extends RefCounted
## Classic mods: mods made to be copied next to HOOD.exe with their own override.cfg (for example WAF Core).
## Drop the mod's folder (or its .zip), as downloaded, into HOOD\mods\. The loader:
##   - finds the folder that holds its override.cfg (up to 2 levels down),
##   - checks the whole folder with Mod Guard, like any other mod,
##   - while the mod is on: places its files next to HOOD.exe, where its author expects them (or in the
##     game's data folder, for mods whose override.cfg loads scripts from user://), starts the autoloads
##     listed in its override.cfg itself ([autoload_prepend] ones before the game's, like Godot would) and
##     applies its other settings (key bindings and so on). The game's real override.cfg is never touched.
##   - files that replace one of the game's own files go in the loader's overlay pack instead (loose files
##     next to HOOD.exe cannot replace what is inside HOOD.pck),
##   - when it is turned off, stopped by Mod Guard or removed: takes its files away again.
## It never overwrites a file it did not place, never touches the game's or the loader's files, and only
## removes files nobody changed since it placed them.
## Also handles folders of extra game files with no override.cfg (like waf_vanilla), see detect_loose().
## Engine-only: runs in the loader's early phase.

const DEPLOY_LIST := "user://hood_mods/classic_deployed.json"
const PROTECTED_TOP := ["hood_modloader", "mods", ".godot"]
const PROTECTED_FILES := ["override.cfg", "hood.exe", "hood.pck", "hood.console.exe"]
const DOC_EXT := ["md", "txt"]   # readmes / changelogs next to override.cfg stay in the mod folder
const AUTOLOAD_SECTIONS := ["autoload_prepend", "autoload"]
const SKIP_SECTIONS := ["autoload_prepend", "autoload", "editor_plugins", "editor"]
const ModGuard := preload("res://hood_modloader/security/mod_guard.gd")


## A classic mod's manifest (a folder with its own override.cfg), or {}.
static func detect(mod_dir: String, folder: String) -> Dictionary:
	var root := _find_root(mod_dir, 0)
	if root == "":
		return {}
	var cfg := ConfigFile.new()
	if cfg.load(root.path_join("override.cfg")) != OK:
		return {}
	var autoloads := []
	var settings := []
	for section in cfg.get_sections():
		for key in cfg.get_section_keys(section):
			if section in AUTOLOAD_SECTIONS:
				autoloads.append({"name": key, "path": str(cfg.get_value(section, key)).trim_prefix("*"), "section": section})
			elif not section in SKIP_SECTIONS:
				settings.append([section, key, cfg.get_value(section, key)])
	# folders the mod loads from the game's data folder (e.g. "*user://mods/x.gd" -> its mods/ folder)
	var user_dirs := []
	for a in autoloads:
		var p := String(a["path"])
		if p.begins_with("user://") and p.trim_prefix("user://").contains("/"):
			var top := p.trim_prefix("user://").get_slice("/", 0)
			if not top in user_dirs:
				user_dirs.append(top)
	var title := clean_name(root.get_file() if root != mod_dir else folder)
	return {"id": _slug(title), "name": title, "version": _version(mod_dir, root, folder), "author": "?",
		"description": "Classic mod (override.cfg): its files are placed next to HOOD.exe while it is on.",
		"entry": "", "_classic": {"root": root, "autoloads": autoloads, "user_dirs": user_dirs, "settings": settings}}


