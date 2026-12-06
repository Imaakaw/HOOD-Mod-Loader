extends RefCounted
## Universal mod support: lets the loader run mods that were NOT made for it. A mod goes in HOOD\mods\
## exactly as it was downloaded, and the loader works out what it is:
##   1. a HOOD Mod Loader mod (mod.json), also inside a download folder or several in one pack,
##   2. a Godot Mod Loader mod (manifest.json + mod_main.gd), run through compat/gml/,
##   3. a classic mod with its own override.cfg (classic_mods.gd),
##   4. a replacement mod: files at the game's own paths (textures, sounds, models, scenes, scripts...),
##      put over the game's files by the overlay pack (overlay.gd),
##   5. a folder of extra game files its scenes expect at res://<folder>/ (classic_mods.gd, like waf_vanilla),
##   6. a folder that only holds .pck packs.
## A .zip that isn't a HOOD Mod Loader pack is unpacked to user://hood_mods/unpacked/ (again only when the zip
## changes) and then handled like a folder. Unpacking never runs anything; Mod Guard checks the zip first and
## a zip with programs inside is never unpacked.
## Engine-only: runs in the loader's early phase.

const Classic := preload("res://hood_modloader/classic_mods.gd")
const Gml := preload("res://hood_modloader/compat/gml/gml.gd")
const ModGuard := preload("res://hood_modloader/security/mod_guard.gd")
const UNPACKED := "user://hood_mods/unpacked"
const STAMP := ".hood_unpacked"
const MAX_DEPTH := 3
const MAX_FILES := 4000
const SKIP_DIRS := [".git", ".github", "__MACOSX", ".vscode", ".idea", ".import"]
## Files at a mod's root that are never game files (project leftovers, readmes, manifests).
const IGNORE_ROOT := ["project.godot", "export_presets.cfg", "override.cfg", "icon.svg", "icon.svg.import",
	"icon.png", "icon.png.import", "default_bus_layout.tres", "default_env.tres", "mod.json", "manifest.json",
	"license", "readme", "changelog"]
const DOC_EXT := ["md", "txt", "pdf", "url", "log", "rtf", "docx"]
const NEVER_TOP := ["hood_modloader", "mods"]

static var _game_top := {}


## Everything a folder holds that the loader can run: a list of manifests (each with "_dir").
## `folder` is the name the player sees (the folder's, or the zip's without .zip).
static func detect(mod_dir: String, folder: String, game_dir: String, log_error: Callable) -> Array:
	var out: Array = []
	# 1. HOOD Mod Loader mods
	for d in _dirs_with(mod_dir, "mod.json", 0):
		if _utf16_manifest(String(d).path_join("mod.json"), log_error):
			continue
		var data = JSON.parse_string(FileAccess.get_file_as_string(String(d).path_join("mod.json")))
		if typeof(data) != TYPE_DICTIONARY or not data.has("id"):
			log_error.call("invalid manifest (needs a JSON object with \"id\"): " + String(d).path_join("mod.json"))
			continue
		data["id"] = str(data["id"])
		data["_dir"] = d
		data["_scan_dir"] = d
		out.append(data)
	if not out.is_empty():
		return out
	# 2. Godot Mod Loader mods
	for d in _dirs_with(mod_dir, "mod_main.gd", 0):
		if _utf16_manifest(String(d).path_join("manifest.json"), log_error):
			continue
		var m := Gml.manifest(d)
		if not m.is_empty():
			m["_dir"] = d
			m["_scan_dir"] = d
			out.append(m)
	if not out.is_empty():
		return out
	# 3. classic override.cfg mods
	var classic := Classic.detect(mod_dir, folder)
	if not classic.is_empty():
		classic["_dir"] = mod_dir
		classic["_scan_dir"] = mod_dir
		return [classic]
	# 4. replacement mods
	var rep := _replacement(mod_dir, folder, game_dir)
	if not rep.is_empty():
		return [rep]
	# 5. extra game files that sit next to HOOD.exe
	var loose := Classic.detect_loose(mod_dir, folder)
	if not loose.is_empty():
		loose["_dir"] = mod_dir
		loose["_scan_dir"] = mod_dir
		return [loose]
	# 6. only .pck packs
	var packs: Array = []
	for rel in walk(mod_dir):
		if rel.get_extension().to_lower() == "pck":
			packs.append(mod_dir.path_join(rel))
	if not packs.is_empty():
		var title := Classic.clean_name(folder)
		return [{"id": Classic._slug(title), "name": title, "version": Classic._version(mod_dir, mod_dir, folder),
			"author": "?", "description": "Resource pack (.pck).", "entry": "", "_dir": mod_dir, "_scan_dir": mod_dir,
			"_packs": packs}]
	return out


