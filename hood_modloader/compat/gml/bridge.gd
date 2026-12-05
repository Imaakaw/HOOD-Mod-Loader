extends RefCounted
## Shared state of the Godot Mod Loader stand-ins: the HOOD Mod Loader core and the Godot Mod Loader mods.

static var core = null          # HoodModLoader (set before any Godot Mod Loader mod starts)
static var mods := {}           # mod id -> manifest
static var _keep: Array = []    # resources made by save_scene() (the resource cache only keeps weak refs)


static func info(msg, mod_name = "") -> void:
	if core != null:
		core.log_info(str(msg), str(mod_name))
	else:
		print("[ModLoader] [%s] %s" % [mod_name, msg])


static func err(msg, mod_name = "") -> void:
	if core != null:
		core.log_error(str(msg), str(mod_name))
	else:
		push_error("[ModLoader] [%s] %s" % [mod_name, msg])


## "res://mods-unpacked/Author-Mod/extensions/x.gd" -> "Author-Mod".
static func mod_of(path: String) -> String:
	var m := RegEx.create_from_string("mods-unpacked/([^/]+)/").search(path)
	return m.get_string(1) if m != null else ""


static func keep(res: Resource) -> void:
	_keep.append(res)
