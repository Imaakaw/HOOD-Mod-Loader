extends SceneTree

class TestPlayer extends Node:
	var peer_id := 0

class TestItems:
	func get_item(id: StringName) -> Variant: return "item" if id == &"test_item" else null
	func give(_id: StringName, count: int, player: Node) -> int:
		assert(player.peer_id > 1)
		return maxi(0, count - 2)

class TestHood:
	signal player_ready(player)
	var items := TestItems.new()

class TestCore extends Node:
	var hood := TestHood.new()
	func log_info(_text: String) -> void: pass
	func log_error(_text: String) -> void: pass

const WebAdmin := preload("res://hood_modloader/server_web_admin.gd")


func _initialize() -> void:
	call_deferred("run")


func run() -> void:
	var folder := OS.get_environment("HOOD_WEB_ADMIN_TEST_DIR")
	var core := TestCore.new()
	root.add_child(core)
	var mode = load("res://hood_modloader/server_mode.gd").new(core)
	core.add_child(mode)
	var net = root.get_node("Net")
	net.server = true
	var host := ENetMultiplayerPeer.new()
	var port := 29100
	while host.create_server(port, 4) != OK:
		port += 1
		assert(port < 29200)
	get_multiplayer().multiplayer_peer = host
	var client := Node.new()
	client.name = "PanelFixtureClient"
	root.add_child(client)
	var client_api := SceneMultiplayer.new()
	set_multiplayer(client_api, client.get_path())
	var client_peer := ENetMultiplayerPeer.new()
	assert(client_peer.create_client("127.0.0.1", port) == OK)
	client_api.multiplayer_peer = client_peer
	await client_api.connected_to_server
	var target := client_api.get_unique_id()
	net.peers = {1: {"ready": true, "name": "host"}, target: {"ready": true, "name": "<Test Player>"}}
	var world := WorldRuntime.new()
	root.add_child(world)
	WorldRuntime.current = world
	world.players_root = Node.new()
	world.add_child(world.players_root)
	var player := TestPlayer.new()
	player.name = str(target)
	player.peer_id = target
	world.players_root.add_child(player)
	mode._active = true
	mode._stop_request_path = folder.path_join("unused.stop")
	mode._web_admin = WebAdmin.new(folder, mode._web_player_action)
	assert(mode._web_admin.start())
	# Simulate an existing block and confirm the persisted list can be loaded.
	assert(mode._web_admin.ban("192.0.2.55"))
	assert(WebAdmin.new(folder, mode._web_player_action).start())
	assert(mode._web_admin.is_banned("::ffff:192.0.2.55"))
	mode.framework._session_started("Panel test", 27015, 8)
