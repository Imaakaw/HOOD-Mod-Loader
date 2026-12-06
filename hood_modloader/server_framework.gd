extends RefCounted
## Observes the existing dedicated session and exposes its ready players to mods.
## Peer IDs are session-local transport IDs, not authenticated identities.

signal started
signal stopped
signal player_ready(peer_id: int, player_name: String)
signal player_left(peer_id: int, player_name: String)

var _running := false
var _details := {}
var _players := {}
var _mods: Array = []


## Snapshot of discovered dedicated-server mods and their current loader state.
func mods() -> Array:
	var result: Array = []
	for mod: Dictionary in _mods:
		result.append({
			"id": String(mod.get("id", "")),
			"version": String(mod.get("version", "?")),
			"enabled": bool(mod.get("enabled", true)),
			"state": String(mod.get("_state", "discovered")),
		})
	return result


func _bind_mods(source: Array) -> void:
	_mods = source


## True after the dedicated server's Net.session_started, until the session ends.
func is_running() -> bool:
	return _running


## Name, UDP port and capacity for the current dedicated session, or {}.
func info() -> Dictionary:
	return _details.duplicate(true) if _running else {}


## Snapshots of ready remote peers, sorted by peer ID. Never includes the host actor.
func players() -> Array:
	var ids := _players.keys()
	ids.sort()
	var result: Array = []
	for id in ids:
		result.append({"peer_id": id, "name": _players[id]})
	return result


# Called by server_mode from the game's session and peer signals.
func _session_started(server_name: String, port: int, capacity: int) -> void:
	if _running:
		return
	_details = {"name": server_name, "port": port, "max_players": capacity}
	_running = true
	started.emit()


func _peer_ready(peer_id: int, player_name: String) -> void:
	if not _running or peer_id <= 1 or _players.has(peer_id):
		return
	_players[peer_id] = player_name
	player_ready.emit(peer_id, player_name)


func _peer_left(peer_id: int) -> void:
	if not _running or not _players.has(peer_id):
		return
	var player_name: String = _players[peer_id]
	_players.erase(peer_id)
	player_left.emit(peer_id, player_name)


func _session_ended() -> void:
	if not _running:
		return
	var remaining := _players.duplicate()
	_players.clear()
	_running = false
	_details.clear()
	var ids := remaining.keys()
	ids.sort()
	for id in ids:
		player_left.emit(int(id), String(remaining[id]))
	stopped.emit()
