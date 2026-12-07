extends Node
## Starts an explicit headless ENet server and posts periodic heartbeats to a self-hosted directory.
## This is opt-in through --hood-server; ordinary game launches never become public servers.

const CONFIG_NAME := "hood_server.cfg"
const SLOT_STATE := "user://hood_mods/server_slots.json"
const HEARTBEAT_SECONDS := 25.0
## Every 2 s the server tells the local network it exists (UDP broadcast); SERVERS lists it under LAN.
const LAN_PORT := 27099
const LAN_SECONDS := 2.0

var loader
var _config := ConfigFile.new()
var _config_path := ""
var _server_files_dir := ""
var _server_id := ""
var _server_name := ""
var _directory_url := ""
var _directory_token := ""
var _port: int = Net.DEFAULT_PORT
var _max_players: int = Net.MAX_PLAYERS
var _autosave_minutes := 1
var _active := false
var _remote_dedicated := false
var _remote_host_scan_deadline := 0
var _remote_host_scan_accum := 0.0
var _request_busy := false
var _last_error := ""
var _heartbeat: HTTPRequest
var _timer: Timer
var _save_timer: Timer
var _lan_timer: Timer
var _names := {}                 # peer id -> player name, for the console's "left" line
var _public_ip := ""             # from the router (UPnP), when it opened the port
var _lan := PacketPeerUDP.new()
var _stop_request_path := ""
var _stopping := false
var _stop_retry_at := 0
var _admin_password := ""
var _admin_peers: Dictionary = {}
var _admin_challenges: Dictionary = {}
var _admin_last_challenge: Dictionary = {}
var _admin_failures: Dictionary = {}
var _admin_layer: CanvasLayer
var _admin_root: Control
var _admin_status: Label
var _admin_auth_box: VBoxContainer
var _admin_tools_box: VBoxContainer
var _admin_password_edit: LineEdit
var _admin_players_box: VBoxContainer
var _admin_announcement_edit: LineEdit
var _admin_nonce := ""
var _admin_client_authorized := false
var _admin_old_mouse_mode := Input.MOUSE_MODE_CAPTURED


func _init(core) -> void:
	loader = core


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_heartbeat = HTTPRequest.new()
	_heartbeat.timeout = 15.0
	add_child(_heartbeat)
	_heartbeat.request_completed.connect(_on_heartbeat_completed)
	_timer = Timer.new()
	_timer.wait_time = HEARTBEAT_SECONDS
	_timer.one_shot = false
	add_child(_timer)
	_timer.timeout.connect(_send_heartbeat)
	_save_timer = Timer.new()
	_save_timer.one_shot = false
	add_child(_save_timer)
	_save_timer.timeout.connect(_save_world)
	_lan_timer = Timer.new()
	_lan_timer.wait_time = LAN_SECONDS
	add_child(_lan_timer)
	_lan_timer.timeout.connect(_announce_lan)
	Net.session_started.connect(_on_session_started)
	if loader.hood != null:
		loader.hood.player_ready.connect(_on_local_player_ready)
		loader.hood.world_ready.connect(_on_world_up)
	_server_files_dir = _requested_server_files_dir()
	_stop_request_path = _server_files_dir.path_join("hood_server.stop")
	if not Net.peer_left.is_connected(_on_admin_peer_left):
		Net.peer_left.connect(_on_admin_peer_left)
	if not Net.peer_ready.is_connected(_on_dedicated_peer_ready):
		Net.peer_ready.connect(_on_dedicated_peer_ready)
	Net.peer_left.connect(_on_server_peer_left)
	if DisplayServer.get_name() != "headless":
		_build_admin_ui()


func launch_requested() -> bool:
	var args := OS.get_cmdline_args()
	args.append_array(OS.get_cmdline_user_args())
	# the server folder's override.cfg sets hood/dedicated_server: server_console.exe starts it with no arguments
	return args.has("--hood-server") or bool(ProjectSettings.get_setting("hood/dedicated_server", false))


func _requested_server_files_dir() -> String:
	var args := OS.get_cmdline_args()
	args.append_array(OS.get_cmdline_user_args())
	var prefix := "--hood-server-dir="
	for argument in args:
		var value := String(argument)
		if not value.begins_with(prefix):
			continue
		var requested := value.substr(prefix.length()).strip_edges()
		if not requested.is_empty():
			return requested.simplify_path()
	return OS.get_executable_path().get_base_dir()

