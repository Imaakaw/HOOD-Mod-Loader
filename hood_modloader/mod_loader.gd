extends Node
## HOOD Mod Loader - core.
## Runs as the FIRST autoload ([autoload_prepend] in override.cfg, next to HOOD.exe).
##   Early phase (_init, before any game script is loaded): finds mods, mounts their .pck/.zip,
##   patches game scripts (core patches + mods' "patches").
##   Late phase (late_init, called by the HoodModLoaderLate autoload after all game autoloads):
##   creates the `hood` API and runs every mod's _mod_init(hood, mod).
## Engine-only until late_init: this file must not name any game class or autoload, or the game
## script would be compiled before it is patched.
##
## Mods:        anything in <HOOD>/mods/ as it was downloaded (folder or .zip): HOOD Mod Loader mods
##              (mod.json + main.gd), .pck packs, classic override.cfg mods, Godot Mod Loader mods,
##              replacement mods (files at the game's own paths) and extra-file folders. See compat/universal.gd.
## Kill switch: launch option --no-mods, or a file named DISABLE_MODS in mods/
## Dev flags:   files in mods/ named HOOD_DUMP_SOURCES (write readable game scripts to
##              %APPDATA%/Godot/app_userdata/HOOD/hood_cache/decompiled) and HOOD_SELFTEST.

const VERSION := "0.9.10"   # numeric: update notices, caches and the multiplayer mod check compare it
## Public name until v1.0 (ROADMAP.md): "v0.9-<CODENAME>". Only shown to players; VERSION keeps counting inside.
const CODENAME := "Arcane-Workshop"


## What players see: "v0.9-Arcane-Workshop" (or "v0.9.10" without a codename).
static func display_version() -> String:
	if CODENAME == "":
		return "v" + VERSION
	return "v%s.%s-%s" % [VERSION.get_slice(".", 0), VERSION.get_slice(".", 1), CODENAME]
const MANIFEST := "mod.json"
const TAG := "[ModLoader] "
const Patcher := preload("res://hood_modloader/script_patcher.gd")
const CorePatches := preload("res://hood_modloader/core_patches.gd")
const Gdc := preload("res://hood_modloader/gdc_source.gd")
const ModGuard := preload("res://hood_modloader/security/mod_guard.gd")
const Classic := preload("res://hood_modloader/classic_mods.gd")
const Universal := preload("res://hood_modloader/compat/universal.gd")
const Overlay := preload("res://hood_modloader/compat/overlay.gd")
const GmlBridge := preload("res://hood_modloader/compat/gml/bridge.gd")
const CACHE := "user://hood_cache"
const BOOT_MARKER := CACHE + "/boot_marker"
const DISABLED_PATCHES := CACHE + "/disabled_patches.json"
const MOD_STATES := "user://hood_mods/mod_states.json"
## Mods the player allowed despite Mod Guard findings: {id: {hash, perms, approved_at}}.
const TRUST := "user://hood_mods/trust.json"
const OUR_AUTOLOADS := ["HoodModLoader", "HoodModLoaderLate"]
## Versions seen at the last start (loader + every mod), to tell the player what was updated.
const SEEN_VERSIONS := "user://hood_mods/seen_versions.json"
const WHATS_NEW := "res://hood_modloader/whatsnew.json"

signal mods_loaded(loaded: Array)

var game_dir := ""
## Every discovered mod (manifest + "_state", "_dir", "_source").
var mods: Array[Dictionary] = []
## Mod entry-script instances by id.
var instances := {}
## Core features whose patches applied: phone, quests, conditions, vehicles, jobs, world.
var features := {}
var patched_scripts: PackedStringArray = []
var patch_failures: Array = []
var patch_applied: Array = []   # [{script, mod, desc}] of this start
## mod id -> [text]: clashes with other mods (same code patched, same id registered...). Shown in the MODS window.
var conflicts := {}
var loader_safe_mode := false
## HOOD 0.14.36+ has its own mod loader (official mod format + Steam Workshop) at this same autoload name. It runs INSIDE
## this node: the game asks this node (list, fingerprint, Workshop...) and gets the native loader's answers. Mods with
## "mod_api" in mod.json are the game's; the rest (ours, classic, .zip, Godot Mod Loader...) are this loader's.
const NATIVE := "res://scripts/autoload/mod_loader.gd"
var native: Node = null
signal mods_changed
var mods_off := false
## The API object handed to mods (created in late_init). Untyped on purpose (dynamic members).
var hood = null
## Multiplayer: mod check between players + messages for mods (net_sync.gd, created in late_init).
var net = null
## Optional auto-translation of mod texts (autotranslate.gd, off by default).
var autotr = null

## FPS counter (fps_counter.gd), switched from the game's own SETTINGS ("Show FPS").
var fps = null
## "Freeze what you can't see" (perf_freeze.gd), switched from the game's own SETTINGS.
var freeze = null
## PSX shadows: low-res, hard-edged sun shadows (psx_shadows.gd), switched from the game's own SETTINGS.
var psx = null
## "Lower detail far away": LOD for people and props + far NPC animation rate (far_detail.gd), from the game's SETTINGS.
var far = null
## Upscaling (FSR 2 on Vulkan / DirectX 12), switched from the game's own SETTINGS (upscaling.gd).
var upscale = null
## Background preload of character models and NPC/vehicle scenes when a game starts (preload_assets.gd).
var preloader = null
## Pedestrians dodge cars, more pedestrians and traffic around the players (living_streets.gd, host only).
var streets = null
## Proximity voice chat for co-op, hold V (voice_chat.gd, Steam voice), switched from the game's own SETTINGS.
var voice = null
## Multiplayer relief for printers, grow pots, pumps and sprinklers (net_relief.gd; core patches *_net, sprinkler_fx).
var relief = null
## SERVERS window in the main menu, under PLAY (server_browser.gd).
var servers = null
## Automatic mod download from the server (mod_download.gd): sends on the server, receives on players.
var downloads = null
## Explicit headless dedicated-server startup and heartbeat client (server_mode.gd).
var server_mode = null
## Developer console (key under Esc) + hot reload of mods (dev_console.gd). Also on the dedicated server (restart <mod>).
var console = null
## Dedicated server groups, commands and the F9 admin panel (server_admin.gd).
var admin = null
var _world_ready_at := 0
## Core patch "idle_throttle": empty storage and sleeping props run their physics check 1 frame in 4.
var idle_throttle := true
## Cache key of the overlay pack (replacement and Godot Mod Loader mods' files), "" if none.
var overlay_key := ""

var _late_done := false
var _update_report := {}
## Translations from mods' lang/<locale>.json (and the loader's own): {locale: {english text: translated}}.
var _i18n := {}
var _translations: Array = []
var _log_file: FileAccess
var _overlay: CanvasLayer
var _overlay_label: Label
var _overlay_full := false


func _init() -> void:
	_init_ours()
	_start_native()


func _start_native() -> void:
	if not ResourceLoader.exists(NATIVE):
		return   # HOOD before 0.14.36
	var script := load(NATIVE) as GDScript
	if script == null or not script.can_instantiate():
		log_error("the game's own mod loader did not compile; its MODS window and the Workshop are off")
		return
	Engine.set_meta(&"hood_loader", self)   # its first scan runs before the HoodModLoader global exists: it finds us here
	native = script.new()   # its _init scans and mounts the official mods, like when it is the autoload
	native.name = "GameModLoader"
	add_child(native)
	native.connect(&"mods_changed", func() -> void: mods_changed.emit())
	log_info("the game's own mod loader runs inside this one (official mods and Steam Workshop)")


func _init_ours() -> void:
	game_dir = OS.get_executable_path().get_base_dir()
	DirAccess.make_dir_recursive_absolute(CACHE)
	_open_log()
	log_info("HOOD Mod Loader %s (%s) | Godot %s | HOOD %s | %s" % [display_version(), VERSION, Engine.get_version_info().string,
		ProjectSettings.get_setting("application/config/version", "?"), game_dir])
	if _mods_disabled():
		mods_off = true
		log_info("mods disabled (--no-mods or mods/DISABLE_MODS present)")
		return
	if FileAccess.file_exists(BOOT_MARKER):
		loader_safe_mode = true
		DirAccess.remove_absolute(BOOT_MARKER)
		log_error("the previous start stopped while loading. SAFE MODE for this start: no script patches, no mod code. "
			+ "Check this log, fix or remove the mod, and restart.")
	else:
		_write_text(BOOT_MARKER, "booting")
	_discover()
	if loader_safe_mode:
		if not ClassDB.class_exists(&"Steam"):
			_patch_scripts("no_steam")   # a server / PC without Steam: the game's scripts don't compile without it
		return
	var t0 := Time.get_ticks_msec()
	_mount_mod_packs()
	_patch_scripts()
	_start_early()
	log_info("early phase done in %d ms" % (Time.get_ticks_msec() - t0))


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if native != null:   # it first scanned while this node was still being built: now it can see which mods are ours
		native.call_deferred(&"refresh", false)


