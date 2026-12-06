<!-- coderabbit-ai-generated:v1 -->

# Recursos del splash

<!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:10b4891092240b3944cefbad82e13e07fb9129f157864ddccb6fbe5eb273d0e0 -->

<!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:fc07d9db3f480c50a3b9e0a467ab36dbdaa0cdc9264ec84f0088e0e0f0ba2754 -->

El splash incluido en el ModLoader se ha retirado y `--hood-splash` ya no lo activa. El loader deja de descargar su logo y música. Se conserva el parche para que un mod pueda registrar una pantalla propia.

<!-- /coderabbit-ai-generated:v1 -->

<!-- /coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:4ca40cf1a8638f291b91b245f8cf2f2db228af3d131ba0bb31da4fe67b65f856 -->

En `_mod_init(hood, mod)`, registra una fábrica con `hood.loader.register_splash(func(): return MiSplash.new())`. Debe devolver un nodo nuevo, sin padre, que declare `signal finished` y emita esa señal cuando termine o el jugador lo salte. El nodo debe liberarse después de emitirla. Solo se acepta el primer registro válido; no se usa en servidores dedicados. `--no-splash` o `mods/NO_SPLASH` desactiva también los splash de mods. Si la fábrica no devuelve un nodo válido con la señal, el juego continúa sin pantalla.

Al actualizar copiando archivos, las versiones anteriores pueden dejar `hood_modloader/splash/` junto a `HOOD.exe` y `hood_cache/splash/` en los datos del juego. Ya no se utilizan; puedes eliminarlas manualmente con HOOD cerrado si quieres recuperar espacio. No se borran automáticamente.

<!-- /coderabbit-ai-generated:v1 -->
