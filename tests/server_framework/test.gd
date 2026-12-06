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
	var core = FakeLoader.new()
	root.add_child(core)
	var mode = load("res://hood_modloader/server_mode.gd").new(core)
	core.add_child(mode)
	mode._directory_url = "http://127.0.0.1:8790"
	mode._on_heartbeat_completed(HTTPRequest.RESULT_TIMEOUT, 0, PackedStringArray(), PackedByteArray())
	assert(mode._last_error.contains("timed out") and mode._last_error.contains("HOOD_Server_Local.bat"))
	mode._on_heartbeat_completed(HTTPRequest.RESULT_SUCCESS, 200, PackedStringArray(), PackedByteArray())
	assert(mode._last_error == "")
	var framework = mode.framework
	var mods: Array = [{"id": "one", "version": "1.0", "_state": "loaded", "_source": "private"}]
	framework._bind_mods(mods)
	assert(framework.mods() == [{"id": "one", "version": "1.0", "enabled": true, "state": "loaded"}])
	var mod_snapshot = framework.mods()
	mod_snapshot[0]["state"] = "changed"
	assert(framework.mods()[0]["state"] == "loaded")
	mods[0]["_state"] = "error: dependency"
	assert(framework.mods()[0]["state"] == "error: dependency")
	var events: Array = []
	framework.started.connect(func(): events.append("start"))
	framework.stopped.connect(func(): events.append("stop"))
	framework.player_ready.connect(func(id, who): events.append("ready:%d:%s" % [id, who]))
	framework.player_left.connect(func(id, who): events.append("left:%d:%s" % [id, who]))
	var net = root.get_node("Net")
	assert(not framework.is_running())
	assert(framework.info().is_empty() and framework.players().is_empty())
	# A normal session must not activate the dedicated framework.
	net.server = true
	net.session_started.emit()
	assert(not framework.is_running())
	# A peer ready before session_started is recovered from the game's table.
	mode._active = true
	mode._server_name = "Test server"
	mode._port = 7788
	mode._max_players = 8
	net.peers = {1: {"ready": true, "name": "ghost"}, 4: {"ready": true, "name": "Alice"}, 6: {"ready": false, "name": "waiting"}}
	net.session_started.emit()
	assert(framework.is_running())
	assert(framework.info() == {"name": "Test server", "port": 7788, "max_players": 8})
	assert(framework.players() == [{"peer_id": 4, "name": "Alice"}])
	var info = framework.info()
	info["name"] = "tampered"
	var snapshot = framework.players()
	snapshot[0]["name"] = "tampered"
	assert(framework.info()["name"] == "Test server")
	assert(framework.players()[0]["name"] == "Alice")
	framework._peer_ready(4, "duplicate")
	framework._peer_ready(1, "ghost")
	framework._peer_ready(7, "Bob")
	assert(framework.players().size() == 2)
	net.peer_left.emit(4)
	net.peer_left.emit(4)
	assert(framework.players() == [{"peer_id": 7, "name": "Bob"}])
	net.session_ended.emit("closed")
	assert(not framework.is_running() and framework.players().is_empty() and framework.info().is_empty())
	assert(events == ["start", "ready:4:Alice", "ready:7:Bob", "left:4:Alice", "left:7:Bob", "stop"])
	net.session_ended.emit("closed")
	assert(events.size() == 6)
	var cfg = ConfigFile.new()
	assert(cfg.load("res://hood_server.example.cfg") == OK)
	assert(not cfg.get_value("server", "allow_existing_save", true))
	assert(cfg.get_value("directory", "url", "unexpected") == "")
	mode.queue_free()
	core.queue_free()
	await process_frame
	print("PASS: session signals, peer tracking, snapshots, disconnects and configuration")
	quit(0)