## A folder of game resources made to sit next to HOOD.exe with no override.cfg (an extension like waf_vanilla):
## its own scenes/scripts say where they expect to live (res://<folder>/...). Returns {} when it isn't one.
static func detect_loose(mod_dir: String, folder: String) -> Dictionary:
	var refs := _res_roots(mod_dir)
	var only: Array = []
	var root := ""
	if refs.has(folder):
		root = mod_dir.get_base_dir()   # the folder itself goes next to HOOD.exe
		only = [folder]
	else:
		for sub in DirAccess.get_directories_at(mod_dir):
			if refs.has(sub):
				only.append(sub)        # a download wrapper: place the folders its files point at
		if only.is_empty():
			return {}
		root = mod_dir
		if DirAccess.dir_exists_absolute(mod_dir.path_join("config")):
			only.append("config")
	# Reshape Arms ships as a loose `hood_mods/reshape_arms` resource tree without a manifest or
	# override.cfg. Keep this signature narrow so ordinary extra-file mods remain asset-only.
	var reshape_source := _reshape_arms_source(mod_dir, folder, only)
	var is_reshape_arms := reshape_source != ""
	var title := "Reshape Arms" if is_reshape_arms else clean_name(folder)
	var id := "reshape_arms" if is_reshape_arms else _slug(title)
	var description := "Extra game files: placed next to HOOD.exe while the mod is on."
	var autoloads := []
	if is_reshape_arms:
		# Start after the game's autoloads: mod_main.gd looks up ItemDB and UIManager in _ready().
		description = "Reshape Arms: its game resources are placed next to HOOD.exe and its entry script starts after the game."
		autoloads.append({"name": "Mod_reshape_arms", "path": "res://hood_mods/reshape_arms/mod_main.gd", "section": "autoload"})
	return {"id": id, "name": title, "version": _version(mod_dir, mod_dir, folder), "author": "?",
		"description": description,
		"entry": "", "_classic": {"root": root, "autoloads": autoloads, "user_dirs": [], "only": only, "settings": []}}


## Recognize only the actual Reshape Arms layout, from either its download wrapper or a direct hood_mods folder.
static func _reshape_arms_source(mod_dir: String, folder: String, only: Array) -> String:
	var candidates: Array[String] = []
	if only.has(folder):
		candidates.append(mod_dir.path_join("reshape_arms"))
	if only.has("hood_mods"):
		candidates.append(mod_dir.path_join("hood_mods/reshape_arms"))
	for candidate in candidates:
		if FileAccess.file_exists(candidate.path_join("mod_main.gd")) and FileAccess.file_exists(candidate.path_join("glock_mod.gd")):
			return candidate
	return ""


## True when res://<rel> is one of the game's own files (inside HOOD.pck), not a loose file next to HOOD.exe.
static func game_has(game_dir: String, rel: String) -> bool:
	for suffix in ["", ".import", ".remap"]:
		if FileAccess.file_exists("res://" + rel + suffix) and not FileAccess.file_exists(game_dir.path_join(rel + suffix)):
			return true
	return false


## Places the files of every classic mod that may run and takes back those of mods that are off,
## stopped or gone. Files that replace game files are listed in m["_replace"] for the overlay pack.
static func sync(game_dir: String, mods: Array, log_info: Callable, log_error: Callable) -> void:
	var deployed: Dictionary = _read(DEPLOY_LIST)   # {mod id: {relative path: sha256}}
	var wanted := {}
	for m in mods:
		if m.has("_classic") and bool(m.get("enabled", true)) and not m.has("_guard_stop"):
			wanted[String(m["id"])] = m
	for id in deployed.keys():
		if not wanted.has(id):
			var result := _remove_files(game_dir, deployed[id])
			log_info.call("classic mod off: %d file(s) taken away" % result["removed"], id)
			_log_cleanup(result, id, log_error)
			if result["retry"].is_empty():
				deployed.erase(id)
			else:
				deployed[id] = result["retry"]
	var owner := {}
	for id in deployed:
		for rel in deployed[id]:
			owner[rel] = id
	for id in wanted:
		var root := String(wanted[id]["_classic"]["root"])
		var user_dirs: Array = wanted[id]["_classic"].get("user_dirs", [])
		var only: Array = wanted[id]["_classic"].get("only", [])
		var files: PackedStringArray = []
		_walk(root, "", files)
		var mine: Dictionary = deployed.get(id, {})
		var now := {}
		var replaces: Array = []
		var written := 0
		var skipped := 0
		for file_rel in files:
			if not only.is_empty() and not String(file_rel.get_slice("/", 0)) in only:
				continue
			# key = where the file goes: "user://..." for the game's data folder, else a path next to HOOD.exe
			var to_user := String(file_rel.get_slice("/", 0)) in user_dirs
			if not to_user and not _deployable(file_rel):
				continue
			if not to_user and game_has(game_dir, file_rel):
				replaces.append(file_rel)   # replaces a file inside HOOD.pck: goes in the overlay pack
				continue
			var rel: String = "user://" + file_rel if to_user else file_rel
			var bytes := FileAccess.get_file_as_bytes(root.path_join(file_rel))
			var sha := _sha(bytes)
			var dest := _dest(game_dir, rel)
			if owner.has(rel) and owner[rel] != id:
				log_error.call("%s already comes from %s; skipped" % [rel, owner[rel]], id)
				skipped += 1
				continue
			if FileAccess.file_exists(dest):
				var current := _sha(FileAccess.get_file_as_bytes(dest))
				if current == sha:
					if mine.has(rel) and current == String(mine[rel]):
						now[rel] = sha
					else:
						log_info.call("%s already exists with identical content; left in place" % rel, id)
					continue
				if not mine.has(rel) or current != String(mine[rel]):
					log_error.call("%s already exists and is not from this mod; left as is" % rel, id)
					skipped += 1
					continue
			DirAccess.make_dir_recursive_absolute(dest.get_base_dir())
			var f := FileAccess.open(dest, FileAccess.WRITE)
			if f == null:
				log_error.call("cannot write " + dest, id)
				skipped += 1
				continue
			f.store_buffer(bytes)
			f.close()
			now[rel] = sha
			written += 1
		var gone := {}
		for rel in mine:
			if not now.has(rel):
				gone[rel] = mine[rel]
		var result := _remove_files(game_dir, gone)
		_log_cleanup(result, id, log_error)
		now.merge(result["retry"])
		deployed[id] = now
		if not replaces.is_empty():
			wanted[id]["_replace"] = {"root": root, "prefix": "", "files": replaces}
		log_info.call("classic mod: %d file(s) in place (%d written, %d skipped)%s" % [now.size(), written, skipped,
			", %d replace game files" % replaces.size() if not replaces.is_empty() else ""], id)
	DirAccess.make_dir_recursive_absolute(DEPLOY_LIST.get_base_dir())
	var out := FileAccess.open(DEPLOY_LIST, FileAccess.WRITE)
	if out != null:
		out.store_string(JSON.stringify(deployed, "\t"))


