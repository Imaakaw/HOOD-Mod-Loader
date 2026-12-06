extends Node
## Multiplayer for the loader and for mods. Lives at /root/HoodModLoader/HoodNet on every PC that has the
## loader, so its RPCs reach the same node everywhere.
##
##  - Mod check: a joining player's loader sends its mod list to the host; the host compares it with its own
##    and both sides are told what is missing, extra or different. The host can warn (default) or refuse
##    players whose mods differ. Players who join without the loader are noticed too.
##  - Messages between mods (hood.net.send_to_host / broadcast / send_to / on).
##  - Shared values the host owns and every player receives, also players who join later (hood.net.share).
## Mods marked "multiplayer": "local" in mod.json (UI-only mods...) are left out of the comparison.

const SETTINGS := "user://hood_mods/settings.json"
const HELLO_WAIT := 25.0          # seconds to wait for the other side's loader, counted once the world is loaded
const LOAD_WAIT := 180.0          # a joining player loads the whole city first; nothing is sent meanwhile
const MAX_MESSAGE_BYTES := 65536

signal status_changed

var loader                         # HoodModLoader core
var loader_peers := {}             # peer id -> their info (host: every client with the loader; client: the host)
var host_info := {}                # client side: the host's info ({} = no answer yet)
var last_diff := {}                # client side: how my mods differ from the host's
var peer_diffs := {}               # host side: peer id -> diff
var host_without_loader := false   # client side: the host never answered
var no_loader_peers := {}          # host side: peers that joined without the loader
var shared := {}                   # mod id -> {key: value}, owned by the host
var _handlers := {}                # "mod|channel" -> [Callable(from_id, data)]
var _shared_handlers := {}         # mod id -> [Callable(key, value)]
var _shared_events: Array = []
var _emitting_shared := false
var block_mismatch := false
var _client_session := false
var _client_generation := 0


func _ready() -> void:
	name = "HoodNet"
	var s = _read_settings()
	block_mismatch = bool(s.get("mp_block_mismatch", false))
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.server_disconnected.connect(_reset_client)
	if Net.has_signal("peer_ready"):
		Net.peer_ready.connect(_on_peer_ready)
	if Net.has_signal("session_ended"):
		Net.session_ended.connect(func(_r) -> void: _reset_client())


# ------------------------------------------------------------------ public (used by hood.net and the UI)

func is_online() -> bool:
	return multiplayer.multiplayer_peer != null and not multiplayer.multiplayer_peer is OfflineMultiplayerPeer \
		and Net.is_online()


func is_host() -> bool:
	return not is_online() or multiplayer.is_server()


func my_id() -> int:
	return multiplayer.get_unique_id() if multiplayer.multiplayer_peer != null else 1


## Peers I can message through the loader.
func peers() -> PackedInt32Array:
	var out := PackedInt32Array()
	for id in loader_peers:
		out.append(int(id))
	return out


func set_block_mismatch(on: bool) -> void:
	block_mismatch = on
	var s = _read_settings()
	s["mp_block_mismatch"] = on
	DirAccess.make_dir_recursive_absolute(SETTINGS.get_base_dir())
	var f := FileAccess.open(SETTINGS, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(s, "\t"))


## This PC's mods as other players see them.
func my_info() -> Dictionary:
	var mods := {}
	for m in loader.get_loaded_mods():
		var id := String(m["id"])
		if id.begins_with("_"):
			continue
		mods[id] = {"version": String(m.get("version", "?")),
			"hash": String(m.get("_guard", {}).get("hash", "")).substr(0, 16),
			"mp": String(m.get("multiplayer", "required"))}
	return {"loader": loader.VERSION, "game": String(ProjectSettings.get_setting("application/config/version", "")),
		"mods": mods, "voice": loader.voice != null}


