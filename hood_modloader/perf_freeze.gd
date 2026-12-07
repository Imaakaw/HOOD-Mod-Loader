extends Node
## "Freeze what you can't see". Things you can't see stop costing anything until you can see them again:
##   - people and cars ("movers") out of view PAUSE where they are (still drawn, with their shadow, so nothing pops
##     in when you turn round). They only ever VANISH after OCCLUDED_GRACE seconds IN A ROW hidden behind a
##     structure (line of sight from your camera); the moment they aren't behind one any more they are back, still
##     walking/driving from where they were,
##   - other objects with scripts (doors, storage, trash bags...) that are out of view PAUSE,
##   - a grace time first (OUT_GRACE), so whatever you just turned away from is still moving if you look back,
##   - people and cars that just appeared around you keep moving for SPAWN_GRACE seconds, seen or not,
##   - never within NEAR metres of you (the street around you stays alive), never the players, police, chases,
##     missions, gangs, robbers, projectiles.
## Co-op: vanishing is only on your screen. Pausing looks through EVERY player's eyes: something pauses only if no
## player is near it or facing it (other players' view is taken as wide as 2 x REMOTE_HALF_DEG).
## Godot already skips drawing what is outside the camera; this saves the scripts, physics and animation of
## everything you can't see, plus the drawing (and shadows) of people and cars hidden behind buildings.
## Switched with "Freeze what you can't see" in the game's own SETTINGS; saved as "freeze_offscreen" in
## user://hood_mods/settings.json. Off by default.

const SETTINGS := "user://hood_mods/settings.json"
const NEAR := 35.0             # closer than this to you: always running and visible
const MARGIN_DEG := 22.0       # extra view angle on each side counted as "in view"
const WAKE_MARGIN_DEG := 30.0  # a bit wider to come back (no flicker at the edge)
const OUT_GRACE := 3.0         # seconds out of view before pausing
const SPAWN_GRACE := 15.0      # a person/car that just appeared keeps moving this long, seen or not
const OCCLUDED_GRACE := 30.0   # seconds in a row behind a structure before a person/car may vanish
const REMOTE_NEAR := 40.0      # other players: closer than this, always running
const REMOTE_HALF_DEG := 85.0  # other players: anything in front of them counts as seen
const MOVERS_PER_FRAME := 40   # people/cars checked per frame (spread over frames)
const PROPS_PER_FRAME := 160   # objects checked per frame
const RAYS_PER_FRAME := 24     # line-of-sight rays per frame
const CHANGES_PER_FRAME := 4   # people/cars paused, woken, hidden or shown per frame (~2 ms each; 96 at once = 155 ms)
const KEEP_FOR_WAKING := 2     # pausing/hiding only uses the budget above this, so waking always has room
const EYE := Vector3(0, 1.3, 0)
const SKIP_WORDS := ["police", "cop", "chase", "mission", "heist", "gang", "robber", "projectile", "grenade", "bomb",
	"player", "viewmodel", "camera", "director", "quest", "tutorial", "taxi_fare", "explosion", "radio", "nav",
	"spawner", "manager", "stream"]
## Objects (not people or cars) that may be paused: only the game's physical props, by script folder or file.
const WORLD_OBJECT_DIRS := ["res://scripts/props/"]
## Props whose processing is game logic on the host (money printing, plants growing, cooking, crafting, casino games,
## dropped items despawning, loot refills...): pausing them would stop the economy while nobody looks. Never paused.
const KEEP_RUNNING := ["productproduce", "money_printer", "printer_table", "zakaria", "crafting", "kitchen",
	"microwave", "grinder", "chute", "casino", "billiard", "/atm.", "item_pickup", "dumpster", "irrigation"]
const WORLD_OBJECT_FILES := ["res://scripts/gameplay/storage_volume.gd"]
const START_DELAY := 15.0      # seconds after a world is ready before anything is touched (it's still loading)

# per-node state: [last seen by you (ms), last seen by anyone (ms), line of sight clear, hidden by us, its visible,
#                  paused by us, its process_mode, occluded (in view but behind something), was processing,
#                  was physics-processing, behind a structure since (ms, 0 = not)]
enum { SEEN, ANY_SEEN, LOS, HIDDEN, VIS, PAUSED, MODE, OCCL, PROC, PHYS, OCC_SINCE, BORN }

var loader
var enabled := false
var frozen_count := 0
var hidden_count := 0
## How many pauses, resumes, hides and shows so far (to tell stutters apart).
var toggles := 0
var _budget := 999   # changes left this frame (thaw_all, outside _process, has no limit)

