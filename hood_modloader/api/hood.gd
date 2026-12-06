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
##   hood.server    dedicated session and ready-player events (server only)
##   hood.ui        edit any game interface (menu, HUD, windows), native menu buttons and windows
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
var server  # available after server_mode is attached, before mods are initialized
var _keep: Array = []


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