## Called by the HoodModLoaderLate autoload once every game autoload is ready.
func late_init() -> void:
	if _late_done:
		return
	_late_done = true
	_plain_window_title()
	_plain_window_title.call_deferred()
	if not mods_off:
		_verify_patches()
		if not loader_safe_mode:
			_lock_quality()
			load_translations(game_dir.path_join("hood_modloader"), "loader")
			# translations are plain text: load them for every mod that isn't blocked, so the MODS window
			# shows names and descriptions in the player's language even for mods that are off
			for m in mods:
				if String(m.get("_dir", "")) != "" and String(m.get("_guard_state", "ok")) != "blocked":
					load_translations(String(m["_dir"]), String(m["id"]))
			_compute_updates()
			fps = load("res://hood_modloader/fps_counter.gd").new()
			fps.loader = self
			add_child(fps)
			freeze = load("res://hood_modloader/perf_freeze.gd").new()
			freeze.loader = self
			add_child(freeze)
			psx = load("res://hood_modloader/psx_shadows.gd").new()
			psx.loader = self
			add_child(psx)
			far = load("res://hood_modloader/far_detail.gd").new()
			far.loader = self
			add_child(far)
			upscale = load("res://hood_modloader/upscaling.gd").new()
			upscale.loader = self
			add_child(upscale)
			preloader = load("res://hood_modloader/preload_assets.gd").new()
			preloader.loader = self
			add_child(preloader)
			streets = load("res://hood_modloader/living_streets.gd").new()
			streets.loader = self
			add_child(streets)
			relief = load("res://hood_modloader/net_relief.gd").new()
			relief.loader = self
			add_child(relief)
			voice = load("res://hood_modloader/voice_chat.gd").new()
			voice.loader = self
			add_child(voice)
			if not voice.available():
				log_info("voice chat: Steam voice not available (Steam not running?), off")
			autotr =load("res://hood_modloader/autotranslate.gd").new()
			autotr.loader = self
			add_child(autotr)
			net = load("res://hood_modloader/net_sync.gd").new()
			net.name = "HoodNet"
			net.loader = self
			add_child(net)
			hood = load("res://hood_modloader/api/hood.gd").new(self)
			add_child(hood)
			server_mode = load("res://hood_modloader/server_mode.gd").new(self)
			server_mode.name = "HoodDedicatedServer"
			add_child(server_mode)
			admin = load("res://hood_modloader/server_admin.gd").new(self, server_mode)   # same node path on server and players
			add_child(admin)
			if net != null:
				downloads = load("res://hood_modloader/mod_download.gd").new(self)
				downloads.name = "HoodModDownload"
				add_child(downloads)
			if server_mode.launch_requested() and not has_feature("dedicated_server"):
				log_error("dedicated server requested, but the BOOT patch is unavailable; refusing a silent headless start")
				get_tree().quit(2)
			if not server_mode.launch_requested():
				servers = load("res://hood_modloader/server_browser.gd").new(self)
				var join_screen = load("res://hood_modloader/join_screen.gd").new(self)
				join_screen.name = "HoodJoinScreen"
				add_child(join_screen)
			hood.world_ready.connect(freeze.on_world_ready)
			hood.world_ready.connect(psx.apply, CONNECT_DEFERRED)
			hood.world_ready.connect(far.apply, CONNECT_DEFERRED)
			hood.world_ready.connect(upscale.apply, CONNECT_DEFERRED)
			hood.world_ready.connect(preloader.start, CONNECT_DEFERRED)
			hood.world_ready.connect(streets.on_world_ready, CONNECT_DEFERRED)
			for m in _sorted(mods):
				_init_mod(m)
		_dev_tools()
		if hood != null:
			console = load("res://hood_modloader/dev_console.gd").new(self)
			add_child(console)
			if server_mode.launch_requested():   # the local web panel shows this log
				console.log_to(server_mode._server_files_dir.path_join("hood_server.log"))
		for a in foreign_autoloads():
			log_error("Mod Guard: override.cfg also runs a script that is NOT checked by the loader: " + a)
		log_info("%d mod(s) loaded of %d found | fingerprint %s | features %s" % [
			get_loaded_mods().size(), mods.size(), get_fingerprint(), _feature_text()])
	DirAccess.remove_absolute(BOOT_MARKER)
	_build_overlay()
	mods_loaded.emit(get_loaded_mods())


## HOOD ships with Godot's debug template, which titles the window "HOOD (DEBUG)". Show just the name.
func _plain_window_title() -> void:
	if DisplayServer.get_name() == "headless":
		return
	DisplayServer.window_set_title(str(ProjectSettings.get_setting("application/config/name", "HOOD")))


## Called by the BOOT patch. Normal launches keep the game's original menu flow.
func start_dedicated_server() -> bool:
	return server_mode != null and server_mode.start_if_requested()


# ======================================================================== public API (also on `hood`)

func log_info(msg: String, mod_id := "") -> void:
	_write(("[%s] " % mod_id if mod_id != "" else "") + msg, false)


func log_error(msg: String, mod_id := "") -> void:
	_write(("[%s] " % mod_id if mod_id != "" else "") + msg, true)


func get_autoload(autoload_name: String) -> Node:
	return get_tree().root.get_node_or_null(NodePath(autoload_name)) if is_inside_tree() else null


func get_loaded_mods() -> Array:
	return mods.filter(func(m: Dictionary) -> bool: return m.get("_state") == "loaded")


func is_mod_loaded(mod_id: String) -> bool:
	return _state_of(mod_id) == "loaded"


## Two mods doing the same thing: noted for the MODS window and the log (nothing is stopped by this).
func add_conflict(mod_id: String, text: String) -> void:
	if mod_id == "" or mod_id == "core":
		return
	var rows: Array = conflicts.get_or_add(mod_id, [])
	if not text in rows:
		rows.append(text)
		log_error("CONFLICT: " + text, mod_id)


func has_feature(feature: String) -> bool:
	return bool(features.get(feature, false))


## Script extension (Godot Mod Loader style): `child_script_path` extends "res://game/script.gd" and
## overrides methods (call super() to keep the original). Affects objects created afterwards.
func extend_script(child_script_path: String, mod_id := "") -> bool:
	var child := load(child_script_path) as Script
	if child == null:
		log_error("extend_script: cannot load " + child_script_path, mod_id)
		return false
	var parent := child.get_base_script()
	if parent == null or parent.resource_path == "":
		log_error("extend_script: %s does not extend a game script by path" % child_script_path, mod_id)
		return false
	var parent_path := parent.resource_path   # take_over_path() clears it on the parent
	child.take_over_path(parent_path)
	log_info("hooked %s <- %s" % [parent_path, child_script_path], mod_id)
	return true


func mount_pack(pack_path: String, mod_id := "") -> bool:
	var ok := ProjectSettings.load_resource_pack(pack_path, true)
	if ok:
		log_info("mounted " + pack_path, mod_id)
	else:
		log_error("failed to mount " + pack_path, mod_id)
	return ok


## Readable source of any game script (rebuilt from your own HOOD.pck).
func game_source(script_path: String) -> String:
	var r := Gdc.decompile(script_path)
	return r["source"] if r["ok"] else ""


func get_fingerprint() -> String:
	var parts: PackedStringArray = []
	for m in get_loaded_mods():
		parts.append("%s@%s" % [m.get("id"), m.get("version", "0")])
	if parts.is_empty():
		return "vanilla"
	parts.sort()
	return ",".join(parts).sha256_text().substr(0, 12)


# ======================================================================== hooks called by patched game code

## Core patch "item_used" (player.gd _server_consume_item, on the server, after the game accepted it): mods hear it
## through hood.effects.on_use(item_id, callback).
func item_used(player: Node, item_id: StringName) -> void:
	if hood != null and hood.effects != null:
		hood.effects.item_used(player, item_id)


func phone_app_pressed(phone: Object, id: StringName) -> bool:
	return hood != null and hood.phone._app_pressed(phone, id)


func phone_set_page(phone: Object, id: StringName) -> void:
	if hood != null:
		hood.phone._set_page(phone, id)


func phone_built(phone: Object, root: Control) -> void:
	if hood != null:
		hood.phone._built(phone, root)


func phone_back(phone: Object) -> bool:
	return hood != null and hood.phone._back(phone)


func has_condition(cond: Dictionary) -> bool:
	return hood != null and hood.quests._has_condition(cond)


func check_condition(cond: Dictionary, tree: SceneTree) -> bool:
	return hood != null and hood.quests._check(cond, tree)


func condition_progress(cond: Dictionary, tree: SceneTree) -> Vector2i:
	return hood.quests._progress(cond, tree) if hood != null else Vector2i.ZERO


func extra_gun_views(player: Node) -> Array:
	return hood.weapons._views_for(player) if hood != null else []


