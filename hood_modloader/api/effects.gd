extends Node
## hood.effects: effects for drugs, alcohol, hits... in a few lines of a mod.
##
##   hood.effects.screen("wobble", 30.0)                  # only the affected player sees it
##   hood.effects.screen("colors", 30.0, 0.8, player)     # on another player's screen (from the server)
##   hood.effects.hallucinate("clones", 25.0)             # people around you seen two or three times (only you)
##   hood.effects.collapse(player, 8.0)                   # falls to the ground and convulses: EVERYONE sees it
##   hood.effects.on_use(&"joint", func(player, item_id): ...)   # server: someone ate/drank/used that item ("*" = any)
##   hood.effects.clear()                                 # stop every screen effect and hallucination here
##
## Screen kinds: "wobble" (the picture waves), "colors" (colours drift), "double" (double vision), "tunnel" (dark edges,
## bright centre), "blur". They fade in and out and can be stacked. Strength 0..1.
## Screen effects and hallucinations are LOCAL (nothing is sent to the others; their world doesn't change).
## collapse() uses the game's own ragdoll (the server knocks the player down, every PC sees it) and every PC shakes the
## body while it lies there: what you hallucinate is yours alone, the convulsing body on the floor is real for all.

const CH := "loader"
const KINDS := ["wobble", "colors", "double", "tunnel", "blur"]
const SHADER := """
shader_type canvas_item;
uniform sampler2D screen : hint_screen_texture, filter_linear_mipmap;
uniform float wobble = 0.0;
uniform float colors = 0.0;
uniform float double_vision = 0.0;
uniform float tunnel = 0.0;
uniform float blur = 0.0;
uniform float t = 0.0;
vec3 hue(vec3 c, float a) {
	const vec3 k = vec3(0.57735);
	float ca = cos(a);
	return c * ca + cross(k, c) * sin(a) + k * dot(k, c) * (1.0 - ca);
}
void fragment() {
	vec2 uv = SCREEN_UV;
	uv += wobble * 0.012 * vec2(sin(uv.y * 18.0 + t * 2.3), cos(uv.x * 14.0 + t * 1.7));
	vec3 c = textureLod(screen, uv, blur * 3.0).rgb;
	if (double_vision > 0.0) {
		vec2 off = double_vision * 0.025 * vec2(sin(t * 0.9), cos(t * 0.7));
		c = mix(c, textureLod(screen, uv + off, blur * 3.0).rgb, 0.45 * clamp(double_vision, 0.0, 1.0));
	}
	c = mix(c, hue(c, t * 0.8), clamp(colors, 0.0, 1.0));
	c = mix(c, c * vec3(1.2, 0.9, 1.25), colors * 0.4);
	float edge = smoothstep(0.25, 0.85, distance(SCREEN_UV, vec2(0.5)));
	c *= 1.0 - tunnel * edge * 0.9;
	COLOR = vec4(c, 1.0);
}
"""

var hood
var _layer: CanvasLayer
var _rect: ColorRect
var _mat: ShaderMaterial
var _screen := []           # [kind, strength, start ms, end ms]
var _clones_until := 0
var _clone_t := 0.0
var _ghosts := []           # [Node3D, end ms]
var _shaking := {}          # peer id -> end ms (bodies shaking on this PC)
var _use_handlers := {}     # item id or "*" -> [Callable(player, item_id)]


func _init(api) -> void:
	hood = api


