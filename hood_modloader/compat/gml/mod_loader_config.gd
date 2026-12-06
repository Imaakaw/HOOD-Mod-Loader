extends RefCounted
## Stand-in for Godot Mod Loader's ModLoaderConfig: every mod has one config, "default", made of the defaults in
## its config_schema plus user://mod_configs/<mod id>/default.json if the player wrote one.

const Bridge := preload("res://hood_modloader/compat/gml/bridge.gd")


class ModConfig:
	extends RefCounted
	var name := "default"
	var mod_id := ""
	var schema := {}
	var data := {}
	var save_path := ""

	func is_valid() -> bool:
		return true


static func get_current_config(mod_id: String) -> ModConfig:
	return _config(mod_id)


static func get_config(mod_id: String, _config_name := "default") -> ModConfig:
	return _config(mod_id)


static func get_default_config(mod_id: String) -> ModConfig:
	return _config(mod_id)


static func get_current_config_name(_mod_id: String) -> String:
	return "default"


static func get_config_schema(mod_id: String) -> Dictionary:
	var m = Bridge.mods.get(mod_id, {})
	return m.get("_gml", {}).get("config_schema", {}) if m is Dictionary else {}


static func _config(mod_id: String) -> ModConfig:
	var c := ModConfig.new()
	c.mod_id = mod_id
	c.schema = get_config_schema(mod_id)
	c.data = _defaults(c.schema)
	c.save_path = "user://mod_configs/%s/default.json" % mod_id
	if FileAccess.file_exists(c.save_path):
		var saved = JSON.parse_string(FileAccess.get_file_as_string(c.save_path))
		if saved is Dictionary:
			c.data.merge(saved, true)
	return c


static func _defaults(schema) -> Dictionary:
	var out := {}
	if not schema is Dictionary:
		return out
	var props = schema.get("properties", {})
	if not props is Dictionary:
		return out
	for k in props:
		var p = props[k]
		if not p is Dictionary:
			continue
		if p.has("default"):
			out[k] = p["default"]
		elif String(p.get("type", "")) == "object":
			out[k] = _defaults(p)
	return out