static func _utf16_manifest(path: String, log_error: Callable) -> bool:
	if not FileAccess.file_exists(path):
		return false
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null or not ModGuard.is_utf16(file.get_buffer(mini(4, file.get_length()))):
		return false
	log_error.call("UTF-16 manifest: %s; save it as UTF-8 and reload the mod" % path)
	return true


## A .zip's HOOD Mod Loader layout: "mods/<name>/mod.json" inside -> "<name>" (mounted as it is), else "".
static func zip_pack_name(zip_path: String) -> String:
	var zr := ZIPReader.new()
	if zr.open(zip_path) != OK:
		return ""
	var found := ""
	for rel in zr.get_files():
		var parts := String(rel).split("/")
		if parts.size() == 3 and parts[0] == "mods" and parts[2] == "mod.json":
			found = parts[1]
			break
	zr.close()
	return found


## Unpacks a downloaded zip to user://hood_mods/unpacked/<name>/ unless it is already there (same zip).
## Returns the folder, or "" if it wasn't unpacked. `guard_scan` runs first and returns false to stop.
static func unpack(zip_path: String, guard_scan: Callable, log_error: Callable, unpacked_root := UNPACKED) -> String:
	var dest := unpacked_root.path_join(unpacked_name(zip_path, unpacked_root != UNPACKED))
	var stamp := "%d:%d" % [FileAccess.get_modified_time(zip_path), _size(zip_path)]
	if FileAccess.file_exists(dest.path_join(STAMP)) and FileAccess.get_file_as_string(dest.path_join(STAMP)) == stamp:
		return dest
	if not bool(guard_scan.call()):
		return ""
	_rmtree(dest)
	var zr := ZIPReader.new()
	if zr.open(zip_path) != OK:
		log_error.call("cannot open " + zip_path)
		return ""
	DirAccess.make_dir_recursive_absolute(dest)
	for raw in zr.get_files():
		var rel := String(raw).replace("\\", "/").trim_prefix("/")
		if rel.ends_with("/") or rel == "":
			continue
		if not _safe(rel):
			log_error.call("unsafe path inside %s skipped: %s" % [zip_path.get_file(), rel])
			continue
		var out_path := dest.path_join(rel)
		DirAccess.make_dir_recursive_absolute(out_path.get_base_dir())
		var f := FileAccess.open(out_path, FileAccess.WRITE)
		if f == null:
			continue
		f.store_buffer(zr.read_file(raw))
		f.close()
	zr.close()
	var s := FileAccess.open(dest.path_join(STAMP), FileAccess.WRITE)
	if s != null:
		s.store_string(stamp)
	return dest


static func unpacked_name(zip_path: String, scoped := false) -> String:
	if scoped:
		return zip_path.sha256_text()
	var n := Classic._slug(zip_path.get_file().get_basename())
	return n if n != "" else "mod"


## Removes unpacked folders whose zip is gone. `keep` = names still in use.
static func clean_unpacked(keep: Dictionary, unpacked_root := UNPACKED) -> void:
	if not DirAccess.dir_exists_absolute(unpacked_root):
		return
	for d in DirAccess.get_directories_at(unpacked_root):
		if not keep.has(d):
			_rmtree(unpacked_root.path_join(d))


## Every file a folder holds (relative paths), skipping tool folders.
static func walk(root: String) -> PackedStringArray:
	var out: PackedStringArray = []
	_walk(root, "", out)
	return out


# ------------------------------------------------------------------ replacement mods

