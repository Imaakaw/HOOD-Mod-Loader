extends RefCounted
## Stand-in for the old (5.x) Godot Mod Loader API that lived on the ModLoader autoload.

const Bridge := preload("res://hood_modloader/compat/gml/bridge.gd")
const Mod := preload("res://hood_modloader/compat/gml/mod_loader_mod.gd")
const Config := preload("res://hood_modloader/compat/gml/mod_loader_config.gd")


static func install_script_extension(child_script_path: String) -> void:
	Mod.install_script_extension(child_script_path)


static func add_translation_from_resource(resource_path: String) -> void:
	Mod.add_translation(resource_path)


static func append_node_in_scene(modified_scene: Node, node_name := "", node_parent = null,
		instance_path := "", is_visible := true) -> void:
	Mod.append_node_in_scene(modified_scene, node_name, node_parent, instance_path, is_visible)


static func save_scene(modified_scene: Node, scene_path: String) -> void:
	Mod.save_scene(modified_scene, scene_path)


static func mod_log(text, mod_name = "Unknown-Mod", _pretty := false) -> void:
	Bridge.info(text, mod_name)


static func get_mod_config(mod_id := "", key := ""):
	var data: Dictionary = Config.get_current_config(mod_id).data
	return data.get(key) if key != "" else data
