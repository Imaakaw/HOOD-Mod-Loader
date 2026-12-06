# HOOD dedicated servers / Servidores dedicados de HOOD

## Español

El loader incluye un arranque headless ENet para Windows y un navegador SERVERS que consulta un directorio público autohospedado. El directorio solo anuncia los servidores; los jugadores se conectan directamente a cada VPS por UDP.

### Preparar el directorio público

1. Copia `server_directory` a una máquina pública con Node.js 18 o posterior.
2. Genera una clave con `node -e "console.log(require('node:crypto').randomBytes(32).toString('hex'))"`, define ese valor en `DIRECTORY_TOKEN` y ejecuta `npm start` desde esa carpeta.
3. Publica el servicio detrás de un proxy HTTPS. Si el proxy termina TLS, configura `TRUST_PROXY=1` y asegúrate de que solo ese proxy pueda acceder al servicio local.
4. Usa la URL HTTPS base del directorio en cada servidor HOOD y en el menú SERVERS de los jugadores. El servicio no retransmite el juego ni necesita abrir el puerto UDP de HOOD.

### Preparar un servidor HOOD

1. Instala el loader en una instalación de HOOD y conserva la misma carpeta `mods` y las mismas versiones que usarán los jugadores.
2. Ejecuta `HOOD_Server.bat` una vez. Creará `hood_server.cfg` y terminará para que puedas editarlo.
3. Configura `directory.url` con la URL HTTPS del directorio y `directory.token` con el mismo valor de `DIRECTORY_TOKEN`. Puedes cambiar el nombre, el MOTD y el puerto. Deja `save_slot=0` para reservar automáticamente un espacio vacío.
<!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:516550c71853d966f02b48af38275aedb6354bd999511708185061373da72d59 -->

4. En la VPS Windows, haz clic derecho en `HOOD_Server_Firewall.bat` y elige **Ejecutar como administrador**. Usa el puerto UDP de `hood_server.cfg` o escribe otro; debe coincidir con `[server].port`. El script crea o comprueba una regla de entrada para ese puerto. Si cambias el puerto, ejecútalo otra vez: las reglas anteriores no se borran. Abre también el mismo UDP en el firewall del proveedor y, si hay NAT, reenvíalo al servidor. El panel permanece local.

<!-- /coderabbit-ai-generated:v1 -->
5. Ejecuta `HOOD_Server.bat` otra vez. El servidor publica su IP cada 25 segundos; después de apagarse, la entrada vence en un máximo de 90 segundos.

Si el instalador dejó `HOOD_Server.bat.new`, detén el servidor y reemplaza el launcher anterior con ese archivo para que **Apagar** también detenga el ciclo de reinicios.

### Panel del servidor y administración

<!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:a64b76223077a1c376f08722f028d51782eb6ef12031f8381039d6b0d71258cd -->

- Ejecuta HOOD_Server_Control.bat para abrir el control. Pulsa **Administrar jugadores** para abrir /admin; usa la misma clave del panel. La pestaña muestra los jugadores listos para jugar y permite expulsarlos, bloquear su IP, retirar un bloqueo o entregar un ítem por ID.
- Reinicia el servidor tras actualizar el ModLoader; las acciones pasan al proceso del juego por archivos locales en la carpeta del servidor. Mantén esa carpeta en un disco local con permisos de escritura solo para usuarios de confianza. Los bloqueos por IP se guardan en hood_admin.bans.json: conserva ese archivo al actualizar. Una IP compartida puede afectar a varios jugadores. Las acciones de ítems indican cuántos entraron realmente en el inventario. Dar dinero requiere una API de saldo del jugador remoto que aún no está verificada.
- Si el panel rechaza una clave antigua, mueve hood_server_control.token fuera de la carpeta e inicia de nuevo el panel. Se genera una clave aleatoria privada; no copies una de otra instalación.

<!-- /coderabbit-ai-generated:v1 -->
- El panel web escucha solo en `127.0.0.1:8788`. En una VPS, ábrelo dentro de Escritorio remoto o usa un túnel SSH. No publiques ese puerto por HTTP.
- La clave del panel dentro del juego está en `[admin].password` de `hood_server.cfg`. Si está vacía, el servidor genera una aleatoria en su próximo arranque. Entra al juego y pulsa **F8**; solo quien tenga esa clave obtiene la lista, expulsión, anuncios, guardado y apagado.
- El apagado guarda el mundo y detiene el ciclo del launcher. **Node.js 18 o posterior** debe estar instalado para usar la página web.
- Si el servidor ya estaba abierto al instalar la actualización, reinícialo una vez para cargar el control nuevo y el panel F8.

