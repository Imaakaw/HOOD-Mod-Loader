extends Node
## Warm the game's resource cache after world setup without starting a batch of concurrent imports.
## Resources are held for the rest of the run so later NPC/vehicle spawns can reuse them.

const DIRS := ["res://assets/Characters", "res://scenes/npc", "res://scenes/vehicles"]
const EXTS := ["glb", "tscn", "scn"]
const WARMUP_DELAY_MS := 1500

var loader
var _paths := PackedStringArray()
var _next := 0
var _active := ""
var _kept: Array[Resource] = []
var _started := false
var _t0 := 0


func _ready() -> void:
	name = "HoodPreload"
	set_process(false)


## Called once the world is ready; leave the first frames to the game.
func start(_world = null) -> void:
	if _started:
		return
	_started = true
	_t0 = Time.get_ticks_msec()
	set_process(true)


func _collect_paths() -> PackedStringArray:
	var paths := PackedStringArray()
	var seen := {}
	for dir: String in DIRS:
		if not DirAccess.dir_exists_absolute(dir):
			continue
		for f: String in DirAccess.get_files_at(dir):
			var path := dir.path_join(f.trim_suffix(".import").trim_suffix(".remap"))
			if path.get_extension() in EXTS and not seen.has(path):
				paths.append(path)
				seen[path] = true
	return paths


func _process(_delta: float) -> void:
	if Time.get_ticks_msec() - _t0 < WARMUP_DELAY_MS:
		return
	if _paths.is_empty() and _next == 0:
		_paths = _collect_paths()
	if not _active.is_empty():
		var status := ResourceLoader.load_threaded_get_status(_active)
		if status == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			return
		if status == ResourceLoader.THREAD_LOAD_LOADED:
			var resource := ResourceLoader.load_threaded_get(_active)
			if resource != null:
				_kept.append(resource)
		_active = ""
		# Do not consume one load and schedule the next on the same frame.
		return
	if _next < _paths.size():
		var path := _paths[_next]
		_next += 1
		if ResourceLoader.load_threaded_request(path, "", false) == OK:
			_active = path
		return
	_paths.clear()
	set_process(false)
	if loader != null:
		loader.log_info("preloaded %d character model(s) and NPC/vehicle scene(s) over %d ms" % [_kept.size(),
			Time.get_ticks_msec() - _t0])
