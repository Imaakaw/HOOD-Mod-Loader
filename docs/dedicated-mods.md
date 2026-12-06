<!-- coderabbit-ai-generated:v1 -->

# Misiones y mods del servidor dedicado

## Misiones

El servidor iniciado con `--hood-server` usa un catálogo de misiones vacío. La API `hood.quests.add()` tampoco puede registrar misiones en ese servidor. Si el parche del catálogo no coincide con la versión de HOOD, el servidor no arranca. Las partidas en solitario y los anfitriones cooperativos siguen usando el catálogo normal. El cambio no borra el progreso guardado ni modifica la interfaz de los clientes.

## Carpeta propia del servidor

El dedicado lee los mods de `mods/` junto a `hood_server.cfg`, en la carpeta indicada por `--hood-server-dir`. Si la configuración vive junto a `HOOD.exe`, usa `server_mods/` para respetar la carpeta personal `mods/`. Los paquetes compartidos van en la subcarpeta `shared/` de esa carpeta de mods.

Mueve o copia los mods que quieras usar al dedicado y reinícialo. El loader sigue aplicando Mod Guard. Los mods clásicos que necesitan copiar archivos junto al ejecutable no se cargan en el dedicado. Los mods normales de HOOD Mod Loader, los ZIP y los PCK pueden cargarse con el mecanismo existente; solo los ZIP en `shared/` se ofrecen para descarga. La carpeta de mods, el estado de activación y las cachés del loader quedan separados. Esto no aísla el proceso ni las partidas nativas de HOOD.

<!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:84ed228713297a5e8b0628d3c11b107299e8ded1ec7fd2a5f32fadcf870bfad7 -->

## Demostración en una computadora

1. Instala Node.js 18 o posterior, el ModLoader y una copia autorizada de HOOD. Configura la ruta del juego en `hood_game_path.txt`, junto a `HOOD_Server_Local.bat`.
2. Ejecuta `HOOD_Server_Local.bat`. Si crea `hood_server.cfg`, revísalo y vuelve a ejecutar el lanzador. Mantén abierta la ventana del lanzador.
3. Pon los ZIP que quieras compartir en la carpeta indicada por el lanzador: normalmente `mods/shared/` junto a `hood_server.cfg`; si el servidor y `HOOD.exe` están en la misma carpeta, usa `server_mods/shared/`. Reinicia el dedicado para que cargue los cambios.
4. En HOOD abre **SERVERS**, selecciona **Directory URL**, escribe `http://127.0.0.1:8790` y pulsa **REFRESH**. Entra al servidor que aparece y acepta la descarga. El directorio usa un token temporal y lee directamente la carpeta compartida; no hace falta duplicar los ZIP en otra máquina.

<!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:b245acd68c0608c8cb44eebd49131f0f70a288265767e4561d035412ee2f9c84 -->

Esta dirección solo funciona para un cliente en la misma computadora. La prueba con el juego real y Windows está pendiente. Este directorio local no puede iniciar el flujo aislado con su dirección de bucle local. El juego y Steam deben poder ejecutarse en la máquina. El puerto 8790 debe estar libre.

<!-- /coderabbit-ai-generated:v1 --> <!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:3ba7d76ae2563ebc2b6012a1714e50c419fbf11b3242be6b4c2b519b513cef95 -->

Para solicitar el guardado y apagado, pulsa **Apagar** en el panel; comprueba que el proceso haya terminado antes de cerrar la ventana.

<!-- /coderabbit-ai-generated:v1 --> Usa un entorno de prueba y una partida de prueba: los guardados nativos aún no están aislados.

## Descarga desde el listado

<!-- /coderabbit-ai-generated:v1 -->