func start_if_requested() -> bool:
	if not launch_requested():
		return false
	_active = true
	_config_path = _server_files_dir.path_join(CONFIG_NAME)
	var example := _server_files_dir.path_join("hood_server.example.cfg")
	if not FileAccess.file_exists(_config_path) and FileAccess.file_exists(example):
		DirAccess.copy_absolute(example, _config_path)   # first start: the example's settings, edit them later
		loader.log_info("created %s from the example: edit it (name, port, admin) and restart" % _config_path)
	if _config.load(_config_path) != OK:
		_fail_start("Cannot read %s. Copy hood_server.example.cfg to hood_server.cfg and configure it." % _config_path)
		return true
	if not _load_settings():
		_fail_start("Could not persist the dedicated server configuration.")
		return true
	if not _claim_save_slot():
		_fail_start("No safe save slot is available. Set save_slot in hood_server.cfg or free a slot.")
		return true
	if not Net.host_game(_port, _max_players, _server_name):
		_fail_start("Could not start ENet on UDP %d: %s" % [_port, Net.last_error])
		return true
	loader.log_info("dedicated server '%s' started on UDP %d (%d slots), save slot %d" % [
		_server_name, _port, _max_players, SaveGame.slot_index])
	_open_router_port.call_deferred()
	return true


## Asks the router (UPnP) to forward the game's UDP port to this PC, so players on the internet reach the server, and
## learns the public IP to give them. On a thread: finding the router takes a couple of seconds. [network] upnp=false
## in hood_server.cfg turns it off (a VPS, or a router where the port is forwarded by hand).
func _open_router_port() -> void:
	if not bool(_config.get_value("network", "upnp", true)):
		return
	var port := _port
	var job := Thread.new()
	job.start(func() -> Array:
		var u := UPNP.new()
		if u.discover(2500, 2, "InternetGatewayDevice") != UPNP.UPNP_RESULT_SUCCESS or u.get_gateway() == null \
				or not u.get_gateway().is_valid_gateway():
			return [false, ""]
		var ok := u.add_port_mapping(port, port, "HOOD server", "UDP", 0) == UPNP.UPNP_RESULT_SUCCESS
		return [ok, u.query_external_address()])
	while job.is_alive():
		await get_tree().create_timer(0.5).timeout
	var got: Array = job.wait_to_finish()
	_public_ip = String(got[1]) if bool(got[0]) else ""
	if _public_ip != "":
		_console("INTERNET: the router opened UDP %d (UPnP). Players join with %s:%d" % [port, _public_ip, port])
	else:
		_console("INTERNET: the router didn't open UDP %d by itself (UPnP off or not allowed). Forward UDP %d to this PC in the router's page." % [port, port])


func _load_settings() -> bool:
	_server_name = String(_config.get_value("server", "name", "HOOD Dedicated Server")).strip_edges()
	if _server_name == "":
		_server_name = "HOOD Dedicated Server"
	_port = clampi(int(_config.get_value("server", "port", Net.DEFAULT_PORT)), 1, 65535)
	# the game itself has no cap (Net.MAX_PLAYERS = 8 is only its default): a dedicated server may take more
	_max_players = clampi(int(_config.get_value("server", "max_players", Net.MAX_PLAYERS)), 2, 32)
	_autosave_minutes = clampi(int(_config.get_value("server", "autosave_minutes", 1)), 1, 60)
	_directory_url = String(_config.get_value("directory", "url", "")).strip_edges().trim_suffix("/")
	_directory_token = String(_config.get_value("directory", "token", "")).strip_edges()
	_server_id = String(_config.get_value("server", "id", "")).strip_edges()
	if _server_id == "" or _server_id.begins_with("replace-"):
		_server_id = Crypto.new().generate_random_bytes(16).hex_encode()
		_config.set_value("server", "id", _server_id)
		var save_error := _config.save(_config_path)
		if save_error != OK:
			loader.log_error("could not persist generated server id (error %d)" % save_error)
			return false
	var configured_admin_password := String(_config.get_value("admin", "password", "")).strip_edges()
	if configured_admin_password.is_empty():
		configured_admin_password = Crypto.new().generate_random_bytes(32).hex_encode()
		_config.set_value("admin", "password", configured_admin_password)
		var admin_save_error := _config.save(_config_path)
		if admin_save_error != OK:
			_admin_password = ""
			loader.log_error("could not save the generated admin password; in-game admin is disabled")
		else:
			_admin_password = configured_admin_password
			loader.log_info("generated a dedicated admin password; read [admin].password in hood_server.cfg")
	elif configured_admin_password.length() < 6:
		_admin_password = ""
		loader.log_error("admin.password must contain at least 6 characters; in-game admin is disabled")
	else:
		_admin_password = configured_admin_password
	return true


