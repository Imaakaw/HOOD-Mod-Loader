# Changelog

## 0.9.0
- **Auto-translate (built into the loader, off by default):** a switch in the MODS window. Mod texts with no translation
  for the player's language (not in the mod's `lang/`, not in the game) are translated with Google Translate's free
  endpoint; texts already in that language are kept (detected language). Mod names/authors, version strings and
  anything that looks like code or a path are never sent; `%s`/`%d` are protected; results are cached in
  `user://hood_cache/autotranslate.json`. Only mod texts are sent.

## 0.8.0
- **Update notices:** the loader remembers its own version and every mod's version. After an update, the first start
  shows a "What's new" window (after the intro, the splash and the loading screen): the loader's changes for each newer
  version, mods that were updated (old → new) and new mods. Shown once; fully offline. Translated into 12 languages
  (notes in `hood_modloader/whatsnew.json`).

## 0.7.0
- **Multiplayer:** when a player joins, their loader and the host's compare mod lists (version + content); both sides
  are told what is missing, extra or different, and players without the loader are noticed. The host can warn
  (default) or block players whose mods differ (MODS window). Mods marked `"multiplayer": "local"` are left out.
- New `hood.net` for mods: messages between players (`send_to_host`, `broadcast`, `send_to`, `on`) and host-owned
  shared values (`share`, `shared`, `on_shared`) that late joiners receive too. Never triggers Mod Guard.
- MODS window: multiplayer status (who joined with which mods) and the warn/block switch. Translated into 12 languages.

## 0.6.0
- **Classic mods:** mods made to sit next to `HOOD.exe` with their own `override.cfg` (e.g. WAF Core) now work from
  `HOOD\mods\`: the loader finds their `override.cfg`, checks them with Mod Guard, places their files next to `HOOD.exe`
  (or in `user://` for mods that load from there) while they are on, starts their autoloads, and removes the files when
  they are turned off, stopped or deleted. Never overwrites files it didn't place.
- Mod Guard: `set_script()` is no longer flagged (normal modding technique); web pages and shaders are treated as data;
  `settings.cfg` only matches the exact file name.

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
