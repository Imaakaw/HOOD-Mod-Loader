# Dev tools

Not needed to play or to make mods. They were used to build the loader.

| Tool | What it does |
|---|---|
| `gdc_decomp.py` | Turns HOOD's compiled scripts (`.gdc` in `HOOD.pck`) into readable GDScript, to find what to patch. `python gdc_decomp.py "<HOOD folder>/HOOD.pck" out/`. Needs a `libzstd` library (set `HOOD_LIBZSTD`). In-game alternative: create `mods/HOOD_DUMP_SOURCES` and start the game. |
| `beat_analysis.py` | Prints a song's tempo and kick/snare times, used to time the splash pulses in `hood_modloader/splash/splash.json`. `pip install miniaudio numpy`. |

Never publish what `gdc_decomp.py` writes: it is AOZ's code. Share only your own mod files.

<!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:b9cfed0bb31a1f1277336297b2e657dd0120d908dec20c1a20df7c238f3ddadf -->

## Corregir archivos UTF-16 de un mod

Si el registro indica que un manifiesto o script está en UTF-16, puedes crear una copia en UTF-8 sin modificar el original. Necesitas Python 3.9 o posterior. Desde la raíz del repositorio, en Windows:

```bat
py -3 tools\convert_mod_utf8.py "C:\ruta\mod-original" "C:\ruta\mod-corregido"
```

El destino debe ser una carpeta nueva, fuera de la carpeta original. La herramienta convierte archivos de texto con marca UTF-16 (LE o BE), copia los demás archivos y rechaza UTF-16 dañado, UTF-32 y enlaces. No detecta UTF-16 sin marca ni repara otros errores. Si tienes un ZIP, extráelo primero en una carpeta; después de convertirlo, conserva la estructura original del mod. Guarda el original fuera de la carpeta de mods, instala la copia corregida y reinicia HOOD. Mod Guard revisará la copia como cualquier otro mod.


<!-- /coderabbit-ai-generated:v1 -->