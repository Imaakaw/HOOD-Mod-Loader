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
## Mods:        <HOOD>/mods/<id>/mod.json (+ main.gd)   or   <HOOD>/mods/*.pck|*.zip
## Kill switch: launch option --no-mods, or a file named DISABLE_MODS in mods/
## Dev flags:   files in mods/ named HOOD_DUMP_SOURCES (write readable game scripts to
##              %APPDATA%/Godot/app_userdata/HOOD/hood_cache/decompiled) and HOOD_SELFTEST.

const VERSION := "0.9.0"
const MANIFEST := "mod.json"
const TAG := "[ModLoader] "
const Patcher := preload("res://hood_modloader/script_patcher.gd")
const CorePatches := preload("res://hood_modloader/core_patches.gd")
const Gdc := preload("res://hood_modloader/gdc_source.gd")
const ModGuard := preload("res://hood_modloader/security/mod_guard.gd")
const Classic := preload("res://hood_modloader/classic_mods.gd")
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
var safe_mode := false
var mods_off := false
## The API object handed to mods (created in late_init). Untyped on purpose (dynamic members).
var hood = null
## Multiplayer: mod check between players + messages for mods (net_sync.gd, created in late_init).
var net = null
## Optional auto-translation of mod texts (autotranslate.gd, off by default).
var autotr = null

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
	game_dir = OS.get_executable_path().get_base_dir()
	DirAccess.make_dir_recursive_absolute(CACHE)
	_open_log()
	log_info("HOOD Mod Loader %s | Godot %s | HOOD %s | %s" % [VERSION, Engine.get_version_info().string,
		ProjectSettings.get_setting("application/config/version", "?"), game_dir])
	if _mods_disabled():
		mods_off = true
		log_info("mods disabled (--no-mods or mods/DISABLE_MODS present)")
		return
	if FileAccess.file_exists(BOOT_MARKER):
		safe_mode = true
		DirAccess.remove_absolute(BOOT_MARKER)
		log_error("the previous start stopped while loading. SAFE MODE for this start: no script patches, no mod code. "
			+ "Check this log, fix or remove the mod, and restart.")
	else:
		_write_text(BOOT_MARKER, "booting")
	_discover()
	if safe_mode:
		return
	var t0 := Time.get_ticks_msec()
	_patch_scripts()
	log_info("early phase done in %d ms" % (Time.get_ticks_msec() - t0))


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


## Called by the HoodModLoaderLate autoload once every game autoload is ready.
func late_init() -> void:
	if _late_done:
		return
	_late_done = true
	_plain_window_title()
	_plain_window_title.call_deferred()
	if not mods_off:
		_verify_patches()
		if not safe_mode:
			load_translations(game_dir.path_join("hood_modloader"), "loader")
			# translations are plain text: load them for every mod that isn't blocked, so the MODS window
			# shows names and descriptions in the player's language even for mods that are off
			for m in mods:
				if String(m.get("_dir", "")) != "" and String(m.get("_guard_state", "ok")) != "blocked":
					load_translations(String(m["_dir"]), String(m["id"]))
			_compute_updates()
			autotr = load("res://hood_modloader/autotranslate.gd").new()
			autotr.loader = self
			add_child(autotr)
			net = load("res://hood_modloader/net_sync.gd").new()
			net.name = "HoodNet"
			net.loader = self
			add_child(net)
			hood = load("res://hood_modloader/api/hood.gd").new(self)
			add_child(hood)
			for m in _sorted(mods):
				_init_mod(m)
		_dev_tools()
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
	child.take_over_path(parent.resource_path)
	log_info("hooked %s <- %s" % [parent.resource_path, child_script_path], mod_id)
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


