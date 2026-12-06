<!-- coderabbit-ai-generated:v1 -->

# Recursos del splash

<!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:10b4891092240b3944cefbad82e13e07fb9129f157864ddccb6fbe5eb273d0e0 -->

El arranque normal omite el splash del ModLoader. Para mostrarlo, añade `--hood-splash` a las opciones de lanzamiento de HOOD en Steam. `--no-splash` y `mods/NO_SPLASH` siguen teniendo prioridad. El splash opcional descarga el logo PNG y la canción MP3 desde las URL de `hood_modloader/splash/splash.json` y comprueba los hashes SHA-256 antes de utilizarlos o guardarlos en `user://hood_cache/splash/`. Esas copias se reutilizan, incluso sin conexión.

<!-- /coderabbit-ai-generated:v1 -->

Si falta un archivo y no se puede descargar o no coincide con su hash, el splash se omite y el juego continúa. Durante la descarga, SPACE o ESC permite saltarlo. Cada solicitud tiene un límite de tiempo y de tamaño.

Para cambiar un recurso, actualiza tanto su URL como su SHA-256 en `splash.json`; si cambia el contenido en la misma URL, actualiza también el hash. Los `splash.json` antiguos con los campos `logo` y `song` siguen usando sus archivos locales, si existen.

El paquete nuevo ya no incluye `splash/logo.png` ni `splash/jet_set.mp3`. Al actualizar una instalación copiando archivos manualmente, esos dos archivos antiguos pueden permanecer: para recuperar el espacio, ciérralo y elimínalos únicamente si no los usas en una configuración local personalizada. El logo y la música conservan las atribuciones indicadas en `hood_modloader/LICENSE`.
