extends RefCounted
## hood.net: multiplayer for mods. Works the same in solo (you are the host) and in co-op.
##
##   hood.net.is_online() / is_host() / my_id() / peers()     peers = players that have the loader
##   hood.net.on(mod.id, "channel", func(from_id, data): ...) receive messages
##   hood.net.send_to_host(mod.id, "channel", data)            client -> host (or to yourself when hosting)
##   hood.net.broadcast(mod.id, "channel", data)               host -> every player with the loader
##   hood.net.send_to(peer_id, mod.id, "channel", data)
##   hood.net.share(mod.id, "key", value)                      host-owned value every player gets,
##   hood.net.shared(mod.id, "key", fallback)                  players joining later too
##   hood.net.on_shared(mod.id, func(key, value): ...)
##   hood.net.host_has_mod("some_mod")
## Data must be plain values (numbers, strings, arrays, dictionaries, vectors...), at most 64 KB per message.
## Using hood.net never triggers a Mod Guard warning: it only talks to other players' HOOD Mod Loader.

var hood


func _init(api) -> void:
	hood = api


func _n():
	return hood.loader.net


func is_online() -> bool:
	return _n() != null and _n().is_online()


func is_host() -> bool:
	return _n() == null or _n().is_host()


func my_id() -> int:
	return _n().my_id() if _n() != null else 1


func peers() -> PackedInt32Array:
	return _n().peers() if _n() != null else PackedInt32Array()


func on(mod_id: String, channel: String, callback: Callable) -> void:
	if _n() != null:
		_n().on(mod_id, channel, callback)


func send_to_host(mod_id: String, channel: String, data: Variant = null) -> bool:
	return _n() != null and _n().send_to_host(mod_id, channel, data)


func broadcast(mod_id: String, channel: String, data: Variant = null) -> int:
	return _n().broadcast(mod_id, channel, data) if _n() != null else 0


func send_to(peer_id: int, mod_id: String, channel: String, data: Variant = null) -> bool:
	return _n() != null and _n().send_to(peer_id, mod_id, channel, data)


func share(mod_id: String, key: String, value: Variant) -> bool:
	return _n() != null and _n().share(mod_id, key, value)


func shared(mod_id: String, key: String, fallback: Variant = null) -> Variant:
	return _n().get_shared(mod_id, key, fallback) if _n() != null else fallback


func on_shared(mod_id: String, callback: Callable) -> void:
	if _n() != null:
		_n().on_shared(mod_id, callback)


func host_has_mod(mod_id: String) -> bool:
	if is_host():
		return hood.loader.is_mod_loaded(mod_id)
	return (_n().host_info.get("mods", {}) as Dictionary).has(mod_id)
