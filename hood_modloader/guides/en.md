# Mod developer guide: the example mods

**English** · [Español](es.md) · [Русский](ru.md) · [简体中文](zh_CN.md) · [繁體中文](zh_TW.md) · [Português (Brasil)](pt_BR.md) · [日本語](ja.md) · [한국어](ko.md) · [Deutsch](de.md) · [Français](fr.md) · [Italiano](it.md) · [Türkçe](tr.md)

The loader ships two example mods, turned **off**. Open **MODS** on the main menu, press **ENABLE** on one and restart HOOD.

## Install the example mods

They come installed with the loader, in `HOOD\mods\hello_hood` and `HOOD\mods\ejemplo_hood`, but turned **off**.

1. Start HOOD and open **MODS** on the main menu (or press **F10**).
2. Press **ENABLE** on Hello HOOD or Ejemplo HOOD.
3. Restart HOOD.

If you deleted them, copy the `mods\hello_hood` and `mods\ejemplo_hood` folders from the loader zip back into `HOOD\mods\`.

## Hello HOOD

The smallest possible mod. It writes the game's autoloads and every scene change to the log (`%APPDATA%\Godot\app_userdata\HOOD\logs\hood_modloader.log`). Read `mods/hello_hood/main.gd`: it is about 20 lines.

## Ejemplo HOOD

One readable file (`mods/ejemplo_hood/main.gd`) that uses every part of the API:

| What it adds | How |
|---|---|
| Street SMG (automatic pistol variant) | `hood.items.derive` |
| Sedan Cohete at the car dealer | `hood.vehicles.derive`, `hood.vehicles.add_to_dealer` |
| EJEMPLO phone app | `hood.phone.add_app` |
| "Modded" mission with custom objectives | `hood.quests.add_condition`, `hood.quests.add` |
| Orange platform on the map | `hood.world.add_block` |
| Native window, HUD label, messages | `hood.ui.window`, `hood.ui.add_hud`, `hood.ui.toast` |
| SETTINGS button in the MODS window | `_mod_settings(box, hood)` |

**Try it:** enable Ejemplo HOOD, start a game, open the phone and use the EJEMPLO app. The "Modded" mission guides you through the rest.

## Make your own mod

Copy one of the examples, rename the folder and change `id` in `mod.json`. The loader calls `_mod_init(hood, mod)` when the game starts.

```
mods/
  my_mod/
    mod.json
    main.gd
    lang/
      es.json
```

```json
{ "id": "my_mod", "name": "My Mod", "version": "1.0.0", "author": "you", "entry": "main.gd", "permissions": [] }
```

```gdscript
extends Node

func _mod_init(hood, mod: Dictionary) -> void:
    hood.ui.toast(hood.t("Hello from my mod!"))
```

## Translate your mod

Write your texts in English and show them with `hood.t("...")`. Add one file per language in `lang/`, with the English text as the key:

```json
{ "Hello from my mod!": "Hello from my mod!" }
```

HOOD's languages: `ru es zh_CN zh_TW pt_BR ja ko de fr it tr`. Texts in the MODS window (name, description) are translated the same way. Missing texts stay in English.

## Mod Guard

Every mod is checked before it runs. If yours needs something unusual (internet, running programs, files outside the game's data…), list it in `"permissions"` in `mod.json`. Players still have to allow it in the MODS window. To save data, use `user://hood_mods/<your_mod>/`: that never triggers a warning.

## More

Full step-by-step guides: [docs/guides](../../docs/guides/README.md). API reference: [MODDING.md](../../MODDING.md) (Spanish) and [README.md](../../README.md) (English and Spanish).
