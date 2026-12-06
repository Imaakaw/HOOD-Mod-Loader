<!-- coderabbit-ai-generated:v1 -->

# Misiones y mods del servidor dedicado

## Misiones

El servidor iniciado con `--hood-server` usa un catálogo de misiones vacío. La API `hood.quests.add()` tampoco puede registrar misiones en ese servidor. Si el parche del catálogo no coincide con la versión de HOOD, el servidor no arranca. Las partidas en solitario y los anfitriones cooperativos siguen usando el catálogo normal. El cambio no borra el progreso guardado ni modifica la interfaz de los clientes.

## Carpeta propia del servidor

El dedicado lee los mods de `mods/` junto a `hood_server.cfg`, en la carpeta indicada por `--hood-server-dir`. Si la configuración vive junto a `HOOD.exe`, usa `server_mods/` para respetar la carpeta personal `mods/`. Los paquetes compartidos van en la subcarpeta `shared/` de esa carpeta de mods.

Mueve o copia los mods que quieras usar al dedicado y reinícialo. El loader sigue aplicando Mod Guard. Los mods clásicos que necesitan copiar archivos junto al ejecutable no se cargan en el dedicado. Los mods normales de HOOD Mod Loader, los ZIP y los PCK pueden cargarse con el mecanismo existente; solo los ZIP en `shared/` se ofrecen para descarga. La carpeta de mods, el estado de activación y las cachés del loader quedan separados. Esto no aísla el proceso ni las partidas nativas de HOOD.

## Descarga desde el listado

1. Consigue el `[server].id` de `hood_server.cfg`. Si todavía no existe, arranca el servidor una vez para que lo genere.
2. En la máquina que ejecuta el **directorio web**, prepara una carpeta pública por ID con la estructura `<raíz>/<id>/mods/shared/`. Copia allí solo los ZIP de la subcarpeta compartida del servidor que quieras publicar. La ruta de publicación siempre acaba en `mods/shared/`, aunque el juego tenga los archivos bajo `server_mods/shared/`. No publiques la configuración ni los mods privados.
3. Configura `SHARED_MODS_ROOT` con la ruta absoluta de esa raíz y reinicia el directorio Node.js. Mantén HTTPS para el directorio público.
4. Activa `[directory].shared_mods=true` en el dedicado, reinícialo y actualiza **SERVERS** en los clientes. <!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:639943d4b8b22b5bbd003a545bb1a3586d49dafa2f9f05c68b61a5aab18f53ab -->

Al pulsar **JOIN** en una entrada que ofrece mods, el cliente pregunta si quieres descargarlos. Al elegir **Descargar**, obtiene el manifiesto, descarga y verifica los ZIP y después se conecta. **Cancelar** deja la conexión sin iniciar y no descarga nada.

<!-- /coderabbit-ai-generated:v1 -->

Se admiten hasta 16 ZIP, de hasta 16 MiB cada uno y 64 MiB en total. Usa nombres que empiecen por una letra o número y contengan solo letras ASCII, números, puntos, guiones o guiones bajos. El navegador reutiliza archivos que coinciden en tamaño y SHA-256 en `user://hood_mods/server_downloads/`. Si un archivo no coincide o el directorio falla, no se intenta la conexión desde esa entrada. Las conexiones directas por IP no conocen el manifiesto.

Los ZIP se guardan sin extraerlos, instalarlos ni ejecutar sus scripts. Si el servidor exige esos mods para jugar, aún se deben instalar en un perfil de prueba de confianza según la configuración del servidor. La activación automática del código necesita un entorno de juego aislado; este cambio no lo implementa.

## Prueba de desarrollo

Desde la raíz del repositorio, ejecuta `GODOT_BIN=/ruta/a/godot tests/server_framework/run.sh` con Godot 4.5.1, Python 3 y Node.js 18 o posterior. La prueba inicia un directorio privado temporal y verifica la descarga y el rechazo de contenido corrupto. Las misiones se prueban aplicando el parche a un catálogo de prueba; queda pendiente verificar el comportamiento en HOOD.