## Called by the game's settings block (core patch "settings_fps"): adds "Show FPS" right under VSync,
## styled like the game's own checkboxes, with its own description on hover.
## Shadows and draw distance are the loader's: shadows LOW (with PSX shadows and the reach fix on top) and draw
## distance ULTRA. Set at every start; the game's two rows are hidden from its SETTINGS.
const LOCKED_SHADOWS := 1          # ShadowQuality.LOW
const LOCKED_VIEW := 320.0         # GameConfig.VIEW_DISTANCES ULTRA


func _lock_quality() -> void:
	var cfg := get_node_or_null(^"/root/GameConfig")
	if cfg == null:
		return
	if int(cfg.get("shadows")) != LOCKED_SHADOWS:
		cfg.set("shadows", LOCKED_SHADOWS)
	if not is_equal_approx(float(cfg.get("view_distance")), LOCKED_VIEW):
		cfg.set("view_distance", LOCKED_VIEW)
	log_info("quality locked: shadows LOW, draw distance ULTRA")


func settings_fps_row(block: Node) -> void:
	for row_name in ["ShadowsRow", "ViewDistRow"]:
		var row := block.find_child(row_name, true, false) as Control
		if row != null:
			row.visible = false
	if fps == null:
		return
	var vsync := block.get("vsync_check") as CheckBox
	if vsync == null:
		log_error("settings: VSync checkbox not found, Show FPS not added")
		return
	var check := vsync.duplicate(0) as CheckBox
	check.name = "HoodFpsCheck"
	check.unique_name_in_owner = false
	check.text = "Show FPS"
	check.set_pressed_no_signal(bool(fps.enabled))
	check.toggled.connect(func(on: bool) -> void: fps.set_enabled(on))
	vsync.add_sibling(check)
	if block.has_method(&"_hook_hover"):
		block.call(&"_hook_hover", check, tr_text("Show FPS"),
			tr_text("Shows the frame rate (frames per second) in the top-right corner of the screen. Added by HOOD Mod Loader."))
	if freeze == null:
		return
	var fz := vsync.duplicate(0) as CheckBox
	fz.name = "HoodFreezeCheck"
	fz.unique_name_in_owner = false
	fz.text = "Freeze what you can't see"
	fz.set_pressed_no_signal(bool(freeze.enabled))
	fz.toggled.connect(func(on: bool) -> void: freeze.set_enabled(on))
	check.add_sibling(fz)
	if block.has_method(&"_hook_hover"):
		block.call(&"_hook_hover", fz, tr_text("Freeze what you can't see"),
			tr_text("People, cars and objects out of view pause right where they are and carry on when you can see them "
				+ "again. People and cars only vanish after 30 seconds in a row behind a building. Helps a lot on weak "
				+ "computers. Works in co-op too. Added by HOOD Mod Loader."))
	if psx == null:
		return
	var ps := vsync.duplicate(0) as CheckBox
	ps.name = "HoodPsxShadowsCheck"
	ps.unique_name_in_owner = false
	ps.text = "PSX shadows"
	ps.set_pressed_no_signal(bool(psx.enabled))
	ps.toggled.connect(func(on: bool) -> void: psx.set_enabled(on))
	fz.add_sibling(ps)
	if block.has_method(&"_hook_hover"):
		block.call(&"_hook_hover", ps, tr_text("PSX shadows"),
			tr_text("Low-resolution, hard-edged shadows that match the game's PSX look and are lighter to draw. "
				+ "The Shadows setting still decides how far they reach. Added by HOOD Mod Loader."))
	if far == null:
		return
	var fd := vsync.duplicate(0) as CheckBox
	fd.name = "HoodFarDetailCheck"
	fd.unique_name_in_owner = false
	fd.text = "Lower detail far away"
	fd.set_pressed_no_signal(bool(far.enabled))
	fd.toggled.connect(func(on: bool) -> void: far.set_enabled(on))
	ps.add_sibling(fd)
	if block.has_method(&"_hook_hover"):
		block.call(&"_hook_hover", fd, tr_text("Lower detail far away"),
			tr_text("Far people and props switch to simpler models sooner, and far people animate at fewer frames "
				+ "per second, PSX style. Buildings, crowds, traffic and draw distance stay as the game has them. "
				+ "Added by HOOD Mod Loader."))
	if voice != null:
		var vc := vsync.duplicate(0) as CheckBox
		vc.name = "HoodVoiceCheck"
		vc.unique_name_in_owner = false
		vc.text = "Voice chat (hold V to talk)"
		vc.set_pressed_no_signal(bool(voice.enabled))
		vc.toggled.connect(func(on: bool) -> void: voice.set_enabled(on))
		fd.add_sibling(vc)
		if block.has_method(&"_hook_hover"):
			block.call(&"_hook_hover", vc, tr_text("Voice chat (hold V to talk)"),
				tr_text("In co-op, hold V to talk. Other players hear you from your character, quieter the farther "
					+ "away they are. Uses Steam's voice and the microphone chosen in Steam. Only players with HOOD Mod "
					+ "Loader hear it. Added by HOOD Mod Loader."))
	if upscale == null:
		return
	# a row of buttons styled like the game's own (its SettingRows helper, loaded here: late phase only)
	var rows = load("res://scripts/ui/setting_rows.gd")
	var row: HBoxContainer = rows.row(tr_text("Upscaling (FSR)"), "HoodUpscaleRow")
	var box := HBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(box)
	var labels := []
	for l in upscale.LABELS:
		labels.append(tr_text(l))
	var held := {}   # lambdas capture locals by value: the buttons go in a dictionary they can see
	held["b"] = rows.presets(box, labels, "Upscale_", func(i: int) -> void:
		upscale.set_level(i)
		rows.light(held["b"], upscale.level))
	rows.light(held["b"], upscale.level)
	fd.add_sibling(row)
	if block.has_method(&"_hook_hover"):
		block.call(&"_hook_hover", row, tr_text("Upscaling (FSR)"),
			tr_text("Renders the 3D scene at a lower resolution and rebuilds it with AMD FSR 2. Helps on dedicated "
				+ "graphics cards at high resolutions; on integrated graphics it can cost FPS. Needs Vulkan or "
				+ "DirectX 12 (Graphics API); on OpenGL it is simple scaling. Added by HOOD Mod Loader."))


## Core patch "ped_spawn" (pedestrian_path.gd next_offset): pedestrians appear where nobody is looking. Picks one
## of the path's spawn slots that is out of every player's view and not right next to the local player.
## -1 = let the game pick as usual (no camera yet, or every slot can be seen).
func ped_spawn_offset(path: Node) -> float:
	if not path.is_inside_tree():
		return -1.0
	var cam := path.get_viewport().get_camera_3d()
	var span := float(path.call("length"))
	if cam == null or span < 0.05:
		return -1.0
	var views := _player_views(cam)
	var slots := maxi(int(path.call("target_count")), 1)
	var first := randi() % slots
	for k in slots:
		var off := (float((first + k) % slots) + 0.37) / float(slots) * span
		var at: Vector3 = path.call("sample_offset", off)
		if at.distance_to(cam.global_position) >= 10.0 and not _in_views(views, at):
			return off
	return -1.0


## Every player's eye as [position, forward, cos(half view angle)]: the local camera (its FOV + a margin) and each
## other player's head (85 degrees either side).
func _player_views(cam: Camera3D) -> Array:
	var views: Array = [[cam.global_position, -cam.global_transform.basis.z, cos(deg_to_rad(cam.fov * 0.9 + 20.0))]]
	for pl in get_tree().get_nodes_in_group(&"player"):
		var eye := (pl as Node).get_node_or_null(^"CameraPivot/Head") as Node3D
		if eye == null and pl is Node3D:
			eye = pl
		if eye != null and eye.global_position.distance_to(cam.global_position) > 1.0:
			views.append([eye.global_position, -eye.global_transform.basis.z, cos(deg_to_rad(85.0))])
	return views


static func _in_views(views: Array, at: Vector3) -> bool:
	for v in views:
		var d: float = (at - v[0]).length()
		if d < 6.0 or (v[1] as Vector3).dot((at - v[0]) / maxf(d, 0.001)) > float(v[2]):
			return true
	return false


## Core patches "traffic_unstick" / "traffic_view" (vehicle.gd): could any player see `at`? A stuck car is only put
## back on its lane, and a car at a road's end only jumps to its start, while nobody can. The game draws the world
## in a SubViewport, so the camera is looked up from `node`; no camera = treat as seen.
func point_seen(node: Node3D, at: Vector3) -> bool:
	var cam := node.get_viewport().get_camera_3d()
	return cam == null or _in_views(_player_views(cam), at)


## Core patch "traffic_view" (mavs_traffic_path.gd next_offset): a new car only appears out of every player's view and
## at least 10 m from the camera. Free for the first seconds of a session, so the streets aren't empty at the start.
func traffic_slot_free(path: Node3D, off: float) -> bool:
	if Time.get_ticks_msec() - _world_ready_at < 10000:
		return true
	var cam := path.get_viewport().get_camera_3d()
	if cam == null:
		return true
	var at: Vector3 = path.call("sample_offset", off)
	return at.distance_to(cam.global_position) >= 10.0 and not _in_views(_player_views(cam), at)