func _ready() -> void:
	_layer = CanvasLayer.new()
	_layer.layer = 40   # over the world, under the game's windows and the loader's screens
	add_child(_layer)
	_rect = ColorRect.new()
	_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sh := Shader.new()
	sh.code = SHADER
	_mat = ShaderMaterial.new()
	_mat.shader = sh
	_rect.material = _mat
	_rect.visible = false
	_layer.add_child(_rect)
	var net = hood.loader.net
	if net != null:
		net.on(CH, "fx_screen", func(from: int, d: Variant) -> void:
			if from == 1 and d is Array and d.size() == 3:
				screen(String(d[0]), float(d[1]), float(d[2])))
		net.on(CH, "fx_halluc", func(from: int, d: Variant) -> void:
			if from == 1 and d is Array and d.size() == 2:
				hallucinate(String(d[0]), float(d[1])))
		net.on(CH, "fx_convulse", func(from: int, d: Variant) -> void:
			if from == 1 and d is Array and d.size() == 2:
				_shake(int(d[0]), float(d[1])))
		net.on(CH, "fx_collapse", func(from: int, d: Variant) -> void:
			if hood.net.is_host() and (d is float or d is int):
				collapse(player_of(from), float(d)))   # a player may only knock down HIMSELF
	set_process(false)


# ------------------------------------------------------------------------------------------------ screen

## A screen effect on this PC, or on `player`'s PC when called on the server for someone else.
func screen(kind: String, seconds: float, strength := 1.0, player: Node = null) -> void:
	if not kind in KINDS or seconds <= 0.0:
		return
	if player != null and not _is_me(player):
		_send(player, "fx_screen", [kind, seconds, strength])
		return
	var now := Time.get_ticks_msec()
	_screen.append([kind, clampf(strength, 0.0, 1.5), now, now + int(seconds * 1000.0)])
	_rect.visible = true
	set_process(true)


## Hallucinations (only this player sees them). "clones": the people around you, seen two or three times.
func hallucinate(kind: String, seconds: float, player: Node = null) -> void:
	if kind != "clones" or seconds <= 0.0:
		return
	if player != null and not _is_me(player):
		_send(player, "fx_halluc", [kind, seconds])
		return
	_clones_until = maxi(_clones_until, Time.get_ticks_msec() + int(seconds * 1000.0))
	set_process(true)


func clear() -> void:
	_screen.clear()
	_clones_until = 0
	for g in _ghosts:
		if is_instance_valid(g[0]):
			g[0].queue_free()
	_ghosts.clear()


# ------------------------------------------------------------------------------------------------ body

## Falls to the ground and convulses for `seconds`; everyone sees it. On the server any player; on a player's PC only
## himself (the server is asked).
func collapse(player: Node, seconds: float, convulse := true) -> void:
	if player == null or seconds <= 0.0:
		return
	if not hood.net.is_host():
		if _is_me(player):
			hood.net.send_to_host(CH, "fx_collapse", seconds)
		return
	if player.has_method("apply_prop_knock"):
		player.call("apply_prop_knock", Vector3.ZERO, (player as Node3D).global_position, seconds)
	if convulse:
		var peer := int(player.get("peer_id"))
		_shake(peer, seconds)
		if hood.net.is_online():
			hood.loader.net.broadcast(CH, "fx_convulse", [peer, seconds])


func _shake(peer: int, seconds: float) -> void:
	_shaking[peer] = Time.get_ticks_msec() + int(seconds * 1000.0)
	set_process(true)


# ------------------------------------------------------------------------------------------------ item use

## Server: `callback(player, item_id)` when someone eats, drinks or uses `item_id` ("*" = any item).
func on_use(item_id: Variant, callback: Callable) -> void:
	(_use_handlers.get_or_add(String(item_id), []) as Array).append(callback)


func item_used(player: Node, item_id: StringName) -> void:
	for key in [String(item_id), "*"]:
		for cb in _use_handlers.get(key, []):
			(cb as Callable).call(player, item_id)


# ------------------------------------------------------------------------------------------------ every frame