static func diff(host: Dictionary, client: Dictionary) -> Dictionary:
	var hm: Dictionary = host.get("mods", {})
	var cm: Dictionary = client.get("mods", {})
	var missing := []
	var extra := []
	var different := []
	for id in hm:
		if String(hm[id].get("mp", "required")) == "local":
			continue
		if not cm.has(id):
			missing.append("%s %s" % [id, hm[id].get("version", "")])
		elif hm[id].get("version") != cm[id].get("version") or hm[id].get("hash") != cm[id].get("hash"):
			different.append("%s (%s / %s)" % [id, hm[id].get("version", "?"), cm[id].get("version", "?")])
	for id in cm:
		if String(cm[id].get("mp", "required")) != "local" and not hm.has(id):
			extra.append("%s %s" % [id, cm[id].get("version", "")])
	return {"missing": missing, "extra": extra, "different": different}


static func diff_is_empty(d: Dictionary) -> bool:
	return d.get("missing", []).is_empty() and d.get("extra", []).is_empty() and d.get("different", []).is_empty()


static func diff_text(d: Dictionary, tr_fn: Callable) -> String:
	var parts := PackedStringArray()
	if not d.get("missing", []).is_empty():
		parts.append(String(tr_fn.call("missing: %s")) % ", ".join(PackedStringArray(d["missing"])))
	if not d.get("extra", []).is_empty():
		parts.append(String(tr_fn.call("extra: %s")) % ", ".join(PackedStringArray(d["extra"])))
	if not d.get("different", []).is_empty():
		parts.append(String(tr_fn.call("different version: %s")) % ", ".join(PackedStringArray(d["different"])))
	return "; ".join(parts)


# ---- messages between mods

func on(mod_id: String, channel: String, callback: Callable) -> void:
	(_handlers.get_or_add(mod_id + "|" + channel, []) as Array).append(callback)


func send_to(peer_id: int, mod_id: String, channel: String, data: Variant = null) -> bool:
	if not is_online() or not _small(data):
		return false
	if peer_id == my_id():
		_deliver(my_id(), mod_id, channel, data)
		return true
	if not loader_peers.has(peer_id):
		return false   # no loader there: the message would land on a missing node
	_msg.rpc_id(peer_id, mod_id, channel, data)
	return true


func send_to_host(mod_id: String, channel: String, data: Variant = null) -> bool:
	if not _small(data):
		return false
	if is_host():
		_deliver(my_id(), mod_id, channel, data)
		return true
	return send_to(1, mod_id, channel, data)


## Host only: to every player that has the loader.
func broadcast(mod_id: String, channel: String, data: Variant = null) -> int:
	if not is_online() or not multiplayer.is_server() or not _small(data):
		return 0
	for id in loader_peers:
		_msg.rpc_id(int(id), mod_id, channel, data)
	return loader_peers.size()


# ---- values the host shares with everyone

func share(mod_id: String, key: String, value: Variant) -> bool:
	if not is_host() or not _small(value):
		return false
	var stored = _copy_shared(value)
	(shared.get_or_add(mod_id, {}) as Dictionary)[key] = stored
	# Queue this update before callbacks can publish a newer value for the same key.
	if is_online():
		for id in loader_peers:
			_shared_set.rpc_id(int(id), mod_id, key, stored)
	_emit_shared(mod_id, key, stored)
	return true


func get_shared(mod_id: String, key: String, fallback: Variant = null) -> Variant:
	return _copy_shared((shared.get(mod_id, {}) as Dictionary).get(key, fallback))


func on_shared(mod_id: String, callback: Callable) -> void:
	(_shared_handlers.get_or_add(mod_id, []) as Array).append(callback)


# ------------------------------------------------------------------ handshake

func _on_connected_to_server() -> void:
	_client_generation += 1
	_client_session = true
	# Locally shared values do not belong to the remote host's session.
	shared.clear()
	host_info = {}
	last_diff = {}
	host_without_loader = false
	_hello.rpc_id(1, my_info())
	status_changed.emit()
	_watch_host_answer(_client_generation)