## Core patch "ped_spawn" (pedestrian_path.gd wants_spawn): while every spawn slot of a path can be seen, its next
## pedestrian waits until someone looks away (it then appears where nobody is looking). Free for the first seconds
## of a session, so the streets aren't empty when the game starts.
func ped_spawn_allowed(path: Node) -> bool:
	if Time.get_ticks_msec() - _world_ready_at < 10000:
		return true
	if not path.is_inside_tree() or path.get_viewport().get_camera_3d() == null:
		return true
	return ped_spawn_offset(path) >= 0.0


func world_ready(world: Node) -> void:
	_world_ready_at = Time.get_ticks_msec()
	if hood != null:
		hood.world._on_world_ready(world)


## Loader splash after the game's intro ("HOOD MOD LOADER BY JuCyCaaT"). Off with mods/NO_SPLASH or --no-splash.
func splash_wanted() -> bool:
	var args := OS.get_cmdline_args() + OS.get_cmdline_user_args()
	return not args.has("--no-splash") and not FileAccess.file_exists(game_dir.path_join("mods/NO_SPLASH")) \
		and FileAccess.file_exists("res://hood_modloader/splash/splash.gd")


## Called by the patched BootIntro._finish: plays the splash, then `done` lets the intro hand over.
func play_splash(intro: Node, done: Callable) -> void:
	var script := load("res://hood_modloader/splash/splash.gd") as GDScript
	if script == null or not script.can_instantiate() or intro.get_parent() == null:
		log_error("splash could not start; skipped")
		done.call_deferred()
		return
	var splash: Node = script.new()
	splash.name = "HoodModLoaderSplash"
	splash.connect(&"finished", func() -> void: done.call(), CONNECT_ONE_SHOT)
	intro.get_parent().add_child(splash)
	log_info("splash playing")


# ======================================================================== update notices

## What changed since the last start: {"loader_from", "loader_to", "notes", "mods_updated", "mods_new"}, or {}.
func update_report() -> Dictionary:
	return _update_report


## Remembers the current versions, so the same update is only announced once.
func mark_versions_seen() -> void:
	var seen_mods := {}
	for m in mods:
		if not String(m["id"]).begins_with("_"):
			seen_mods[String(m["id"])] = String(m.get("version", "?"))
	DirAccess.make_dir_recursive_absolute(SEEN_VERSIONS.get_base_dir())
	_write_text(SEEN_VERSIONS, JSON.stringify({"loader": VERSION, "mods": seen_mods}, "	"))


func _compute_updates() -> void:
	var seen: Dictionary = _read_json(SEEN_VERSIONS, {})
	var report := {"loader_from": "", "loader_to": VERSION, "notes": [], "mods_updated": [], "mods_new": []}
	var prev := String(seen.get("loader", ""))
	var changed := prev != VERSION
	if changed:
		report["loader_from"] = prev
		report["notes"] = _notes_since(prev)
	if seen.has("mods"):
		var before: Dictionary = seen["mods"]
		for m in mods:
			var id := String(m["id"])
			if id.begins_with("_"):
				continue
			var now := String(m.get("version", "?"))
			var title := String(m.get("name", id))
			if not before.has(id):
				report["mods_new"].append("%s %s" % [title, now])
			elif String(before[id]) != now:
				report["mods_updated"].append("%s %s → %s" % [title, before[id], now])
	if changed or not report["mods_updated"].is_empty() or not report["mods_new"].is_empty():
		_update_report = report
		log_info("update notice: loader %s -> %s, %d mod(s) updated, %d new" % [prev if prev != "" else "(first start)",
			VERSION, report["mods_updated"].size(), report["mods_new"].size()])
	elif not FileAccess.file_exists(SEEN_VERSIONS):
		mark_versions_seen()


## Notes of every version after `prev` up to this one, newest first, in the player's language.
func _notes_since(prev: String) -> Array:
	var all = JSON.parse_string(FileAccess.get_file_as_string(WHATS_NEW))
	if not all is Dictionary:
		return []
	var versions: Array = all.keys()
	versions.sort_custom(func(a, b) -> bool: return _version_after(String(a), String(b)))
	var locale := TranslationServer.get_locale()
	var out := []
	for v in versions:
		if _version_after(String(v), VERSION):
			continue
		if prev != "" and not _version_after(String(v), prev):
			break
		var by_lang: Dictionary = all[v]
		var lines = by_lang.get(locale, by_lang.get(locale.get_slice("_", 0), by_lang.get("en", [])))
		for line in lines:
			out.append("%s: %s" % [v, line])
		if prev == "":
			break   # first start: only this version's notes
	return out


static func _version_after(a: String, b: String) -> bool:
	var pa := a.split(".")
	var pb := b.split(".")
	for i in maxi(pa.size(), pb.size()):
		var x := int(pa[i]) if i < pa.size() else 0
		var y := int(pb[i]) if i < pb.size() else 0
		if x != y:
			return x > y
	return false


# ======================================================================== translations

## Registers <dir>/lang/<locale>.json ({"English text": "translation"}) with the game's own translation
## system, so mod texts follow the language picked in HOOD's settings. Missing texts stay in English.
func load_translations(dir: String, owner_id := "") -> int:
	var lang_dir := dir.path_join("lang")
	var d := DirAccess.open(lang_dir)
	if d == null:
		return 0
	var count := 0
	for f in d.get_files():
		if f.get_extension().to_lower() != "json":
			continue
		var data = JSON.parse_string(FileAccess.get_file_as_string(lang_dir.path_join(f)))
		if not data is Dictionary:
			log_error("lang/%s is not a JSON object" % f, owner_id)
			continue
		var locale := f.get_basename()
		var t := Translation.new()
		t.locale = locale
		var table: Dictionary = _i18n.get_or_add(locale, {})
		for k in data:
			if k is String and data[k] is String and not String(k).begins_with("_") and String(data[k]) != "":
				t.add_message(k, data[k])
				table[k] = data[k]
		TranslationServer.add_translation(t)
		_translations.append(t)
		count += 1
	if count > 0:
		_game_translations_last()
		log_info("%d language(s) loaded" % count, owner_id)
	return count


## Text in the player's language: mods' and loader's own translations first, then the game's.
func tr_text(text: String, game_fallback := true) -> String:
	var locale := TranslationServer.get_locale()
	for key in [locale, locale.get_slice("_", 0)]:
		var table: Dictionary = _i18n.get(key, {})
		if table.has(text):
			return String(table[text])
	if game_fallback:
		var from_game := String(TranslationServer.translate(text))
		if from_game != text:
			return from_game
	# nothing anywhere: the optional auto-translator (cached, or queued for next time)
	return autotr.lookup(text) if autotr != null else text


## The game's translator also guesses partial matches for text it doesn't know; put it after the mods'
## exact translations so those win.
func _game_translations_last() -> void:
	var loc = load("res://scripts/core/loc.gd")
	var wrappers = loc.get("_wrappers") if loc != null else null
	if not wrappers is Array:
		return
	for t in wrappers:
		if t is Translation:
			TranslationServer.remove_translation(t)
			TranslationServer.add_translation(t)


# ======================================================================== Mod Guard (security)

## Is this mod allowed to load? "ok" mods yes; "ask" mods only with the player's permission for this
## exact content; "blocked" mods never.
func _guard_allows(mod_id: String, scan: Dictionary) -> bool:
	match String(scan.get("verdict", "ok")):
		"ok":
			return true
		"ask":
			var t: Dictionary = _read_json(TRUST, {}).get(mod_id, {})
			return String(t.get("hash", "")) != "" and String(t.get("hash", "")) == String(scan.get("hash", "?"))
	return false


## Decides the mod's guard state, keeps unsafe mods from running (no patches, no code) and logs why.
func _apply_guard(m: Dictionary) -> void:
	var scan: Dictionary = m.get("_guard", {})
	var id := String(m["id"])
	var verdict := String(scan.get("verdict", "ok"))
	var lines := PackedStringArray()
	for f in scan.get("findings", []):
		lines.append("%s: %s:%d %s" % [f["perm"], f["file"], int(f["line"]), f["text"]])
	if verdict == "ok":
		m["_guard_state"] = "ok"
		return
	if verdict == "ask" and _guard_allows(id, scan):
		m["_guard_state"] = "approved"
		log_info("Mod Guard: allowed by the player (%s): %s" % [", ".join(PackedStringArray(scan["perms"])), "; ".join(lines)], id)
		return
	m["_guard_state"] = "blocked" if verdict == "blocked" else "needs_approval"
	m["enabled"] = false
	if verdict == "blocked":
		m["_guard_stop"] = "blocked by Mod Guard: it ships executable files"
	else:
		m["_guard_stop"] = "waiting for your permission (Mod Guard)"
	log_error("Mod Guard: %s NOT loaded (%s): %s" % [id, m["_guard_stop"], "; ".join(lines)], id)


