# HOOD Server Directory

This small Node.js service keeps a public list of dedicated HOOD servers. Each dedicated server posts a heartbeat every 25 seconds. Entries disappear 90 seconds after the last heartbeat. The directory stores entries in memory, so it does not need a database.

## Run it

Use Node.js 18 or newer. Set a long random `DIRECTORY_TOKEN`, then run `npm start` (or `node server.js`). By default the service listens on `127.0.0.1:8790`, which is suitable behind an HTTPS reverse proxy. Set `HOST=0.0.0.0` only when the service must accept direct connections.

<!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:177c67ffd4a01e08034078d9ba932cf71ae9999d3f711ef78351ee958eee2596 -->

Set the public HTTPS base URL in the dedicated server's `hood_server.cfg`. Distributors can set the same URL in `hood_modloader/server_directory.cfg` so **SERVERS** fetches the directory on open without asking each player to paste it. Players can still choose a directory in **SERVERS**; a saved URL takes precedence over the bundled default. The registration token belongs only in the hosting configuration.

## How the hosting panel fits / Cómo encaja el panel

El panel web corre los comandos de arranque y parada en la máquina que aloja el juego. Esa máquina ejecuta el servidor de HOOD y recibe el tráfico UDP de los jugadores. El directorio es un servicio HTTP aparte: recibe un anuncio cuando arranca la sesión y el ModLoader lo consulta desde **SERVERS**. Al elegir **JOIN**, el jugador se conecta directamente por ENet a la IP y al puerto anunciados. El panel y el directorio no necesitan Steam.

Si el ejecutable disponible de HOOD requiere Steam, la máquina que lo ejecuta sigue necesitando Steam. Para un hosting sin cliente de Steam hace falta una compilación dedicada compatible del desarrollador, que este confirme que funciona sin iniciar sesión en Steam como un jugador. [SteamCMD puede distribuir una compilación dedicada si el desarrollador la publica](https://partner.steamgames.com/doc/sdk/uploading/distributing_gs).

The Node.js directory and the web panel do not run the game. The panel starts the dedicated game process on the host machine. If that build requires Steam, the host still needs Steam; hosting without the Steam client requires a compatible dedicated build from the developer.

<!-- /coderabbit-ai-generated:v1 -->

When TLS terminates at a trusted reverse proxy, set `TRUST_PROXY=1` so the directory records the originating server IP from `X-Forwarded-For`. Only enable this behind a proxy you control. The directory needs an HTTPS public URL because server heartbeats include the registration token.

The directory does not open or relay game traffic. Each HOOD server must accept inbound UDP on its configured game port, and players connect directly to that public IP and port. If a server is behind NAT, forward that UDP port to the game process.

## Endpoints

- `GET /health` returns `{ "ok": true }`.
<!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:9d4a5cc7059985af94441f1132f5521b8ec3e5dbb0c24f56d1ee0b2e6ae67ce3 -->

- `GET /api/servers` returns public rows with a recent heartbeat, marked `game_id: "hood"`. A row can remain visible for up to 90 seconds after a session ends; the directory does not test if the UDP port is reachable.
- `POST /api/heartbeat` registers or updates a server; requires `Authorization: Bearer <DIRECTORY_TOKEN>`. New servers send `game_id: "hood"`. The HOOD directory accepts legacy requests without that field and rejects explicit IDs for other games. The browser also hides entries explicitly marked as another game, while supporting older HOOD directories. The game ID is a catalog label; it does not authenticate the game binary or check version compatibility.

<!-- /coderabbit-ai-generated:v1 -->