El primer arranque genera un ID estable en `hood_server.cfg` y reserva un espacio de guardado exclusivo para ese servidor. Si los cuatro espacios ya están ocupados, el servidor se detiene en vez de sobrescribir uno. El actor peer 1 del juego se aparca fuera del mapa, se quita del grupo que usan los NPC y se excluye de los guardados del jugador. Conserva `hood_server.cfg` y los datos de usuario de Godot del mismo usuario de Windows para que el mundo se reanude tras reiniciar. El autosave del servidor es cada minuto por defecto (`autosave_minutes`, de 1 a 60). El `.bat` crea `steam_appid.txt` si hace falta y reinicia el proceso si se cierra; pulsa Ctrl+C para detener el ciclo. Un error de configuración o de puerto termina el lanzador para no repetir el fallo. Si el lanzador creó `steam_appid.txt`, puedes borrarlo después de detener el ciclo. Si copias un archivo `hood_server.cfg` ya generado a otro VPS, cambia su `server.id` para que el directorio distinga ambos servidores.

<!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:6dc7f7742d442ea2801f690f4fd2628e39d5fa9f3cfdb3d6be42b64932eda603 -->

### Probar el dedicado sin generar el App ID de Steam

El dedicado retransmite paquetes de voz por ENet sin acceder a Steam. Cada jugador sigue usando el códec de Steam para grabar y reproducir su voz.

Para comprobar el arranque del juego base, usa una instalación de HOOD autorizada y separada para el servidor, sin `steam_appid.txt` ni el cliente de Steam en ejecución. Desde CMD en la carpeta del lanzador:

```bat
set "HOOD_SERVER_SKIP_STEAM_APPID=1"
HOOD_Server.bat
```

Esto solo evita que el lanzador genere `steam_appid.txt`. No borra un archivo existente ni cambia cómo `HOOD.exe` inicializa Steam. Si la prueba se hace desde el panel web, abre el panel desde ese mismo CMD para que herede la variable. Para volver al arranque habitual, cierra ese CMD o limpia la variable con `set "HOOD_SERVER_SKIP_STEAM_APPID="`.

Comprueba que el servidor abre el puerto UDP, que un cliente puede conectarse por IP, y que el mundo se guarda y se restaura después de reiniciar. Si el juego abre Steam o no llega a arrancar el servidor, hace falta un ejecutable dedicado compatible del desarrollador. El arranque del juego sin Steam aún no está verificado.

### Conectarse

<!-- /coderabbit-ai-generated:v1 -->

Abre **SERVERS**, escribe la URL base del directorio y pulsa **REFRESH**. El loader recuerda esa URL y vuelve a consultar la lista al abrir la ventana. Pulsa **JOIN** junto a un servidor para conectarte; también siguen disponibles las direcciones guardadas y la conexión directa por IP.

Todos deben usar la misma versión de HOOD y los mismos mods. El lanzador incluido es para Windows; Linux requiere una versión/exportación de HOOD compatible con Linux y un lanzador equivalente.

## English

The loader includes a Windows headless ENet launcher and a SERVERS browser that reads a self-hosted public directory. The directory advertises servers; players connect directly to each VPS over UDP.

### Set up the public directory

1. Copy `server_directory` to a public machine with Node.js 18 or newer.
2. Generate a token with `node -e "console.log(require('node:crypto').randomBytes(32).toString('hex'))"`, set it as `DIRECTORY_TOKEN`, and run `npm start` from that folder.
3. Publish the service behind an HTTPS reverse proxy. When TLS terminates at the proxy, set `TRUST_PROXY=1` and allow only that proxy to reach the local service.
4. Use the directory's HTTPS base URL in each HOOD server and in each player's SERVERS window. The directory does not relay game traffic or need HOOD's UDP port.

### Set up a HOOD server

1. Install the loader into a HOOD installation. Keep the same `mods` folder and mod versions that players will use.
2. Run `HOOD_Server.bat` once. It creates `hood_server.cfg` and exits so you can edit it.
3. Set `directory.url` to the directory's HTTPS URL and `directory.token` to the same value as `DIRECTORY_TOKEN`. Set the name, MOTD, and port as needed. Leave `save_slot=0` to reserve an empty save slot automatically.
<!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:887fb3003c1d267099a6ccdb5618e65087611d451841cffaf54459ca54be5537 -->