## Player's OK for a mod Mod Guard stopped (MODS window). Tied to the mod's exact content.
func approve_mod(mod_id: String) -> bool:
	for m in mods:
		if String(m["id"]) == mod_id:
			var scan: Dictionary = m.get("_guard", {})
			if String(scan.get("verdict", "")) != "ask" or String(scan.get("hash", "")) == "":
				return false
			var trust: Dictionary = _read_json(TRUST, {})
			trust[mod_id] = {"hash": scan["hash"], "perms": scan.get("perms", []), "approved_at": int(Time.get_unix_time_from_system())}
			DirAccess.make_dir_recursive_absolute(TRUST.get_base_dir())
			_write_text(TRUST, JSON.stringify(trust, "\t"))
			set_mod_enabled(mod_id, true)
			log_info("Mod Guard: the player allowed %s (%s)" % [mod_id, ", ".join(PackedStringArray(scan.get("perms", [])))], mod_id)
			return true
	return false


func revoke_mod(mod_id: String) -> void:
	var trust: Dictionary = _read_json(TRUST, {})
	if trust.erase(mod_id):
		_write_text(TRUST, JSON.stringify(trust, "\t"))
		log_info("Mod Guard: permission removed for " + mod_id, mod_id)


## Scripts other programs registered in override.cfg: they run outside the loader, with no checks.
func foreign_autoloads() -> PackedStringArray:
	var out := PackedStringArray()
	var cfg := ConfigFile.new()
	if cfg.load(game_dir.path_join("override.cfg")) != OK:
		return out
	for section in ["autoload", "autoload_prepend"]:
		if not cfg.has_section(section):
			continue
		for key in cfg.get_section_keys(section):
			if not key in OUR_AUTOLOADS:
				out.append("%s = %s" % [key, str(cfg.get_value(section, key)).trim_prefix("*")])
	return out


# ======================================================================== early phase

func _mods_disabled() -> bool:
	var args := OS.get_cmdline_args() + OS.get_cmdline_user_args()
	return args.has("--no-mods") or FileAccess.file_exists(game_dir.path_join("mods/DISABLE_MODS"))


func _discover() -> void:
	var found: Array[Dictionary] = []
	var unpacked_in_use := {}
	for root in [game_dir.path_join("mods"), "user://mods"]:
		var dir := DirAccess.open(root)
		if dir == null:
			continue
		var files := Array(dir.get_files())
		files.sort()
		for f: String in files:
			var ext := f.get_extension().to_lower()
			if not ext in ["pck", "zip"]:
				continue
			var pack_path: String = root.path_join(f)
			if ext == "pck":
				_discover_pack(pack_path, f, f.get_basename(), found)
				continue
			var pack_name := Universal.zip_pack_name(pack_path)
			if pack_name != "":
				_discover_pack(pack_path, f, pack_name, found)   # a HOOD Mod Loader pack: mounted as it is
			else:
				# any other zip: a mod as it was downloaded. Unpacked once, then looked at like a folder.
				unpacked_in_use[Universal.unpacked_name(pack_path)] = true
				_discover_zip(pack_path, f, found)
		var dirs := Array(dir.get_directories())
		dirs.sort()
		for d: String in dirs:
			var mod_dir: String = root.path_join(d)
			if _discover_packed(mod_dir, found):
				continue
			if _discover_dir(mod_dir, d, mod_dir, found) == 0:
				log_info("folder mods/%s: nothing the loader can use inside, ignored" % d)
	_discover_workshop(found)
	Universal.clean_unpacked(unpacked_in_use)
	var seen := {}
	for m in found:
		if int(m.get("mod_api", 0)) >= 1 and ResourceLoader.exists(NATIVE):
			log_info("%s: official HOOD mod (mod_api): the game's MODS window runs it" % m["id"])
			continue
		if seen.has(m["id"]):
			log_error("duplicate mod id '%s' at %s, ignored" % [m["id"], m["_source"]])
			continue
		seen[m["id"]] = true
		mods.append(m)
	# the player's choice (MODS window) wins over "enabled" in mod.json
	var states: Dictionary = _read_json(MOD_STATES, {})
	var names := PackedStringArray()
	for m in mods:
		if states.has(m["id"]):
			m["enabled"] = bool(states[m["id"]])
		_apply_guard(m)
		names.append(String(m["id"]) + ("" if bool(m.get("enabled", true)) else " (off)"))
	log_info("found %d mod(s): %s" % [mods.size(), ", ".join(names)])
	# classic mods: their files go next to HOOD.exe while they are on (and leave when they are off)
	Classic.sync(game_dir, mods, log_info, log_error)


## A HOOD Mod Loader .pck/.zip pack: checked by Mod Guard BEFORE mounting (mounting makes its scripts loadable).
## Steam Workshop items the player is subscribed to: <library>\steamapps\workshop\content\5165390\<item id>\ (the
## same Steam library as the game). Whatever form a mod has there, it goes through the same detection, Mod Guard and
## server download as any other; each is tagged "_workshop" (its item id). A copy in HOOD\mods wins (same id).
func _discover_workshop(found: Array[Dictionary]) -> void:
	var root := game_dir.path_join("../../workshop/content/5165390").simplify_path()
	if not DirAccess.dir_exists_absolute(root):
		return
	var items := Array(DirAccess.get_directories_at(root))
	items.sort()
	var n := 0
	for item: String in items:
		var before := found.size()
		if not _discover_packed(root.path_join(item), found):
			_discover_dir(root.path_join(item), item, root.path_join(item), found)
		for i in range(before, found.size()):
			found[i]["_workshop"] = item
			n += 1
	if n > 0:
		log_info("workshop: %d mod(s) from %d subscribed item(s)" % [n, items.size()])


## The game's Workshop layout: a folder with a mod.json and the whole mod inside one .zip/.pck (mods/<id>/...).
## The pack is used as it is (mounted, like a loose HOOD Mod Loader pack); the outer mod.json is only its label.
func _discover_packed(dir: String, found: Array[Dictionary]) -> bool:
	if not FileAccess.file_exists(dir.path_join(MANIFEST)):
		return false
	var outer := _read_manifest(dir.path_join(MANIFEST))
	var entry := String(outer.get("entry", ""))
	if outer.is_empty() or (entry != "" and FileAccess.file_exists(dir.path_join(entry))):
		return false   # a normal folder mod
	for f in DirAccess.get_files_at(dir):
		var ext := f.get_extension().to_lower()
		if ext != "zip" and ext != "pck":
			continue
		var pack_name := Universal.zip_pack_name(dir.path_join(f)) if ext == "zip" else String(outer["id"])
		if pack_name != "":
			_discover_pack(dir.path_join(f), f, pack_name, found)
			return true
	return false


func _discover_pack(pack_path: String, f: String, pack_name: String, found: Array[Dictionary]) -> void:
	var is_zip := f.get_extension().to_lower() == "zip"
	var pre: Dictionary = ModGuard.zip_manifest(pack_path) if is_zip else {}
	var declared: Array = pre.get("permissions", []) if pre.get("permissions") is Array else []
	var scan: Dictionary = ModGuard.scan_zip(pack_path, declared) if is_zip else ModGuard.scan_pck(pack_path, declared)
	var pack_id := String(pre.get("id", pack_name))
	if not _guard_allows(pack_id, scan):
		var held := pre.duplicate()
		held.merge({"id": pack_id, "name": pre.get("name", f), "version": pre.get("version", "?"), "entry": ""})
		held["_dir"] = ""
		held["_source"] = pack_path
		held["_guard"] = scan
		found.append(held)
		return
	if not mount_pack(pack_path):
		return
	var m := _read_manifest("res://mods/%s/%s" % [pack_name, MANIFEST])
	if m.is_empty():
		m = {"id": pack_name, "name": f, "version": "?", "entry": ""}
	m["_dir"] = "res://mods/%s" % pack_name
	m["_source"] = pack_path
	m["_guard"] = scan
	found.append(m)


## A zip as downloaded: Mod Guard checks it first (a zip with programs inside is never unpacked), then it is
## unpacked to user://hood_mods/unpacked/ and looked at like a folder.
func _discover_zip(zip_path: String, f: String, found: Array[Dictionary]) -> void:
	var held := {}
	var check := func() -> bool:
		var scan: Dictionary = ModGuard.scan_zip(zip_path, [])
		if String(scan.get("verdict", "")) != "blocked":
			return true
		var title := Classic.clean_name(f.get_basename())
		held.merge({"id": Classic._slug(title), "name": title, "version": "?", "entry": "", "_dir": "",
			"_source": zip_path, "_guard": scan})
		return false
	var dir := Universal.unpack(zip_path, check, log_error)
	if dir == "":
		if not held.is_empty():
			found.append(held)
		return
	if _discover_dir(dir, f.get_basename(), zip_path, found) == 0:
		log_error("%s: nothing the loader can use was found inside" % f)


