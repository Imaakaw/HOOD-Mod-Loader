extends RefCounted
## Stand-in for Godot Mod Loader's ModLoaderMod (the calls mods use most).

const Bridge := preload("res://hood_modloader/compat/gml/bridge.gd")


static func install_script_extension(child_script_path: String) -> void:
	if Bridge.core != null:
		Bridge.core.extend_script(child_script_path, Bridge.mod_of(child_script_path))


static func install_script_hooks(_vanilla_script_path: String, hook_script_path: String) -> void:
	Bridge.err("install_script_hooks is not supported by HOOD Mod Loader; use install_script_extension (%s)"
		% hook_script_path, Bridge.mod_of(hook_script_path))


static func add_hook(_mod_callable: Callable, script_path: String, method_name: String) -> void:
	Bridge.err("add_hook is not supported by HOOD Mod Loader (%s.%s); use install_script_extension"
		% [script_path, method_name])


static func register_global_classes_from_array(_new_global_classes: Array) -> void:
	pass


static func add_translation(resource_path: String) -> void:
	var t = load(resource_path)
	if t is Translation:
		TranslationServer.add_translation(t)
	else:
		Bridge.err("cannot load translation " + resource_path, Bridge.mod_of(resource_path))


## Loads a game scene, lets `edit_callable` change it, and makes the game use the changed one.
static func extend_scene(scene_vanilla_path: String, edit_callable: Callable) -> void:
	var ps := load(scene_vanilla_path) as PackedScene
	if ps == null:
		Bridge.err("extend_scene: cannot load " + scene_vanilla_path)
		return
	var root := ps.instantiate()
	edit_callable.call(root)
	save_scene(root, scene_vanilla_path)
	root.free()


static func append_node_in_scene(modified_scene: Node, node_name := "", node_parent = null,
		instance_path := "", is_visible := true) -> void:
	var new_node: Node
	if instance_path != "":
		var ps := load(instance_path) as PackedScene
		if ps == null:
			Bridge.err("append_node_in_scene: cannot load " + instance_path)
			return
		new_node = ps.instantiate()
	else:
		new_node = Node.new()
	if node_name != "":
		new_node.name = node_name
	if "visible" in new_node:
		new_node.set("visible", is_visible)
	var parent: Node = modified_scene
	if node_parent != null and str(node_parent) != "":
		parent = modified_scene.get_node(NodePath(str(node_parent)))
	parent.add_child(new_node)
	new_node.owner = modified_scene


## Makes load(scene_path) return the changed scene from now on.
static func save_scene(modified_scene: Node, scene_path: String) -> void:
	var ps := PackedScene.new()
	if ps.pack(modified_scene) != OK:
		Bridge.err("save_scene: cannot pack the scene for " + scene_path)
		return
	ps.take_over_path(scene_path)
	Bridge.keep(ps)


static func get_mod_data(mod_id: String):
	return Bridge.mods.get(mod_id)


static func get_mod_data_all() -> Dictionary:
	return Bridge.mods


static func get_unpacked_dir() -> String:
	return "res://mods-unpacked/"


static func is_mod_loaded(mod_id: String) -> bool:
	return Bridge.core != null and Bridge.core.is_mod_loaded(mod_id)


static func is_mod_active(mod_id: String) -> bool:
	return is_mod_loaded(mod_id)
