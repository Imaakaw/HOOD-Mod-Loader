# Changelog

## 0.9.10 = v0.9-Arcane-Workshop
- **Two mods doing the same thing no longer break the game: the loader warns and avoids it.**
  - Patches: one mod's changes to a game script go in all together or not at all. When a mod's change can't apply
    because another mod already changed that code, NONE of its changes to that script are applied (a half-patched
    mod is what crashed games), and both mods get a warning naming each other.
  - A script that two mods break together: from the next start only those mods' changes to it are turned off (the
    loader's own patches stay); before, every change to that script was dropped.
  - The same id registered by two mods (item, phone app, quest, dealer car, job): the later one wins and both are told
    which replaces which.
  - Warnings in yellow on each mod's card in the MODS window and as "CONFLICT" in the log.
- **HOOD 0.14.36 and its own mod loader, side by side.** The game now ships a mod loader (official mod format and
  Steam Workshop) under the same autoload name. It now runs INSIDE ours: the game's MODS button, its Workshop
  (browse, subscribe, publish) and its mod check work as in the vanilla game, and everything this loader adds keeps
  working. Rule: a mod.json with `"mod_api"` is an official mod (the game's MODS window turns it on); without it
  (this loader's mods, classic, .zip, Godot Mod Loader, replacement mods) this loader runs it, and the game's window
  shows it as "Runs with HOOD Mod Loader (F10)" so it is never started twice. One MODS button (the game's), with a
  "HOOD MOD LOADER ›" button at its top that opens ours (also F10).
- Official mods turned on / off in the game's MODS window apply right away too (no "Restart to apply"; only a new
  version of an already loaded mod still needs one). This loader's mods are listed in its own window only.
- HOOD 0.14.36: the `printer_net` patches are gone, the game itself now syncs printers only while printing and shows
  "+$" only within 20 m. The no-Steam server patch also covers the new Workshop script. Dedicated server pack rebuilt
  for 0.14.36 (a 0.14.36 player joined).
- Mods on the dedicated server without restarting: every 3 s the server looks at its mods folder (new = start,
  changed = restart, removed = stop; mods that patch game scripts wait for a server restart) and sends the new list to
  players online, who download and load / stop the same mods without restarting. Joining: a download of mods that can
  start in place no longer restarts the game.
- **Server administration** (`server_admin.gd`, replaces the F8 password panel):
  - Groups by player account: `setgroup "Name" admin|mod|none` in the server console. admin = everything, mod =
    kick, heal, announce. Saved in the server's `user://hood_mods/server_groups.json`.
  - **F9 admin panel** in game: players list (target), money, items and weapons with search (mods included), vehicles
    from the dealer list (mods included) spawned next to the player, heal, kick, announcement, hour, save, command line.
    Every action is checked again on the server against the sender's group and logged with their name.
  - Commands shared by the server console window (stdin), the web panel and the F9 panel: help, players, status, mods,
    groups, setgroup, kick, heal, announce, money, give, car, items, cars, restart/stop/start <mod>, refresh (new
    mods without restarting), time, save, shutdown. They reuse the game's own dev actions (DevTools._execute).
  - Security: the game's cheat menu (on in debug builds, which the server is) answered ANY player's money/item
    requests; it is turned off on the dedicated server.
  - **txAdmin-style local web page** (`HOOD_Server_Panel.html` + `server_control.js`): start / restart / stop, live
    console with command line (the server writes `hood_server.log`), players with group, +$1000, heal, kick, mods with
    restart / stop / start / find new, announcement, hour, save. The server writes `hood_server.status.json` every 2 s
    and runs lines from `hood_server.commands`.
  - Tested: the server started from the page, 10+ commands from the web, a client joined, got admin from the web,
    gave itself $5000, a pistol and a sedan from F9, was set to mod and was refused money; restart from the page.
  - The F9 panel is in the 11 languages (19 new strings) and builds itself again when the player changes language.
    Its lists and the server's replies are not auto-translated (item ids and player names stay as they are).
- **Mods turn on and off without restarting.** ENABLE / DISABLE in MODS applies at once (built on hot reload): the mod
  starts (Mod Guard first) or stops and forgets what it registered, the list redraws and a toast confirms it. Still
  "Restart HOOD to apply", with the reason, for mods that act before the game's scripts compile (their own script
  patches, `.pck` packs, replacement files, classic and Godot Mod Loader mods), for a mod another loaded mod needs,
  and for non-local mods during an online game (every PC must keep the same mods). Items a mod added stay in the
  item list until the next start (inventories may hold them). New strings in the 11 languages.
  Tested in game: drug_effects off -> on -> off -> on through the API and through the MODS button, 1 handler each time.
- **Developer console + hot reload** (`dev_console.gd`), for modders:
  - Key under Esc (º / ` / ²): the loader's and the game's log live (an engine `Logger`, so script errors show in red
    with the mod file and line), commands `help`, `mods`, `reload [mod]`, `dev on|off`, `clear`, and any expression
    (`hood.items.give("pistol", 1)`, `player.global_position`...) with `hood`, `player`, `loader`, `world`, `tree`.
    History with Up/Down; the game stops reading movement while it is open (UIManager cinematic).
  - Hot reload (`dev on`, `mods/HOOD_DEV` or `--hood-dev`): every second the files of loaded mods are checked; a saved
    change stops the mod (`_mod_unload()`, the node is freed), Mod Guard scans it again, its scripts are reloaded in
    place, and it starts again. `hood.forget_mod()` drops what it registered (menu buttons, HUD parts, windows, world
    content, phone/quest/net/effects callbacks) and frees its tracked nodes, so nothing is doubled. A mod that fails to
    compile comes back by itself once fixed.
  - New `hood.track(node, mod_id)`: a node your mod made elsewhere goes away with it on reload. Menu buttons, HUD
    parts and world content are tracked automatically; HUD parts added while playing show at once.
  - Tested in game: v1 -> v2 -> a version with a type error (the engine reports it at main.gd:3; the console now keeps that location) -> v3 with the game open, always 1
    net handler, 1 on_use handler and 1 menu button; console commands and expressions; 80 s stable after.
- **`hood.effects`: drug, alcohol and hit effects for mods** (`api/effects.gd`):
  - `screen(kind, seconds, strength, player)`: `wobble`, `colors`, `double` (double vision), `tunnel`, `blur`. A
    full-screen shader over the world (CanvasLayer 40), fading in 1.5 s and out 3 s, stackable. Only the affected
    player sees it; the server sends it to that player's PC.
  - `hallucinate("clones", seconds, player)`: see-through, drifting copies of the people within 25 m, only on that
    player's screen.
  - `collapse(player, seconds)`: the game's own ragdoll (`apply_prop_knock`, server side, every PC sees it) plus a
    convulsion: single limbs twitch (small impulses per physical bone; a whole-body push launched it into the sky).
    A player's PC may only ask the server to collapse itself.
  - `on_use(item_id | "*", func(player, item_id))`: server side, when someone eats, drinks or smokes an item (new
    optional core patch `item_used` on `_server_consume_item` and `_begin_smoke`). `clear()`, `player_of(peer_id)`.
  - Example mod **`mods/drug_effects`** (off by default): Blunt (smoke), Lean (drink, 1 in 3 you pass out) and
    Strange Pill (always ends convulsing on the floor); F8 asks the host for one of each. Tested in game (solo):
    4 screen effects + 8-9 clones active, ragdoll + convulsion on the ground, back up after 12 s, 0 script errors.
- **Steam Workshop:** mods in `steamapps/workshop/content/5165390/<id>/` are found and loaded like `HOOD\mods\`
  ones (same Mod Guard, same MODS window). Ready for the game's native Workshop.
- **Dedicated server without Steam** (`HOOD_Server_Slim`, `server_console.exe`): the official Godot 4.7.2 build with
  only the files a server needs; `no_steam` patches; LAN discovery (UDP 27099), UPnP port opening, console that no
  longer freezes when clicked (QuickEdit off), max 32 players, public server list (`api/servers`).
- **Joining:** loading screen with the real steps, `fast_join` (character ~2x sooner), and **mandatory automatic mod
  download** from the server (48 KB chunks, SHA-256 per file, old files set aside, game restarts and rejoins alone).
- **`mods/identity`**: name, nationality and height once per world, ID card (F6, SHOW), fly-over of the city while
  you create it.

## 0.9.9
- **SERVERS browser** (main menu, right under PLAY; `server_browser.gd`): tabs ALL / RECENT / FAVORITES, a search
  box (type an IP:port and press Enter to join it), FILTER (all / not full / with players), SORT (players / name)
  and one dark row per server: coloured emblem, name and message, tags (HOOD and loader version), players x/y
  (green with room, red when full) and a favourite star. Click selects, double-click joins; the last 12 servers joined
  are kept in RECENT. Public servers come from the self-hosted directory (DIRECTORY button), favourites from
  `user://hood_mods/servers.json`. Translated into 12 languages.
- **Main menu fits its screen.** The menu is drawn on the in-game monitor (360 px tall); with SERVERS and MODS it
  needed 410 px and PLAY was cut off. The loader now takes back only the overflow (gaps between rows, then 3 px per
  row); the text size is never changed.
- Mod Guard also holds code files with an invalid or UTF-16 encoding (a way to hide code from the scanner).
- **Almost any mod works, made for this loader or not.** Drop it in `HOOD\mods\` exactly as downloaded:
  - **.zip as downloaded** (any layout, e.g. GitHub's "Download ZIP"): unpacked once to `user://hood_mods/unpacked/`
    and handled like a folder. Mod Guard checks the zip first; a zip with programs inside is never unpacked.
  - **Download folders and packs:** `mod.json` is found up to 3 levels down; one pack may hold several mods.
  - **Godot Mod Loader mods** (`manifest.json` + `mod_main.gd`): placed at `res://mods-unpacked/<id>/`, started before
    the game's autoloads; stand-ins for `ModLoaderMod`, `ModLoaderLog`, `ModLoaderConfig`, `ModLoaderUtils` and the
    old `ModLoader` API (script extensions, translations, scene edits, config defaults). Not supported: v7 hooks.
  - **Replacement mods:** files at the game's own paths (textures, sounds, .glb/.fbx models, fonts, scenes, scripts,
    JSON...) go in an overlay pack mounted over `HOOD.pck`; raw files are converted like the Godot editor would
    import them (no editor needed). Rebuilt only when something changes.
  - **override.cfg mods:** `[autoload_prepend]` scripts start before the game's own, `[input]` bindings and other
    settings are applied, and files that replace game files go in the overlay instead of next to `HOOD.exe`.
  - Folders with only `.pck` packs (Mod Guard asks first).
  - Mod names and ids drop version numbers and GitHub's `-main`, so updating a mod keeps its id and your choices.
- **Dedicated ENet server mode:** `HOOD_Server.bat` starts HOOD headless with an isolated, reserved save slot. Normal game launches are unchanged.
- **Self-hosted public server list:** dedicated servers send authenticated heartbeats to a small Node.js directory; SERVERS lists them and joins directly over UDP. Saved addresses and direct IP joining remain available.
- **Show FPS:** a new switch in the game's own SETTINGS, under VSync (with its description on hover). Shows the frame
  rate in the top-right corner, coloured by speed. Off by default; remembered. Translated into 12 languages.
- **Freeze what you can't see** (game SETTINGS, under Show FPS): people, cars and the game's physical props
  (doors, storage, trash bags...) out of view pause right where they are (scripts, animation and physics) and carry
  on when you can see them again; they stay drawn, with their shadows. People and cars only ever vanish after
  30 seconds in a row behind a structure (line of sight from the camera) and are back the moment they aren't. The
  street within 35 m of you always stays alive; 3 s grace before pausing; people and cars that just appeared keep
  moving for 15 s; never police/chases/missions/gangs; never
  the game's systems (only NPCs, cars and props). In co-op it looks through every player's eyes before pausing
  anything. Starts 15 s after the world is ready. About +18% FPS in our test (HOOD 0.14.33, 1280x720, OpenGL).
- **PSX shadows** (on by default): the sun's shadow map at a quarter of the game's size (512-1024 px) with hard
  edges, re-applied after every change of the game's Shadows setting. About +15% FPS.
- **Fix for the game's cut-off shadows** (always on): the sun's shadows stopped at 25-45 m with a visible line
  that moved with you. Now 1.5x the reach (67 m on HIGH), shadow splits blended and a long fade at the end.
  No measurable FPS cost (2x cost 18%, so 1.5x it is).
- **Lower detail far away** (on by default): level of detail for people and props ONLY. Their meshes switch to
  their simplified versions sooner (per-object `lod_bias` 0.15 on skinned meshes and the game's `prop_culled` group;
  about 220 people and 4,600 prop meshes), and far NPCs animate at 20 / 12 fps past 12 / 24 m instead of the game's
  30 / 20 (core patch "far_detail" makes npc.gd's ANIM_* constants static vars). Buildings, streets, crowd density,
  traffic and draw distance stay exactly as the game has them. No clear FPS change on our test PC (few props ship
  LOD levels).
- **Upscaling (FSR)** (game SETTINGS, buttons OFF / QUALITY / BALANCED / PERFORMANCE, off by default): AMD FSR 2 on
  Vulkan / DirectX 12 (Forward+), FSR 1 on Mobile, bilinear on OpenGL. On an integrated AMD GPU at 720p it cost
  15-18% FPS, so it is for dedicated cards at high resolutions. DLSS and frame generation don't exist in Godot.
- **Pedestrians appear where nobody is looking** (core patch "ped_spawn" on pedestrian_path.gd): the spawn slot is
  picked out of every player's view and at least 10 m from you; while every slot of a path can be seen, its next
  pedestrian waits until someone looks away (free during the first 10 s of a session). Crowd size unchanged
  (tested: 0 spawns in view, 103 -> 105 NPCs over 40 s).
- **Idle objects tick less** (core patch "idle_throttle"): empty storage volumes and sleeping physics props run their
  physics check 1 frame in 4 (spread by instance); anything held, tracked or awake runs every frame. +2-4% FPS.
- **Fewer stutters** (walking and turning for 60 s: 96 -> 23 frames over 30 ms, worst 155 -> 50 ms): "Freeze what
  you can't see" now changes at most 4 people/cars per frame (waking first) and only pauses objects' own scripts (no
  more taking them out of the physics world); character models and NPC/vehicle scenes are preloaded on a background
  thread when a game starts (45 files, ~5 s).
- **Shadows and draw distance are set by the loader**: shadows LOW (with PSX shadows and the reach fix) and draw
  distance ULTRA, every start; the game's two rows are hidden from its SETTINGS. Same FPS as HIGH shadows + 220 m
  (-1%), with 320 m of city drawn.
- **Shorter fade into the game** (core patch "fast_fade" on boot.gd): 0.28 s hold + 1.45 s fade -> 0.35 s.
- **Living streets** (living_streets.gd, runs on the host):
  - Pedestrians hurry out of the way: a car faster than 4 m/s that would reach someone within 1.8 s makes them run
    (the game's running pace, 4.6 m/s) along their own route (sidewalk, crosswalk) for 1.8 s, then walk on at their
    own pace; standing on their route, they set off along it. No panic, nobody leaves their route. Works for traffic
    and players' cars. Pedestrians walking in a group don't hurry. In co-op the other players see them hurry with the
    walking animation (the pace isn't synced).
  - Traffic brakes for people (core patch "traffic_hold" on vehicle.gd): the game's own look-ahead only counted a
    person within 2.2 m of the car's centre, right at the bumper, so cars often didn't stop. Now a traffic car with a
    pedestrian or a player on foot in its stopping distance (speed^2 / 12 + 5 m, 1.6 m either side) brakes, and stays
    stopped 2 s after the way is clear, then drives on. Tested: never hit, stops ~3-4 m before the person.
  - Crashed traffic recovers (core patch "traffic_unstick" on vehicle.gd): the game reset its "stuck" timer while
    anything was in front of the car, so a car that hit another car stayed there forever. Now a car that is waiting,
    pressed against something (< 2.5 m from its centre; a queue stops at ~3 m) and turned > ~70 degrees from its
    route, or inside another car (< 1 m), backs up and retries every 4 s; after 10 s it is put back on its lane, only
    when neither the car nor that spot can be seen and nobody is within 12 m (was: nobody within 30 m). Cars waiting
    in a queue or a turn wait as before.
  - Roads that turn (dead ends linked): the game links a road's end to roads starting within 10 m, but never for the
    oncoming lanes it generates for two-way streets, so cars on them drove straight into the wall at the end and were
    teleported back to the road's start. Dead ends now also link to roads starting within 14 m that don't turn back
    (7 roads in the city); the rest are map edges.
  - Far traffic (core patch "traffic_view"): past 63 m the game stops driving a car and slides it onto its guide point
    (20 m/s, through anything), and at a dead end jumps it back to the road's start. The game never drew cars that
    far, but the loader's draw distance (ULTRA, 84 m for cars) does, so they were seen racing and teleporting. Now cars
    slide only past the distance they're drawn at, the jump to a road's start waits until neither end can be seen,
    new cars appear out of every player's view (like pedestrians), and "Freeze what you can't see" leaves sliding
    cars alone (paused, their guide point ran ahead and they jumped when they woke).
  - More people and cars around you: pedestrian density one step above the game's setting (HIGH 3 -> 4), traffic up
    to 14 cars (8), a new car every 1.4 s (2.2 s), +1 car on the roads that already have traffic (6; roads the game
    keeps at 0 are links and dead ends). Cars still only appear where the game's own check finds no other vehicle
    within 7.5 m. Tested: 90 -> 184 NPCs after 2 minutes; this costs FPS (about 41 -> 31 on our test PC as the crowd
    grows).
- **Less multiplayer lag from busy bases** (net_relief.gd; core patches "printer_net", "pot_net", "pump_net",
  "sprinkler_fx"): the game sent a full reliable update to every player each time ONE money printer made $1, each time
  a sprinkler topped up a pot (every 3 s per pot) and each time a pump's tank moved 1%, and every PC built the "+$"
  pop-ups and spray effects of every printer and sprinkler on the map. Reliable messages are delivered in order, so
  dozens of printers delayed everything else. Now: printer racks send their state at most every 4 s while printing,
  pots their water at most every 5 s, pumps their tank at most every 2 s (at once when it runs dry or is refilled),
  always the newest state; collecting, mounting, harvesting... still go out at once. "+$" pop-ups and spray effects
  only play for players within 30 m. Tested with two copies of HOOD: a client 50 m away built 0 pop-ups instead of
  48; a full A/B with printers running is still to do.
- **Fix: "Freeze what you can't see" no longer stops production.** It paused the scripts of props out of view,
  so on the host money printers stopped printing and plants stopped growing while nobody looked. Printers, grow
  pots / drying racks / packaging, kitchen, crafting, casino, billiards, ATMs, dropped items, dumpsters and
  irrigation now always keep running.
- **Voice chat for co-op** (voice_chat.gd, game SETTINGS "Voice chat (hold V to talk)", on by default): hold V to
  talk; the others hear you from your character's head, quieter with distance (gone past 45 m), and see a
  microphone over your head while you talk (same size on screen at any distance, hidden by walls); you see sound
  waves in the bottom-left corner while you talk (icons in `hood_modloader/voice/`, their white background made
  transparent once and cached in `user://hood_cache/`). Uses Steam's voice (GodotSteam: the microphone chosen in Steam, noise cut, compressed, a few
  KB/s) over the game's own connection (LAN or Steam). Packets go through the host, which forwards them only to
  players whose loader announces voice chat ("voice" in the loader handshake). V isn't used by the game; it does
  nothing while typing in a text field or when the window isn't focused.
- **Reshape Arms** (a loose `hood_mods/reshape_arms` mod without a manifest) is recognised and its `mod_main.gd`
  starts after the game's autoloads.
- Mod Guard: `"/root/..."` (Godot node paths) is no longer taken for a system folder; a mod's own `override.cfg` is not
  scanned (Godot never uses it from there); `.pck` files inside a folder need the player's OK.
- Tested in game: Hood-Gib-Mod (GitHub zip), a Godot Mod Loader mod with a script extension, texture / sound / model /
  JSON / scene replacements, an `override.cfg` with `[autoload_prepend]` and `[input]`, a nested zip, a zip with a
  disguised program (blocked), and WAF Core + WAF Vanilla.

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