func _claim_save_slot() -> bool:
	var state: Dictionary = {}
	if FileAccess.file_exists(SLOT_STATE):
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(SLOT_STATE))
		if parsed is Dictionary:
			state = parsed
	var slot := int(state.get(_server_id, 0))
	var configured_slot := int(_config.get_value("server", "save_slot", 0))
	if slot < 1 or slot > SaveGame.SLOT_COUNT:
		slot = configured_slot
	if slot < 1 or slot > SaveGame.SLOT_COUNT:
		slot = 0
		for i in range(1, SaveGame.SLOT_COUNT + 1):
			if not bool(SaveGame.peek_slot(i).get("occupied", false)):
				slot = i
				break
	if slot < 1 or slot > SaveGame.SLOT_COUNT:
		return false
	var already_reserved := int(state.get(_server_id, 0)) == slot
	if bool(SaveGame.peek_slot(slot).get("occupied", false)) and not already_reserved:
		if not bool(_config.get_value("server", "allow_existing_save", false)):
			return false
	if not SaveGame.select_slot(slot, "", false):
		return false
	state[_server_id] = slot
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(SLOT_STATE.get_base_dir()))
	var file := FileAccess.open(SLOT_STATE, FileAccess.WRITE)
	if file == null:
		loader.log_error("could not save server-to-slot mapping; refusing to start to protect the world save")
		return false
	file.store_string(JSON.stringify(state, "\t"))
	return true


func _on_session_started() -> void:
	if not Net.is_server():
		_remote_dedicated = false
		return
	if not _active:
		return
	_timer.start()
	_save_timer.wait_time = _autosave_minutes * 60.0
	_save_timer.start()
	_send_heartbeat()
	_lan.set_broadcast_enabled(true)
	_lan_timer.start()
	_announce_lan()


func _on_local_player_ready(player: Node) -> void:
	if not is_instance_valid(player) or int(player.get("peer_id")) != NetUtil.SERVER_ID:
		return
	if _active:
		call_deferred("_park_host_actor", player)
	elif _remote_dedicated:
		call_deferred("_hide_remote_host_actor", player)

func is_dedicated_session() -> bool:
	return _active or _remote_dedicated

func _on_dedicated_peer_ready(peer_id: int) -> void:
	if not _active or not Net.is_server() or peer_id <= NetUtil.SERVER_ID:
		return
	_rpc_dedicated_session_marker.rpc_id(peer_id)
	_names[peer_id] = Net.peer_name(peer_id)
	_console("%s joined (id %d) - %d/%d players" % [_names[peer_id], peer_id, _players(), _max_players])


func _on_server_peer_left(peer_id: int) -> void:
	if _active and _names.has(peer_id):
		_console("%s left - %d/%d players" % [_names[peer_id], _players(), _max_players])
		_names.erase(peer_id)


## The world is built: tell whoever runs the server how players get in.
func _on_world_up(_world: Node) -> void:
	if not _active:
		return
	_console("READY: '%s' on UDP port %d, %d slots" % [_server_name, _port, _max_players])
	_console("  this PC:       127.0.0.1:%d" % _port)
	for ip in IP.get_local_addresses():
		if ip.count(".") == 3 and not ip.begins_with("127.") and not ip.begins_with("169.254."):
			_console("  this network:  %s:%d" % [ip, _port])
	_console("  internet:      %s" % (("%s:%d" % [_public_ip, _port]) if _public_ip != "" else ("your public IP:%d, with UDP %d open on the router" % [_port, _port])))
	_console("  players on this network also see it in SERVERS > ALL, marked LAN")
	_console("  directory:     %s" % (_directory_url if _directory_url != "" else "not listed (directory.url in hood_server.cfg)"))
	_console("  autosave every %d min. Close this window or press Ctrl+C to stop." % _autosave_minutes)