4. On the Windows VPS, right-click `HOOD_Server_Firewall.bat` and select **Run as administrator**. Use the UDP port from `hood_server.cfg` or enter another; it must match `[server].port`. The script creates or verifies an inbound rule for that port. Run it again after changing ports; old rules are not removed. Also allow the same UDP port in the VPS provider firewall and forward it to the server if behind NAT. The panel remains local.

<!-- /coderabbit-ai-generated:v1 -->
5. Run `HOOD_Server.bat` again. The server advertises its IP every 25 seconds; after shutdown, the entry expires within 90 seconds.

If the installer created `HOOD_Server.bat.new`, stop the server and replace the old launcher with that file so **Stop** also ends the restart loop.

### Server control and in-game administration

<!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:7129b08597dc9b61e9148bfa403881db5d9fbab8481acec3333ed51a4e076869 -->

- Run HOOD_Server_Control.bat to open server control, then select **Administrar jugadores** to open /admin. Use the same panel token to list ready players, kick, ban or unban an IP, and grant an item by ID. Remote money grants are unavailable until the game provides a verified per-player balance API.
- Restart the dedicated server after updating the loader. Keep the server folder on a local filesystem writable only by trusted users. Retain hood_admin.bans.json on updates; bans apply to every player sharing the IP. If the panel rejects an old token, move hood_server_control.token aside and restart to generate a private key.

<!-- /coderabbit-ai-generated:v1 -->
- The web panel listens only on `127.0.0.1:8788`. On a VPS, open it in Remote Desktop or use an SSH tunnel. Do not expose that port over plain HTTP.
- The in-game admin key is `[admin].password` in `hood_server.cfg`. If it is empty, the server generates a random key on its next start. Join the game and press **F8**; only a player with that key can see the player list, kick, announce, save, or stop the server.
- Shutdown saves the world and stops the launcher restart loop. **Node.js 18 or newer** is required for the web page.
- If the server was already running during the update, restart it once to load the new control and F8 panel.

The first run writes a stable server ID to `hood_server.cfg` and reserves a dedicated save slot. If all four slots are occupied, startup stops rather than overwriting one. HOOD's peer 1 actor is parked off-map, removed from the group used by NPCs, and excluded from player saves. Keep `hood_server.cfg` and Godot user data under the same Windows account to resume the world after restarts. The server autosaves every minute by default (`autosave_minutes`, from 1 to 60). The batch launcher creates `steam_appid.txt` if needed and restarts the process after it exits; press Ctrl+C to stop the loop. A configuration or port error exits the launcher instead of repeating. If the launcher created `steam_appid.txt`, you can remove it after stopping the loop. If you copy an already generated `hood_server.cfg` to another VPS, change `server.id` so the directory treats them as separate servers.

<!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:337617a6446725f384f3625f0d156e2ddb608edcfd154833804162a90f800347 -->

### Test dedicated startup without generating a Steam App ID

The dedicated server relays voice packets over ENet without accessing Steam. Players still use the Steam voice codec to capture and play audio.

To check base-game startup, use a separate, authorized HOOD installation for the server with no `steam_appid.txt` and no Steam client running. From CMD in the launcher folder:

```bat
set "HOOD_SERVER_SKIP_STEAM_APPID=1"
HOOD_Server.bat
```

This only stops the launcher from creating `steam_appid.txt`. It does not delete an existing file or change how `HOOD.exe` initializes Steam. To test from the web panel, start the panel from the same CMD so it inherits the variable. To restore normal startup, close that CMD or clear the variable with `set "HOOD_SERVER_SKIP_STEAM_APPID="`.

Check that the server opens its UDP port, a client can join by IP, and the world saves and loads after restart. If the game opens Steam or cannot start the server, a compatible dedicated build from the game developer is needed. Base-game startup without Steam is not yet verified.

### Join

<!-- /coderabbit-ai-generated:v1 -->

Open **SERVERS**, enter the directory's base URL, and press **REFRESH**. The loader remembers the URL and refreshes the list when the window opens. Press **JOIN** next to a server, or use the saved and direct-IP entries.

Everyone needs the same HOOD version and mods. The included launcher targets Windows; Linux hosting requires a compatible Linux HOOD build/export and launcher.