## Every mod a folder holds (see compat/universal.gd), checked by Mod Guard. Returns how many.
func _discover_dir(mod_dir: String, folder: String, source: String, found: Array[Dictionary]) -> int:
	var list := Universal.detect(mod_dir, folder, game_dir, log_error)
	for m: Dictionary in list:
		m["_source"] = source
		var declared: Array = m.get("permissions", []) if m.get("permissions") is Array else []
		m["_guard"] = ModGuard.scan_dir(String(m.get("_scan_dir", m["_dir"])), declared)
		m.erase("_scan_dir")
		found.append(m)
	return list.size()


## Early phase: mounts the .pck packs inside mod folders, applies classic mods' override.cfg settings and
## builds/mounts the overlay pack (replacement mods' and Godot Mod Loader mods' files over res://).
func _mount_mod_packs() -> void:
	var entries: Array = []
	for m in _sorted(mods):
		if not bool(m.get("enabled", true)) or m.has("_guard_stop"):
			continue
		var id := String(m["id"])
		for p in m.get("_packs", []):
			mount_pack(String(p), id)
		if m.has("_classic"):
			Classic.apply_settings(m, log_info, log_error)
		if m.has("_replace"):
			var r: Dictionary = m["_replace"]
			entries.append({"mod": id, "root": r["root"], "prefix": r.get("prefix", ""), "files": r["files"]})
		if m.has("_gml"):
			var files: Array = []
			for rel in Universal.walk(String(m["_dir"])):
				if not rel.get_extension().to_lower() in Universal.DOC_EXT:
					files.append(rel)
			entries.append({"mod": id, "root": m["_dir"], "prefix": String(m["_gml"]["res"]).trim_prefix("res://") + "/",
				"files": files, "gml": true})
	if entries.is_empty():
		return
	var ov := Overlay.new()
	ov.log_info = log_info
	ov.log_error = log_error
	var pck := _game_pck()
	overlay_key = ov.build_and_mount(entries, "%s|%d:%d" % [VERSION, FileAccess.get_modified_time(pck), _file_size(pck)])


## The game's pack: HOOD.pck, or server.pck next to a dedicated server's engine (server.exe).
func _game_pck() -> String:
	var own := OS.get_executable_path().get_basename() + ".pck"
	return own if FileAccess.file_exists(own) else game_dir.path_join("HOOD.pck")


## Early phase, after the patches: starts what must run before the game's own autoloads, as it would without
## the loader: Godot Mod Loader mods (their mod_main.gd) and classic mods' [autoload_prepend] scripts.
func _start_early() -> void:
	GmlBridge.core = self
	for m in mods:
		if m.has("_gml"):
			GmlBridge.mods[String(m["id"])] = m
	for m in _sorted(mods):
		if not bool(m.get("enabled", true)) or m.has("_guard_stop"):
			continue
		if m.has("_gml"):
			_start_gml(m)
		elif m.has("_classic"):
			_start_classic(m, true)


func _start_gml(m: Dictionary) -> void:
	var id := String(m["id"])
	for dep in m.get("dependencies", []):
		if _state_of(dep) != "loaded":
			m["_state"] = "error: dependency '%s' not loaded" % dep
			log_error(m["_state"], id)
			return
	var path := String(m["_gml"]["res"]).path_join("mod_main.gd")
	var script := load(path) as GDScript
	if script == null or not script.can_instantiate():
		m["_state"] = "error: cannot compile " + path
		log_error(m["_state"] + " (the GDScript error is just above in godot.log)", id)
		return
	m["_state"] = "loaded"
	var inst: Object = script.new()
	if inst is Node:
		(inst as Node).name = id.validate_node_name()
		add_child(inst)
	instances[id] = inst
	log_info("loaded Godot Mod Loader mod %s v%s by %s" % [m.get("name", id), m.get("version", "?"), m.get("author", "?")], id)


## Turns a mod on/off for the next start (saved per player, overrides "enabled" in mod.json).
## Saves the choice and, when the mod allows it, applies it right now (no restart). Returns "" when applied now,
## otherwise why it waits for the next start (or why it failed to start).
## force: the dedicated server's own command (start/stop <mod>): applied even with players online.
func set_mod_enabled(mod_id: String, on: bool, force := false) -> String:
	var states: Dictionary = _read_json(MOD_STATES, {})
	states[mod_id] = on
	_write_text(MOD_STATES, JSON.stringify(states, "\t"))
	var m := {}
	for x in mods:
		if x["id"] == mod_id:
			m = x
	var why := _needs_restart(m, on, force)
	if why != "":
		log_info("%s for the next start (%s)" % ["enabled" if on else "disabled", why], mod_id)
		return why
	m["enabled"] = on
	if on:
		var st: String = console.reload_mod(mod_id)
		log_info("enabled now: " + st, mod_id)
		return "" if st == "loaded" else st
	console.stop_mod(mod_id)
	m["_state"] = "disabled"
	log_info("disabled now", mod_id)
	return ""


## Why a mod can't be switched while the game runs ("" = it can). Patches, packs, replacement files, classic and
## Godot Mod Loader mods act before the game's scripts compile; in an online game every PC must keep the same mods.
func _needs_restart(m: Dictionary, on: bool, force := false) -> String:
	if m.is_empty() or console == null:
		return "restart"
	if m.has("_classic") or m.has("_gml"):
		return "classic mod"
	if String(m.get("entry", "main.gd")) == "" or m.has("_replace"):
		return "replaces game files"
	if not _mod_patches(m).is_empty():
		return "patches game scripts"
	var d := DirAccess.open(String(m.get("_dir", "")))
	if d == null:
		return "restart"
	for f in d.get_files():
		if f.get_extension().to_lower() == "pck":
			return "has a .pck pack"
	# solo play is a session without peers too: only other players connected force a restart
	if not force and not get_tree().get_multiplayer().get_peers().is_empty() and String(m.get("multiplayer", "")) != "local":
		return "online game"
	if not on:
		for other in mods:
			if other.get("_state") == "loaded" and m["id"] in other.get("dependencies", []):
				return "%s needs it" % other.get("name", other["id"])
	return ""


## Looks in the mods folders again and adds the mods that weren't there at start (not started: start <mod>).
func refresh_mods() -> PackedStringArray:
	var old := mods.duplicate()
	var known := {}
	for m in old:
		known[m["id"]] = true
	mods.clear()
	_discover()
	var fresh := mods.duplicate()
	mods = old
	var added := PackedStringArray()
	for m in fresh:
		if not known.has(m["id"]):
			m["_state"] = "disabled" if not bool(m.get("enabled", true)) else "not started"
			mods.append(m)
			added.append(m["id"])
			if String(m.get("_dir", "")) != "":
				load_translations(String(m["_dir"]), String(m["id"]))
	return added


# ------------------------------------------------------------------ the game's own loader, through this node

func is_hood_loader() -> bool:
	return native != null


## Native rows this loader runs instead (no "mod_api"): the game's MODS window must not start them too.
func owns_mod(row: Dictionary) -> bool:
	if int(row.get("mod_api", 0)) >= 1:
		return false
	var id := String(row.get("id", ""))
	return mods.any(func(m: Dictionary) -> bool: return m["id"] == id)


func _get(property: StringName) -> Variant:
	if native != null and property in [&"safe_mode", &"crashed_mods", &"scan_cut", &"workshop", &"extra_sources"]:
		return native.get(property)
	return null


## The game's MODS window lists official mods only: this loader's mods are in its own window (button at the top, F10).
func list():
	if native == null:
		return []
	return (native.call(&"list") as Array).filter(func(row: Dictionary) -> bool: return not owns_mod(row))


func mod(id: String):
	return native.call(&"mod", id) if native != null else {}


func mod_info(row: Dictionary):
	return native.call(&"mod_info", row) if native != null else {}


func fingerprint():
	return native.call(&"fingerprint") if native != null else ""


func workshop_ids():
	return native.call(&"workshop_ids") if native != null else ""


func enabled_gameplay_mods():
	return native.call(&"enabled_gameplay_mods") if native != null else []


func needs_restart():
	return native.call(&"needs_restart") if native != null else false


func needs_consent(id: String):
	return native.call(&"needs_consent", id) if native != null else false


func grant_consent(id: String) -> void:
	if native != null:
		native.call(&"grant_consent", id)


## The game's MODS window: saved like the game does, then applied right away (no "Restart to apply").
func set_enabled(id: String, on: bool):
	if native == null or not bool(native.call(&"set_enabled", id, on)):
		return false
	_native_live(id, on)
	return true