var _world: Node
var _movers: Array = []
var _props: Array = []
var _st := {}
var _never := {}
var _skip_cache := {}
var _cursor := 0
var _mcursor := 0
var _others: Array = []
var _players_at := 0
var _start_at := 0
var _remote_cos := cos(deg_to_rad(REMOTE_HALF_DEG))
var _ray := PhysicsRayQueryParameters3D.new()


func _ready() -> void:
	name = "HoodFreeze"
	process_mode = Node.PROCESS_MODE_ALWAYS
	enabled = bool(_read().get("freeze_offscreen", false))
	_ray.collide_with_areas = false
	_ray.hit_back_faces = false
	get_tree().node_added.connect(_on_node_added)


func set_enabled(on: bool) -> void:
	enabled = on
	var s := _read()
	s["freeze_offscreen"] = on
	DirAccess.make_dir_recursive_absolute(SETTINGS.get_base_dir())
	var f := FileAccess.open(SETTINGS, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(s, "\t"))
	if not on:
		thaw_all()
	if loader != null:
		loader.log_info("freeze what you can't see " + ("on" if on else "off"))


## Called when a play session's world is ready (hood.world_ready).
func on_world_ready(world: Node) -> void:
	_world = world
	_start_at = Time.get_ticks_msec() + int(START_DELAY * 1000.0)
	_movers.clear()
	_props.clear()
	_st.clear()
	_never.clear()
	frozen_count = 0
	hidden_count = 0
	for n in world.find_children("*", "Node3D", true, false):
		_consider(n)
	if loader != null:
		loader.log_info("freeze: %d people/car(s), %d object(s) watched" % [_movers.size(), _props.size()])


## Everything back as it was (option turned off).
func thaw_all() -> void:
	_budget = 1 << 30   # everything back at once when switched off
	for n in _st.keys():
		var st: Array = _st[n]
		if is_instance_valid(n):
			_show(n, st)
			_resume(n, st)
		st[HIDDEN] = false
		st[PAUSED] = false
	frozen_count = 0
	hidden_count = 0


