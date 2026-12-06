extends Node
signal session_started
signal session_ended(reason)
signal peer_left(peer_id)
signal peer_ready(peer_id)
signal peer_list_changed
const DEFAULT_PORT = 7777
const MAX_PLAYERS = 32
var peers := {}
var server := false
var last_error := ""
func is_server(): return server
func is_online(): return true
func player_count(): return peers.size()
func peer_name(peer_id): return str(peers.get(peer_id, {}).get("name", ""))
func kick(_peer_id): pass
func host_game(_port, _max_players, _name): return false

signal connection_failed(reason: String)
var joins: Array = []
func join_game(address: String, port: int, player_name: String) -> bool:
	joins.append([address, port, player_name])
	return true
