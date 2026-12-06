extends SceneTree

const Universal := preload("res://hood_modloader/compat/universal.gd")


func put(path: String, text: String) -> void:
	assert(DirAccess.make_dir_recursive_absolute(path.get_base_dir()) == OK)
	var file := FileAccess.open(path, FileAccess.WRITE)
	assert(file != null)
	file.store_string(text)
	file.close()


func _initialize() -> void:
	# Fresh install with no ZIPs must not create the directory or print a Godot error.
	assert(not DirAccess.dir_exists_absolute(Universal.UNPACKED))
	Universal.clean_unpacked({})
	assert(not DirAccess.dir_exists_absolute(Universal.UNPACKED))
	# Existing extracted mods still get cleaned when their source ZIP goes away.
	var keep := Universal.UNPACKED.path_join("keep/marker.txt")
	var stale := Universal.UNPACKED.path_join("stale/sub/marker.txt")
	var unrelated := "user://hood_mods/personal.txt"
	put(keep, "active")
	put(stale, "old")
	put(unrelated, "personal")
	Universal.clean_unpacked({"keep": true})
	assert(FileAccess.get_file_as_string(keep) == "active")
	assert(not DirAccess.dir_exists_absolute(Universal.UNPACKED.path_join("stale")))
	assert(FileAccess.get_file_as_string(unrelated) == "personal")
	print("PASS: missing unpacked directory and stale mod cleanup")
	quit(0)