func _players() -> int:
	return maxi(0, Net.player_count() - 1)   # minus the server's own parked actor


## What the server's console window shows: the time and a plain line about the server.
func _console(text: String) -> void:
	print("%s [Server] %s" % [Time.get_time_string_from_system(), text])

@rpc("authority", "call_remote", "reliable")
func _rpc_dedicated_session_marker() -> void:
	if Net.is_server():
		return
	_remote_dedicated = true
	_remote_host_scan_deadline = Time.get_ticks_msec() + 30000
	_remote_host_scan_accum = 0.0
	_hide_remote_host_replica()
	Net.peer_list_changed.emit()

func _hide_remote_host_actor(player: Node) -> void:
	if not _remote_dedicated or not is_instance_valid(player):
		return
	if int(player.get("peer_id")) != NetUtil.SERVER_ID:
		return
	var body := player as CharacterBody3D
	if body != null:
		body.visible = false

func _hide_remote_host_replica() -> bool:
	if not _remote_dedicated or WorldRuntime.current == null or WorldRuntime.current.players_root == null:
		return false
	var host := WorldRuntime.current.players_root.get_node_or_null(str(NetUtil.SERVER_ID))
	if host == null:
		return false
	_hide_remote_host_actor(host)
	return true


func _park_host_actor(player: Node) -> void:
	if not _active or not is_instance_valid(player):
		return
	var body := player as CharacterBody3D
	if body == null:
		return
	var at := Vector3(0.0, -1000.0, 0.0)
	player.add_to_group(&"hood_server_ghost")
	player.remove_from_group(&"player")
	body.visible = false
	body.set_process_input(false)
	body.set_process(false)
	body.set_physics_process(false)
	body.collision_layer = 0
	body.collision_mask = 0
	body.global_position = at
	player.set("net_position", at)
	player.set("velocity", Vector3.ZERO)
	body.reset_physics_interpolation()
	loader.log_info("parked the dedicated host actor outside the world; NPCs and saves ignore it")


func _send_heartbeat() -> void:
	if not _active or _request_busy:
		return
	if _directory_url == "":
		if _last_error != "unlisted":   # a private server is fine: say it once, as a note
			_last_error = "unlisted"
			loader.log_info("server directory: not listed (directory.url is empty); players join with this machine's IP and port %d" % _port)
		return
	var local_http := _is_local_http(_directory_url)
	if not _directory_url.begins_with("https://") and not local_http:
		_log_directory_error("Use HTTPS for the public directory (HTTP is allowed only on localhost)")
		return
	if _directory_token == "" or _directory_token.begins_with("replace-"):
		_log_directory_error("Set directory.token in hood_server.cfg to the directory service token")
		return
	var body := _info()
	var headers := PackedStringArray([
		"Content-Type: application/json",
		"Authorization: Bearer " + _directory_token,
	])
	_request_busy = true
	var err := _heartbeat.request(_directory_url + "/api/heartbeat", headers, HTTPClient.METHOD_POST, JSON.stringify(body))
	if err != OK:
		_request_busy = false
		_log_directory_error("Heartbeat request failed to start (error %d)" % err)


## What the directory and the local network are told about this server.
func _info() -> Dictionary:
	return {
		"id": _server_id,
		"name": _server_name,
		"motd": String(_config.get_value("server", "motd", "")),
		"port": _port,
		"players": maxi(0, Net.player_count() - 1),
		"max_players": _max_players,
		"game_version": String(ProjectSettings.get_setting("application/config/version", "")),
		"loader_version": String(HoodModLoader.VERSION),
		"fingerprint": String(HoodModLoader.get_fingerprint()),
	}


## One small UDP packet to the whole local network, and one to this PC (a game on the same PC hears it too).
func _announce_lan() -> void:
	if not _active:
		return
	var packet := JSON.stringify({"hood_server": 1, "info": _info()}).to_utf8_buffer()
	for to in ["255.255.255.255", "127.0.0.1"]:
		_lan.set_dest_address(to, LAN_PORT)
		_lan.put_packet(packet)


func _on_heartbeat_completed(result: int, response_code: int, _headers: PackedStringArray, _body: PackedByteArray) -> void:
	_request_busy = false
	if result != HTTPRequest.RESULT_SUCCESS or response_code < 200 or response_code >= 300:
		_log_directory_error("Directory heartbeat failed (HTTP %d, result %d)" % [response_code, result])
		return
	_last_error = ""