func _process(_delta: float) -> void:
	if not enabled or _world == null or not is_instance_valid(_world) or not _world.is_inside_tree():
		return
	var now := Time.get_ticks_msec()
	if now < _start_at:
		return
	var dedicated := DisplayServer.get_name() == "headless"
	var cam := _world.get_viewport().get_camera_3d()
	if cam == null and not dedicated:
		return
	if now >= _players_at:
		_players_at = now + 300
		_refresh_others()
	# A dedicated host has no player camera. Use every connected player's view and never
	# hide entities globally on the server; clients apply their own local visibility culling.
	var cpos := Vector3.ZERO
	var fwd := Vector3.ZERO
	var in_cos := -1.0
	var wake_cos := -1.0
	var space: PhysicsDirectSpaceState3D = null
	var rays := 0
	if not dedicated:
		cpos = cam.global_position
		fwd = -cam.global_transform.basis.z
		var aspect := 16.0 / 9.0
		var vp := _world.get_viewport()
		if vp is SubViewport and (vp as SubViewport).size.y > 0:
			aspect = float((vp as SubViewport).size.x) / float((vp as SubViewport).size.y)
		var half := rad_to_deg(atan(tan(deg_to_rad(cam.fov * 0.5)) * aspect))
		in_cos = cos(deg_to_rad(minf(half + MARGIN_DEG, 179.0)))
		wake_cos = cos(deg_to_rad(minf(half + WAKE_MARGIN_DEG, 179.0)))
		space = cam.get_world_3d().direct_space_state
		rays = RAYS_PER_FRAME
	_budget = CHANGES_PER_FRAME
	# people and cars: a slice per frame, line of sight within the ray budget
	for k in mini(MOVERS_PER_FRAME, _movers.size()):
		if _movers.is_empty():
			break
		if _mcursor >= _movers.size():
			_mcursor = 0
		var m = _movers[_mcursor]
		if not is_instance_valid(m) or not (m as Node).is_inside_tree():
			_forget(m)
			_movers.remove_at(_mcursor)
			continue
		_mcursor += 1
		var node := m as Node3D
		var st: Array = _st[node]
		var pos := node.global_position
		var seen := false
		if dedicated:
			seen = not _others.is_empty() and _seen_by_others(pos)
			st[OCCL] = false
			st[OCC_SINCE] = 0
			if st[HIDDEN]:
				_show(node, st)
		else:
			var d := cpos.distance_to(pos)
			var asleep: bool = st[HIDDEN] or st[PAUSED]
			var in_view := fwd.dot((pos - cpos) / maxf(d, 0.001)) > (wake_cos if asleep else in_cos)
			seen = d < NEAR
			st[OCCL] = false
			if not seen and in_view:
				if rays >= 2:
					rays -= 2
					st[LOS] = _line_of_sight(space, cpos, node)
					seen = st[LOS]
					st[OCCL] = not seen
			if seen:
				st[SEEN] = now
			# vanishing: ONLY after OCCLUDED_GRACE seconds in a row behind a structure
			if st[OCCL]:
				if int(st[OCC_SINCE]) == 0:
					st[OCC_SINCE] = now
			else:
				st[OCC_SINCE] = 0
			if not st[OCCL]:
				_show(node, st)
			elif not st[HIDDEN] and now - int(st[OCC_SINCE]) >= OCCLUDED_GRACE * 1000.0:
				_hide(node, st)
		var any := seen
		if not dedicated:
			any = seen or (not _others.is_empty() and _seen_by_others(pos))
		if any:
			st[ANY_SEEN] = now
			_resume(node, st)
		elif not st[PAUSED] and now - int(st[ANY_SEEN]) > OUT_GRACE * 1000.0 and now - int(st[BORN]) > SPAWN_GRACE * 1000.0:
			_pause(node, st)
	# other objects: a slice per frame, out of view = paused (they stay visible)
	for k in mini(PROPS_PER_FRAME, _props.size()):
		if _props.is_empty():
			break
		if _cursor >= _props.size():
			_cursor = 0
		var o = _props[_cursor]
		if not is_instance_valid(o) or not (o as Node).is_inside_tree():
			_forget(o)
			_props.remove_at(_cursor)
			continue
		_cursor += 1
		var node := o as Node3D
		var st: Array = _st[node]
		var pos := node.global_position
		var any: bool
		if dedicated:
			any = not _others.is_empty() and _seen_by_others(pos)
		else:
			var d := cpos.distance_to(pos)
			any = d < NEAR or fwd.dot((pos - cpos) / maxf(d, 0.001)) > (wake_cos if st[PAUSED] else in_cos) or (not _others.is_empty() and _seen_by_others(pos))
		if any:
			st[ANY_SEEN] = now
			_resume(node, st)
		elif not st[PAUSED] and now - int(st[ANY_SEEN]) > OUT_GRACE * 1000.0:
			_pause(node, st)

func _forget(n) -> void:
	if _st.has(n):
		var st: Array = _st[n]
		if st[PAUSED]:
			frozen_count -= 1
		if st[HIDDEN]:
			hidden_count -= 1
		_st.erase(n)


## Clear line from the camera to the mover's body (two rays: chest, and head shifted sideways): only walls,
## buildings and other static things block it; people, cars and loose objects in between don't.
func _line_of_sight(space: PhysicsDirectSpaceState3D, from: Vector3, node: Node3D) -> bool:
	var excl: Array[RID] = []
	if node is CollisionObject3D:
		excl.append((node as CollisionObject3D).get_rid())
	_ray.exclude = excl
	var side := node.global_transform.basis.x.normalized() * 0.5
	for target in [node.global_position + EYE, node.global_position + EYE * 1.35 + side]:
		_ray.from = from
		_ray.to = target
		var hit := space.intersect_ray(_ray)
		if hit.is_empty() or not (hit["collider"] is StaticBody3D or hit["collider"] is AnimatableBody3D or hit["collider"] is CSGShape3D):
			return true
	return false


func _hide(n: Node3D, st: Array) -> void:
	if st[HIDDEN] or _budget <= KEEP_FOR_WAKING:
		return
	_budget -= 1
	st[VIS] = n.visible
	n.visible = false
	st[HIDDEN] = true
	hidden_count += 1
	toggles += 1


func _show(n: Node3D, st: Array) -> void:
	if not st[HIDDEN] or _budget <= 0:
		return
	_budget -= 1
	if not n.visible:
		n.visible = st[VIS]
	st[HIDDEN] = false
	hidden_count -= 1
	toggles += 1