func world_ready(world: Node) -> void:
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
	for root in [game_dir.path_join("mods"), "user://mods"]:
		var dir := DirAccess.open(root)
		if dir == null:
			continue
		var files := Array(dir.get_files())
		files.sort()
		for f: String in files:
			if not f.get_extension().to_lower() in ["pck", "zip"]:
				continue
			var pack_path: String = root.path_join(f)
			# Mod Guard: check the pack BEFORE mounting it (mounting makes its scripts loadable)
			var is_zip := f.get_extension().to_lower() == "zip"
			var pre: Dictionary = ModGuard.zip_manifest(pack_path) if is_zip else {}
			var declared: Array = pre.get("permissions", []) if pre.get("permissions") is Array else []
			var scan: Dictionary = ModGuard.scan_zip(pack_path, declared) if is_zip else ModGuard.scan_pck(pack_path, declared)
			var pack_id := String(pre.get("id", f.get_basename()))
			if not _guard_allows(pack_id, scan):
				var held := pre.duplicate()
				held.merge({"id": pack_id, "name": pre.get("name", f), "version": pre.get("version", "?"), "entry": ""})
				held["_dir"] = ""
				held["_source"] = pack_path
				held["_guard"] = scan
				found.append(held)
				continue
			if not mount_pack(pack_path):
				continue
			var m := _read_manifest("res://mods/%s/%s" % [f.get_basename(), MANIFEST])
			if m.is_empty():
				m = {"id": f.get_basename(), "name": f, "version": "?", "entry": ""}
			m["_dir"] = "res://mods/%s" % f.get_basename()
			m["_source"] = pack_path
			m["_guard"] = scan
			found.append(m)
		var dirs := Array(dir.get_directories())
		dirs.sort()
		for d: String in dirs:
			var mod_dir: String = root.path_join(d)
			var m := _read_manifest(mod_dir.path_join(MANIFEST))
			if m.is_empty():
				# no mod.json: maybe a classic mod made to sit next to HOOD.exe with its own override.cfg
				m = Classic.detect(mod_dir, d)
				if m.is_empty():
					continue
			m["_dir"] = mod_dir
			m["_source"] = mod_dir
			var declared: Array = m.get("permissions", []) if m.get("permissions") is Array else []
			m["_guard"] = ModGuard.scan_dir(mod_dir, declared)
			found.append(m)
	var seen := {}
	for m in found:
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


## Turns a mod on/off for the next start (saved per player, overrides "enabled" in mod.json).
func set_mod_enabled(mod_id: String, on: bool) -> void:
	var states: Dictionary = _read_json(MOD_STATES, {})
	states[mod_id] = on
	_write_text(MOD_STATES, JSON.stringify(states, "\t"))
	log_info("%s for the next start" % ("enabled" if on else "disabled"), mod_id)


func is_mod_enabled(mod_id: String) -> bool:
	var states: Dictionary = _read_json(MOD_STATES, {})
	if states.has(mod_id):
		return bool(states[mod_id])
	for m in mods:
		if m["id"] == mod_id:
			return bool(m.get("enabled", true))
	return false


func _patch_scripts() -> void:
	var all: Array = []
	for p: Dictionary in CorePatches.list():
		var row := p.duplicate()
		row["mod"] = "core"
		all.append(row)
	for m in _sorted(mods):
		if not bool(m.get("enabled", true)):
			continue
		for p in _mod_patches(m):
			all.append(p)

	var disabled: Dictionary = _read_json(DISABLED_PATCHES, {})
	if not disabled.is_empty():
		all = all.filter(func(p: Dictionary) -> bool: return not disabled.has(p["script"]))
		log_error("patches skipped for scripts that failed to compile last time: %s (delete %s to retry)" % [
			", ".join(PackedStringArray(disabled.keys())), ProjectSettings.globalize_path(DISABLED_PATCHES)])

	var pck := game_dir.path_join("HOOD.pck")
	var stamp := "%d:%d" % [FileAccess.get_modified_time(pck), _file_size(pck)]
	var key := "%s|%s|%s" % [VERSION, stamp, JSON.stringify(all).sha256_text()]
	var patcher := Patcher.new()
	patcher.log_info = log_info
	patcher.log_error = log_error
	if not patcher.build_and_mount(all, key):
		log_error("could not mount the script patch pack; game scripts stay vanilla")
		return
	patched_scripts = patcher.scripts
	patch_failures = patcher.failed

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
	disabled.merge(broken, true)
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
func _start_classic(m: Dictionary) -> void:
	var id := String(m["id"])
	var started := PackedStringArray()
	for a in m["_classic"].get("autoloads", []):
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
		get_tree().root.add_child.call_deferred(node)
		started.append(String(a["name"]))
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
	_overlay.visible = safe_mode or mods_off or not patch_failures.is_empty() or hood == null
	get_tree().create_timer(15.0, true).timeout.connect(func() -> void:
		if not _overlay_full:
			_overlay.visible = false)


func _refresh_overlay() -> void:
	var head := "HOOD Mod Loader %s - %d mod(s)  [F10]" % [VERSION, get_loaded_mods().size()]
	if mods_off:
		head += "  (MODS OFF)"
	if safe_mode:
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