## While the city loads nothing gets through, so only judge the host's silence once the world is up.
func _watch_host_answer(generation: int) -> void:
	var world_up := [false]
	var on_world := func(_w) -> void: world_up[0] = true
	if loader.hood != null:
		loader.hood.world_ready.connect(on_world, CONNECT_ONE_SHOT)
	var waited := 0.0
	while generation == _client_generation and not world_up[0] and waited < LOAD_WAIT and is_online() and host_info.is_empty():
		await get_tree().create_timer(1.0, true).timeout
		waited += 1.0
	if loader.hood != null and loader.hood.world_ready.is_connected(on_world):
		loader.hood.world_ready.disconnect(on_world)
	if generation != _client_generation or not host_info.is_empty() or not is_online():
		return
	await get_tree().create_timer(HELLO_WAIT, true).timeout
	if generation == _client_generation and is_online() and not multiplayer.is_server() and host_info.is_empty():
		host_without_loader = true
		_tell("The host doesn't use HOOD Mod Loader: your mods only work on your side.", 2)
		status_changed.emit()


func _on_peer_ready(id: int) -> void:
	if not multiplayer.is_server() or id == 1:
		return
	get_tree().create_timer(HELLO_WAIT, true).timeout.connect(func() -> void:
		if not multiplayer.is_server() or loader_peers.has(id) or not Net.peers.has(id):
			return
		no_loader_peers[id] = true
		var who := String(Net.peer_name(id))
		loader.log_info("multiplayer: %s joined without HOOD Mod Loader" % who)
		var needed := not diff_is_empty(diff(my_info(), {"mods": {}}))
		if block_mismatch and needed:
			_tell(_t("%s was removed: they don't have HOOD Mod Loader.") % who, 2)
			Net.kick(id)
		elif needed:
			_tell(_t("%s joined without HOOD Mod Loader: your mods only work on your side.") % who, 2)
		status_changed.emit())


func _on_peer_disconnected(id: int) -> void:
	loader_peers.erase(id)
	peer_diffs.erase(id)
	no_loader_peers.erase(id)
	status_changed.emit()


func _reset_client() -> void:
	var was_client := _client_session or not host_info.is_empty() or host_without_loader
	_client_session = false
	_client_generation += 1
	loader_peers.clear()
	peer_diffs.clear()
	no_loader_peers.clear()
	host_info = {}
	last_diff = {}
	host_without_loader = false
	if was_client:
		shared.clear()   # those values belonged to the host we just left
		_shared_events.clear()
	status_changed.emit()


@rpc("any_peer", "call_remote", "reliable")
func _hello(info: Dictionary) -> void:
	if not multiplayer.is_server():
		return
	var id := multiplayer.get_remote_sender_id()
	loader_peers[id] = _clean_info(info)
	no_loader_peers.erase(id)
	var d := diff(my_info(), loader_peers[id])
	peer_diffs[id] = d
	var who := String(Net.peer_name(id))
	_welcome.rpc_id(id, my_info(), d, shared)
	if diff_is_empty(d):
		loader.log_info("multiplayer: %s joined with the same mods" % who)
	else:
		loader.log_info("multiplayer: %s has different mods: %s" % [who, diff_text(d, func(s): return s)])
		if block_mismatch:
			_tell(_t("%s was removed: different mods (%s).") % [who, diff_text(d, _t)], 2)
			get_tree().create_timer(1.0, true).timeout.connect(func() -> void: Net.kick(id))
		else:
			_tell(_t("%s has different mods: %s") % [who, diff_text(d, _t)], 2)
	status_changed.emit()


@rpc("authority", "call_remote", "reliable")
func _welcome(info: Dictionary, d: Dictionary, host_shared: Dictionary) -> void:
	host_info = _clean_info(info)
	loader_peers[1] = host_info
	last_diff = d
	host_without_loader = false
	for mod_id in host_shared:
		var values = host_shared[mod_id]
		if values is Dictionary:
			for key in values:
				if not _small(values[key]):
					continue
				var stored = _copy_shared(values[key])
				(shared.get_or_add(String(mod_id), {}) as Dictionary)[String(key)] = stored
				_emit_shared(String(mod_id), String(key), stored)
	if diff_is_empty(d):
		loader.log_info("multiplayer: same mods as the host")
		_tell("Same mods as the host.", 1)
	else:
		loader.log_info("multiplayer: mods differ from the host: " + diff_text(d, func(s): return s))
		_tell(_t("Your mods differ from the host's: %s") % diff_text(d, _t), 2)
	status_changed.emit()


