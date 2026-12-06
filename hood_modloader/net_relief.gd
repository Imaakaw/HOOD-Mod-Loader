extends Node
## Multiplayer relief for busy bases: money printers, grow pots, water pumps and sprinklers.
## The game sent a full, reliable state update to every player each time ONE printer made $1, each time a sprinkler
## topped up a pot (every 3 s per pot) and each time a pump's tank moved by 1%, and every PC built the "+$" pop-ups
## and spray effects of every printer and sprinkler in the map. With dozens of them that floods the reliable channel
## (lag for everything else, it is delivered in order) and costs every PC frames. Core patches "printer_net",
## "pot_net", "pump_net" and "sprinkler_fx" route them through here:
##  - those updates go out at most once every few seconds per object, always with the newest state. Nothing is lost:
##    the host keeps the real numbers, and collecting, mounting, harvesting... still go out at once;
##  - pop-ups and spray effects only play for players within EFFECT_RANGE of them.

const EFFECT_RANGE := 30.0

var loader
var enabled := true          # false = the game's own behaviour (A/B tests)
var calls := 0               # updates the game asked to send
var sent := 0                # updates actually sent
var _last := {}              # "instance id:key" -> msec of the last send
var _due := {}               # "instance id:key" -> [WeakRef(node), Callable, msec when due]


func _ready() -> void:
	name = "HoodNetRelief"


## Run `call` (it sends `node`'s current state) now, or, if it ran less than `every_ms` ago, once that time is up.
## Several requests in between become one, made with the newest state.
func send(node: Object, key: StringName, every_ms: int, call: Callable) -> void:
	calls += 1
	var id := "%d:%s" % [node.get_instance_id(), key]
	var now := Time.get_ticks_msec()
	if not enabled or every_ms <= 0 or now - int(_last.get(id, -10000000)) >= every_ms:
		_last[id] = now
		_due.erase(id)
		sent += 1
		call.call()
	elif not _due.has(id):
		_due[id] = [weakref(node), call, int(_last[id]) + every_ms]


func _process(_delta: float) -> void:
	if _due.is_empty():
		return
	var now := Time.get_ticks_msec()
	for id in _due.keys():
		var d: Array = _due[id]
		if now < int(d[2]):
			continue
		_due.erase(id)
		var n = (d[0] as WeakRef).get_ref()
		if n != null and (n as Node).is_inside_tree():
			_last[id] = now
			sent += 1
			(d[1] as Callable).call()


## Is `node` close to this PC's camera? (The world is drawn in a SubViewport: the camera is looked up from the node.)
func near_camera(node: Node3D, reach: float = EFFECT_RANGE) -> bool:
	if not enabled or not node.is_inside_tree():
		return true
	var cam := node.get_viewport().get_camera_3d()
	return cam == null or cam.global_position.distance_squared_to(node.global_position) < reach * reach


## Core patch "printer_net" (money_printer_rack.gd _notify_print_pops): a printer's "+$" pop-up, for the players near
## it only (the game sent it to everyone and every PC built it). Returns true: the game's own code is skipped.
func printer_pops(rack: Node3D, index: int, count: int) -> bool:
	var mp := rack.multiplayer
	var online := mp.has_multiplayer_peer() and not mp.multiplayer_peer is OfflineMultiplayerPeer
	var pop := Callable(rack, &"_rpc_print_pop")
	if not enabled:
		if online:
			pop.rpc(index, count)
		else:
			rack.call(&"_play_print_pops", index, count)
		return true
	if near_camera(rack):
		rack.call(&"_play_print_pops", index, count)
	if not online:
		return true
	var me := mp.get_unique_id()
	var reach := EFFECT_RANGE * EFFECT_RANGE
	for p in get_tree().get_nodes_in_group(&"player"):
		var peer := int(p.get("peer_id")) if "peer_id" in p else 0
		if peer > 0 and peer != me and p is Node3D \
				and (p as Node3D).global_position.distance_squared_to(rack.global_position) < reach:
			pop.rpc_id(peer, index, count)
	return true
