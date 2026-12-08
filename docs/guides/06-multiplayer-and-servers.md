# 6. Multiplayer and servers

[← UI and effects](05-ui-and-effects.md) · [Index](README.md) · [Next: Patches and game code →](07-patches-and-game-code.md) · [Español](../guias/06-multijugador-y-servidores.md)

## How it works

- A co-op game is hosted by a **host** (a player or a dedicated server). Mods run on **every PC**.
- The host is in charge: money, other players' items, cars, quest objectives, effects on other players. What a client
  tries, the game ignores. In solo you are the host.
- On joining, the loader compares your mods with the host's. On dedicated servers, the ones you lack **download by
  themselves** (checked with SHA-256).
- If your mod only changes the player's own screen (a HUD, a filter), set `"multiplayer": "local"` in `mod.json`:
  it isn't counted when comparing mods.

## `hood.net`: messages between each player's mods

```gdscript
hood.net.is_online()     # is there a network game?
hood.net.is_host()       # am I the host? (in solo, yes)
hood.net.my_id()         # my network id (1 = host)
hood.net.peers()         # players that have the loader
hood.net.host_has_mod("other_mod")

# receive
hood.net.on(mod["id"], "ask_heal", func(from_id: int, data) -> void:
	if hood.net.is_host():
		print("player ", from_id, " asks for ", data))

# send
hood.net.send_to_host(mod["id"], "ask_heal", {"amount": 20})   # client -> host (or to yourself when hosting)
hood.net.broadcast(mod["id"], "announce", "Hi everyone")        # host -> everyone
hood.net.send_to(peer_id, mod["id"], "just_for_you", 42)        # to one player
```

- Plain values only (numbers, strings, arrays, dictionaries, vectors…), at most 64 KB per message.
- Never triggers Mod Guard: it only talks to the other players' loader.
- **Always validate on the host** what a client asks for: don't trust what arrives.

### Shared values (the host sets them, everyone gets them)

```gdscript
hood.net.share(mod["id"], "fuel_price", 3.5)               # on the host
var p = hood.net.shared(mod["id"], "fuel_price", 1.0)      # anywhere (with a default)
hood.net.on_shared(mod["id"], func(key: String, value) -> void:
	print(key, " = ", value))
```

Players who join later get the values too.

### The player of an id

```gdscript
var p: Node = hood.effects.player_of(from_id)   # that player's Player node (or null)
```

## Your mod on a dedicated server

The dedicated server (`HOOD_Server_Slim`, `server_console.exe`) loads the mods in its `mods` folder like the game.
Good to know:

- **No screen and no local player** on the server: `hood.player()` is null. Don't build UI there; check
  `hood.loader.server_mode.launch_requested()` to know you are on a dedicated server.
- Players who join **download your mod** from the server automatically.
- **No server restart needed:** every 3 s it looks at its `mods` folder. A new mod starts, a changed one restarts and
  a removed one stops. Players online get and load the change right away. (Mods that patch game scripts wait for a
  server restart.)
- Server console and web panel commands: `mods`, `restart <mod>`, `stop <mod>`, `start <mod>`, `refresh`. Every
  command: `help`.
- Admin panel (F9 in game) for players with a group: `setgroup "Name" admin` in the server console.

## Tips

- What must be the same for everyone (prices, events, world state): decide it on the host and spread it with `share`
  or `broadcast`.
- What belongs to one player (their HUD, their screen effects): do it on their PC.
- Test with two games: your game + the dedicated server on your PC (`127.0.0.1`).
