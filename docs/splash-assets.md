<!-- coderabbit-ai-generated:v1 -->

# Recursos del splash

El splash descarga el logo PNG y la canción MP3 desde las URL de `hood_modloader/splash/splash.json`. Comprueba los hashes SHA-256 antes de utilizarlos o guardarlos en `user://hood_cache/splash/`. Los archivos verificados se reutilizan al arrancar, incluso sin conexión.

Si falta un archivo y no se puede descargar o no coincide con su hash, el splash se omite y el juego continúa. Durante la descarga, SPACE o ESC permite saltarlo. Cada solicitud tiene un límite de tiempo y de tamaño.

Para cambiar un recurso, actualiza tanto su URL como su SHA-256 en `splash.json`; si cambia el contenido en la misma URL, actualiza también el hash. Los `splash.json` antiguos con los campos `logo` y `song` siguen usando sus archivos locales, si existen.

El paquete nuevo ya no incluye `splash/logo.png` ni `splash/jet_set.mp3`. Al actualizar una instalación copiando archivos manualmente, esos dos archivos antiguos pueden permanecer: para recuperar el espacio, ciérralo y elimínalos únicamente si no los usas en una configuración local personalizada. El logo y la música conservan las atribuciones indicadas en `hood_modloader/LICENSE`.