func _save_world() -> void:
	if not _active or not Net.is_server():
		return
	if SaveGame.save_now():
		SaveGame._autosave_acc = 0.0
		loader.log_info("dedicated server autosaved slot %d" % SaveGame.slot_index)
	else:
		loader.log_error("dedicated server could not autosave slot %d" % SaveGame.slot_index)


func _log_directory_error(message: String) -> void:
	if message == _last_error:
		return
	_last_error = message
	loader.log_error("server directory: " + message)


static func _is_local_http(url: String) -> bool:
	var re := RegEx.new()
	re.compile("^http://(?:localhost|127\\.0\\.0\\.1|\\[::1\\])(?::[0-9]+)?(?:/|$)")
	return re.search(url) != null


func _fail_start(message: String) -> void:
	loader.log_error(message)
	printerr("[HoodServer] " + message)
	get_tree().quit(2)

func _process(delta: float) -> void:
	if _remote_dedicated and _remote_host_scan_deadline > 0:
		_remote_host_scan_accum += delta
		if _remote_host_scan_accum >= 0.25:
			_remote_host_scan_accum = 0.0
			if _hide_remote_host_replica() or Time.get_ticks_msec() >= _remote_host_scan_deadline:
				_remote_host_scan_deadline = 0
	if not _active or _stopping or _stop_request_path.is_empty():
		return
	if not FileAccess.file_exists(_stop_request_path):
		return
	var now := Time.get_ticks_msec()
	if now < _stop_retry_at:
		return
	_stop_retry_at = now + 5000
	_stop_dedicated("web control panel")


func _stop_dedicated(source: String) -> bool:
	if not _active or _stopping or not Net.is_server():
		return false
	if not FileAccess.file_exists(_stop_request_path):
		var marker := FileAccess.open(_stop_request_path, FileAccess.WRITE)
		if marker == null:
			loader.log_error("could not write server stop marker; server remains running")
			return false
		marker.store_string(Time.get_datetime_string_from_system())
	if not SaveGame.save_now():
		loader.log_error("dedicated server could not save before shutdown; server remains running")
		return false
	SaveGame._autosave_acc = 0.0
	_stopping = true
	_active = false
	if _timer != null:
		_timer.stop()
	if _save_timer != null:
		_save_timer.stop()
	loader.log_info("dedicated server saved and is shutting down (" + source + ")")
	get_tree().create_timer(0.5).timeout.connect(func() -> void:
		get_tree().quit(0))
	return true


func _on_admin_peer_left(peer_id: int) -> void:
	_admin_peers.erase(peer_id)
	_admin_challenges.erase(peer_id)
	_admin_last_challenge.erase(peer_id)
	_admin_failures.erase(peer_id)


func _admin_digest(secret: String, nonce: String) -> String:
	var ctx := HashingContext.new()
	if ctx.start(HashingContext.HASH_SHA256) != OK:
		return ""
	ctx.update((nonce + ":" + secret).to_utf8_buffer())
	return ctx.finish().hex_encode()


func _constant_time_equal(left: String, right: String) -> bool:
	var a := left.to_utf8_buffer()
	var b := right.to_utf8_buffer()
	if a.size() != b.size():
		return false
	var diff := 0
	for i in a.size():
		diff = diff | (int(a[i]) ^ int(b[i]))
	return diff == 0


func _admin_rows() -> Array:
	var rows: Array = []
	var ids: Array[int] = []
	for key in Net.peers.keys():
		ids.append(int(key))
	ids.sort()
	for id in ids:
		if id <= NetUtil.SERVER_ID:
			continue
		var info: Dictionary = Net.peers.get(id, {})
		if not bool(info.get("ready", false)):
			continue
		rows.append({"peer_id": id, "name": String(info.get("name", "Player %d" % id))})
	return rows


func _admin_reply(peer_id: int, allowed: bool, message: String) -> void:
	if peer_id <= NetUtil.SERVER_ID or not multiplayer.get_peers().has(peer_id):
		return
	_rpc_admin_update.rpc_id(peer_id, allowed, message, _admin_rows() if allowed else [])


func _admin_sender() -> int:
	if not _active or not Net.is_server():
		return 0
	var peer_id := multiplayer.get_remote_sender_id()
	return peer_id if peer_id > NetUtil.SERVER_ID else 0