1. Consigue el `[server].id` de `hood_server.cfg`. Si todavía no existe, arranca el servidor una vez para que lo genere.
2. En la máquina que ejecuta el **directorio web**, prepara una carpeta pública por ID con la estructura `<raíz>/<id>/mods/shared/`. Copia allí solo los ZIP de la subcarpeta compartida del servidor que quieras publicar. La ruta de publicación siempre acaba en `mods/shared/`, aunque el juego tenga los archivos bajo `server_mods/shared/`. No publiques la configuración ni los mods privados.
3. Configura `SHARED_MODS_ROOT` con la ruta absoluta de esa raíz y reinicia el directorio Node.js. Mantén HTTPS para el directorio público.
4. Activa `[directory].shared_mods=true` en el dedicado, reinícialo y actualiza **SERVERS** en los clientes. <!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:639943d4b8b22b5bbd003a545bb1a3586d49dafa2f9f05c68b61a5aab18f53ab -->

<!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:a835fa7ff4dfc0070289f65dec688adbe0fbfabd1a3dedd807c880f3047f73d1 -->

<!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:3f986447d5a41eb198c7f78b8328fd26abd6b01740299cc57347f399eda6a798 -->

Al pulsar **JOIN** en una entrada que ofrece mods, el cliente pregunta si quieres descargarlos. Al elegir **Descargar**, obtiene el manifiesto, descarga y verifica los ZIP, y compara los mods activos con los requisitos anunciados. **Cancelar** no descarga nada ni inicia la conexión.

<!-- /coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:2cc57fb294bc43d74aca37997925c344118ae22bae80f6aeb66a584da393c8ab -->

<!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:1ab00331e4f7aecda71a5ef6e3574cdb124414c08b64f36c018900e930966e85 -->

El directorio y el servidor deben anunciar `mod_requirements` para comprobar versiones y hashes de los mods activos. Si faltan esos datos o un hash requerido, el cliente se detiene. Si los mods no coinciden, muestra la carpeta de los ZIP: cópialos manualmente a `HOOD/mods/`, reinicia HOOD y vuelve a intentar. Los directorios y servidores anteriores que ofrecen ZIP necesitan actualizarse. La información anunciada es orientativa y puede quedar desactualizada; no autentica el servidor ni sustituye la comprobación de seguridad. Las conexiones directas y las entradas sin descarga conservan su flujo.

<!-- /coderabbit-ai-generated:v1 -->

<!-- /coderabbit-ai-generated:v1 -->

<!-- /coderabbit-ai-generated:v1 -->

<!-- /coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:4568fd6708fb9ef803e331424b6791b7f66231f155cee52565100c7b09901aed -->

Se admiten hasta 16 ZIP, de hasta 16 MiB cada uno y 64 MiB en total. Los nombres deben empezar por una letra o número y contener solo letras ASCII, números, puntos, guiones o guiones bajos. Si un ZIP tiene un nombre inválido, está vacío o supera los límites, el directorio rechaza la lista y muestra el motivo en la consola; renómbralo o retíralo antes de conectar.

<!-- /coderabbit-ai-generated:v1 --> <!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:b3b22eb49d500e7ed06d2fba9f6e04e39ad231a83b9eef223fd4dcd0946bc89d -->

<!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:a3f1cdee77cd896cf43a1993737035b446565aea4db9ab3c26d101431c748908 -->

<!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:996700c896c00200647971767367b31702268efb117eb5ce050879cefadcbab0 -->

<!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:e16383b705eeabbe715f7e88f09122b64875df46a1973c7ce4c31d5ed97ebe2e -->

<!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:508539042c7c30e71bf83b13222c40308f32438e4f81b94874ff586bc5b194b5 -->

El navegador reutiliza archivos que coinciden en tamaño y SHA-256 en `user://hood_mods/server_downloads/`. Después de verificar los ZIP, guarda un registro por servidor con sus hashes y tamaños. La descarga desde el navegador no prepara una instancia ni instala los mods. Cuando los mods requeridos no están activos o no coinciden, muestra la ruta de los ZIP descargados para copiarlos manualmente. Los nombres de los ZIP en caché son sus hashes.