@rpc("any_peer", "call_remote", "reliable")
func _msg(mod_id: String, channel: String, data: Variant) -> void:
	var from := multiplayer.get_remote_sender_id()
	if (multiplayer.is_server() and not loader_peers.has(from)) or not _small(data):
		return
	_deliver(from, mod_id, channel, data)


@rpc("authority", "call_remote", "reliable")
func _shared_set(mod_id: String, key: String, value: Variant) -> void:
	if not _small(value):
		return
	var stored = _copy_shared(value)
	(shared.get_or_add(mod_id, {}) as Dictionary)[key] = stored
	_emit_shared(mod_id, key, stored)


# ------------------------------------------------------------------ internals

func _deliver(from: int, mod_id: String, channel: String, data: Variant) -> void:
	if not loader.is_mod_loaded(mod_id):
		return
	for cb in _handlers.get(mod_id + "|" + channel, []):
		(cb as Callable).call(from, data)


func _emit_shared(mod_id: String, key: String, value: Variant) -> void:
	_shared_events.append([mod_id, key, _copy_shared(value)])
	if _emitting_shared:
		return
	_emitting_shared = true
	while not _shared_events.is_empty():
		var event: Array = _shared_events.pop_front()
		var handlers: Array = (_shared_handlers.get(event[0], []) as Array).duplicate()
		for cb in handlers:
			(cb as Callable).call(event[1], _copy_shared(event[2]))
	_emitting_shared = false


# Shared state is host-owned: mutations outside share() must not alter a snapshot.
func _copy_shared(value: Variant) -> Variant:
	if value is Array or value is Dictionary:
		return value.duplicate(true)
	if typeof(value) in [TYPE_PACKED_BYTE_ARRAY, TYPE_PACKED_INT32_ARRAY, TYPE_PACKED_INT64_ARRAY,
			TYPE_PACKED_FLOAT32_ARRAY, TYPE_PACKED_FLOAT64_ARRAY, TYPE_PACKED_STRING_ARRAY,
			TYPE_PACKED_VECTOR2_ARRAY, TYPE_PACKED_VECTOR3_ARRAY, TYPE_PACKED_COLOR_ARRAY,
			TYPE_PACKED_VECTOR4_ARRAY]:
		return value.duplicate()
	return value


func _small(data: Variant) -> bool:
	return var_to_bytes(data).size() <= MAX_MESSAGE_BYTES


## Only plain data from other PCs: a mods table of strings, nothing else.
func _clean_info(info: Variant) -> Dictionary:
	var out := {"loader": "", "game": "", "mods": {}}
	if not info is Dictionary:
		return out
	out["loader"] = String(info.get("loader", "")).substr(0, 32)
	out["game"] = String(info.get("game", "")).substr(0, 32)
	out["voice"] = info.get("voice", false) == true   # its loader has voice chat (HoodVoice)
	var mods = info.get("mods", {})
	if mods is Dictionary:
		for id in mods:
			if out["mods"].size() >= 256:
				break
			var row = mods[id]
			if row is Dictionary:
				out["mods"][String(id).substr(0, 64)] = {"version": String(row.get("version", "")).substr(0, 32),
					"hash": String(row.get("hash", "")).substr(0, 16), "mp": String(row.get("mp", "required")).substr(0, 16)}
	return out


func _tell(text: String, kind: int) -> void:
	UIManager.toast(_t(text), kind, 6.0)


func _t(s: String) -> String:
	return loader.tr_text(s, false)


func _read_settings() -> Dictionary:
	if not FileAccess.file_exists(SETTINGS):
		return {}
	var d = JSON.parse_string(FileAccess.get_file_as_string(SETTINGS))
	return d if d is Dictionary else {}
