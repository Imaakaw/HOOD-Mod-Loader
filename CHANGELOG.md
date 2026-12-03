# Changelog

## 0.5.0
- **Mod Guard:** every mod is checked before any of its code runs. Mods with programs/native code are blocked; mods that
  could run programs, use the network, reach files outside the game's data, hide code, tamper with startup files or load
  unchecked packs stay off until the player allows them (tied to the mod's SHA-256). Warns about scripts other tools put
  in `override.cfg`.
- **Translations:** mods (and the loader) can ship `lang/<locale>.json`; texts follow the language set in HOOD.
  New `hood.t()`. Loader UI and the example mods are translated into all 12 of HOOD's languages.
- Guides for mod developers in 12 languages (`hood_modloader/guides/`), including how to install and try the example mods.
- Install is drag and drop: copy `override.cfg`, `hood_modloader` and `mods` next to `HOOD.exe`.

## 0.4.0
- Splash screen after the game's intro: "HOOD MOD LOADER BY JuCyCaaT", logo sprayed on in 7 beats of the song, SPACE skips.
- Removed the extra credit line from the "made by" intro.

## 0.3.0
- MODS button next to CREDITS on the main menu; per-mod enable/disable; example mods ship disabled.
- Window title "HOOD" instead of "HOOD (DEBUG)".

## 0.2.0
- Modding API (`hood.items`, `vehicles`, `phone`, `quests`, `jobs`, `world`, `ui`, `assets`, `weapons`), runtime script
  patching with a built-in decompiler, `autoload_prepend` start, safe mode.

## 0.1.0
- First loader: `override.cfg` autoload, mod discovery, logging.
