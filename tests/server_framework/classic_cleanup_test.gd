extends SceneTree

const Classic := preload("res://hood_modloader/classic_mods.gd")


func put(path: String, value: String) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	assert(f != null)
	f.store_string(value)
	f.close()


func _initialize() -> void:
	var root := "user://cleanup_test"
	var source := root.path_join("source")
	var game := ProjectSettings.globalize_path(root.path_join("game"))
	var original := game.path_join("already/personal.txt")
	var altered := game.path_join("changed/modified.txt")
	var locked := game.path_join("locked/owned.txt")
	put(source.path_join("already/personal.txt"), "already there")
	put(original, "already there")
	put(source.path_join("changed/modified.txt"), "original mod file")
	put(source.path_join("locked/owned.txt"), "owned by mod")
	var messages: Array = []
	var log := func(message, _id): messages.append(message)
	var mods := [{"id": "crew_test", "enabled": true, "_classic": {"root": source}}]
	Classic.sync(game, mods, log, log)
	assert(FileAccess.file_exists(locked))
	assert(FileAccess.file_exists(altered))
	var records: Dictionary = Classic._read(Classic.DEPLOY_LIST)
	assert(not records["crew_test"].has("already/personal.txt"))
	assert(records["crew_test"].has("locked/owned.txt"))
	put(altered, "changed by player")
	var can_lock := OS.get_name() == "Linux" and OS.execute("chmod", ["500", locked.get_base_dir()]) == 0
	Classic.sync(game, [], log, log)
	assert(FileAccess.get_file_as_string(original) == "already there")
	assert(FileAccess.get_file_as_string(altered) == "changed by player")
	assert(messages.any(func(msg): return msg.contains("changed after installation")))
	if can_lock:
		assert(FileAccess.file_exists(locked))
		records = Classic._read(Classic.DEPLOY_LIST)
		assert(records["crew_test"].has("locked/owned.txt"))
		assert(messages.any(func(msg): return msg.contains("will retry on next start")))
		assert(OS.execute("chmod", ["700", locked.get_base_dir()]) == 0)
		Classic.sync(game, [], log, log)
		assert(not FileAccess.file_exists(locked))
		assert(not Classic._read(Classic.DEPLOY_LIST).has("crew_test"))
	print("PASS: classic removal preserves pre-existing and modified files, retries failed cleanup")
	quit(0)
