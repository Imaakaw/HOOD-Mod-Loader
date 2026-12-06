<!-- coderabbit-ai-generated:v1 -->

# Dedicated server framework: first integration

The loader exposes `hood.server` to mods after `server_mode` is initialized. It observes the existing dedicated session, `Net.peer_ready` and `Net.peer_left`; the game remains responsible for connections, replication and disconnections. `hood.net` remains the interface for existing mod messages and host-owned shared values.

```gdscript
func _mod_init(hood, _mod):
    hood.server.started.connect(func():
        print("Dedicated server:", hood.server.info()))
    hood.server.player_ready.connect(func(peer_id, player_name):
        print("Ready:", peer_id, player_name))
    hood.server.player_left.connect(func(peer_id, player_name):
        print("Left:", peer_id, player_name))
    hood.server.stopped.connect(func(): print("Dedicated session ended"))
    if hood.server.is_running():
        print(hood.server.players())
```

- `is_running()` reports the dedicated server's current session state. A normal or client session reports false.
- `info()` returns a copy containing `name`, `port` and `max_players`, or an empty dictionary when stopped.
- `players()` returns a new array of `{ "peer_id": int, "name": String }` for ready remote peers in peer-ID order. It excludes the dedicated host actor. On session end, remaining peers emit `player_left` before `stopped`.
- Signals describe game transport events. Peer IDs are session-local and names are untrusted; neither establishes identity, permissions, authenticated admission or compatibility with the host's mods. `player_ready` does not mean a mod check passed.

## Starting a private test server

<!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:74546460caf95a37e5138ecc32d87638e492864c1fa57ed8dd50bda4c4f33554 -->

Copy `hood server/hood_server.example.cfg` to `hood_server.cfg` next to the game executable, or into the directory selected by `--hood-server-dir`. Adjust the server name, UDP port and capacity. The loader generates and saves a server ID and admin password if they are empty; keep the resulting configuration private. The optional directory URL and token are only needed for listing. Start the game with Godot's `--headless` option and the user argument `--hood-server`; use `--hood-server-dir=<path>` when the configuration is elsewhere. The `hood server` directory also contains the Windows launcher and directory service.


<!-- /coderabbit-ai-generated:v1 -->
<!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:786b3d315ae5971fd0fc38de423083f902c835a29f389367700b027521264966 -->

<!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:98f7e6a2f34cf0bb58318b107bc9857b48ffbfbd89598cf97ac1d3c3c7c39a58 -->

The server uses the game's `SaveGame` slots and `user://` paths. Back up personal saves before testing, use an unused slot and a separate test environment. `--hood-server-dir` alone does not isolate saves, mods, caches or settings. Compatibility, startup, event order, connections and synchronization still require testing in HOOD with two clients. The current server is not an authenticated public-server platform, and this API does not provide isolation or permissions.

<!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:d517785fea5ca605094950c60368789433ecb6ec77033a103c05654efefdf794 -->

`hood.net` uses the existing handshake and RPCs. A newly connected client clears values from its previous session before applying the host's state. The 64 KiB serialized value limit also applies to locally delivered host messages and to individual received messages or shared values, including values in the initial snapshot. This check runs after Godot receives and decodes the RPC: it is not a packet size limit, rate limit, authentication mechanism, or protection against large aggregate snapshots.

Shared arrays, dictionaries and packed arrays are copied when published, read, and delivered to callbacks. Mutating a previously published value or a value returned by `shared()` does not publish or alter the stored state; the host must call `share()` again. Callbacks that publish a newer value are delivered in publication order. These rules cover the plain data types supported by `hood.net`, not arbitrary object references.


<!-- /coderabbit-ai-generated:v1 -->

<!-- /coderabbit-ai-generated:v1 -->
## Development test

<!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:c98dc5554a1e81f20a7ef7f9746e35356fdd11491a7d21d2cba5b78a032490bf -->

With Godot 4.5.1 installed, run `GODOT_BIN=/path/to/godot tests/server_framework/run.sh` from the repository root. The tests load the actual framework, server and network scripts with substitute game APIs. Local ENet tests exercise the peer-ready signal, the dedicated marker RPC, mod handshake, messages, shared values and disconnect handling. They do not run HOOD or validate its real lifecycle, saves, player state or synchronization.


<!-- /coderabbit-ai-generated:v1 -->

<!-- /coderabbit-ai-generated:v1 -->