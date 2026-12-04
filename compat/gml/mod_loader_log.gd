extends RefCounted
## Stand-in for Godot Mod Loader's ModLoaderLog: everything goes to hood_modloader.log.

const Bridge := preload("res://hood_modloader/compat/gml/bridge.gd")


static func fatal(message, mod_name = "", _only_once := false) -> void:
	Bridge.err("FATAL: " + str(message), mod_name)


static func error(message, mod_name = "", _only_once := false) -> void:
	Bridge.err(message, mod_name)


static func warning(message, mod_name = "", _only_once := false) -> void:
	Bridge.err("warning: " + str(message), mod_name)


static func info(message, mod_name = "", _only_once := false) -> void:
	Bridge.info(message, mod_name)


static func success(message, mod_name = "", _only_once := false) -> void:
	Bridge.info(message, mod_name)


static func hint(message, mod_name = "", _only_once := false) -> void:
	Bridge.info(message, mod_name)


static func debug(message, mod_name = "", _only_once := false) -> void:
	Bridge.info(message, mod_name)


static func debug_json_print(message, json_printable, mod_name = "", _only_once := false) -> void:
	Bridge.info("%s %s" % [message, JSON.stringify(json_printable, "  ")], mod_name)
