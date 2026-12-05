extends Node
## Preload: when a game starts, every character model and every NPC and vehicle scene is loaded on a background
## thread and kept in memory, so the first time someone of a kind appears the game doesn't stop to read it from
## disk (that was a 30-50 ms stutter). Nothing is created or shown; the game uses its own cache as usual.

const DIRS := ["res://assets/Characters", "res://scenes/npc", "res://scenes/vehicles"]
const EXTS := ["glb", "tscn", "scn"]

var loader
var _pending: PackedStringArray = []
var _kept: Array = []   # keeps them in the game's resource cache
var _t0 := 0


func _ready() -> void:
	name = "HoodPreload"
	set_process(false)


## Called when a play session's world is ready (hood.world_ready).
func start(_world = null) -> void:
	if not _kept.is_empty() or not _pending.is_empty():
		return   # already done this run
	_t0 = Time.get_ticks_msec()
	for dir: String in DIRS:
		for f: String in DirAccess.get_files_at(dir):
			var path: String = dir.path_join(f.trim_suffix(".import").trim_suffix(".remap"))
			if path.get_extension() in EXTS and not path in _pending:
				if ResourceLoader.load_threaded_request(path, "", true) == OK:
					_pending.append(path)
	set_process(not _pending.is_empty())


func _process(_delta: float) -> void:
	var i := 0
	while i < _pending.size():
		var status := ResourceLoader.load_threaded_get_status(_pending[i])
		if status == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			i += 1
			continue
		if status == ResourceLoader.THREAD_LOAD_LOADED:
			_kept.append(ResourceLoader.load_threaded_get(_pending[i]))
		_pending.remove_at(i)
	if _pending.is_empty():
		set_process(false)
		if loader != null:
			loader.log_info("preloaded %d character model(s) and NPC/vehicle scene(s) in %d ms" % [_kept.size(),
				Time.get_ticks_msec() - _t0])