@rpc("any_peer", "call_remote", "reliable")
func _rpc_admin_request_challenge() -> void:
	if not _active or not Net.is_server():
		return
	var peer_id := _admin_sender()
	if peer_id == 0:
		return
	var now := Time.get_ticks_msec()
	var previous := int(_admin_last_challenge.get(peer_id, 0))
	if previous > 0 and now - previous < 1000:
		return
	_admin_last_challenge[peer_id] = now
	if _admin_password.is_empty():
		_admin_reply(peer_id, false, "Server admin password is not configured.")
		return
	var nonce := Crypto.new().generate_random_bytes(32).hex_encode()
	_admin_challenges[peer_id] = {"nonce": nonce, "created": now}
	_rpc_admin_challenge_received.rpc_id(peer_id, nonce)


@rpc("authority", "call_remote", "reliable")
func _rpc_admin_challenge_received(nonce: String) -> void:
	if _admin_status == null:
		return
	_admin_nonce = nonce
	_admin_status.text = loader.tr_text("Enter the admin password to continue.")


@rpc("any_peer", "call_remote", "reliable")
func _rpc_admin_auth_response(proof: String) -> void:
	if not _active or not Net.is_server():
		return
	var peer_id := _admin_sender()
	if peer_id == 0:
		return
	var challenge: Dictionary = _admin_challenges.get(peer_id, {})
	_admin_challenges.erase(peer_id)
	if challenge.is_empty() or Time.get_ticks_msec() - int(challenge.get("created", 0)) > 30000:
		_admin_reply(peer_id, false, "Request expired. Try again.")
		return
	var expected := _admin_digest(_admin_password, String(challenge.get("nonce", "")))
	if proof.length() != 64 or not _constant_time_equal(expected, proof):
		var failures := int(_admin_failures.get(peer_id, 0)) + 1
		_admin_failures[peer_id] = failures
		_admin_reply(peer_id, false, "Incorrect password.")
		if failures >= 5:
			Net.kick(peer_id)
		return
	_admin_failures.erase(peer_id)
	_admin_peers[peer_id] = true
	_admin_reply(peer_id, true, "Admin access granted.")


@rpc("any_peer", "call_remote", "reliable")
func _rpc_admin_refresh() -> void:
	var peer_id := _admin_sender()
	if peer_id > 0 and _admin_peers.has(peer_id):
		_admin_reply(peer_id, true, "Player list refreshed.")


@rpc("any_peer", "call_remote", "reliable")
func _rpc_admin_kick(target_peer: int) -> void:
	var peer_id := _admin_sender()
	if peer_id == 0 or not _admin_peers.has(peer_id):
		return
	if target_peer <= NetUtil.SERVER_ID or not Net.peers.has(target_peer):
		_admin_reply(peer_id, true, "That player is no longer connected.")
		return
	Net.kick(target_peer)
	_admin_reply(peer_id, true, "Player will be kicked.")
	


@rpc("any_peer", "call_remote", "reliable")
func _rpc_admin_announce(message: String) -> void:
	var peer_id := _admin_sender()
	if peer_id == 0 or not _admin_peers.has(peer_id):
		return
	var clean := message.strip_edges().replace("\r", " ").replace("\n", " ").substr(0, 180)
	if clean.is_empty():
		_admin_reply(peer_id, true, "Write an announcement first.")
		return
	_rpc_admin_announce_broadcast.rpc(clean)
	_admin_reply(peer_id, true, "Announcement sent.")


@rpc("authority", "call_local", "reliable")
func _rpc_admin_announce_broadcast(message: String) -> void:
	if DisplayServer.get_name() != "headless":
		UIManager.toast(loader.tr_text("Admin: %s") % message)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_admin_save() -> void:
	var peer_id := _admin_sender()
	if peer_id == 0 or not _admin_peers.has(peer_id):
		return
	var ok := SaveGame.save_now()
	if ok:
		SaveGame._autosave_acc = 0.0
	_admin_reply(peer_id, true, "World saved." if ok else "Could not save the world.")


@rpc("any_peer", "call_remote", "reliable")
func _rpc_admin_logout() -> void:
	var peer_id := _admin_sender()
	if peer_id == 0:
		return
	_admin_peers.erase(peer_id)
	_admin_reply(peer_id, false, "Admin session closed.")