<!-- /coderabbit-ai-generated:v1 -->

<!-- /coderabbit-ai-generated:v1 -->

<!-- /coderabbit-ai-generated:v1 -->

<!-- /coderabbit-ai-generated:v1 -->

<!-- /coderabbit-ai-generated:v1 --> Las conexiones directas por IP no conocen el manifiesto.

<!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:0e434a7f5a793ae2eb06e0fd56a16e983df2cf98da64345b0b6769cd75df28a3 -->

<!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:4f5c0125c5c7ef3a84b6b0ea2fd4d37fd4ef06b798aec03c2b3a7e2168499e81 -->

<!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:17a396b8840c3a89c9240a9773f936a5e502cfdb8c762402ffee23eb1039d3ea -->

El cliente guarda los ZIP sin instalarlos. Para usarlos, copia los ZIP de la ruta mostrada a `HOOD/mods/`, reinicia el juego y comprueba que estén activos en **MODS**. Algunos mods clásicos dependen del nombre original del ZIP; si no coinciden, solicita el archivo original al administrador. La integración con Steam Workshop aún no está implementada.

<!-- /coderabbit-ai-generated:v1 -->

<!-- /coderabbit-ai-generated:v1 -->

<!-- /coderabbit-ai-generated:v1 -->

## Prueba de desarrollo

<!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:95cb80223b49cc597b9bb7412957dba6bbb781688f74c2a662300809ff01c6ba -->

Desde la raíz del repositorio, ejecuta `GODOT_BIN=/ruta/a/godot tests/server_framework/run.sh` con Godot 4.5.1, Python 3 y Node.js 18 o posterior. La prueba inicia un directorio privado temporal y verifica la descarga y el rechazo de contenido corrupto. Las misiones se prueban aplicando el parche a un catálogo de prueba.

<!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:df1ac6583c1381231109eb6379ef0fc073c216020e118440e8ce82f028883005 -->

<!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:73a026835da6cb173811e2711d3b752a33761a19d7a1775eb0c8e3d5e2300b18 -->

<!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:8e852777b3b974d86f81508d384c5baca28c029f9e0e5a8eca4e88b08e52354d -->

La suite comprueba con un proyecto de Godot sintético que `override.cfg` selecciona carpetas `user://` distintas antes del primer autoload y que tres perfiles no sobrescriben sus archivos de prueba. Esto no prueba el ejecutable de HOOD, Steam ni el aislamiento de scripts.

## Activar mods en Windows Sandbox (experimental)

<!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:eb3158b6e8af65ae40b1a77e995ac99eac658425b8fc96f3f2f700e755d43bc1 -->

<!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:31c0db739831f6e8b8dbd378d2ee0d107490a82d1cffba12950c340359da1c9f -->

La herramienta experimental de Sandbox solo se inicia mediante un comando explícito: el navegador ya no la abre ni instala mods al conectar. Requiere Windows Sandbox, Python 3 y una instalación de Steam y HOOD dentro del invitado. El asistente instala los mods en el invitado después de la confirmación; el cliente principal conserva sus archivos. El arranque completo con HOOD y Steam sigue pendiente de prueba en Windows.

<!-- /coderabbit-ai-generated:v1 -->

Para preparar o abrir un Sandbox desde una generación existente sin elegir destino en el navegador, también puedes ejecutar:

```powershell
py -3 tools/isolated_mods.py "C:\ruta\a\la\generacion" --network --automate --launch
```

Con este comando manual, el cliente no recibe un destino y debes elegir el servidor desde **SERVERS**.

<!-- /coderabbit-ai-generated:v1 -->

<!-- /coderabbit-ai-generated:v1 -->

<!-- /coderabbit-ai-generated:v1 -->

<!-- /coderabbit-ai-generated:v1 -->

<!-- /coderabbit-ai-generated:v1 -->