func _process(delta: float) -> void:
	var now := Time.get_ticks_msec()
	# screen: each kind takes the strongest running effect, faded in (1.5 s) and out (3 s)
	var amount := {}
	for e in _screen.duplicate():
		if now >= int(e[3]):
			_screen.erase(e)
			continue
		var fade := minf(clampf((now - int(e[2])) / 1500.0, 0.0, 1.0), clampf((int(e[3]) - now) / 3000.0, 0.0, 1.0))
		amount[e[0]] = maxf(float(amount.get(e[0], 0.0)), float(e[1]) * fade)
	for k in KINDS:
		_mat.set_shader_parameter("double_vision" if k == "double" else k, float(amount.get(k, 0.0)))
	_mat.set_shader_parameter("t", now / 1000.0)
	_rect.visible = not _screen.is_empty()
	# hallucinated clones of people near me
	if now < _clones_until:
		_clone_t -= delta
		if _clone_t <= 0.0:
			_clone_t = 1.2
			_spawn_ghosts()
	for g in _ghosts.duplicate():
		var node: Node3D = g[0]
		if not is_instance_valid(node) or now >= int(g[1]):
			if is_instance_valid(node):
				node.queue_free()
			_ghosts.erase(g)
			continue
		node.global_position += Vector3(sin(now / 400.0 + node.get_instance_id()), 0.0, cos(now / 500.0)) * delta * 0.6
	# convulsing bodies: small random kicks to the ragdoll while it lies there
	for peer in _shaking.keys():
		var p := player_of(peer)
		if now >= int(_shaking[peer]) or p == null:
			_shaking.erase(peer)
			continue
		var ch = p.get("character")
		if ch == null or not ch.has_method("physical_rids") or not bool(p.call("is_ragdolling")):
			continue
		# twitch single limbs, not the whole body (a whole-body push every frame launches it into the sky)
		for rid: RID in ch.call("physical_rids"):
			if randf() < 0.25:
				var mass := float(PhysicsServer3D.body_get_param(rid, PhysicsServer3D.BODY_PARAM_MASS))
				var kick := Vector3(randf_range(-1, 1), randf_range(-0.4, 0.5), randf_range(-1, 1)) * mass * 1.4
				PhysicsServer3D.body_apply_central_impulse(rid, kick)
	if _screen.is_empty() and now >= _clones_until and _ghosts.is_empty() and _shaking.is_empty():
		set_process(false)


## Up to 3 people within 25 m get a see-through copy of their look next to them, drifting, for a few seconds.
func _spawn_ghosts() -> void:
	var me := UIManager.local_player as Node3D
	if me == null:
		return
	var made := 0
	for n in get_tree().get_nodes_in_group(&"npc"):
		if made >= 3 or _ghosts.size() >= 9:
			break
		var body := n as Node3D
		if body == null or body.global_position.distance_to(me.global_position) > 25.0 or randf() < 0.5:
			continue
		var look = body.get("character")
		if not look is Node3D:
			continue
		var ghost := (look as Node3D).duplicate(0) as Node3D   # a frozen copy of how they look right now
		if ghost == null:
			continue
		WorldRuntime.current.add_child(ghost)   # the 3D world lives in a SubViewport, not in current_scene
		ghost.global_transform = (look as Node3D).global_transform
		ghost.global_position += Vector3(randf_range(-1.6, 1.6), 0.0, randf_range(-1.6, 1.6))
		for m in ghost.find_children("*", "GeometryInstance3D", true, false):
			(m as GeometryInstance3D).transparency = 0.45
			(m as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_ghosts.append([ghost, Time.get_ticks_msec() + randi_range(2500, 5000)])
		made += 1


# ------------------------------------------------------------------------------------------------ helpers

func _is_me(player: Node) -> bool:
	return player == UIManager.local_player or not hood.net.is_online()


func _send(player: Node, channel: String, data: Variant) -> void:
	if hood.net.is_host():
		hood.loader.net.send_to(int(player.get("peer_id")), CH, channel, data)


## The Player node of a peer id (1 = host), or null.
func player_of(peer: int) -> Node:
	var w := WorldRuntime.current
	if w == null or w.players_root == null:
		return null
	for p in w.players_root.get_children():
		if p is Player and (p as Player).peer_id == peer:
			return p
	return null
