# HOOD Server Directory

This small Node.js service keeps a public list of dedicated HOOD servers. Each dedicated server posts a heartbeat every 25 seconds. Entries disappear 90 seconds after the last heartbeat. The directory stores entries in memory, so it does not need a database.

## Run it

Use Node.js 18 or newer. Set a long random `DIRECTORY_TOKEN`, then run `npm start` (or `node server.js`). By default the service listens on `127.0.0.1:8790`, which is suitable behind an HTTPS reverse proxy. Set `HOST=0.0.0.0` only when the service must accept direct connections.

Put the public HTTPS base URL in the dedicated server's `hood_server.cfg` and in each player's SERVERS window. The loader calls `/api/heartbeat` and `/api/servers` automatically. Keep the token private and set the same value as `directory.token` on each dedicated server. Clients only need the public URL.

When TLS terminates at a trusted reverse proxy, set `TRUST_PROXY=1` so the directory records the originating server IP from `X-Forwarded-For`. Only enable this behind a proxy you control. The directory needs an HTTPS public URL because server heartbeats include the registration token.

The directory does not open or relay game traffic. Each HOOD server must accept inbound UDP on its configured game port, and players connect directly to that public IP and port. If a server is behind NAT, forward that UDP port to the game process.

## Endpoints

- `GET /health` returns `{ "ok": true }`.
- `GET /api/servers` returns active public server rows.
- `POST /api/heartbeat` registers or updates a server; requires `Authorization: Bearer <DIRECTORY_TOKEN>`.