@rpc("any_peer", "call_remote", "reliable")
func _rpc_admin_shutdown() -> void:
	var peer_id := _admin_sender()
	if peer_id == 0 or not _admin_peers.has(peer_id):
		return
	if _stop_dedicated("in-game admin"):
		_admin_reply(peer_id, true, "World saved; server is shutting down.")


@rpc("authority", "call_remote", "reliable")
func _rpc_admin_update(allowed: bool, message: String, players: Array) -> void:
	if _admin_status == null:
		return
	_admin_client_authorized = allowed
	_admin_auth_box.visible = not allowed
	_admin_tools_box.visible = allowed
	_admin_status.text = loader.tr_text(message)
	if not allowed:
		_admin_password_edit.clear()
		_admin_nonce = ""
	_admin_render_players(players)


func _input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F8):
		return
	if _admin_root == null or not Net.is_online():
		return
	_admin_root.visible = not _admin_root.visible
	if _admin_root.visible:
		_admin_old_mouse_mode = Input.mouse_mode
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		if _admin_client_authorized:
			_rpc_admin_refresh.rpc_id(NetUtil.SERVER_ID)
		else:
			_admin_nonce = ""
			_admin_status.text = loader.tr_text("Requesting access from server…")
			_rpc_admin_request_challenge.rpc_id(NetUtil.SERVER_ID)
	else:
		Input.mouse_mode = _admin_old_mouse_mode
	get_viewport().set_input_as_handled()


func _admin_login_pressed() -> void:
	if _admin_nonce.is_empty():
		_admin_status.text = loader.tr_text("Still waiting for the request. Close and reopen the panel.")
		return
	var proof := _admin_digest(_admin_password_edit.text, _admin_nonce)
	_admin_nonce = ""
	_admin_password_edit.clear()
	_admin_status.text = loader.tr_text("Validating password…")
	_rpc_admin_auth_response.rpc_id(NetUtil.SERVER_ID, proof)


func _admin_render_players(players: Array) -> void:
	if _admin_players_box == null:
		return
	for child in _admin_players_box.get_children():
		child.queue_free()
	if players.is_empty():
		var empty := Label.new()
		empty.text = loader.tr_text("No players connected.")
		_admin_players_box.add_child(empty)
		return
	for row in players:
		if not row is Dictionary:
			continue
		var peer_id := int(row.get("peer_id", 0))
		var hbox := HBoxContainer.new()
		var label := Label.new()
		var player_name := String(row.get("name", "")).strip_edges()
		if player_name.is_empty():
			player_name = loader.tr_text("Player %d") % peer_id
		label.text = loader.tr_text("%s  ·  #%d") % [player_name, peer_id]
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		hbox.add_child(label)
		var kick := Button.new()
		kick.text = loader.tr_text("Kick")
		kick.pressed.connect(_admin_kick_requested.bind(peer_id))
		hbox.add_child(kick)
		_admin_players_box.add_child(hbox)


func _admin_kick_requested(peer_id: int) -> void:
	# The server rechecks the caller before applying this request.
	_rpc_admin_kick.rpc_id(NetUtil.SERVER_ID, peer_id)


func _admin_announce_pressed() -> void:
	if _admin_announcement_edit == null:
		return
	_rpc_admin_announce.rpc_id(NetUtil.SERVER_ID, _admin_announcement_edit.text)
	_admin_announcement_edit.clear()


func _admin_save_pressed() -> void:
	_rpc_admin_save.rpc_id(NetUtil.SERVER_ID)


func _admin_shutdown_pressed() -> void:
	if not _admin_client_authorized:
		return
	var dialog := ConfirmationDialog.new()
	dialog.dialog_text = loader.tr_text("The world will be saved and the server will shut down.")
	_admin_root.add_child(dialog)
	dialog.confirmed.connect(func() -> void:
		_rpc_admin_shutdown.rpc_id(NetUtil.SERVER_ID)
		dialog.queue_free())
	dialog.canceled.connect(dialog.queue_free)
	dialog.popup_centered()


func _admin_logout_pressed() -> void:
	_rpc_admin_logout.rpc_id(NetUtil.SERVER_ID)
	_admin_client_authorized = false


