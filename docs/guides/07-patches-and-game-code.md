# 7. Patches and game code

[← Multiplayer and servers](06-multiplayer-and-servers.md) · [Index](README.md) · [Next: Translations, security and publishing →](08-translations-security-and-publishing.md) · [Español](../guias/07-parches-y-codigo-del-juego.md)

When the `hood` API isn't enough you can change **any game script**. It's the most powerful tool and the most
delicate one: use it only when there's no other way.

## 1. Read the game's code

Create an empty file called `HOOD_DUMP_SOURCES` in `HOOD\mods\` and start the game. The loader writes every game
script, readable, to:

`%APPDATA%\Godot\app_userdata\HOOD\hood_cache\decompiled\`

They are rebuilt from **your** copy of the game: use them to read, **don't share them**. Delete the file when done.

From code: `hood.game_source("res://scripts/player/player.gd")` returns a script's text.

## 2. Patches in `mod.json`

They are applied **when the game starts, before the game compiles its scripts**. That's why a mod with patches needs
a game restart to turn on or off (other mods don't).

```json
"patches": [
  {"script": "res://scripts/player/player.gd", "func": "_ready", "prepend": "print('player ready')"},
  {"script": "res://scripts/ui/hud.gd", "find": "exact text", "replace": "new text"},
  {"script": "res://scripts/npc/npc.gd", "regex": "const SPEED := [0-9.]+", "replace": "const SPEED := 9.0"},
  {"script": "res://scripts/core/item_data.gd", "append": "func my_function():\n\treturn 1"}
]
```

| Kind | What it does |
|---|---|
| `find` + `replace` | Changes an exact text (the first one; with `"all": true`, every one) |
| `regex` + `replace` | Regular expression over the whole script (every match) |
| `func` + `prepend` | Inserts lines at the top of a function (no indentation: the loader adds it) |
| `append` | Adds text at the end of the script (new functions, inner classes) |

- `"optional": true`: if the text isn't found (another game version), it doesn't count as an error.
- `"prepend_file"` / `"append_file"`: the code in a file of your mod, for long pieces.
- `"patches": "patches.json"`: the list in a separate file.
- `\n` and `\t` inside JSON: new line and tab.

### Calling your mod from a patch

A patch can call the loader (`HoodModLoader`) or your own code. The cleanest pattern: the patch calls a static
function or a signal of yours, and all the logic lives in your mod.

```json
{"script": "res://scripts/player/player.gd", "func": "_die", "prepend": "MyModGlobal.on_death(self)"}
```

### If two mods change the same thing

- A mod's changes to a script go in **all together or not at all**. If another mod already changed that same code,
  none of the second mod's changes to that script are applied (never half) and both mods get a warning in the MODS
  window naming each other. The game keeps running.
- If two mods break a script together, from the next start only those mods' changes to it are turned off.
- If two mods register the same id (item, app, quest, car, job), the later one wins and both get the warning. That's
  why ids should start with your mod's prefix.

### If a patch breaks the game

- If a script doesn't compile with your changes, the loader says so in the log and **disables that script's patches
  on the next start**.
- If the game doesn't finish loading, the next start runs in **safe mode** (no patches, no mods) and the log says
  what happened.
- When HOOD updates, a `find` may stop finding its text: keep patches to short pieces and use `"optional": true` when
  you can.

## 3. Extend a game script

Godot Mod Loader style: your script inherits the original and overrides functions. It affects what is created
**afterwards**.

```gdscript
# mods/mymod/npc_extra.gd
extends "res://scripts/npc/npc.gd"

func _ready() -> void:
	super()            # the original
	print("a new NPC")
```

```gdscript
# in _mod_init
hood.extend_script(String(mod["_dir"]).path_join("npc_extra.gd"), mod["id"])
```

## 4. Replace game resources

A game texture, sound, model or scene, without touching `HOOD.pck`:

```gdscript
var tex := hood.assets.texture("textures/my_logo.png", mod["_dir"])
hood.replace_resource("res://textures/ui/logo.png", tex, mod["id"])
```

Or without code: a **replacement mod** puts files at the game's own paths (`res://textures/...`) inside its folder;
the loader mounts them over the game's.

## 5. Use the game directly

Any mod can use the game's classes and autoloads: `GameState`, `ItemDB`, `QuestLog`, `UIManager`, `WorldRuntime`,
`Net`, `SaveGame`, `Player`, `Vehicle`, `Npc`… Read their code (step 1) to know what they do.
