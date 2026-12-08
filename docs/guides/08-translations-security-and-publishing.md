# 8. Translations, security and publishing

[← Patches and game code](07-patches-and-game-code.md) · [Index](README.md) · [Español](../guias/08-traducciones-seguridad-y-publicar.md)

## Translating your mod

1. Write your texts **in English** and show them with `hood.t("...")`:

```gdscript
hood.ui.toast(hood.t("Hello from my mod!"))
hood.ui.toast(hood.t("%d racks") % 5)
```

2. Create `lang/<language>.json` in your mod, with the English text as the key:

```json
{ "Hello from my mod!": "¡Hola desde mi mod!", "%d racks": "%d fajos" }
```

- HOOD's languages: `es ru zh_CN zh_TW pt_BR ja ko de fr it tr` (plus English).
- Anything missing shows in English. Your `mod.json` name and description are translated the same way.
- Keep the same `%s` / `%d` in every translation.

## Mod Guard: the security check

Before loading anything from a mod, the loader checks it.

- **Blocked** (never loads): it ships programs or native code (`.exe`, `.dll`, `.bat`, `.ps1`, `.gdextension`…, or a
  program with another extension).
- **Held until the player allows it** in the MODS window, when the code uses something a normal mod doesn't need:

| Permission | Triggered by |
|---|---|
| `processes` | `OS.execute`, `OS.create_process`, `OS.shell_open`… |
| `network` | `HTTPRequest`, `StreamPeerTCP`, `WebSocketPeer`… |
| `files` | absolute paths, `%APPDATA%`, `..\`, environment variables, the game folder |
| `hidden_code` | `Expression`, `GDScript.new`, `str_to_var`, split names like `"exe" + "cute"` |
| `tamper` | touching `override.cfg` or the loader's files |
| `packs` | `.pck`, `load_resource_pack` |

- If you really need it, list it in `"permissions"` in `mod.json` (e.g. `["network"]`). The player still has to allow
  it, but they'll see you declared it.
- The permission is tied to the content: if you change the mod, it must be allowed again.
- To save data use `user://hood_mods/<your_mod>/`: never triggers anything.
- `hood.net` never triggers anything (it only talks to the other players' loader).

## Ways to package your mod

| Form | When |
|---|---|
| Folder `mods/my_mod/` with `mod.json` | The normal way |
| A `.zip` as downloaded | The loader unpacks it by itself (Mod Guard checks it first) |
| A pack with `mods/<id>/...` inside a `.zip`/`.pck` | Mounted as it is |
| A folder with `mod.json` + a `.zip` with `mods/<id>/...` | The game's Workshop format: works too |
| Files at the game's paths (`textures/...`) | Replacement mod, no code |

## Publishing

### Nexus Mods and GitHub

1. Raise the version in `mod.json` (`"version": "1.1.0"`).
2. Zip your mod's folder (the one with `mod.json`).
3. In the description: "Requires HOOD Mod Loader" with the link, and what your mod does.
4. Players unzip it into `HOOD\mods\` (or leave the `.zip` as it is).

### Steam Workshop (HOOD 0.14.36+)

HOOD ships its own mod loader and Workshop, and they work **at the same time** as HOOD Mod Loader:

- **Official-format mods** (`mod.json` with `"mod_api": 1`): turned on in the game's MODS window and published from
  there (the mod's publish button). You need Steam running, a `.png`/`.jpg` cover image under 1 MB inside the mod, and
  **the HOOD team reviews it** before others can see it. These mods do **not** get the `hood` API:
  `_mod_init(loader, info)` receives the game's loader.
- **HOOD Mod Loader mods** (no `"mod_api"`, with the `hood` API): loaded by this loader. If you put them on the
  Workshop, subscribers need HOOD Mod Loader installed. The loader finds Workshop mods by itself.
- The game does **not** allow Workshop mods with `override.cfg` or that replace game files, so HOOD Mod Loader itself
  is installed from Nexus/GitHub.

## Rules

- Don't share game files or decompiled code: only your `mod.json`, your scripts and your assets.
- Prefix ids with your mod's name (`mymod_smg`, `mymod_radio`) so they don't clash with other mods.
- Test your mod in solo **and** in co-op before publishing.