## An official mod on / off while the game runs: mounted and started, or stopped. Its files stay mounted until the next
## start (harmless); a new version of an already mounted mod still needs a restart (the game's own bar says so).
func _native_live(id: String, on: bool) -> void:
	var row: Dictionary = native.call(&"_row", id)
	if row.is_empty():
		return
	var boot: PackedStringArray = native.get(&"_boot_enabled")
	if on:
		if not bool(row["mounted"]) and not bool(native.call(&"_mount", row)):
			log_error("official mod %s: could not mount it now (%s)" % [id, row.get("error", "")])
			return
		if not bool(row["loaded"]):
			native.call(&"_init_entry", row)
		for f in row.get("files", PackedStringArray()):   # items / recipes it adds: the item list reads them again
			if String(f).begins_with("resources/items/") or String(f).begins_with("resources/recipes/"):
				if ItemDB.has_method(&"reload"):
					ItemDB.reload()
				break
		if not boot.has(id):
			boot.append(id)
	else:
		var node = row.get("node")
		if node is Node and is_instance_valid(node):
			if node.has_method(&"_mod_unload"):
				node.call(&"_mod_unload")
			node.queue_free()
		row["node"] = null
		row["loaded"] = false
		var at := boot.find(id)
		if at >= 0:
			boot.remove_at(at)
	native.set(&"_boot_enabled", boot)
	log_info("official mod %s %s now, no restart" % [id, "started" if on else "stopped"])


func move(id: String, delta: int):
	return native.call(&"move", id, delta) if native != null else false


func open_settings(id: String, box: VBoxContainer):
	return native.call(&"open_settings", id, box) if native != null else false


func unsubscribe(id: String):
	return native.call(&"unsubscribe", id) if native != null else false


func log_lines():
	return native.call(&"log_lines") if native != null else PackedStringArray()


func refresh(announce: bool = true) -> void:
	if native != null:
		native.call(&"refresh", announce)


func blocked_reason(id: String, workshop_id: int):
	return native.call(&"blocked_reason", id, workshop_id) if native != null else ""


func block(id: Variant, workshop_id: Variant, reason: Variant) -> void:
	if native != null:
		native.call(&"block", id, workshop_id, reason)


func game_mods_dir():
	return native.call(&"game_mods_dir") if native != null else game_dir.path_join("mods")


func folder_to_open():
	return native.call(&"folder_to_open") if native != null else game_dir.path_join("mods")


func is_mod_enabled(mod_id: String) -> bool:
	var states: Dictionary = _read_json(MOD_STATES, {})
	if states.has(mod_id):
		return bool(states[mod_id])
	for m in mods:
		if m["id"] == mod_id:
			return bool(m.get("enabled", true))
	return false


## only_feature: SAFE MODE applies just that core feature (no_steam: without it the game can't even compile).
func _patch_scripts(only_feature := "") -> void:
	var all: Array = []
	for p: Dictionary in CorePatches.list():
		if only_feature != "" and String(p.get("feature", "")) != only_feature:
			continue
		var row := p.duplicate()
		row["mod"] = "core"
		all.append(row)
	for m in _sorted(mods):
		if not bool(m.get("enabled", true)) or only_feature != "":
			continue
		for p in _mod_patches(m):
			all.append(p)

	var disabled: Dictionary = _read_json(DISABLED_PATCHES, {})
	if not disabled.is_empty():
		all = all.filter(func(p: Dictionary) -> bool:
			var d = disabled.get(p["script"])
			if d == null:
				return true
			if d is Dictionary:   # only the mods that broke it together; the loader's own patches stay
				return not String(p.get("mod", "")) in (d.get("mods", []) as Array)
			return false)
		log_error("patches skipped for scripts that failed to compile last time: %s (delete %s to retry)" % [
			", ".join(PackedStringArray(disabled.keys())), ProjectSettings.globalize_path(DISABLED_PATCHES)])

	var pck := _game_pck()
	var stamp :="%d:%d" % [FileAccess.get_modified_time(pck), _file_size(pck)]
	# the overlay can replace a script that also gets patched: its key is part of the patch cache's
	var key := "%s|%s|%s|%s" % [VERSION, stamp, overlay_key, JSON.stringify(all).sha256_text()]
	var patcher := Patcher.new()
	patcher.log_info = log_info
	patcher.log_error = log_error
	if not patcher.build_and_mount(all, key):
		log_error("could not mount the script patch pack; game scripts stay vanilla")
		return
	patched_scripts = patcher.scripts
	patch_failures = patcher.failed
	patch_applied = patcher.applied
	for f: Dictionary in patcher.failed:
		var others: Array = f.get("conflict", [])
		if others.is_empty():
			continue
		var script := String(f["script"]).get_file()
		add_conflict(String(f["mod"]), "Changes the same game code as %s (%s): its changes there are off" % [", ".join(PackedStringArray(others)), script])
		for o in others:
			add_conflict(String(o), "%s also changes the same game code (%s): %s's changes there are off, this mod's stay" % [f["mod"], script, f["mod"]])

	for p: Dictionary in CorePatches.list():
		features[p["feature"]] = true
	for f: Dictionary in patcher.failed:
		if f.get("mod") != "core":
			continue
		for p: Dictionary in CorePatches.list():
			if p["script"] == f["script"] and p.get("desc") == f.get("desc") and not bool(p.get("optional", false)):
				features[p["feature"]] = false
	for p: Dictionary in CorePatches.list():
		if not patched_scripts.has(p["script"]):
			features[p["feature"]] = false


func _mod_patches(m: Dictionary) -> Array:
	var raw = m.get("patches", [])
	if raw is String:
		var path: String = String(m["_dir"]).path_join(raw)
		raw = _read_json(path, [])
	var out: Array = []
	if not raw is Array:
		log_error("\"patches\" must be a list or a .json file name", m["id"])
		return out
	for p in raw:
		if not p is Dictionary or not p.has("script"):
			log_error("patch without \"script\" ignored", m["id"])
			continue
		var row: Dictionary = p.duplicate()
		row["mod"] = m["id"]
		if row.has("prepend_file"):
			row["prepend"] = FileAccess.get_file_as_string(String(m["_dir"]).path_join(row["prepend_file"]))
		if row.has("append_file"):
			row["append"] = FileAccess.get_file_as_string(String(m["_dir"]).path_join(row["append_file"]))
		out.append(row)
	return out


# ======================================================================== late phase

func _verify_patches() -> void:
	var broken := {}
	for path in patched_scripts:
		var s := load(path) as Script
		if s == null or not (s.can_instantiate() or (s.has_method("is_abstract") and s.call("is_abstract"))):
			broken[path] = "did not compile after patching"
	if broken.is_empty():
		if not patched_scripts.is_empty():
			log_info("verified %d patched script(s)" % patched_scripts.size())
		return
	var disabled: Dictionary = _read_json(DISABLED_PATCHES, {})
	for path in broken:
		var mods_on: Array = []
		for a: Dictionary in patch_applied:
			if a["script"] == path and a["mod"] != "core" and not a["mod"] in mods_on:
				mods_on.append(a["mod"])
		if not mods_on.is_empty() and not disabled.get(path) is Dictionary:
			# first time: turn off only these mods' changes to it (the loader's own stay); still broken -> all
			disabled[path] = {"mods": mods_on, "why": "did not compile after patching"}
			for m in mods_on:
				add_conflict(String(m), "With %s it broke %s: its changes there are off from the next start" % [
					", ".join(PackedStringArray(mods_on.filter(func(x) -> bool: return x != m))) if mods_on.size() > 1 else "the game", String(path).get_file()])
		else:
			disabled[path] = broken[path]
	_write_text(DISABLED_PATCHES, JSON.stringify(disabled, "\t"))
	for path in broken:
		log_error("PATCHED SCRIPT FAILED TO COMPILE: %s. Its patches are disabled from the next start; restart the game." % path)
		for p: Dictionary in CorePatches.list():
			if p["script"] == path:
				features[p["feature"]] = false


func _init_mod(m: Dictionary) -> void:
	var id: String = m["id"]
	if m.has("_guard_stop"):
		m["_state"] = m["_guard_stop"]
		return
	if not bool(m.get("enabled", true)):
		m["_state"] = "disabled"
		log_info("disabled in mod.json", id)
		return
	if m.has("_gml"):
		if not m.has("_state"):
			m["_state"] = "error: not started"   # started in the early phase (see _start_gml)
		return
	for dep in m.get("dependencies", []):
		if _state_of(dep) != "loaded":
			m["_state"] = "error: dependency '%s' not loaded" % dep
			log_error(m["_state"], id)
			return
	for f in m.get("requires_features", []):
		if not has_feature(f):
			m["_state"] = "error: loader feature '%s' unavailable (see patch errors above)" % f
			log_error(m["_state"], id)
			return
	if m.has("_classic"):
		_start_classic(m)
		return
	var entry: String = m.get("entry", "main.gd")
	if entry == "":
		m["_state"] = "loaded"
		if m.has("_replace"):
			log_info("replacement mod %s v%s: %d file(s) over the game's" % [m.get("name", id), m.get("version", "?"),
				(m["_replace"]["files"] as Array).size()], id)
		else:
			log_info("asset pack %s v%s" % [m.get("name", id), m.get("version", "?")], id)
		return
	var path: String = String(m["_dir"]).path_join(entry)
	var script := load(path) as GDScript
	if script == null or not script.can_instantiate():
		m["_state"] = "error: cannot compile " + path
		log_error(m["_state"] + " (the GDScript error is just above in godot.log)", id)
		return
	var inst: Object = script.new()
	if inst is Node:
		(inst as Node).name = "Mod_" + id.validate_node_name()
		add_child(inst)
	instances[id] = inst
	m["_state"] = "loaded"
	if inst.has_method("_mod_init"):
		inst.call("_mod_init", hood, m)
	log_info("loaded %s v%s by %s" % [m.get("name", id), m.get("version", "?"), m.get("author", "?")], id)


