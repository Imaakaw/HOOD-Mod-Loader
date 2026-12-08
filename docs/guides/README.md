# HOOD Mod Loader modding guides

**English** · [Español](../guias/README.md)

Everything you need to make mods for HOOD with HOOD Mod Loader, from zero to publishing. Every chapter has examples
you can copy as they are.

| # | Chapter | You learn |
|---|---|---|
| 1 | [Getting started](01-getting-started.md) | Your first mod, the full `mod.json`, the `hood` object, console, hot reload, logs and common errors |
| 2 | [Items, weapons and assets](02-items-weapons-and-assets.md) | New items, variants, guns with their own model and animations, loading `.fbx`/`.glb`/`.png` |
| 3 | [Vehicles and the map](03-vehicles-and-map.md) | Cars at the dealer, variants, spawning, adding things to the city |
| 4 | [Phone, quests and jobs](04-phone-quests-and-jobs.md) | Your own apps, editing the game's apps, quests with your own objectives, jobs |
| 5 | [UI and effects](05-ui-and-effects.md) | Menu buttons, windows, HUD, toasts, drug/alcohol effects, collapsing |
| 6 | [Multiplayer and servers](06-multiplayer-and-servers.md) | Messages between players, shared values, mods on dedicated servers |
| 7 | [Patches and game code](07-patches-and-game-code.md) | Change any game script, read its code, extend scripts, replace resources |
| 8 | [Translations, security and publishing](08-translations-security-and-publishing.md) | 12 languages, Mod Guard and permissions, Nexus, GitHub and the Workshop |

## Before you start

- Install HOOD Mod Loader (copy `override.cfg` and the `hood_modloader` folder next to `HOOD.exe`).
- You don't need the Godot editor: mods are plain-text `.gd` scripts plus your own files.
- Press the key **under Esc** (`` ` ``) in game to open the console and type `dev on`: from then on, every time you
  save a file of your mod it reloads by itself, without restarting the game.

## Quick reference

| Part | For |
|---|---|
| `hood.items` | Items, weapons, food, recipes, giving items |
| `hood.weapons` | Guns with their own model and animations |
| `hood.assets` | Loading models, textures and animations from your folder |
| `hood.vehicles` | Cars: variants, dealer, spawning |
| `hood.world` | Adding scenes and blocks to the city |
| `hood.phone` | Phone apps |
| `hood.quests` | Quests, conditions, flags |
| `hood.jobs` | Phone jobs |
| `hood.ui` | Menu, windows, HUD, toasts |
| `hood.effects` | Screen effects, hallucinations, collapsing, "when someone uses an item" |
| `hood.net` | Multiplayer between mods |