## A folder whose files sit at the game's own paths (maybe under a download folder). The mod's "res root" is
## the folder level where most of its files match game files.
static func _replacement(mod_dir: String, folder: String, game_dir: String) -> Dictionary:
	var files := walk(mod_dir)
	if files.is_empty():
		return {}
	var top := _game_top_level()
	var cands := {}   # folder (relative to mod_dir) that stands for res://
	for rel in files:
		var parts := rel.split("/")
		for i in mini(parts.size(), MAX_DEPTH + 1):
			if top.has(parts[i]):
				cands["/".join(parts.slice(0, i))] = true
	if top.has(folder):
		cands["<self>"] = true   # the player dropped one of the game's own folders (e.g. mods/scenes/)
	var best := ""
	var best_hits := 0
	for c: String in cands:
		var prefix := folder + "/" if c == "<self>" else ""
		var from := "" if c == "<self>" or c == "" else c + "/"
		var hits := 0
		for rel in files:
			if from != "" and not rel.begins_with(from):
				continue
			var inner := rel.substr(from.length())
			if _counts(inner) and Classic.game_has(game_dir, prefix + inner):
				hits += 1
		if hits > best_hits:
			best_hits = hits
			best = c
	if best_hits == 0:
		return {}
	var prefix := folder + "/" if best == "<self>" else ""
	var from := "" if best == "<self>" or best == "" else best + "/"
	var root := mod_dir if from == "" else mod_dir.path_join(best)
	var take: Array = []
	for rel in files:
		if from != "" and not rel.begins_with(from):
			continue
		var inner := rel.substr(from.length())
		if _packable(inner):
			take.append(inner)
	var title := Classic.clean_name(folder)
	return {"id": Classic._slug(title), "name": title, "version": Classic._version(mod_dir, root, folder),
		"author": "?", "description": "Replaces game files: its files are used instead of the game's while it is on.",
		"entry": "", "_dir": mod_dir, "_scan_dir": mod_dir,
		"_replace": {"root": root, "prefix": prefix, "files": take, "replaces": best_hits}}


## Files and folders at the top of the game's res:// (inside HOOD.pck).
static func _game_top_level() -> Dictionary:
	if _game_top.is_empty():
		for d in DirAccess.get_directories_at("res://"):
			if not d in NEVER_TOP and d != ".godot":
				_game_top[d] = true
		for f in DirAccess.get_files_at("res://"):
			_game_top[f.trim_suffix(".import").trim_suffix(".remap")] = true
	return _game_top


## Whether a file at this path counts as "matches a game file" when finding the res root.
static func _counts(rel: String) -> bool:
	return _packable(rel) and not rel.begins_with(".godot/")


## Whether a file goes in the overlay pack at all.
static func _packable(rel: String) -> bool:
	var parts := rel.split("/")
	for p in parts:
		if p in SKIP_DIRS:
			return false
	if String(parts[0]) in NEVER_TOP:
		return false
	if rel.get_extension().to_lower() in DOC_EXT:
		return false
	if parts.size() == 1:
		var low := rel.to_lower()
		if low in IGNORE_ROOT or low.get_basename() in IGNORE_ROOT:
			return false
	return true


# ------------------------------------------------------------------ internals

## Folders (this one or below, up to MAX_DEPTH) that hold `file`. Doesn't look inside a folder that has it.
static func _dirs_with(dir: String, file: String, depth: int) -> Array:
	if FileAccess.file_exists(dir.path_join(file)):
		return [dir]
	var out: Array = []
	if depth >= MAX_DEPTH:
		return out
	var subs := Array(DirAccess.get_directories_at(dir))
	subs.sort()
	for sub in subs:
		if sub in SKIP_DIRS:
			continue
		out.append_array(_dirs_with(dir.path_join(sub), file, depth + 1))
	return out


static func _walk(root: String, rel: String, out: PackedStringArray) -> void:
	if out.size() >= MAX_FILES:
		return
	var here := root.path_join(rel) if rel != "" else root
	for f in DirAccess.get_files_at(here):
		if f == STAMP:
			continue
		out.append(rel.path_join(f) if rel != "" else f)
	for d in DirAccess.get_directories_at(here):
		if d in SKIP_DIRS:
			continue
		_walk(root, rel.path_join(d) if rel != "" else d, out)


## No "..", no absolute paths, no drive letters: a zip can only write inside its own folder.
static func _safe(rel: String) -> bool:
	if rel.contains(":") or rel.begins_with("/"):
		return false
	for p in rel.split("/"):
		if p == ".." or p == ".":
			return false
	return true


## Deletes a folder and everything in it, only inside user://hood_mods/unpacked/.
static func _rmtree(path: String) -> void:
	if not path.begins_with(UNPACKED + "/") or not DirAccess.dir_exists_absolute(path):
		return
	for f in DirAccess.get_files_at(path):
		DirAccess.remove_absolute(path.path_join(f))
	for d in DirAccess.get_directories_at(path):
		_rmtree(path.path_join(d))
	DirAccess.remove_absolute(path)


static func _size(path: String) -> int:
	var f := FileAccess.open(path, FileAccess.READ)
	return f.get_length() if f else 0
