extends RefCounted
## Stand-in for the few ModLoaderUtils helpers mods call directly.


static func file_exists(path: String) -> bool:
	return FileAccess.file_exists(path) or ResourceLoader.exists(path)


static func dir_exists(path: String) -> bool:
	return DirAccess.dir_exists_absolute(path)


static func get_json_as_dict(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var d = JSON.parse_string(FileAccess.get_file_as_string(path))
	return d if d is Dictionary else {}


static func get_file_name_from_path(path: String, make_lower_case := true, remove_extension := false) -> String:
	var n := path.get_file()
	if remove_extension:
		n = n.get_basename()
	return n.to_lower() if make_lower_case else n
