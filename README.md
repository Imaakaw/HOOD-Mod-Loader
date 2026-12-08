<p align="center">
  <img src="docs/images/logo.png" alt="HOOD Mod Loader logo" width="260">
</p>

<h1 align="center">HOOD Mod Loader</h1>
<p align="center"><b>by JuCyCaaT</b> · the mod loader made for <a href="https://store.steampowered.com/app/5165390/HOOD/">HOOD</a> (AOZ)</p>
<p align="center"><a href="#español">Leer en español</a></p>

---

HOOD Mod Loader lets you install mods for HOOD and lets anyone make them: new weapons and items, cars at the dealer, phone apps, missions, jobs, map additions, and changes to the game's own menus, HUD and windows. Mods look and feel like part of the game.

It never edits `HOOD.exe` or `HOOD.pck`. Everything happens in memory when the game starts, and every mod is checked for malware tricks **before** any of its code runs.

<p align="center">
  <img src="docs/images/splash.png" alt="Loader splash screen" width="45%">
  <img src="docs/images/mod_guard.png" alt="In-game MODS window with Mod Guard" width="45%">
</p>

## Contents

- [Install](#install)
- [Almost any mod works](#almost-any-mod-works)
- [Living streets](#living-streets)
- [Voice chat (co-op)](#voice-chat-co-op)
- [Why this loader](#why-this-loader)
- [Mod Guard: protection against malicious mods](#mod-guard-protection-against-malicious-mods)
- [Making mods](#making-mods)
- [Translations: 12 languages](#translations-12-languages)
- [Multiplayer](#multiplayer)
- [Multiplayer, compatibility and FAQ](#multiplayer-compatibility-and-faq)
- [Open source: project layout and contributing](#open-source-project-layout-and-contributing)
- [Español](#español)

## Install

Requirements: HOOD on Steam (Windows). Tested on HOOD 0.14.30 – 0.14.33.

No installer: you just copy files.

1. Download the latest release zip.
2. In Steam: **HOOD > right click > Manage > Browse local files**.
3. Drag `override.cfg`, `hood_modloader` and `mods` from the zip into that folder, next to `HOOD.exe`. For server hosting, also include `HOOD_Server.bat` and `hood_server.example.cfg`; put `server_directory/` on the public directory host.
4. Start HOOD. The main menu now has a **MODS** button next to CREDITS.

To host a headless dedicated server or set up the public server list, see [SERVER.md](SERVER.md). The source includes `HOOD_Server.bat`, `hood_server.example.cfg` and the self-hosted `server_directory/` service.

Got a mod that comes with its own `override.cfg`? Don't copy that file: put the whole mod folder in `HOOD\mods\` (see [Almost any mod works](#almost-any-mod-works)).

**Installing mods:** put each mod folder (the one with a `mod.json`) in `HOOD\mods\`, then turn mods on or off in the **MODS** window. The two example mods ship turned off.

**Uninstall:** delete `override.cfg` and the `hood_modloader` folder. The game is vanilla again.

| Launch option / file in `mods\` | What it does |
|---|---|
| `--no-mods` or `mods\DISABLE_MODS` | Start the game without any mod |
| `--no-splash` or `mods\NO_SPLASH` | Skip the loader splash screen |
| Log | `%APPDATA%\Godot\app_userdata\HOOD\logs\hood_modloader.log` |

**Check your download:** compare the release's SHA-256 with the one published on the release page:

```powershell
Get-FileHash .\HOOD_Mod_Loader_v0.9-Arcane-Workshop.zip -Algorithm SHA256
```

## Almost any mod works

Drop a mod in `HOOD\mods\` **exactly as you downloaded it**, folder or `.zip`, made for this loader or not. The loader works out what it is:

| What you drop | What the loader does |
|---|---|
| A `.zip`, in any layout (also GitHub's "Download ZIP") | Unpacks it once to the game's data folder and looks inside. Mod Guard checks the zip first; a zip with programs inside is never unpacked. |
| A HOOD Mod Loader mod (`mod.json`), even inside a download folder, or several in one pack | Loads it normally. |
| A mod with its own `override.cfg` (e.g. **WAF Core**, **Hood-Gib-Mod**) | Places its files where its author expects them while it is on (next to `HOOD.exe`, or the data folder for `user://` mods), starts its autoloads (`[autoload_prepend]` ones before the game's), applies its `[input]` bindings and other settings, and takes everything away again when you turn it off or delete it. The game's real `override.cfg` is never touched. |
| A **Godot Mod Loader** mod (`manifest.json` + `mod_main.gd`) | Runs it through a compatibility layer: `ModLoaderMod`, `ModLoaderLog`, `ModLoaderConfig`… script extensions, translations and scene edits work. (Godot Mod Loader 7 "hooks" are not supported.) |
| A **replacement mod**: files at the game's own paths (textures, sounds, `.glb`/`.fbx` models, fonts, scenes, scripts, JSON…) | Puts them over the game's own files with an overlay pack, converting raw files the way the Godot editor would. `HOOD.pck` is never edited. |
| A folder of extra game files its scenes expect at `res://<folder>/` (e.g. **WAF Vanilla**) | Places it next to `HOOD.exe` while it is on. |
| A folder with only `.pck` packs | Mounts them after you allow it (Mod Guard can't look inside a `.pck`). |

It never overwrites a file it didn't place and never touches the game's or the loader's files. Tested in game with WAF Core 1.0.2, WAF Vanilla, Hood-Gib-Mod (GitHub zip), a Godot Mod Loader mod with a script extension, and texture/sound/model/scene/JSON replacements.

> Not supported: `.rar` and `.7z` archives (Godot can't open them: unzip them or repack as `.zip`), and a classic mod that replaces one of the game's own autoloads by name (the log says so).

### Show FPS

The game's own **SETTINGS** get a **Show FPS** switch under VSync. It shows the frame rate in the top-right corner (green, yellow under 55, red under 30). Off by default, remembered between starts.

### Performance (for weak PCs)

Also in the game's own **SETTINGS**, under Show FPS:

- **Freeze what you can't see:** people, cars and objects out of view pause right where they are and carry on when you can see them again (they stay drawn, with their shadows). People and cars only vanish after 30 seconds in a row behind a building. The street within 35 m of you always stays alive; never police, chases or missions. Works in co-op (it checks every player's view). About **+18% FPS** in our test.
- **PSX shadows** (on by default): low-resolution, hard-edged sun shadows that suit HOOD's PSX look. About **+15% FPS**.
- **Upscaling (FSR)** (off by default): AMD FSR 2 on Vulkan / DirectX 12. Helps on dedicated graphics cards at high resolutions; on integrated graphics it can cost FPS.
- **Pedestrians never pop in front of you:** they appear where no player is looking; the crowd size stays the game's.
- **Cut-off shadows fixed:** the game's sun shadows stopped at 45 m with a line that moved with you; now they reach 67 m and fade out smoothly, at no FPS cost.
- **Lower detail far away** (on by default): far people and props switch to their simplified models sooner and far people animate at fewer frames per second, PSX style. Buildings, crowds, traffic and draw distance stay as the game has them.

- **Fewer stutters:** people and car models are loaded in the background when a game starts (96 → 23 frames over 30 ms in our 60 s test).
- **Faster entry:** the black fade into the game takes 0.35 s instead of 1.7 s.

The loader sets **shadows to LOW** (with PSX shadows and the reach fix) and **draw distance to ULTRA** on every start, and hides those two rows from SETTINGS: same FPS as HIGH shadows + 220 m, with 320 m of city drawn. The game's own Pixelation setting helps a lot too (+25% in our test).

### Living streets

- **Pedestrians get out of the way:** when a car is about to hit them, they run along their own path (sidewalk, crosswalk) and then walk on.
- **Cars brake for you:** traffic stops for pedestrians and players on foot in its way and waits 2 seconds after you're clear (the game's own check only saw people right at the bumper).
- **Crashed cars recover:** they back up and retry instead of pushing into each other forever; if still stuck, they go back to their lane where nobody can see it.
- **Cars turn at dead ends** instead of driving into the wall and teleporting back to the start of the road, and far cars no longer race or teleport in view.
- **Busier streets around you:** pedestrians one step above your density setting and up to 14 cars (the game: 8). New cars and people appear where nobody is looking, and cars never spawn on top of each other. More people costs some FPS.

### Voice chat (co-op)

Hold **V** to talk. Other players hear you from your character, quieter the farther away they are (up to 45 m), and see a microphone over your head while you talk; you see sound waves in the corner of your screen. It uses Steam's voice (the microphone chosen in Steam, with noise reduction) over the game's own connection, at a few KB/s. On by default; switch it in SETTINGS. Only players with this loader version hear it.

## Why this loader

There is no other mod loader for HOOD today. The options people use are a generic Godot loader, or script mods that each ship their own `override.cfg`.

| | **HOOD Mod Loader** | Generic Godot Mod Loader ([GodotModding](https://github.com/GodotModding/godot-mod-loader)) | Standalone script mods (own `override.cfg`) |
|---|---|---|---|
| Made for | HOOD as it ships on Steam | Games whose developer builds it in | One mod each |
| Install | Copy one folder + one `override.cfg` | Not built into HOOD: must be injected into the game pack | Each mod brings its own `override.cfg`, so two of them overwrite each other |
| Game files touched | None | The game pack, when injected | None |
| Starts | **Before** the game's 25 core systems (`autoload_prepend`) | Last, when added through `override.cfg` (known Godot limitation) | Last |
| Changing game scripts | Text patches against readable source the loader rebuilds itself; each patched script is compile-checked on start and auto-disabled if it fails | Script extensions | By hand, in each mod |
| Game API | HOOD-specific: items, vehicles and dealer, phone apps, quests, jobs, map, menus, HUD, native windows, runtime .fbx/.glb/.png | Generic (load mods, logs, options) | None |
| In-game mod menu | **MODS** button next to CREDITS, in HOOD's style: on/off, settings, open folder | Depends on the game | None (edit the script files) |
| Game updates | Patches anchored on text; the cache rebuilds itself; if an update removes something, only that feature switches off and the log says what. Tested through 0.14.30 → 0.14.33 | Depends on the game | Usually break silently |
| Other mods | **Classic `override.cfg` mods work too**: drop them in `mods\`, the loader places and starts them | Its own format only | They overwrite each other's `override.cfg` |
| Multiplayer | Mod check on join (warn or block) + `hood.net` messages and shared values for mods | Up to each game | None |
| Protection against malicious mods | **Mod Guard**: every mod is checked before its code runs (below) | No | No |
| Translations | Mods ship `lang/<locale>.json`; texts follow HOOD's language setting. Loader and bundled mods in all 12 of HOOD's languages | Up to each mod | Up to each mod |

Extras:
- **Safe mode:** if the game crashed while loading mods, the next start runs without mod code and tells you why.
- **Your saves are never touched:** the loader doesn't change save files.
- **Window title:** HOOD ships with a debug build titled "HOOD (DEBUG)". With the loader the window just says "HOOD".
- **Update notices:** after you update the loader or a mod, the first start shows a "What's new" window: the loader's changes, mods that were updated (old → new version) and new mods. Offline: the loader only compares the versions it saw last time.
- **Auto-translate (optional, off by default):** turn it on in the MODS window and mod texts that have no translation in your language are translated with Google Translate. Texts already in your language are left as they are, names and anything that looks like code are never sent, `%s`/`%d` placeholders are kept, and each text is translated once and cached. Only the mods' texts are sent, never your data.

## Mod Guard: protection against malicious mods

A mod is code, and code can do harm. HOOD's engine, GDScript, has no sandbox. A plain script mod could run programs, download files or read your documents the moment it loads. Mod Guard puts a checkpoint in front of that.

**When:** every mod is checked when the game starts, **before** its pack is mounted, before its patches are applied and before any of its scripts are loaded. Even code that runs as soon as a script loads never gets the chance.

**What it looks for:**

| The mod… | Examples it catches |
|---|---|
| ships programs or native code | `.exe .dll .bat .ps1 .vbs .js .scr .gdextension …`, or a Windows program renamed to `.png` |
| runs programs or opens files/links | `OS.execute`, `OS.create_process`, `OS.shell_open`, `OS.kill` |
| uses the network | `HTTPRequest`, `HTTPClient`, `StreamPeerTCP`, `WebSocketPeer`, UDP, WebRTC |
| reaches files outside the game's data | absolute paths, `%APPDATA%`, `..\`, environment variables, system folders, the game folder |
| hides code | `Expression`, building scripts at runtime, `str_to_var`, `Engine.get_singleton`, names split across strings like `"exe" + "cute"`, text built from character codes |
| tampers with startup | writes to `override.cfg`, the loader's own files or its permission list |
| loads unchecked packs | `.pck` files, `load_resource_pack` |

It also checks the code inside `mod.json` patches, `.zip` mods (read without mounting them), compiled `.gdc` scripts (decompiled first) and scripts embedded in scenes.

**What happens:**

| Result | Meaning |
|---|---|
| **OK** | Nothing risky found. The mod loads normally. |
| **STOPPED** | The mod could do something risky. It does not run. The MODS window lists exactly what it can do and where (file and line), and whether its `mod.json` declared it. You can **ALLOW** it (two clicks, at your own risk). |
| **BLOCKED** | The mod ships programs or native code. It never loads. |

- **Permissions are tied to content:** an allowed mod is remembered with the SHA-256 of all its files. If the mod changes (an update, or someone tampering with it), it is stopped again until you allow the new version.
- **Scripts outside the loader:** if another tool registered scripts in `override.cfg`, the loader warns you in the log and in the MODS window, because those scripts run outside Mod Guard.
- **No network unless you ask:** the loader only goes online if you turn on **auto-translate** (off by default), and then it only sends mod texts to Google Translate. It never downloads code.

> Mod Guard is a strong filter, not a guarantee. Only install mods from people you trust, and read the MODS window before allowing anything.

**Tested** with harmless fake-malware mods: code that runs as soon as the script loads, a hidden `"exe" + "cute"` call, a fake `.exe`, a program disguised as `.png`, a patch that injects `OS.shell_open`, network code inside a `.zip`, and an unreadable `.pck`. None of them ran. Allowing one worked, and editing it afterwards stopped it again.

## Making mods

A mod is a folder in `HOOD\mods\`:

```
mods/
  my_mod/
    mod.json
    main.gd
```

```json
{
  "id": "my_mod",
  "name": "My Mod",
  "version": "1.0.0",
  "author": "you",
  "description": "What it does.",
  "entry": "main.gd",
  "permissions": []
}
```

```gdscript
extends Node

func _mod_init(hood, mod: Dictionary) -> void:
    hood.items.derive(&"pistol", &"my_smg", {"display_name": "Street SMG", "automatic": true}, mod.id)
    hood.ui.toast("My mod is on!")
```

The `hood` object gives you `hood.items`, `hood.vehicles`, `hood.phone`, `hood.quests`, `hood.jobs`, `hood.world`, `hood.ui`, `hood.assets` and `hood.weapons`. You can also patch any game script from `mod.json`. The full guide, in Spanish, is [MODDING.md](MODDING.md); a short developer guide in 12 languages is in [hood_modloader/guides](hood_modloader/guides/en.md).

**Permissions:** if your mod really needs something Mod Guard flags (for example `"network"`), list it in `"permissions"`. Players still have to allow it, but they see that you declared it. Declared permissions: `processes`, `network`, `files`, `hidden_code`, `tamper`, `packs`.

## Translations: 12 languages

The loader's interface and the example mods are translated into every language HOOD has, and switch with the game's language setting:

English · Русский · Español · 简体中文 · 繁體中文 · Português (Brasil) · 日本語 · 한국어 · Deutsch · Français · Italiano · Türkçe

Translating your own mod takes one file per language. Write your texts in English and show them with `hood.t("...")`, then add `lang/<locale>.json` with the English text as the key:

```
mods/my_mod/lang/es.json   { "Hello from my mod!": "¡Hola desde mi mod!" }
mods/my_mod/lang/ja.json   { "Hello from my mod!": "私のMODからこんにちは！" }
```

Locales: `ru es zh_CN zh_TW pt_BR ja ko de fr it tr`. Your mod's name and description in the MODS window are translated the same way. Missing texts stay in English. Translation files are plain text, so Mod Guard lets them through.

**Guides for mod developers** in all 12 languages: [hood_modloader/guides](hood_modloader/guides/en.md).

## Multiplayer

HOOD's co-op is player-hosted, and mods run on each player's PC. The loader keeps everyone in step:

- **Mod check on join.** When someone joins, their loader and the host's compare mod lists, versions and content. Both sides see exactly what is missing, extra or different. Players who join without the loader are noticed too.
- **Warn or block.** By default the host gets a warning. In the MODS window the host can switch to **block**, and then players whose mods differ are removed.
- **`hood.net` for mods.** Mods can send messages between players (`send_to_host`, `broadcast`, `send_to`, `on`) and share values the host owns (`share`, `shared`, `on_shared`). Players who join later get the shared values too. It only talks to other players' loaders, so it never triggers Mod Guard.
- **Voice chat.** Hold V to talk to the others (see [Voice chat](#voice-chat-co-op)).
- **Local-only mods.** A mod that only changes your own screen can say `"multiplayer": "local"` in its `mod.json`, and it's left out of the comparison.

```gdscript
# host: tell everyone the upgrade level of a box
hood.net.share(mod.id, "box_level", 3)
# every player: react to it (also on join)
hood.net.on_shared(mod.id, func(key, value): print(key, " = ", value))
# a client asks the host for something
hood.net.send_to_host(mod.id, "buy", {"box": ref})
hood.net.on(mod.id, "buy", func(from_id, data): pass)   # runs on the host
```

Tested with two copies of HOOD on one PC (host + client via `127.0.0.1`): mod check, messages both ways and shared values.

## Multiplayer, compatibility and FAQ

- **Co-op:** everyone should have the same mods. The loader checks it when players join (see [Multiplayer](#multiplayer)).
- **Game updates:** HOOD is in Early Access. If an update changes something a mod relies on, that feature switches off and the log says what.
- **"Verify integrity of game files" in Steam:** safe. The loader adds files and never changes the game's own.
- **My antivirus complains:** the loader has no programs in it, only text scripts, a picture, a song and translations. Check the SHA-256 of your download against the release page.
- **HOOD is made by AOZ.** This is an unofficial fan project. Do not share the game's files or decompiled code.

Credits: HOOD Mod Loader by **JuCyCaaT**. Splash music: "JET SET!" by XmegaLxl.

## Open source: project layout and contributing

```
override.cfg              the only line HOOD reads: starts the loader before the game's own scripts
hood_modloader/
  mod_loader.gd           core: finds mods, Mod Guard, patches game scripts, translations, starts mods
  late.gd                 runs after the game's systems are up and starts the mods
  core_patches.gd         the loader's own small patches to HOOD (phone, quests, dealer, splash...)
  script_patcher.gd       applies text patches and mounts them as a script pack in memory
  gdc_source.gd           decompiler for HOOD's compiled scripts (to patch them by text)
  security/mod_guard.gd   Mod Guard: the checks run on every mod before it loads
  classic_mods.gd         runs mods made for override.cfg (places their files, starts their autoloads)
  api/                    the `hood` object mods receive (items, vehicles, phone, quests, ui...)
  splash/                 splash screen (script, timing, logo, song)
  lang/                   the loader's translations
  guides/                 guides for mod developers, 12 languages
mods/                     the two example mods (with lang/)
tools/                    dev tools: Python decompiler, beat analysis for the splash
```

The loader is plain GDScript: there is nothing to build. To work on it, copy `override.cfg`, `hood_modloader` and `mods` next to `HOOD.exe`, edit them there and restart HOOD. The log in `%APPDATA%\Godot\app_userdata\HOOD\logs\hood_modloader.log` tells you what loaded, what was patched and what failed.

Contributions are welcome:
- **Translations:** fix or improve any `lang/<locale>.json`.
- **New API helpers:** add them under `hood_modloader/api/`.
- **Patch anchors:** if a HOOD update breaks something, fix its anchor in `core_patches.gd` and say which HOOD version you tested.
- **Mod Guard rules:** keep them strict. Anything a normal game mod never needs belongs behind the player's permission.

Never commit HOOD's files or decompiled code (`.gitignore` blocks `.pck`/`.gdc`/`decompiled/`).

**License:** the code is [MIT](LICENSE). The logo and the splash song are not covered by it (see `LICENSE`). HOOD belongs to AOZ.

---

## Español

**HOOD Mod Loader** es el mod loader hecho para HOOD (de AOZ). Sirve para instalar mods y para que cualquiera los cree: armas y objetos nuevos, coches en el concesionario, apps del móvil, misiones, trabajos, cosas en el mapa, y cambios en los menús, el HUD y las ventanas del propio juego, que se ven como parte de él. No modifica `HOOD.exe` ni `HOOD.pck`: todo pasa en memoria al arrancar, y cada mod se revisa en busca de trucos de virus **antes** de ejecutar nada suyo.

### Instalación

Necesitas HOOD en Steam (Windows). Probado en HOOD 0.14.30 – 0.14.33.

Sin instalador: solo se copian archivos.

1. Descarga el zip de la última versión.
2. En Steam: **HOOD > clic derecho > Administrar > Ver archivos locales**.
3. Arrastra `override.cfg`, `hood_modloader` y `mods` del zip a esa carpeta, al lado de `HOOD.exe`. Para alojar servidores, incluye también `HOOD_Server.bat` y `hood_server.example.cfg`; pon `server_directory/` en el host del directorio público.
4. Abre HOOD. En el menú principal aparece un botón **MODS** al lado de CRÉDITOS.

Para alojar un servidor dedicado headless o configurar la lista pública, mira [SERVER.md](SERVER.md). El código fuente incluye `HOOD_Server.bat`, `hood_server.example.cfg` y el servicio autohospedado `server_directory/`.

¿Tienes un mod que trae su propio `override.cfg`? No copies ese archivo: mete la carpeta entera del mod en `HOOD\mods\` (mira [Mods clásicos](#mods-clásicos-casi-cualquier-mod-de-hood-funciona)).

**Instalar mods:** mete la carpeta de cada mod (la que tiene `mod.json`) en `HOOD\mods\` y actívalo o desactívalo en la ventana **MODS**. Los dos mods de ejemplo vienen desactivados.

**Desinstalar:** borra `override.cfg` y la carpeta `hood_modloader`.

| Opción o archivo en `mods\` | Qué hace |
|---|---|
| `--no-mods` o `mods\DISABLE_MODS` | Arrancar sin ningún mod |
| `--no-splash` o `mods\NO_SPLASH` | Quitar la pantalla del loader |
| Registro | `%APPDATA%\Godot\app_userdata\HOOD\logs\hood_modloader.log` |

**Comprueba tu descarga:** compara su SHA-256 con el que aparece en la página de la versión (`Get-FileHash .\HOOD_Mod_Loader_v0.7.0.zip -Algorithm SHA256`).

### Funciona casi cualquier mod

Mete el mod en `HOOD\mods\` **tal cual lo descargaste**, carpeta o `.zip`, esté hecho para este loader o no. El loader averigua qué es:

- **Un `.zip` con cualquier estructura** (también el "Download ZIP" de GitHub): lo descomprime una vez en la carpeta de datos del juego y mira dentro. Mod Guard revisa el zip antes; un zip con programas dentro nunca se descomprime.
- **Un mod de HOOD Mod Loader** (`mod.json`), aunque venga dentro de otra carpeta, o varios en un mismo paquete.
- **Un mod con su propio `override.cfg`** (WAF Core, Hood-Gib-Mod…): coloca sus archivos donde los espera su autor mientras está activado, arranca sus autoloads (los de `[autoload_prepend]` antes que los del juego), aplica sus controles `[input]` y demás ajustes, y lo retira todo al desactivarlo o borrarlo. El `override.cfg` del juego no se toca.
- **Un mod de Godot Mod Loader** (`manifest.json` + `mod_main.gd`): funciona con una capa de compatibilidad (`ModLoaderMod`, `ModLoaderLog`, `ModLoaderConfig`…). Las "hooks" de Godot Mod Loader 7 no están soportadas.
- **Un mod que reemplaza archivos del juego** (texturas, sonidos, modelos `.glb`/`.fbx`, fuentes, escenas, scripts, JSON…): los pone por encima de los del juego con un paquete superpuesto y convierte los archivos sueltos como lo haría el editor de Godot. `HOOD.pck` nunca se modifica.
- **Una carpeta de archivos extra** que sus escenas esperan en `res://<carpeta>/` (WAF Vanilla): la coloca al lado de `HOOD.exe`.
- **Una carpeta con solo paquetes `.pck`**: los monta cuando le das permiso.

No admite archivos `.rar` ni `.7z` (Godot no puede abrirlos: descomprímelos o pásalos a `.zip`).

### Mostrar FPS

Los **AJUSTES** del propio juego tienen una casilla **Mostrar FPS** debajo de VSync. Muestra los FPS arriba a la derecha (verde; amarillo por debajo de 55; rojo por debajo de 30). Apagado por defecto y se recuerda.

### Rendimiento (para PCs de gama baja)

También en los **AJUSTES** del juego, debajo de Mostrar FPS:

- **Congelar lo que no ves:** las personas, coches y objetos fuera de cámara se pausan justo donde están y siguen cuando vuelves a verlos (se siguen viendo, con su sombra). Las personas y coches solo desaparecen tras 30 segundos seguidos detrás de un edificio. La calle a menos de 35 m de ti siempre sigue viva; nunca la policía, persecuciones ni misiones. Funciona en cooperativo (mira la vista de todos los jugadores). Cerca de **+18 % de FPS** en nuestra prueba.
- **Sombras PSX** (activadas por defecto): sombras del sol de baja resolución y borde duro, a juego con la estética PSX de HOOD. Cerca de **+15 % de FPS**.
- **Escalado (FSR)** (apagado por defecto): AMD FSR 2 con Vulkan / DirectX 12. Ayuda con gráficas dedicadas a resoluciones altas; con gráficas integradas puede costar FPS.
- **Los peatones ya no aparecen delante de ti:** salen donde ningún jugador está mirando; la cantidad de gente es la del juego.
- **Sombras cortadas, arregladas:** las sombras del sol del juego se cortaban a 45 m con una línea que se movía contigo; ahora llegan a 67 m y se desvanecen suavemente, sin coste de FPS.
- **Menos detalle a lo lejos** (activado por defecto): las personas y props lejanos pasan antes a sus modelos simplificados y las personas lejanas se animan con menos imágenes por segundo, al estilo PSX. Los edificios, la cantidad de gente, el tráfico y la distancia de dibujado se quedan como los tiene el juego.

- **Menos tirones:** los modelos de personas y coches se cargan en segundo plano al empezar la partida (de 96 a 23 imágenes de más de 30 ms en nuestra prueba de 60 s).
- **Entrada más rápida:** el fundido a negro al entrar a la partida dura 0,35 s en vez de 1,7 s.

El loader pone las **sombras en BAJO** (con las sombras PSX y el arreglo del alcance) y la **distancia de dibujado en ULTRA** en cada arranque, y oculta esas dos filas de los AJUSTES: los mismos FPS que sombras ALTAS + 220 m, con 320 m de ciudad visibles. El ajuste del propio juego Pixelación también ayuda mucho (+25 % en nuestra prueba).

### Calles vivas

- **Los peatones se apartan:** cuando un coche va a atropellarlos, corren por su propio camino (acera, paso de cebra) y luego siguen andando.
- **Los coches frenan por ti:** el tráfico para ante peatones y jugadores a pie que tiene delante y espera 2 segundos después de que te quitas (el juego solo los veía pegados al parachoques).
- **Los coches que chocan se recuperan:** dan marcha atrás y lo vuelven a intentar en vez de quedarse empujando para siempre; si siguen atascados, vuelven a su carril donde nadie lo ve.
- **Los coches giran en los callejones** en vez de chocar contra la pared y teletransportarse al inicio de la calle, y los coches lejanos ya no van a toda velocidad ni se teletransportan a la vista.
- **Más vida a tu alrededor:** peatones un nivel por encima de tu ajuste de densidad y hasta 14 coches (el juego: 8). Los coches y personas nuevos aparecen donde nadie mira, y los coches nunca aparecen uno encima de otro. Más gente cuesta algo de FPS.

### Chat de voz (cooperativo)

Mantén **V** para hablar. Los demás jugadores te oyen desde tu personaje, más bajo cuanto más lejos (hasta 45 m), y ven un micrófono sobre tu cabeza mientras hablas; tú ves unas ondas en la esquina de tu pantalla. Usa la voz de Steam (el micrófono elegido en Steam, con reducción de ruido) por la propia conexión del juego, con pocos KB/s. Activado por defecto; se cambia en AJUSTES. Solo lo oyen los jugadores con esta versión del loader.

### Por qué este loader

Hoy no existe otro mod loader para HOOD. Lo que hay es el loader genérico de Godot (pensado para que el desarrollador lo meta en su juego) o mods sueltos que traen cada uno su propio `override.cfg` y se pisan entre ellos.

- **Hecho para HOOD:** una API que ya conoce el juego (objetos, coches y concesionario, apps del móvil, misiones, trabajos, mapa, menús, HUD, ventanas nativas y modelos .fbx/.glb/.png cargados al momento).
- **No toca archivos del juego:** instalar es copiar y desinstalar es borrar.
- **Arranca antes que el juego:** carga antes que sus 25 sistemas, así que puede cambiar sus scripts antes de que se usen. Los loaders que entran por `override.cfg` de la forma normal cargan los últimos.
- **Parches seguros:** cada script parcheado se comprueba al arrancar y, si falla, se desactiva solo.
- **Aguanta actualizaciones:** probado de la 0.14.30 a la 0.14.33. Si una actualización quita algo, solo se apaga esa función y el registro dice cuál.
- **Menú MODS dentro del juego:** con el estilo de HOOD, para activar y desactivar mods, abrir sus ajustes y abrir la carpeta.
- **Mods clásicos:** los mods que traen su propio `override.cfg` también funcionan: se meten en `mods\` y el loader los coloca y los arranca.
- **Mod Guard:** protección contra mods maliciosos. Ningún otro lo tiene.
- **Extras:** modo seguro si el juego se colgó cargando mods y título de ventana sin "(DEBUG)".
- **Avisos de actualización:** tras actualizar el loader o un mod, al abrir el juego sale una ventana "Novedades" con lo que cambió, los mods actualizados (versión vieja → nueva) y los mods nuevos. Sin internet: solo compara con las versiones de la última vez.
- **Traductor automático (opcional, apagado por defecto):** actívalo en la ventana MODS y los textos de mods sin traducción a tu idioma se traducen con Google Translate. Lo que ya está en tu idioma se deja igual, los nombres y lo que parezca código no se envían nunca, los `%s`/`%d` se conservan y cada texto se traduce una sola vez (queda en caché). Solo se envían textos de mods, nunca tus datos.

### Mod Guard: protección contra mods con virus

Al arrancar, cada mod se revisa **antes** de montar su paquete, aplicar sus parches o cargar cualquiera de sus scripts. Así ni siquiera se ejecuta el código que corre nada más cargar un script.

**Qué detecta:** mods que traen programas (`.exe`, `.dll`, `.bat`, `.ps1`…, o un `.exe` renombrado a `.png`), que ejecutan programas o abren enlaces, que usan internet, que tocan archivos fuera de los datos del juego, que esconden código (como `"exe" + "cute"` o texto hecho con códigos de caracteres), que intentan cambiar el arranque del juego o los ajustes del loader, o que cargan paquetes `.pck` que no se pueden revisar. También revisa el código de los parches de `mod.json`, los mods en `.zip` (sin montarlos) y los scripts compilados `.gdc`.

**Qué pasa:**
- **OK:** el mod no usa nada peligroso y carga normal.
- **PARADO:** no se ejecuta. La ventana MODS dice qué podría hacer, en qué archivo y línea, y si lo avisaba en su `mod.json`. Puedes **PERMITIRLO** (con dos pulsaciones, bajo tu riesgo).
- **BLOQUEADO:** trae programas o código nativo y no se carga nunca.

**El permiso va atado al contenido exacto** (SHA-256): si el mod cambia, se vuelve a parar hasta que lo permitas otra vez. Si otra herramienta metió scripts en `override.cfg`, el loader te avisa, porque esos scripts no pasan por Mod Guard. El loader solo se conecta a internet si activas el **traductor automático** (apagado por defecto), y entonces solo envía textos de mods a Google Translate.

> Mod Guard es un filtro fuerte, no una garantía: instala solo mods de gente de confianza.

**Probado** con mods falsos inofensivos que imitaban virus: código que se ejecuta nada más cargar el script, una llamada escondida, un `.exe` falso, un programa disfrazado de `.png`, un parche malicioso, red dentro de un `.zip` y un `.pck`. Ninguno llegó a ejecutarse.

### Crear mods

Mira la estructura de arriba ([Making mods](#making-mods)) y la guía completa en [MODDING.md](MODDING.md). Si tu mod necesita algo que Mod Guard marca, decláralo en `"permissions"` de `mod.json`. El jugador tendrá que permitirlo igualmente, pero verá que lo avisaste.

### Multijugador

El co-op de HOOD lo aloja un jugador y los mods corren en cada PC. El loader lo mantiene todo en orden:

- **Comprobación al entrar:** cuando alguien se une, su loader y el del host comparan listas, versiones y contenido. Los dos ven qué falta, qué sobra y qué es distinto, y también se detecta a quien entra sin el loader.
- **Avisar o bloquear:** por defecto el host recibe un aviso. En la ventana MODS puede cambiarlo a **bloquear**, y entonces los jugadores con mods distintos salen de la partida.
- **`hood.net` para los mods:** mensajes entre jugadores (`send_to_host`, `broadcast`, `send_to`, `on`) y valores que comparte el host (`share`, `shared`, `on_shared`), que también reciben los que entran más tarde. No dispara Mod Guard.
- **Chat de voz:** mantén V para hablar con los demás (mira [Chat de voz](#chat-de-voz-cooperativo)).
- **Mods solo locales:** un mod que solo cambia tu pantalla puede poner `"multiplayer": "local"` en su `mod.json` y no cuenta en la comparación.

Probado con dos copias de HOOD en el mismo PC (host y cliente por `127.0.0.1`).

### Traducciones

El loader y los mods de ejemplo están en los 12 idiomas de HOOD y cambian con el idioma del juego. Para traducir tu mod: escribe los textos en inglés, muéstralos con `hood.t("...")` y añade `lang/<idioma>.json` (`ru es zh_CN zh_TW pt_BR ja ko de fr it tr`) con el texto en inglés como clave. Guías para desarrolladores de mods en 12 idiomas: [hood_modloader/guides](hood_modloader/guides/es.md).

### Código abierto

Todo el código del loader está aquí, en GDScript sin compilar: no hay nada que construir. Copia `override.cfg`, `hood_modloader` y `mods` al lado de `HOOD.exe`, edítalos ahí y reinicia HOOD. La estructura está explicada en [Open source](#open-source-project-layout-and-contributing). Se aceptan contribuciones: traducciones, funciones nuevas de la API, arreglos de parches tras una actualización de HOOD y reglas de Mod Guard. Nunca subas archivos de HOOD ni código descompilado.

**Licencia:** el código es [MIT](LICENSE). El logo y la canción de la pantalla de inicio no entran en esa licencia.

Créditos: HOOD Mod Loader por **JuCyCaaT**. Música de la pantalla de inicio: "JET SET!" de XmegaLxl. HOOD es de AOZ; esto es un proyecto de fans no oficial.
