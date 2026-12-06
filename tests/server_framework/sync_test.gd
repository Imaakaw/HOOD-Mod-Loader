extends SceneTree

class FakeLoader extends Node:
	var VERSION := "test"
	var hood = null
	var voice = null
	var net = null
	func get_loaded_mods() -> Array: return [{"id": "example", "version": "1", "_guard": {"hash": "123"}}]
	func is_mod_loaded(id: String) -> bool: return id == "example"
	func log_info(_text: String) -> void: pass
	func tr_text(text: String, _game_fallback := true) -> String: return text

# Keep the production voice RPC on all peers and observe its output without the Steam codec.
class VoiceProbe extends "res://hood_modloader/voice_chat.gd":
	var received: Array = []
	func available() -> bool: return super.available() if relay_only else true
	func play(speaker: int, data: PackedByteArray) -> void: received.append([speaker, data])

func _add_voice(peer_root: FakeLoader, relay: bool) -> VoiceProbe:
	var voice := VoiceProbe.new()
	voice.loader = peer_root
	voice.relay_only = relay
	peer_root.voice = voice
	peer_root.add_child(voice)
	return voice

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var host_root = FakeLoader.new()
	host_root.name = "Host"
	root.add_child(host_root)
	var host_peer = ENetMultiplayerPeer.new()
	var port = 0
	for candidate in range(29100, 29200):
		if host_peer.create_server(candidate, 4) == OK:
			port = candidate
			break
	assert(port > 0)
	var host_mp = SceneMultiplayer.new()
	host_mp.multiplayer_peer = host_peer
	set_multiplayer(host_mp, host_root.get_path())
	var host = load("res://hood_modloader/net_sync.gd").new()
	host.loader = host_root
	host_root.net = host
	var relay := _add_voice(host_root, true)
	assert(not relay.available() and not relay.is_processing() and relay.get_child_count() == 0)
	host_root.add_child(host)
	var messages: Array = []
	host.on("example", "buy", func(from, data): messages.append([from, data]))
	# Stored state must not change when the caller mutates the original value.
	var source = {"items": [{"count": 2}]}
	assert(host.share("example", "inventory", source))
	source["items"][0]["count"] = 999
	assert(host.get_shared("example", "inventory")["items"][0]["count"] == 2)
	# Reads must not mutate the stored state either, including packed arrays.
	var readback = host.get_shared("example", "inventory")
	readback["items"][0]["count"] = 888
	assert(host.get_shared("example", "inventory")["items"][0]["count"] == 2)
	var packed = PackedByteArray([1, 2])
	assert(host.share("example", "packed", packed))
	packed[0] = 9
	assert(host.get_shared("example", "packed")[0] == 1)
	var packed_read = host.get_shared("example", "packed")
	packed_read[0] = 7
	assert(host.get_shared("example", "packed")[0] == 1)
	var observed: Array = []
	host.on_shared("example", func(key, value):
		if key == "watched": value["items"][0]["count"] = 500)
	host.on_shared("example", func(key, value):
		if key == "watched": observed.append(value["items"][0]["count"]))
	assert(host.share("example", "watched", {"items": [{"count": 3}]}))
	assert(observed == [3] and host.get_shared("example", "watched")["items"][0]["count"] == 3)
	assert(host.share("example", "counter", 7))
	assert(not host.send_to_host("example", "buy", "x".repeat(70000)))
	var client_roots: Array = []
	var clients: Array = []
	var client_peers: Array = []
	for index in 2:
		var client_root = FakeLoader.new()
		client_root.name = "Client%d" % index
		root.add_child(client_root)
		var client_peer = ENetMultiplayerPeer.new()
		assert(client_peer.create_client("127.0.0.1", port) == OK)
		var client_mp = SceneMultiplayer.new()
		client_mp.multiplayer_peer = client_peer
		set_multiplayer(client_mp, client_root.get_path())
		var client = load("res://hood_modloader/net_sync.gd").new()
		client.loader = client_root
		client_root.net = client
		_add_voice(client_root, false).set_process(false)
		client_root.add_child(client)
		client.shared = {"example": {"stale": "old session"}}
		client_roots.append(client_root)
		clients.append(client)
		client_peers.append(client_peer)
	var deadline = Time.get_ticks_msec() + 5000
	while Time.get_ticks_msec() < deadline and (host.loader_peers.size() != 2 or clients.any(func(c): return c.host_info.is_empty())):
		await process_frame
	assert(host.loader_peers.size() == 2)
	assert(clients.all(func(client): return client.host_info.get("voice", false)))
	var sender: VoiceProbe = client_roots[0].voice
	var recipient: VoiceProbe = client_roots[1].voice
	var packet := PackedByteArray([1, 2, 3])
	sender._voice.rpc_id(1, clients[1].my_id(), packet)
	deadline = Time.get_ticks_msec() + 5000
	while Time.get_ticks_msec() < deadline and recipient.received.is_empty():
		await process_frame
	assert(recipient.received == [[clients[0].my_id(), packet]])
	assert(sender.received.is_empty() and relay.received.is_empty())
	print("PASS: dedicated voice relay without Steam")
	for client in clients:
		assert(client.get_shared("example", "counter") == 7)
		assert(client.get_shared("example", "inventory")["items"][0]["count"] == 2)
		assert(client.get_shared("example", "packed")[0] == 1)
		assert(client.get_shared("example", "watched")["items"][0]["count"] == 3)
		assert(client.get_shared("example", "stale", null) == null)
	var broadcasts: Array = []
	for client in clients:
		client.on("example", "notice", func(from, data): broadcasts.append([from, data]))
	assert(host.broadcast("example", "notice", Vector3(1, 2, 3)) == 2)
	deadline = Time.get_ticks_msec() + 5000
	while Time.get_ticks_msec() < deadline and broadcasts.size() < 2:
		await process_frame
	assert(broadcasts == [[1, Vector3(1, 2, 3)], [1, Vector3(1, 2, 3)]])
	assert(clients[0].send_to_host("example", "buy", {"amount": 2}))
	deadline = Time.get_ticks_msec() + 5000
	while Time.get_ticks_msec() < deadline and messages.is_empty():
		await process_frame
	assert(messages.size() == 1 and messages[0][1] == {"amount": 2})
	# A peer bypassing the public API must not bypass the receiver's size limit.
	clients[0]._msg.rpc_id(1, "example", "buy", "x".repeat(70000))
	var client_id = clients[0].my_id()
	host._shared_set.rpc_id(client_id, "example", "oversized", "x".repeat(70000))
	host._welcome.rpc_id(client_id, host.my_info(), {"missing": [], "extra": [], "different": []},
		{"example": {"large_snapshot": "x".repeat(70000), "valid_snapshot": 42}})
	for _i in 50: await process_frame
	assert(messages.size() == 1)
	assert(clients[0].get_shared("example", "oversized", null) == null)
	assert(clients[0].get_shared("example", "large_snapshot", null) == null)
	assert(clients[0].get_shared("example", "valid_snapshot") == 42)
	var client_seen: Array = []
	clients[0].on_shared("example", func(key, value):
		if key == "update": value["items"][0]["count"] = 500)
	clients[0].on_shared("example", func(key, value):
		if key == "update": client_seen.append(value["items"][0]["count"]))
	assert(host.share("example", "update", {"items": [{"count": 4}]}))
	deadline = Time.get_ticks_msec() + 5000
	while Time.get_ticks_msec() < deadline and client_seen.is_empty():
		await process_frame
	assert(client_seen == [4])
	assert(clients[0].get_shared("example", "update")["items"][0]["count"] == 4)
	# A callback publishing a newer value must not be overtaken by the older update.
	var reentrant_observed: Array = []
	host.on_shared("example", func(key, value):
		if key == "reentrant" and value == 1: host.share("example", key, 2))
	host.on_shared("example", func(key, value):
		if key == "reentrant": reentrant_observed.append(value))
	assert(host.share("example", "reentrant", 1))
	assert(reentrant_observed == [1, 2])
	deadline = Time.get_ticks_msec() + 5000
	while Time.get_ticks_msec() < deadline and clients.any(func(c): return c.get_shared("example", "reentrant") != 2):
		await process_frame
	assert(host.get_shared("example", "reentrant") == 2)
	assert(clients.all(func(c): return c.get_shared("example", "reentrant") == 2))
	assert(host.share("example", "counter", 9))
	deadline = Time.get_ticks_msec() + 5000
	while Time.get_ticks_msec() < deadline and clients.any(func(c): return c.get_shared("example", "counter") != 9):
		await process_frame
	assert(clients.all(func(c): return c.get_shared("example", "counter") == 9))
	# Removing the character must release audio even before the peer leaves.
	var body := Node3D.new()
	client_roots[1].add_child(body)
	var sender_id: int = clients[0].my_id()
	var vanished: WeakRef = weakref(recipient._attach(sender_id, body)["playback"])
	assert(vanished.get_ref() != null)
	body.queue_free()
	await process_frame
	recipient._show(false)
	assert(recipient._voices.is_empty())
	assert(vanished.get_ref() == null)

	# ENet peer departure must free voice resources even if the character outlives it.
	var remaining_body := Node3D.new()
	client_roots[1].add_child(remaining_body)
	var stream: WeakRef = weakref(recipient._attach(sender_id, remaining_body)["playback"])
	assert(stream.get_ref() != null)
	await create_timer(1.2).timeout
	for i in range(client_peers.size()):
		client_peers[i].disconnect_peer(1)
		deadline = Time.get_ticks_msec() + 5000
		while Time.get_ticks_msec() < deadline and host.loader_peers.size() > client_peers.size() - i - 1:
			await process_frame
		assert(host.loader_peers.size() == client_peers.size() - i - 1)
		if i == 0:
			while Time.get_ticks_msec() < deadline and stream.get_ref() != null:
				await process_frame
			assert(recipient._voices.is_empty())
			assert(remaining_body.get_child_count() == 0)
			assert(stream.get_ref() == null)
	assert(host.loader_peers.is_empty())
	assert(clients.all(func(c): return c.shared.is_empty()))
	var reconnect_peer = ENetMultiplayerPeer.new()
	assert(reconnect_peer.create_client("127.0.0.1", port) == OK)
	clients[0].multiplayer.multiplayer_peer = reconnect_peer
	deadline = Time.get_ticks_msec() + 5000
	while Time.get_ticks_msec() < deadline and (host.loader_peers.size() != 1 or clients[0].host_info.is_empty()):
		await process_frame
	assert(host.loader_peers.size() == 1)
	assert(clients[0].get_shared("example", "counter") == 9)
	assert(clients[0].get_shared("example", "stale", null) == null)
	var reconnect_body := Node3D.new()
	client_roots[0].add_child(reconnect_body)
	var reconnect_stream: WeakRef = weakref(sender._attach(1, reconnect_body)["playback"])
	assert(reconnect_stream.get_ref() != null)
	root.get_node("Net").session_ended.emit("test")
	await process_frame
	assert(sender._voices.is_empty() and reconnect_body.get_child_count() == 0)
	assert(reconnect_stream.get_ref() == null)
	await create_timer(1.2).timeout
	reconnect_peer.disconnect_peer(1)
	deadline = Time.get_ticks_msec() + 5000
	while Time.get_ticks_msec() < deadline and not host.loader_peers.is_empty():
		await process_frame
	assert(host.loader_peers.is_empty())
	reconnect_peer.close()
	for client_peer in client_peers: client_peer.close()
	host_peer.close()
	for client_root in client_roots: client_root.queue_free()
	host_root.queue_free()
	await process_frame
	print("PASS: ENet handshake, mod messages, late shared state, payload limits and session cleanup")
	quit(0)