## A classic mod runs through the autoloads its own override.cfg lists: the loader creates them under /root
## with the same names (so get_node("/root/Name") works), without touching the game's override.cfg.
## [autoload_prepend] ones are created in the early phase (early = true), before the game's autoloads.
func _start_classic(m: Dictionary, early := false) -> void:
	var id := String(m["id"])
	var started: PackedStringArray = m.get("_started", PackedStringArray())
	for a in m["_classic"].get("autoloads", []):
		if (String(a.get("section", "autoload")) == "autoload_prepend") != early:
			continue
		if ProjectSettings.has_setting("autoload/" + String(a["name"])):
			log_error("%s replaces one of the game's own autoloads; that only works by editing override.cfg. "
				% a["name"] + "It runs next to the game's one instead, so it may not work", id)
		var path := String(a["path"])
		var res = load(path)
		var node: Node = null
		if res is PackedScene:
			node = (res as PackedScene).instantiate()
		elif res is Script and (res as Script).can_instantiate():
			var obj = (res as Script).new()
			if obj is Node:
				node = obj
		if node == null:
			log_error("classic autoload %s (%s) could not be created" % [a["name"], path], id)
			continue
		node.name = String(a["name"])
		(Engine.get_main_loop() as SceneTree).root.add_child.call_deferred(node)
		started.append(String(a["name"]))
	m["_started"] = started
	if early:
		return
	m["_state"] = "loaded" if not started.is_empty() or m["_classic"].get("autoloads", []).is_empty() else "error: no autoload could start"
	log_info("classic mod %s v%s started (%s)" % [m.get("name", id), m.get("version", "?"), ", ".join(started)], id)


## Orders by "priority" (lower first), then id, with "dependencies" placed before their dependants.
func _sorted(list: Array[Dictionary]) -> Array[Dictionary]:
	var pending: Array[Dictionary] = list.duplicate()
	pending.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var pa := int(a.get("priority", 0))
		var pb := int(b.get("priority", 0))
		return pa < pb if pa != pb else str(a["id"]) < str(b["id"]))
	var ids := {}
	for m in list:
		ids[m["id"]] = true
	var out: Array[Dictionary] = []
	var placed := {}
	var progress := true
	while not pending.is_empty() and progress:
		progress = false
		for m in pending.duplicate():
			var deps: Array = m.get("dependencies", [])
			var missing := deps.filter(func(dep) -> bool: return not ids.has(dep))
			if not missing.is_empty():
				m["_state"] = "error: missing dependency " + ", ".join(PackedStringArray(missing))
				pending.erase(m)
				progress = true
				continue
			if deps.all(func(dep) -> bool: return placed.has(dep)):
				out.append(m)
				placed[m["id"]] = true
				pending.erase(m)
				progress = true
	for m in pending:
		m["_state"] = "error: dependency cycle"
	return out


func _state_of(mod_id: String) -> String:
	for m in mods:
		if m["id"] == mod_id:
			return str(m.get("_state", ""))
	return ""


func _read_manifest(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var data = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(data) != TYPE_DICTIONARY or not data.has("id"):
		log_error("invalid manifest (needs a JSON object with \"id\"): " + path)
		return {}
	data["id"] = str(data["id"])
	return data


# ======================================================================== dev tools

func _dev_tools() -> void:
	var dump := FileAccess.file_exists(game_dir.path_join("mods/HOOD_DUMP_SOURCES"))
	var test := FileAccess.file_exists(game_dir.path_join("mods/HOOD_SELFTEST"))
	if not dump and not test:
		return
	var paths := PackedStringArray()
	_collect_scripts("res://", paths)
	log_info("dev tools: %d game scripts found" % paths.size())
	var out_dir := CACHE + "/decompiled"
	var ok := 0
	var bad := PackedStringArray()
	var re_class := RegEx.create_from_string("(?m)^class_name\\s+\\w+.*$")
	for path in paths:
		var r := Gdc.decompile(path)
		if not r["ok"]:
			bad.append("%s (decompile: %s)" % [path, r["error"]])
			continue
		if dump:
			var dst: String = out_dir.path_join(path.trim_prefix("res://"))
			DirAccess.make_dir_recursive_absolute(dst.get_base_dir())
			_write_text(dst, r["source"])
		if test:
			var s := GDScript.new()
			s.source_code = re_class.sub(r["source"], "", true)
			s.resource_path = path.get_base_dir().path_join("__hood_selftest__" + path.get_file())
			var err := s.reload()
			if err == OK:
				ok += 1
			else:
				bad.append("%s (compile error %d)" % [path, err])
	if dump:
		log_info("readable game scripts written to " + ProjectSettings.globalize_path(out_dir))
	if test:
		log_info("SELFTEST: %d/%d scripts recompiled OK. Expected noise: editor-only scripts (Editor*), and type " % [
			ok, paths.size()] + "mismatches naming __hood_selftest__ (the test copy is not the real class). Anything else is a decompiler bug.")
	for b in bad:
		log_error("SELFTEST: " + b)


func _collect_scripts(dir_path: String, out: PackedStringArray) -> void:
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return
	for f in dir.get_files():
		if f.ends_with(".gd.remap"):
			var p := dir_path.path_join(f.trim_suffix(".remap"))
			if not p.begins_with("res://hood_"):
				out.append(p)
	for d in dir.get_directories():
		if d.begins_with(".") or d.begins_with("hood_"):
			continue
		_collect_scripts(dir_path.path_join(d), out)


# ======================================================================== logging, files, overlay

func _open_log() -> void:
	DirAccess.make_dir_recursive_absolute("user://logs")
	_log_file = FileAccess.open("user://logs/hood_modloader.log", FileAccess.WRITE)


func _write(msg: String, is_error: bool) -> void:
	var line := TAG + msg
	if is_error:
		push_error(line)
	else:
		print(line)
	if _log_file:
		_log_file.store_line("%s %s%s" % [Time.get_time_string_from_system(), "ERROR " if is_error else "", line])
		_log_file.flush()


func _write_text(path: String, text: String) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f:
		f.store_string(text)


func _read_json(path: String, fallback: Variant) -> Variant:
	if not FileAccess.file_exists(path):
		return fallback
	var data = JSON.parse_string(FileAccess.get_file_as_string(path))
	return data if typeof(data) == typeof(fallback) else fallback


func _file_size(path: String) -> int:
	var f := FileAccess.open(path, FileAccess.READ)
	return f.get_length() if f else 0


func _feature_text() -> String:
	var parts: PackedStringArray = []
	for k in features:
		parts.append(("" if features[k] else "!") + str(k))
	return " ".join(parts) if not parts.is_empty() else "none"


func _build_overlay() -> void:
	_overlay = CanvasLayer.new()
	_overlay.layer = 128
	_overlay.name = "ModLoaderOverlay"
	_overlay_label = Label.new()
	_overlay_label.position = Vector2(12, 8)
	_overlay_label.add_theme_font_size_override("font_size", 14)
	_overlay_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_overlay_label.add_theme_constant_override("outline_size", 4)
	_overlay_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.add_child(_overlay_label)
	add_child(_overlay)
	_refresh_overlay()
	# no overlay when all is well (the MODS button / F10 window is the UI); keep it for problems
	_overlay.visible = loader_safe_mode or mods_off or not patch_failures.is_empty() or hood == null
	get_tree().create_timer(15.0, true).timeout.connect(func() -> void:
		if not _overlay_full:
			_overlay.visible = false)


func _refresh_overlay() -> void:
	var head := "HOOD Mod Loader %s - %d mod(s)  [F10]" % [display_version(), get_loaded_mods().size()]
	if mods_off:
		head += "  (MODS OFF)"
	if loader_safe_mode:
		head += "  SAFE MODE: see logs/hood_modloader.log"
	elif not patch_failures.is_empty():
		head += "  %d patch error(s): see logs/hood_modloader.log" % patch_failures.size()
	var lines: PackedStringArray = [head]
	if _overlay_full:
		for m in mods:
			lines.append("  %s %s v%s - %s" % ["*" if m.get("_state") == "loaded" else "-",
				m.get("name", m["id"]), m.get("version", "?"), m.get("_state", "?")])
		lines.append("  features: " + _feature_text())
		lines.append("  fingerprint: " + get_fingerprint())
	_overlay_label.text = "\n".join(lines)


func _input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F10):
		return
	if hood != null:
		hood.ui.toggle(&"hood_mods")   # native MODS window (also in the main menu)
		return
	if _overlay:
		_overlay_full = not _overlay_full
		_overlay.visible = _overlay_full
		_refresh_overlay()