## The thing and everything on it (its parts, wheels, the items in a cabinet) stop: scripts, animation and physics.
## People and cars: the whole thing stops (scripts, animation, physics) - costly to switch (~2 ms: it leaves the
## physics world and tells every child), so few per frame. Objects: only their own script stops - nearly free.
func _pause(n: Node3D, st: Array) -> void:
	if st[PAUSED]:
		return
	if n.process_mode == Node.PROCESS_MODE_DISABLED or n.process_mode == Node.PROCESS_MODE_ALWAYS:
		return
	if _is_mover(n):
		# far traffic in the game's cheap mode costs nothing; paused, its guide point runs up to 80 m ahead and the car
		# jumps there when it wakes
		if _budget <= KEEP_FOR_WAKING or (n is Vehicle and (n as Vehicle)._traffic_culled):
			return
		_budget -= 1
		st[MODE] = n.process_mode
		n.process_mode = Node.PROCESS_MODE_DISABLED
	else:
		st[PROC] = n.is_processing()
		st[PHYS] = n.is_physics_processing()
		if not (st[PROC] or st[PHYS]):
			return
		n.set_process(false)
		n.set_physics_process(false)
	st[PAUSED] = true
	frozen_count += 1
	toggles += 1


func _resume(n: Node3D, st: Array) -> void:
	if not st[PAUSED]:
		return
	if _is_mover(n):
		if _budget <= 0:
			return
		_budget -= 1
		n.process_mode = st[MODE]
	else:
		if st[PROC]:
			n.set_process(true)
		if st[PHYS]:
			n.set_physics_process(true)
	st[PAUSED] = false
	frozen_count -= 1
	toggles += 1


static func _is_mover(n: Node) -> bool:
	return n is CharacterBody3D or n is VehicleBody3D


## Other players' eyes: [position, facing] for every player in the world except the local one.
func _refresh_others() -> void:
	_others.clear()
	var root := _world.get_node_or_null(^"Entities/Players")
	if root == null:
		return
	var me := str(multiplayer.get_unique_id()) if multiplayer.has_multiplayer_peer() else ""
	for pl in root.get_children():
		if not pl is Node3D or str(pl.name) == me:
			continue
		var eye := pl.get_node_or_null(^"CameraPivot/Head") as Node3D
		if eye == null:
			eye = pl as Node3D
		_others.append([eye.global_position, -eye.global_transform.basis.z])


func _seen_by_others(p: Vector3) -> bool:
	for o in _others:
		var op: Vector3 = o[0]
		var d := op.distance_to(p)
		if d < REMOTE_NEAR or (o[1] as Vector3).dot((p - op) / maxf(d, 0.001)) > _remote_cos:
			return true
	return false


func _on_node_added(n: Node) -> void:
	if _world != null and n is Node3D and n.get_script() != null and _world.is_ancestor_of(n):
		_consider(n)


func _consider(n: Node) -> void:
	if _st.has(n) or n.get_script() == null:
		return
	var path := String(n.get_script().resource_path)
	if not _skip_cache.has(path):
		var low := path.to_lower()
		var skip := false
		for w in SKIP_WORDS + KEEP_RUNNING:
			if low.contains(w):
				skip = true
				break
		_skip_cache[path] = skip
	if String(n.get_path()).contains("/Players/"):
		return
	var mover := n is CharacterBody3D or n is VehicleBody3D
	# only things IN the world: people, cars and the game's physical objects. Never the game's systems (the NPC
	# navigation baker, streamers, directors...): pausing one of those would stop the game itself.
	if not mover and not n is RigidBody3D and not _is_world_object(path):
		return
	if bool(_skip_cache[path]):
		if mover and not _never.has(n):
			_never[n] = true   # a police car: its insides are left alone too
			n.tree_exiting.connect(func(): _never.erase(n), CONNECT_ONE_SHOT)   # gone cars no longer pile up here
		return
	# inside a person or a car (its parts, its wheels) or inside one never touched: it follows that one
	var p := n.get_parent()
	while p != null and p != _world:
		if _never.has(p) or (_st.has(p) and _is_mover(p)):
			return
		p = p.get_parent()
	var now := Time.get_ticks_msec()
	_st[n] = [now, now, true, false, true, false, Node.PROCESS_MODE_INHERIT, false, false, false, 0, now]
	if mover:
		_movers.append(n)
	else:
		_props.append(n)


static func _is_world_object(path: String) -> bool:
	for dir in WORLD_OBJECT_DIRS:
		if path.begins_with(dir):
			return true
	return path in WORLD_OBJECT_FILES


func _read() -> Dictionary:
	if not FileAccess.file_exists(SETTINGS):
		return {}
	var d = JSON.parse_string(FileAccess.get_file_as_string(SETTINGS))
	return d if d is Dictionary else {}
