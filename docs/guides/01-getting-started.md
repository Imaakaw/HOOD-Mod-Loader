# 1. Getting started

[← Index](README.md) · [Next: Items, weapons and assets →](02-items-weapons-and-assets.md) · [Español](../guias/01-empezar.md)

## Your first mod in 2 minutes

1. Create the folder `HOOD\mods\my_mod\`.
2. Inside it, create `mod.json`:

```json
{
  "id": "my_mod",
  "name": "My Mod",
  "version": "1.0.0",
  "author": "Your name",
  "description": "My first mod.",
  "entry": "main.gd"
}
```

3. And `main.gd`:

```gdscript
extends Node

var hood

func _mod_init(api, mod: Dictionary) -> void:
	hood = api
	hood.log_info("My mod started!", mod["id"])
	hood.world.on_ready(func(_world) -> void:
		hood.ui.toast("Hello from my mod", 1))
```

4. Start HOOD. When you enter a game you'll see the toast. Your mod is listed in **MODS → HOOD MOD LOADER ›** (or **F10**).

> Indent `.gd` files with **tabs** (like the rest of the game). Mixing spaces and tabs is an error.

## The full `mod.json`

| Field | Required | What it does |
|---|---|---|
| `id` | yes | Unique id: lowercase letters, numbers and `_`. Don't change it after publishing. |
| `name` | yes | The name players see. |
| `version` | yes | `1.0.0`. Raise it with every release: servers and the "what's new" notice compare it. |
| `author`, `description` | no | Shown in the MODS window. |
| `entry` | no | Main script (`main.gd`). Without it the mod only brings files. |
| `enabled` | no | `false` = ships off until the player turns it on. |
| `priority` | no | Load order: **lower first** (default 0). `dependencies` always load before. |
| `dependencies` | no | `["other_mod"]`: doesn't start if those mods aren't loaded. |
| `requires_features` | no | Loader parts you need (`"phone"`, `"quests"`, `"item_used"`…). If one is missing the mod doesn't start and says why. |
| `permissions` | no | What Mod Guard will find and you declare: see [chapter 8](08-translations-security-and-publishing.md). |
| `patches` | no | Changes to game scripts: see [chapter 7](07-patches-and-game-code.md). |
| `multiplayer` | no | `"local"` = only changes your own screen, not counted when comparing mods with the host. |

> **Don't add `"mod_api"`**: that field marks mods in the **game's official format** (without the `hood` API). With
> it, this loader leaves the mod to the game's own loader. See [chapter 8](08-translations-security-and-publishing.md).

## Your mod's lifecycle

```gdscript
extends Node

func _mod_init(hood, mod: Dictionary) -> void:
	# when the game starts (or the mod is turned on / reloaded): register everything here
	pass

func _mod_settings(box: VBoxContainer, hood) -> void:
	# optional: SETTINGS button in the MODS window; add your controls to `box`
	box.add_child(hood.ui.text("My mod's options"))

func _mod_unload() -> void:
	# optional: right before the mod is turned off or reloaded; free what you made on your own
	pass
```

- `mod` holds your `mod.json` data plus `mod["_dir"]`: your mod's folder (to load your files).
- Your script is a `Node`: `_process`, `_input`, `get_tree()`, timers… all work.

### Working when turned on in the middle of a game

Mods are turned on, off and reloaded **without restarting**. To make yours cope:

- For anything that needs the city use `hood.world.on_ready(func(world): ...)`: if the city is already loaded it
  runs right away. (The `hood.world_ready` signal only fires the next time a game is loaded.)
- What you register through `hood` (items, buttons, apps, HUD, net messages…) is forgotten and registered again by
  itself.
- What you create on your own outside your node: mark it with `hood.track(node, mod["id"])` or free it in
  `_mod_unload()`.

## The `hood` object

| Function | What it does |
|---|---|
| `hood.log_info(text, mod_id)` / `hood.log_error(...)` | Writes to the log (and the console) |
| `hood.t("Text")` | Text in the player's language ([chapter 8](08-translations-security-and-publishing.md)) |
| `hood.player()` | The local player (null in menus) |
| `hood.autoload("GameState")` | A game autoload by name |
| `hood.has_feature("phone")` | Whether a loader part is active |
| `hood.track(node, mod_id)` | That node is freed when your mod is turned off or reloaded |
| `hood.replace_resource(path, resource)` | Replaces a game texture, sound or scene ([ch. 7](07-patches-and-game-code.md)) |
| `hood.extend_script(...)`, `hood.game_source(...)` | See [chapter 7](07-patches-and-game-code.md) |
| Signals `hood.world_ready(world)`, `hood.player_ready(player)` | When the city loads / your character appears |

You can also use **any game class or autoload** directly: `GameState`, `ItemDB`, `QuestLog`, `UIManager`,
`WorldRuntime`, `Net`, `Player`, `Vehicle`…

## Console and hot reload

- **Open the console:** the key under Esc (`` ` ``, `º` or `²`). Close it with the same key or Esc.
- Shows the log live: your errors in **red** with file and line.
- Commands: `help`, `mods`, `reload my_mod`, `dev on` / `dev off`, `clear`.
- Anything else runs as an expression, with `hood`, `player`, `loader`, `world` and `tree` at hand:

```
hood.items.give("pistol", 1)
player.global_position
hood.effects.screen("colors", 10)
```

- **`dev on`**: save a file of your mod and it reloads in under a second. If it has an error, it shows in red; once
  you fix it and save, it comes back by itself.

## Where to look when something fails

| File | What's in it |
|---|---|
| `%APPDATA%\Godot\app_userdata\HOOD\logs\hood_modloader.log` | What the loader did with each mod |
| `%APPDATA%\Godot\app_userdata\HOOD\logs\godot.log` | Every game and script error |

### Common errors

| Message | What's going on |
|---|---|
| `cannot compile .../main.gd` | Syntax or type error: the exact line is in the console or `godot.log` |
| `disabled in mod.json` | You have `"enabled": false` and the player didn't turn it on |
| `dependency 'x' not loaded` | A mod in `dependencies` is missing or didn't start |
| `loader feature 'x' unavailable` | A loader patch failed on this game version (see the log) |
| `waiting for your permission (Mod Guard)` | Your code uses something sensitive: [chapter 8](08-translations-security-and-publishing.md) |
| `Invalid access to property ... on a null value` | You used `hood.player()` or the city before they exist: use `hood.world.on_ready` |

## Real examples

These ship turned off in `HOOD\mods\`:

- `hello_hood`: the smallest possible mod.
- `ejemplo_hood`: one file that uses almost the whole API (gun, car, app, quest, map, window, HUD).
- `drug_effects`: items with screen effects, hallucinations and collapsing.
- `identity`: a server mod with its own window, saved data and messages between players.