func _build_admin_ui() -> void:
	_admin_layer = CanvasLayer.new()
	_admin_layer.name = "HoodServerAdminLayer"
	_admin_layer.layer = 140
	add_child(_admin_layer)
	_admin_root = Control.new()
	_admin_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_admin_root.mouse_filter = Control.MOUSE_FILTER_STOP
	_admin_root.visible = false
	_admin_layer.add_child(_admin_root)
	var shade := ColorRect.new()
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.color = Color(0.025, 0.035, 0.03, 0.82)
	shade.mouse_filter = Control.MOUSE_FILTER_STOP
	_admin_root.add_child(shade)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_admin_root.add_child(center)
	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(620, 520)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.075, 0.095, 0.082, 1.0)
	style.border_color = Color(0.58, 0.78, 0.48, 0.85)
	style.set_border_width_all(2)
	style.set_corner_radius_all(8)
	style.content_margin_left = 22
	style.content_margin_right = 22
	style.content_margin_top = 18
	style.content_margin_bottom = 18
	card.add_theme_stylebox_override("panel", style)
	center.add_child(card)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 10)
	card.add_child(body)
	var title := Label.new()
	title.text = loader.tr_text("HOOD  ·  ADMIN PANEL")
	title.add_theme_font_size_override("font_size", 22)
	body.add_child(title)
	var subtitle := Label.new()
	subtitle.text = loader.tr_text("Press F8 to open/close · The server verifies permissions")
	subtitle.add_theme_color_override("font_color", Color(0.67, 0.75, 0.69))
	body.add_child(subtitle)
	_admin_status = Label.new()
	_admin_status.text = loader.tr_text("Enter the server admin password.")
	_admin_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(_admin_status)
	_admin_auth_box = VBoxContainer.new()
	_admin_auth_box.add_theme_constant_override("separation", 8)
	body.add_child(_admin_auth_box)
	_admin_password_edit = LineEdit.new()
	_admin_password_edit.placeholder_text = loader.tr_text("Server admin password")
	_admin_password_edit.secret = true
	_admin_password_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_admin_auth_box.add_child(_admin_password_edit)
	var login := Button.new()
	login.text = loader.tr_text("Verify access")
	login.pressed.connect(_admin_login_pressed)
	_admin_auth_box.add_child(login)
	_admin_tools_box = VBoxContainer.new()
	_admin_tools_box.add_theme_constant_override("separation", 8)
	_admin_tools_box.visible = false
	body.add_child(_admin_tools_box)
	var player_title := Label.new()
	player_title.text = loader.tr_text("PLAYERS")
	player_title.add_theme_font_size_override("font_size", 16)
	_admin_tools_box.add_child(player_title)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 170)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_admin_tools_box.add_child(scroll)
	_admin_players_box = VBoxContainer.new()
	_admin_players_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_admin_players_box)
	var actions := HBoxContainer.new()
	_admin_tools_box.add_child(actions)
	var refresh := Button.new()
	refresh.text = loader.tr_text("Refresh")
	refresh.pressed.connect(func() -> void: _rpc_admin_refresh.rpc_id(NetUtil.SERVER_ID))
	actions.add_child(refresh)
	var save := Button.new()
	save.text = loader.tr_text("Save world")
	save.pressed.connect(_admin_save_pressed)
	actions.add_child(save)
	var logout := Button.new()
	logout.text = loader.tr_text("Log out")
	logout.pressed.connect(_admin_logout_pressed)
	actions.add_child(logout)
	_admin_announcement_edit = LineEdit.new()
	_admin_announcement_edit.placeholder_text = loader.tr_text("Announcement for everyone (max 180 characters)")
	_admin_tools_box.add_child(_admin_announcement_edit)
	var send_announcement := Button.new()
	send_announcement.text = loader.tr_text("Send announcement")
	send_announcement.pressed.connect(_admin_announce_pressed)
	_admin_tools_box.add_child(send_announcement)
	var shutdown := Button.new()
	shutdown.text = loader.tr_text("Save and shut down server")
	shutdown.pressed.connect(_admin_shutdown_pressed)
	_admin_tools_box.add_child(shutdown)
	var footer := Label.new()
	footer.text = loader.tr_text("Server admin key: hood_server.cfg  ·  [admin] password")
	footer.add_theme_font_size_override("font_size", 12)
	footer.add_theme_color_override("font_color", Color(0.67, 0.75, 0.69))
	body.add_child(footer)
