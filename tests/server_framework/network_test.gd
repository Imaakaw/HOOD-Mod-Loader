extends SceneTree

class FakeHood:
	signal player_ready(player)
class FakeLoader extends Node:
	var hood = FakeHood.new()
	func log_info(_text): pass
	func log_error(_text): pass
	func tr_text(text): return text

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var net = root.get_node("Net")
	net.server = true
	var server_root = FakeLoader.new()
	server_root.name = "Server"
	root.add_child(server_root)
	var client_root = FakeLoader.new()
	client_root.name = "Client"
	root.add_child(client_root)
	var host = ENetMultiplayerPeer.new()
	var port = 0
	for candidate in range(29000, 29100):
		if host.create_server(candidate, 2) == OK:
			port = candidate
			break
	assert(port > 0)
	var server_mp = SceneMultiplayer.new()
	server_mp.multiplayer_peer = host
	set_multiplayer(server_mp, server_root.get_path())
	var client_peer = ENetMultiplayerPeer.new()
	assert(client_peer.create_client("127.0.0.1", port) == OK)
	var client_mp = SceneMultiplayer.new()
	client_mp.multiplayer_peer = client_peer
	set_multiplayer(client_mp, client_root.get_path())
	var mode = load("res://hood_modloader/server_mode.gd").new(server_root)
	mode.name = "HoodDedicatedServer"
	server_root.add_child(mode)
	var client_mode = load("res://hood_modloader/server_mode.gd").new(client_root)
	client_mode.name = "HoodDedicatedServer"
	client_root.add_child(client_mode)
	mode._active = true
	mode._server_name = "Network test"
	mode._port = port
	mode._max_players = 2
	net.session_started.emit()
	server_mp.peer_connected.connect(func(id):
		net.peers[id] = {"name": "Client", "ready": true}
		net.peer_ready.emit(id)
		net.server = false)
	server_mp.peer_disconnected.connect(func(id):
		net.peer_left.emit(id)
		net.peers.erase(id))
	var deadline = Time.get_ticks_msec() + 5000
	while Time.get_ticks_msec() < deadline and (mode.framework.players().is_empty() or not client_mode._remote_dedicated):
		await process_frame
	assert(client_mode._remote_dedicated)
	var players = mode.framework.players()
	assert(players.size() == 1 and players[0]["name"] == "Client")
	for _i in 20:
		await process_frame
	client_peer.disconnect_peer(1)
	deadline = Time.get_ticks_msec() + 5000
	while Time.get_ticks_msec() < deadline and not mode.framework.players().is_empty():
		await process_frame
	assert(mode.framework.players().is_empty())
	client_peer.close()
	server_mp.multiplayer_peer = null
	client_mp.multiplayer_peer = null
	host.close()
	server_root.queue_free()
	client_root.queue_free()
	await process_frame
	print("PASS: ENet peer ready, dedicated marker RPC and disconnect")
	quit(0)
