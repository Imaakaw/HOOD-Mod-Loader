extends Node
## "Lower detail far away": level of detail for PEOPLE and PROPS only (buildings and streets keep the game's own
## detail, and the game's crowd, traffic and draw distance are never touched):
##   - models: people's and props' meshes switch to their simplified versions (made when the game was exported)
##     sooner, with a per-object LOD bias (GeometryInstance3D.lod_bias = LOD_BIAS instead of 1),
##   - animation: far NPCs animate at fewer frames per second, PSX style (the game itself already does 30 / 20 fps
##     past 12 / 24 m; this makes it 20 / 12 fps). Needs the core patch "far_detail" on npc.gd.
## People = meshes with a skeleton or skin; props = the game's own "prop_culled" group (props, furniture, physics
## props). New ones (NPCs spawning, props placed) are picked up as they appear.
## Switched with "Lower detail far away" in the game's own SETTINGS; saved as "far_detail" in
## user://hood_mods/settings.json. On by default.

const SETTINGS := "user://hood_mods/settings.json"
const NPC_SCRIPT := "res://scripts/npc/npc.gd"
const PROP_GROUP := &"prop_culled"
const LOD_BIAS := 0.15        # < 1 = simpler versions sooner (0.15 ~ 7x sooner)
## [ANIM_NEAR, ANIM_FAR, ANIM_MID_STEP, ANIM_FAR_STEP]: the game's values and ours.
const GAME_ANIM := [12.0, 24.0, 1.0 / 30.0, 1.0 / 20.0]
const FAR_ANIM := [12.0, 24.0, 1.0 / 20.0, 1.0 / 12.0]

var loader
var enabled := true
var tracked_count := 0
var _world: Node
var _tracked := {}            # GeometryInstance3D -> its own lod_bias


func _ready() -> void:
	name = "HoodFarDetail"
	enabled = bool(_read().get("far_detail", true))
	get_tree().node_added.connect(_on_node_added)


func set_enabled(on: bool) -> void:
	enabled = on
	var s := _read()
	s["far_detail"] = on
	DirAccess.make_dir_recursive_absolute(SETTINGS.get_base_dir())
	var f := FileAccess.open(SETTINGS, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(s, "\t"))
	apply()
	if loader != null:
		loader.log_info("lower detail far away " + ("on" if on else "off"))


## Called when a play session's world is ready (hood.world_ready), and when switched.
func apply(world = null) -> void:
	if world is Node and (world as Node).is_inside_tree():
		_world = world
		_tracked.clear()
		for gi in (world as Node).find_children("*", "GeometryInstance3D", true, false):
			_track(gi)
	for gi in _tracked.keys():
		if is_instance_valid(gi):
			(gi as GeometryInstance3D).lod_bias = LOD_BIAS if enabled else float(_tracked[gi])
		else:
			_tracked.erase(gi)
	tracked_count = _tracked.size()
	if loader != null and loader.has_feature("far_detail"):
		var npc = load(NPC_SCRIPT)
		var v: Array = FAR_ANIM if enabled else GAME_ANIM
		for i in 4:
			npc.set(["ANIM_NEAR", "ANIM_FAR", "ANIM_MID_STEP", "ANIM_FAR_STEP"][i], v[i])


func _on_node_added(n: Node) -> void:
	if _world != null and n is GeometryInstance3D and is_instance_valid(_world) and _world.is_ancestor_of(n):
		_track_later.call_deferred(n)   # props join the game's group in their own _ready


func _track_later(n) -> void:
	if is_instance_valid(n) and (n as Node).is_inside_tree() and _track(n) and enabled:
		(n as GeometryInstance3D).lod_bias = LOD_BIAS
		tracked_count = _tracked.size()


## People (skinned meshes) and the game's props only. Returns true if it is now tracked.
func _track(n) -> bool:
	var gi := n as GeometryInstance3D
	if gi == null or _tracked.has(gi):
		return false
	var person := gi is MeshInstance3D and ((gi as MeshInstance3D).skin != null or (gi as MeshInstance3D).skeleton != NodePath(""))
	if not person and not gi.is_in_group(PROP_GROUP):
		return false
	_tracked[gi] = gi.lod_bias
	return true


func _read() -> Dictionary:
	if not FileAccess.file_exists(SETTINGS):
		return {}
	var d = JSON.parse_string(FileAccess.get_file_as_string(SETTINGS))
	return d if d is Dictionary else {}