## Applies the non-autoload settings of a classic mod's override.cfg: [input] actions go to the InputMap
## (the game already read its key bindings), everything else to ProjectSettings.
static func apply_settings(m: Dictionary, log_info: Callable, log_error: Callable) -> void:
	var settings: Array = m["_classic"].get("settings", [])
	if settings.is_empty():
		return
	var applied := 0
	for s in settings:
		var section := String(s[0])
		var key := String(s[1])
		var value = s[2]
		if section == "input":
			if not value is Dictionary:
				log_error.call("input action %s in override.cfg is not readable; ignored" % key, String(m["id"]))
				continue
			if InputMap.has_action(key):
				InputMap.action_erase_events(key)
			else:
				InputMap.add_action(key, float(value.get("deadzone", 0.5)))
			for ev in value.get("events", []):
				if ev is InputEvent:
					InputMap.action_add_event(key, ev)
			applied += 1
		else:
			ProjectSettings.set_setting(section + "/" + key, value)
			applied += 1
	if applied > 0:
		log_info.call("classic mod: %d setting(s) from its override.cfg applied" % applied, String(m["id"]))


## "Hood-Gib-Mod-v0.1.1-beta" -> "Hood-Gib-Mod": the version stays out of names and ids, so updating a
## mod keeps its id (and the player's choices).
static func clean_name(s: String) -> String:
	var re := RegEx.create_from_string("(?i)[\\s._-]+v?\\d+(\\.\\d+)+.*$")
	var out := re.sub(s, "")
	out = RegEx.create_from_string("(?i)-(main|master)$").sub(out, "")   # GitHub "Download ZIP" folders
	return out if out.strip_edges() != "" else s


static func _slug(s: String) -> String:
	var out := ""
	for c in s.to_lower():
		out += c if (c >= "a" and c <= "z") or (c >= "0" and c <= "9") else "_"
	while out.contains("__"):
		out = out.replace("__", "_")
	return out.strip_edges().trim_prefix("_").trim_suffix("_")


