# Dev tools

Not needed to play or to make mods. They were used to build the loader.

| Tool | What it does |
|---|---|
| `gdc_decomp.py` | Turns HOOD's compiled scripts (`.gdc` in `HOOD.pck`) into readable GDScript, to find what to patch. `python gdc_decomp.py "<HOOD folder>/HOOD.pck" out/`. Needs a `libzstd` library (set `HOOD_LIBZSTD`). In-game alternative: create `mods/HOOD_DUMP_SOURCES` and start the game. |
| `beat_analysis.py` | Prints a song's tempo and kick/snare times, used to time the splash pulses in `hood_modloader/splash/splash.json`. `pip install miniaudio numpy`. |

Never publish what `gdc_decomp.py` writes: it is AOZ's code. Share only your own mod files.
