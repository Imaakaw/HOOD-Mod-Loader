extends Node
## `hood`: the object every mod receives in  func _mod_init(hood, mod).
##
##   hood.items     weapons, food, tools... (ItemData) + recipes, give items
##   hood.vehicles  car dealer entries, vehicle variants, spawn vehicles
##   hood.phone     new phone apps, edit / replace existing apps
##   hood.quests    new quests, custom objective conditions, flags
##   hood.world     map additions (scenes, blocks), world-ready events, pickups
##   hood.jobs      job templates
##   hood.weapons   guns with their own model + animations (first and third person)
##   hood.assets    load .fbx / .glb / .png from your mod folder at runtime
##   hood.net       multiplayer: messages between players' mods, values the host shares
##   hood.ui        edit any game interface (menu, HUD, windows), native menu buttons and windows
##   hood.effects   drug / alcohol effects: screen effects, hallucinations, collapse and convulse, on item use
##
## Plus: hood.autoload("GameState"), hood.player(), hood.log_info(), hood.extend_script(), and the
## signals below. Mods can also use any game class/autoload directly (ItemDB, GameState, Vehicle...).

const VERSION := "0.2.0"

signal world_ready(world: Node)
signal player_ready(player: Node)

var loader  # HoodModLoader core (untyped: dynamic members)
var items
var vehicles
var phone
var quests
var world
var jobs
var ui
var assets
var weapons
var net
var effects   # hood.effects: screen effects, hallucinations, collapse/convulse, "when someone uses an item"
var _keep: Array = []
var _owners := {}   # "kind:id" -> mod that registered it (claim)


func _init(core) -> void:
	loader = core
	name = "HoodAPI"
	process_mode = Node.PROCESS_MODE_ALWAYS
	items = preload("res://hood_modloader/api/items.gd").new(self)
	vehicles = preload("res://hood_modloader/api/vehicles.gd").new(self)
	phone = preload("res://hood_modloader/api/phone.gd").new(self)
	quests = preload("res://hood_modloader/api/quests.gd").new(self)
	world = preload("res://hood_modloader/api/world.gd").new(self)
	jobs = preload("res://hood_modloader/api/jobs.gd").new(self)
	ui = preload("res://hood_modloader/api/ui.gd").new(self)
	assets = preload("res://hood_modloader/api/assets.gd").new(self)
	weapons = preload("res://hood_modloader/api/weapons.gd").new(self)
	net = preload("res://hood_modloader/api/net.gd").new(self)
	effects = preload("res://hood_modloader/api/effects.gd").new(self)
	effects.name = "Effects"
	add_child(effects)


func _ready() -> void:
	ui.attach(get_tree())
	UIManager.local_player_changed.connect(func(p: Node) -> void:
		if p != null:
			player_ready.emit(p))


func log_info(msg: String, mod_id := "") -> void:
	loader.log_info(msg, mod_id)


func log_error(msg: String, mod_id := "") -> void:
	loader.log_error(msg, mod_id)


## A game autoload by name: GameState, ItemDB, Stores, Jobs, QuestLog, Net, SaveGame, UIManager, ...
func autoload(autoload_name: String) -> Node:
	return loader.get_autoload(autoload_name)


## The local player node (null in menus).
func player() -> Node:
	return UIManager.local_player


func has_feature(feature: String) -> bool:
	return loader.has_feature(feature)


func extend_script(child_script_path: String, mod_id := "") -> bool:
	return loader.extend_script(child_script_path, mod_id)


## Makes `resource` answer every later load(res_path): replace a texture, sound, scene...
## (keeps a reference so it stays alive).
func replace_resource(res_path: String, resource: Resource, mod_id := "") -> void:
	_keep.append(resource)
	resource.take_over_path(res_path)
	log_info("replaced " + res_path, mod_id)


## Text in the player's language (from your mod's lang/<locale>.json, then the game's translations).
## Use English as the key: hood.t("Street SMG"), hood.t("%d racks") % n
func t(text: String) -> String:
	return loader.tr_text(text)


## Readable source of a game script, rebuilt from your own HOOD.pck (to write patches against).
func game_source(script_path: String) -> String:
	return loader.game_source(script_path)


## Two mods registering the same id (item, phone app, quest, car...): the later one wins, both get a warning.
func claim(kind: String, id: String, mod_id: String) -> void:
	if mod_id == "":
		return
	var key := kind + ":" + id
	var prev := String(_owners.get(key, ""))
	if prev != "" and prev != mod_id:
		loader.add_conflict(mod_id, "Its %s '%s' replaces the one from %s" % [kind, id, prev])
		loader.add_conflict(prev, "Its %s '%s' is replaced by %s" % [kind, id, mod_id])
	_owners[key] = mod_id


## Marks a node your mod made outside itself (in the world, the HUD, a menu...) as yours: when the mod is
## reloaded (developer console, hot reload) the node is freed with it. Returns the node.
func track(node: Node, mod_id: String) -> Node:
	if node != null and mod_id != "":
		node.add_to_group(StringName("hood_mod_" + mod_id))
	return node


## Hot reload: forgets everything `mod_id` registered (its callbacks are already invalid: the mod was freed).
func forget_mod(mod_id: String) -> void:
	for n in get_tree().get_nodes_in_group(StringName("hood_mod_" + mod_id)):
		if n.get_parent() != null:
			n.get_parent().remove_child(n)   # out now: the new copy can take the same name
		n.queue_free()
	_sweep(ui._node_hooks, func(e): return _alive(e["cb"]))
	_sweep(ui._menu_buttons, func(e): return e["mod"] != mod_id and _alive(e["cb"]))
	_sweep(ui._hud_parts, func(e): return e["mod"] != mod_id and _alive(e["make"]))
	for id in ui._windows.keys():
		if not _alive(ui._windows[id]["build"]):
			var w := UIManager.find_window(id)
			if w != null:
				w.queue_free()
			ui._windows.erase(id)
	_sweep(world._ready_cbs, _alive)
	_sweep(world._content, func(e): return e["mod"] != mod_id and _alive(e["make"]))
	_sweep(phone._built_cbs, _alive)
	for k in phone.overrides.keys():
		if not _alive(phone.overrides[k]):
			phone.overrides.erase(k)
	for k in quests.conditions.keys():
		if not _alive(quests.conditions[k]["check"]):
			quests.conditions.erase(k)
	for k in effects._use_handlers:
		_sweep(effects._use_handlers[k], _alive)
	if loader.net != null:
		for k in loader.net._handlers.keys():
			if String(k).begins_with(mod_id + "|"):
				loader.net._handlers.erase(k)
		loader.net._shared_handlers.erase(mod_id)


static func _alive(c: Variant) -> bool:
	return c is Callable and (c as Callable).is_valid()


static func _sweep(list: Array, keep: Callable) -> void:
	for i in range(list.size() - 1, -1, -1):
		if not keep.call(list[i]):
			list.remove_at(i)
