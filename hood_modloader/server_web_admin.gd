extends RefCounted
## Local file bridge between the dedicated game and the loopback web controller.

const MAX_BANS := 1024
const LIVE := "hood_admin.live.json"
const REQUEST := "hood_admin.request.json"
const RESULT := "hood_admin.result.json"
const BANS := "hood_admin.bans.json"

var _folder: String
var _session := ""
var _next_tick := 0
var _players := {}
var _bans := {}
var _action: Callable


func _init(folder: String, action: Callable) -> void:
	_folder = folder
	_action = action


func start() -> bool:
	_bans.clear()
	_next_tick = 0
	var path := _folder.path_join(BANS)
	if FileAccess.file_exists(path) or FileAccess.file_exists(path + ".backup"):
		var file := path if FileAccess.file_exists(path) else path + ".backup"
		var stored := _read(file, 128 * 1024)
		if not stored.get("addresses") is Array or stored["addresses"].size() > MAX_BANS:
			return false
		for address in stored["addresses"]:
			if not address is String or not address.is_valid_ip_address():
				return false
			_bans[_normalize_ip(address)] = true
	_session = _random_id()
	return true


func stop() -> void:
	_session = ""
	_players.clear()
	DirAccess.remove_absolute(_folder.path_join(LIVE))


func peer_left(id: int) -> void:
	_players.erase(id)


func is_banned(address: String) -> bool:
	return _bans.has(_normalize_ip(address))


func tick(rows: Array) -> void:
	var now := Time.get_ticks_msec()
	if _session == "" or now < _next_tick:
		return
	_next_tick = now + 500
	var present := {}
	var players: Array = []
	for row in rows:
		var id: int = row["peer_id"]
		present[id] = true
		if not _players.has(id):
			_players[id] = _random_id()
		players.append({"peer_id": id, "name": String(row["name"]).substr(0, 64), "key": _players[id]})
	for id in _players.keys():
		if not present.has(id):
			_players.erase(id)
	var request_path := _folder.path_join(REQUEST)
	if FileAccess.file_exists(request_path):
		var request := _read(request_path, 4096)
		# Consume before applying the command, even if the web request times out.
		if DirAccess.remove_absolute(request_path) == OK and _valid_request(request):
			var reply := _execute(request)
			reply["id"] = request["id"]
			_write(RESULT, reply)
	_write(LIVE, {"version": 1, "session": _session, "updated": int(Time.get_unix_time_from_system()),
		"players": players, "bans": _bans.keys()})


func _valid_request(row: Dictionary) -> bool:
	var stamp = row.get("expires")
	var id = row.get("id")
	return row.get("session") == _session and id is String and id.length() == 32 and id.is_valid_hex_number() \
		and (stamp is int or stamp is float) and stamp >= Time.get_unix_time_from_system() \
		and stamp <= Time.get_unix_time_from_system() + 10


func _execute(row: Dictionary) -> Dictionary:
	var action = row.get("action")
	if action == "unban":
		var address = row.get("address")
		if not address is String or not _bans.has(address):
			return _error("La IP ya no está bloqueada.")
		_bans.erase(address)
		if not _write_bans():
			_bans[address] = true
			return _error("No se pudo guardar la lista de bloqueos.")
		return {"ok": true, "message": "Bloqueo retirado."}
	if action not in ["kick", "ban", "give_item"]:
		return _error("Acción no admitida.")
	var target = row.get("peer_id")
	var key = row.get("key")
	if not (target is int or target is float) or target < 2 or target > 2147483647 or target != int(target) \
			or not key is String or key.is_empty() or _players.get(int(target)) != key:
		return _error("El jugador cambió o ya no está conectado. Actualiza la lista.")
	if action == "give_item":
		var item = row.get("item")
		var count = row.get("count")
		if not item is String or item.is_empty() or item.length() > 64 \
				or not (count is int or count is float) or count < 1 or count > 100 or count != int(count):
			return _error("Ítem o cantidad inválidos (1–100).")
	return _action.call(String(action), int(target), row)


func ban(address: String) -> bool:
	address = _normalize_ip(address)
	if not address.is_valid_ip_address() or _bans.size() >= MAX_BANS:
		return false
	if _bans.has(address):
		return true
	_bans[address] = true
	if _write_bans():
		return true
	_bans.erase(address)
	return false


func _write_bans() -> bool:
	return _write(BANS, {"addresses": _bans.keys()}, true)


func _write(name: String, value: Dictionary, preserve := false) -> bool:
	var path := _folder.path_join(name)
	var tmp := path + ".tmp"
	var file := FileAccess.open(tmp, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify(value))
	file.flush()
	var written := file.get_error() == OK
	file.close()
	if not written:
		return false
	if preserve and FileAccess.file_exists(path):
		if DirAccess.rename_absolute(path, path + ".backup") != OK:
			return false
	if DirAccess.rename_absolute(tmp, path) != OK:
		if preserve and FileAccess.file_exists(path + ".backup"):
			DirAccess.rename_absolute(path + ".backup", path)
		return false
	if preserve:
		DirAccess.remove_absolute(path + ".backup")
	return true


static func _read(path: String, limit: int) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() > limit:
		return {}
	var parser := JSON.new()
	if parser.parse(file.get_as_text()) != OK or not parser.data is Dictionary:
		return {}
	return parser.data


static func _normalize_ip(address: String) -> String:
	return address.to_lower().trim_prefix("::ffff:")


static func _random_id() -> String:
	return Crypto.new().generate_random_bytes(16).hex_encode()


static func _error(message: String) -> Dictionary:
	return {"ok": false, "message": message}