## Top-level res:// folders that the mod's scenes and scripts refer to (res://waf_vanilla/x.tscn -> "waf_vanilla").
static func _res_roots(dir: String) -> Dictionary:
	var out := {}
	var files: PackedStringArray = []
	_walk(dir, "", files)
	var re := RegEx.create_from_string("res://([A-Za-z0-9_-]+)/")
	var checked := 0
	for rel in files:
		if not rel.get_extension().to_lower() in ["tscn", "tres", "gd", "json", "cfg"]:
			continue
		checked += 1
		if checked > 200:
			break
		var bytes := FileAccess.get_file_as_bytes(dir.path_join(rel))
		if not ModGuard._valid_utf8(bytes):
			continue
		for m in re.search_all(bytes.get_string_from_utf8()):
			out[m.get_string(1)] = true
	return out


# ------------------------------------------------------------------ internals

static func _find_root(dir: String, depth: int) -> String:
	if FileAccess.file_exists(dir.path_join("override.cfg")):
		return dir
	if depth >= 2:
		return ""
	var subs := Array(DirAccess.get_directories_at(dir))
	subs.sort()
	for sub in subs:
		var found := _find_root(dir.path_join(sub), depth + 1)
		if found != "":
			return found
	return ""


static func _deployable(rel: String) -> bool:
	var parts := rel.split("/")
	if String(parts[0]).to_lower() in PROTECTED_TOP:
		return false
	if parts.size() == 1:
		if rel.to_lower() in PROTECTED_FILES or rel.get_extension().to_lower() in DOC_EXT:
			return false
	return true


## Removes files this loader placed, only if unchanged; keep failed deletions for a later retry.
static func _remove_files(game_dir: String, files: Dictionary) -> Dictionary:
	var removed := 0
	var retry := {}
	var modified := []
	var dirs := {}
	for rel in files:
		var dest := _dest(game_dir, String(rel))
		if not FileAccess.file_exists(dest):
			continue
		if _sha(FileAccess.get_file_as_bytes(dest)) != String(files[rel]):
			modified.append(rel)
			continue   # someone changed it: leave it
		var err := DirAccess.remove_absolute(dest)
		if err == OK:
			removed += 1
			if String(rel).begins_with("user://"):
				continue   # leave the data folder's own folders (mods/ ...) alone
			var d := String(rel).get_base_dir()
			while d != "":
				dirs[d] = true
				d = d.get_base_dir()
		else:
			retry[rel] = files[rel]
	var ordered := dirs.keys()
	ordered.sort_custom(func(a, b) -> bool: return String(a).length() > String(b).length())
	for d in ordered:
		var full := game_dir.path_join(d)
		if DirAccess.get_files_at(full).is_empty() and DirAccess.get_directories_at(full).is_empty():
			DirAccess.remove_absolute(full)
	return {"removed": removed, "retry": retry, "modified": modified}


static func _log_cleanup(result: Dictionary, id: String, log_error: Callable) -> void:
	for rel in result["modified"]:
		log_error.call("classic mod: %s was changed after installation; left in place" % rel, id)
	for rel in result["retry"]:
		log_error.call("classic mod: could not remove %s; will retry on next start" % rel, id)


static func _dest(game_dir: String, key: String) -> String:
	return key if key.begins_with("user://") else game_dir.path_join(key)


static func _walk(root: String, rel: String, out: PackedStringArray) -> void:
	var here := root.path_join(rel) if rel != "" else root
	for f in DirAccess.get_files_at(here):
		out.append(rel.path_join(f) if rel != "" else f)
	for d in DirAccess.get_directories_at(here):
		_walk(root, rel.path_join(d) if rel != "" else d, out)


static func _version(mod_dir: String, root: String, folder := "") -> String:
	var re := RegEx.create_from_string("(\\d+\\.\\d+(?:\\.\\d+)?)")
	for dir in [mod_dir, root]:
		for doc in ["CHANGELOG.md", "README.md", "installme.md"]:
			var path: String = String(dir).path_join(doc)
			if FileAccess.file_exists(path):
				var m := re.search(FileAccess.get_file_as_string(path).get_slice("\n", 0))
				if m != null:
					return m.get_string(1)
	for name in [folder, mod_dir.get_file()]:
		var from_name := re.search(String(name))
		if from_name != null:
			return from_name.get_string(1)
	return "?"


static func _sha(bytes: PackedByteArray) -> String:
	var hc := HashingContext.new()
	hc.start(HashingContext.HASH_SHA256)
	hc.update(bytes)
	return hc.finish().hex_encode()


static func _read(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var data = JSON.parse_string(FileAccess.get_file_as_string(path))
	return data if data is Dictionary else {}
