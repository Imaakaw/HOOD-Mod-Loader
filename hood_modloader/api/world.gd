extends RefCounted
## hood.world: the city is the WorldRuntime scene. Things added here are (re)built every time a play
## session's world becomes ready, on every machine that has the mod (they are local, not networked).
##
##   hood.world.add_block(Vector3(6, 0.4, 6), Transform3D(Basis(), Vector3(12, 0.2, 58)), Color.ORANGE, mod.id)
##   hood.world.add_scene("res://mods/mymod/skatepark.tscn", Transform3D(Basis(), Vector3(40, 0, 10)), mod.id)
##   hood.world.on_ready(func(world): print("city ready"))
##   hood.world_ready.connect(...)   # same, as a signal on hood
##
## Positions are world coordinates: walk there in game and read hood.world.player_position().

var hood
var _content: Array = []      # [{mod, make: Callable() -> Node3D}]
var _ready_cbs: Array[Callable] = []
var current: Node = null      # the WorldRuntime node while a session runs


func _init(api) -> void:
	hood = api


func on_ready(callback: Callable) -> void:
	_ready_cbs.append(callback)
	if is_instance_valid(current):
		callback.call(current)


## Adds a scene (PackedScene or res:// path) to the city at `xform`.
func add_scene(scene: Variant, xform := Transform3D.IDENTITY, mod_id := "") -> void:
	var packed: PackedScene = load(scene) if scene is String else scene
	if packed == null:
		hood.log_error("world.add_scene: cannot load %s" % [scene], mod_id)
		return
	add_node(func() -> Node3D:
		var n := packed.instantiate() as Node3D
		if n != null:
			n.transform = xform
		return n, mod_id)


## Adds a solid coloured box (floor, wall, ramp...): quick map edits without the editor.
func add_block(size: Vector3, xform := Transform3D.IDENTITY, color := Color(0.5, 0.5, 0.5), mod_id := "") -> void:
	add_node(func() -> Node3D: return make_block(size, xform, color), mod_id)


## Adds whatever `make()` returns (called again for every new session).
func add_node(make: Callable, mod_id := "") -> void:
	_content.append({"mod": mod_id, "make": make})
	if is_instance_valid(current):
		_spawn_one(_content[-1])


static func make_block(size: Vector3, xform := Transform3D.IDENTITY, color := Color(0.5, 0.5, 0.5)) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.transform = xform
	var mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	box.material = mat
	mesh.mesh = box
	body.add_child(mesh)
	var shape := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	shape.shape = bs
	body.add_child(shape)
	return body


func player_position() -> Vector3:
	var p := hood.player() as Node3D
	return p.global_position if p != null else Vector3.ZERO


func _root() -> Node3D:
	if not is_instance_valid(current):
		return null
	var r := current.get_node_or_null(^"HoodModContent") as Node3D
	if r == null:
		r = Node3D.new()
		r.name = "HoodModContent"
		current.add_child(r)
	return r


func _spawn_one(entry: Dictionary) -> void:
	var root := _root()
	if root == null:
		return
	var n = (entry["make"] as Callable).call()
	if n is Node:
		hood.track(n, String(entry["mod"]))
		root.add_child(n)
	else:
		hood.log_error("world content factory returned no node", entry["mod"])


# ------------------------------------------------------------- hook (called from patched WorldRuntime)

func _on_world_ready(world: Node) -> void:
	current = world
	_build.call_deferred(world)


func _build(world: Node) -> void:
	if not is_instance_valid(world):
		return
	for entry in _content:
		_spawn_one(entry)
	if not _content.is_empty():
		hood.log_info("world ready: %d mod object(s) added" % _content.size())
	hood.world_ready.emit(world)
	for cb in _ready_cbs:
		cb.call(world)
