extends RefCounted
## Engine-only launch options, shared by the early loader and the server runtime.

static func requested(args: PackedStringArray) -> bool:
	return args.has("--hood-server")


static func files_dir(args: PackedStringArray, fallback: String) -> String:
	for arg in args:
		if arg.begins_with("--hood-server-dir="):
			var path := arg.trim_prefix("--hood-server-dir=").strip_edges()
			if not path.is_empty():
				return path.simplify_path()
	return fallback


static func mods_dir(args: PackedStringArray, fallback: String) -> String:
	var directory := files_dir(args, fallback)
	var same_folder := directory.simplify_path().replace("\\", "/").trim_suffix("/")
	var game_folder := fallback.simplify_path().replace("\\", "/").trim_suffix("/")
	if OS.get_name() == "Windows":
		same_folder = same_folder.to_lower()
		game_folder = game_folder.to_lower()
	return directory.path_join("server_mods" if same_folder == game_folder else "mods")
