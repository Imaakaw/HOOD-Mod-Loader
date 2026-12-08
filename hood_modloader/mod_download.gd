extends Node
## Automatic mod download from the server you join (like FiveM).
## Joining, the loader sees which of the server's mods you don't have; the join screen offers them with their size.
## The server sends them in 48 KB pieces through the loader's own messages (no extra port, no web server), each file is
## checked (SHA-256) and the mods land in HOOD\mods\<folder>, as if installed by hand. Then the game
## restarts and joins the same server again; Mod Guard checks the new mods at that start like any other mod.
## Never accepted: paths outside the mod's folder, programs (.exe, .dll...), more than MAX_TOTAL bytes in all.
## A mod you have in another version is replaced; yours is kept in hood_modloader_downloads\_replaced\.

const Universal := preload("res://hood_modloader/compat/universal.gd")
const CH := "loader"                       # net_sync channel owner for the loader's own messages
const CHUNK := 48 * 1024
const RATE := 4 * 1024 * 1024              # bytes per second the server sends to each player
const MAX_TOTAL := 1024 * 1024 * 1024
const MAX_FILES := 20000
# HOOD\mods (like mods you install yourself: classic mods such as Reshape Arms only deploy from there) and a work
# folder beside it on the same drive (so finished mods are moved, not copied), outside mods/ so it is never loaded
var _mods := ""
var _part := ""
const PENDING := "user://hood_mods/pending_join.json"
const NEVER := ["exe", "dll", "so", "dylib", "bat", "cmd", "ps1", "vbs", "msi", "scr", "com", "jar", "gdextension", "sh"]
const SAFE_NAME := "^[^/\\\\:*?\"<>|]{1,96}$"

signal offered(mods: Array, total: int)    # player: what the server can send, [{id, name, version, total, count}]
signal progress(done: int, total: int)
signal finished(ok: bool, message: String)

var loader
var active := false                         # player: a download is running
var restarting := false                     # player: the download needs a game restart (mods that patch game scripts)
var live := false                           # player: the server changed its mods while I play: load them without restarting
# server side
var _manifests := {}                        # mod id -> {"id", "name", "version", "folder", "files": [[abs, rel, size, sha]]}
var _queue := {}                            # peer -> [[abs, rel, size, sha, mod id, folder], ...]
var _open := {}                             # peer -> {"f": FileAccess, "left": int}
# player side
var _offer := []
var _expect := 0                            # bytes the chosen mods add up to
var _got := 0
var _file: FileAccess
var _file_left := 0
var _file_path := ""
var _file_sha := ""
var _folders := {}                          # mod id -> folder name in HOOD\mods ("" = a single .zip/.pck)
var _name_rule := RegEx.create_from_string(SAFE_NAME)


func _init(core) -> void:
	loader = core
	_mods = String(core.game_dir).path_join("mods")
	_part = String(core.game_dir).path_join("hood_modloader_downloads")


func _ready() -> void:
	for ch in ["dl_ask", "dl_get"]:
		loader.net.on(CH, ch, Callable(self, "_on_" + ch))
	for ch in ["dl_offer", "dl_file", "dl_chunk", "dl_done", "dl_fail", "mods_changed"]:
		loader.net.on(CH, ch, Callable(self, "_on_" + ch))
	Net.peer_left.connect(func(id: int) -> void:
		_queue.erase(id)
		_open.erase(id))
	set_process(false)


# ================================================================================================ player side

## The server's mods I lack or have in another version (by id), from the join handshake.
func wanted(check_hash := false) -> Array:
	var out := []
	var mine := {}
	for m in loader.get_loaded_mods():
		mine[String(m["id"])] = m
	var host: Dictionary = loader.net.host_info.get("mods", {})
	for id in host:
		var row: Dictionary = host[id]
		if String(row.get("mp", "required")) == "local" or String(id).begins_with("_"):
			continue
		if not mine.has(id):
			out.append(id)
		elif String(mine[id].get("version", "")) != String(row.get("version", "")) or (check_hash and
				String(mine[id].get("_guard", {}).get("hash", "")).substr(0, 16) != String(row.get("hash", ""))):
			out.append(id)   # replaced; mine is kept aside (_set_aside)
	return out


func ask(ids: Array) -> void:
	loader.net.send_to_host(CH, "dl_ask", ids)


func _on_dl_offer(_from: int, rows: Variant) -> void:
	if not rows is Array:
		return
	_offer = []
	var total := 0
	for r in rows:
		if r is Dictionary and _name_rule.search(String(r.get("id", ""))) != null:
			_offer.append({"id": String(r["id"]), "name": String(r.get("name", r["id"])).substr(0, 64),
				"version": String(r.get("version", "")).substr(0, 32), "total": int(r.get("total", 0)),
				"count": int(r.get("count", 0))})
			total += int(r.get("total", 0))
	if not _offer.is_empty():
		offered.emit(_offer, total)
		if live:
			loader.hood.ui.toast(loader.tr_text("Downloading the server's new mods…"), 0)
			start()


## The server added, changed or removed mods while I play: the same here, without restarting when the mods allow it.
func _on_mods_changed(from: int, info: Variant) -> void:
	if from != NetUtil.SERVER_ID or not info is Dictionary or multiplayer.is_server() or active:
		return
	var before: Dictionary = loader.net.host_info.get("mods", {})
	loader.net.host_info = loader.net._clean_info(info)
	var now: Dictionary = loader.net.host_info.get("mods", {})
	for id in before:
		if now.has(id) or loader.console == null:
			continue
		for m in loader.get_loaded_mods():
			if m["id"] == id and String(m.get("multiplayer", "required")) != "local":
				loader.console.stop_mod(id)   # for this session only: my MODS choices are not changed
				m["_state"] = "stopped by the server"
				loader.hood.ui.toast(loader.tr_text("The server removed %s") % m.get("name", id), 0)
	var ids := wanted(true)
	if not ids.is_empty():
		live = true
		ask(ids)


## After a live download: start / restart the mods in place. False = one of them needs a restart (old way).
func _apply_live(ids: Array) -> bool:
	if loader.console == null:
		return false
	loader.refresh_mods()   # new folders become mods
	var names := PackedStringArray()
	for id in ids:
		var found: Array = loader.mods.filter(func(x): return x["id"] == id)
		if found.is_empty() or loader._needs_restart(found[0], true, true) != "":
			return false
		names.append(String(found[0].get("name", id)))
	for id in ids:
		var st: String = loader.console.reload_mod(id)
		if st != "loaded":
			loader.log_error("downloads: %s did not start (%s)" % [id, st], id)
	loader.log_info("downloads: %s loaded from the server without restarting" % ", ".join(names))
	loader.hood.ui.toast(loader.tr_text("Server mods updated: %s") % ", ".join(names), 1, 5.0)
	return true


## The player said yes: ask for every offered mod.
func start() -> void:
	if active or _offer.is_empty():
		return
	_expect = 0
	_got = 0
	_folders.clear()
	for r in _offer:
		_expect += int(r["total"])
	if _expect > MAX_TOTAL:
		finished.emit(false, "more than %s" % size_text(MAX_TOTAL))
		return
	for r in _offer:
		Universal._rmtree(_part.path_join(r["id"]))   # leftovers of a cut download (not _replaced/: old versions)
	active = true
	loader.net.send_to_host(CH, "dl_get", _offer.map(func(r: Dictionary) -> String: return r["id"]))
	progress.emit(0, _expect)


func _on_dl_file(_from: int, h: Variant) -> void:
	if not active:
		return
	if not h is Dictionary:
		_fail("bad file header")
		return
	var id := String(h.get("id", ""))
	var folder := String(h.get("folder", ""))
	var rel := String(h.get("rel", "")).replace("\\", "/")
	var size := int(h.get("size", -1))
	if not _offer.any(func(r: Dictionary) -> bool: return r["id"] == id):
		_fail("a mod that wasn't offered: " + id)
		return
	if (folder != "" and _name_rule.search(folder) == null) or not _safe_rel(rel) or size < 0 \
			or rel.get_extension().to_lower() in NEVER:
		_fail("unsafe file: %s/%s" % [folder, rel])
		return
	if _got + size > _expect or _got + size > MAX_TOTAL:
		_fail("the server sent more than it announced")
		return
	_folders[id] = folder
	_file_path = _part.path_join(id).path_join(rel)
	DirAccess.make_dir_recursive_absolute(_file_path.get_base_dir())
	_file = FileAccess.open(_file_path, FileAccess.WRITE)
	if _file == null:
		_fail("can't write " + _file_path)
		return
	_file_left = size
	_file_sha = String(h.get("sha", ""))
	if size == 0:
		_close_file()


func _on_dl_chunk(_from: int, data: Variant) -> void:
	if not active or _file == null:
		return
	if not data is PackedByteArray or (data as PackedByteArray).size() > _file_left:
		_fail("bad piece")
		return
	_file.store_buffer(data)
	_file_left -= (data as PackedByteArray).size()
	_got += (data as PackedByteArray).size()
	progress.emit(_got, _expect)
	if _file_left == 0:
		_close_file()


func _close_file() -> void:
	_file.close()
	_file = null
	if FileAccess.get_sha256(_file_path) != _file_sha:
		_fail("damaged file: " + _file_path.get_file())


## Everything arrived and checked: the mods go to HOOD\mods, the next start joins this server again.
func _on_dl_done(_from: int, _d: Variant) -> void:
	if not active:
		return
	DirAccess.make_dir_recursive_absolute(_mods)
	for id in _folders:
		var src := _part.path_join(id)
		var folder := String(_folders[id])
		if folder == "":   # a single .zip/.pck mod
			for f in DirAccess.get_files_at(src):
				_set_aside(_mods.path_join(f))
				DirAccess.rename_absolute(src.path_join(f), _mods.path_join(f))
			continue
		_set_aside(_mods.path_join(folder))   # the version I had: kept in the work folder, not deleted
		if DirAccess.rename_absolute(src, _mods.path_join(folder)) != OK:
			_fail("can't move %s into the mods folder" % folder)
			return
	active = false
	live = false
	# joining or already playing: mods that can start in place start now; a restart only for ones that patch game scripts
	if _apply_live(_folders.keys()):
		finished.emit(true, "")
		return
	restarting = true
	var target: Dictionary = loader.servers.last_target if loader.servers != null else {}
	if not target.is_empty():
		var f := FileAccess.open(PENDING, FileAccess.WRITE)
		if f != null:
			target["at"] = int(Time.get_unix_time_from_system())
			f.store_string(JSON.stringify(target))
	loader.log_info("downloads: %d mod(s), %s, from the server; restarting to load them" % [_folders.size(), size_text(_got)])
	finished.emit(true, "")
	await get_tree().create_timer(1.5, true).timeout
	OS.set_restart_on_exit(true, OS.get_cmdline_args())
	get_tree().quit()


func _on_dl_fail(_from: int, why: Variant) -> void:
	if active:
		_fail("the server: " + String(why))


func _fail(why: String) -> void:
	if _file != null:
		_file.close()
		_file = null
	active = false
	live = false
	loader.log_error("downloads: stopped (%s)" % why)
	finished.emit(false, why)


## Moves a mod I already had (another version) to <work folder>/_replaced/<name>-<time> instead of deleting it.
func _set_aside(path: String) -> void:
	if not (DirAccess.dir_exists_absolute(path) or FileAccess.file_exists(path)):
		return
	var keep := _part.path_join("_replaced")
	DirAccess.make_dir_recursive_absolute(keep)
	DirAccess.rename_absolute(path, keep.path_join("%s-%d" % [path.get_file(), int(Time.get_unix_time_from_system())]))


static func _safe_rel(rel: String) -> bool:
	if rel == "" or rel.begins_with("/") or rel.contains(":") or rel.length() > 240:
		return false
	for part in rel.split("/"):
		if part == "" or part == "." or part == ".." or part.length() > 96:
			return false
	return true


static func size_text(bytes: int) -> String:
	return "%.1f MB" % (bytes / 1048576.0)


# ================================================================================================ server side

## Which of my mods a player asked about, with their size.
func _on_dl_ask(from: int, ids: Variant) -> void:
	if not multiplayer.is_server() or not ids is Array:
		return
	var rows := []
	for id in ids.slice(0, 64):
		var m := _manifest(String(id))
		if not m.is_empty():
			var total := 0
			for f in m["files"]:
				total += int(f[2])
			rows.append({"id": m["id"], "name": m["name"], "version": m["version"], "total": total, "count": m["files"].size()})
	loader.net.send_to(from, CH, "dl_offer", rows)


func _on_dl_get(from: int, ids: Variant) -> void:
	if not multiplayer.is_server() or not ids is Array or _queue.has(from):
		return   # one download at a time per player
	var q := []
	for id in ids.slice(0, 64):
		var m := _manifest(String(id))
		for f in m.get("files", []):
			q.append([f[0], f[1], f[2], f[3], m["id"], m["folder"]])
	if q.is_empty():
		loader.net.send_to(from, CH, "dl_fail", "nothing to send")
		return
	_queue[from] = q
	loader.log_info("downloads: sending %d file(s) to %s" % [q.size(), Net.peer_name(from)])
	set_process(true)


func _process(delta: float) -> void:
	if _queue.is_empty():
		set_process(false)
		return
	for peer in _queue.keys():
		var budget := int(RATE * minf(delta, 0.1))
		while budget > 0 and _queue.has(peer):
			budget -= _send_piece(peer)


## One step of one player's download: a file header, a piece, or the end. Returns the bytes sent.
func _send_piece(peer: int) -> int:
	var cur: Dictionary = _open.get(peer, {})
	if cur.is_empty():
		var q: Array = _queue[peer]
		if q.is_empty():
			loader.net.send_to(peer, CH, "dl_done", null)
			_queue.erase(peer)
			return 0
		var item: Array = q.pop_front()
		var f := FileAccess.open(item[0], FileAccess.READ)
		if f == null:
			loader.net.send_to(peer, CH, "dl_fail", "can't read " + String(item[1]))
			_queue.erase(peer)
			return 0
		loader.net.send_to(peer, CH, "dl_file", {"id": item[4], "folder": item[5], "rel": item[1], "size": item[2], "sha": item[3]})
		_open[peer] = {"f": f, "left": int(item[2])}
		return 256
	var f: FileAccess = cur["f"]
	var n := mini(CHUNK, int(cur["left"]))
	if n > 0:
		loader.net.send_to(peer, CH, "dl_chunk", f.get_buffer(n))
		cur["left"] = int(cur["left"]) - n
	if int(cur["left"]) <= 0:
		f.close()
		_open.erase(peer)
	return maxi(n, 256)


## What I can send of a mod: a folder's files (no programs), or the .zip/.pck it came as. Cached; none for mods that
## only change my own screen ("multiplayer": "local") or the server's DEV tools ("_" ids).
func _manifest(id: String) -> Dictionary:
	if _manifests.has(id):
		return _manifests[id]
	var m: Dictionary = {}
	for row in loader.get_loaded_mods():
		if String(row["id"]) == id:
			m = row
	if m.is_empty() or id.begins_with("_") or String(m.get("multiplayer", "required")) == "local":
		return {}
	var src := String(m.get("_source", ""))
	var files := []
	var folder := ""
	if DirAccess.dir_exists_absolute(src):
		folder = src.get_file()
		for rel in Universal.walk(src):
			if not rel.get_extension().to_lower() in NEVER:
				var full := src.path_join(rel)
				files.append([full, rel, _size(full), FileAccess.get_sha256(full)])
	elif FileAccess.file_exists(src):
		files.append([src, src.get_file(), _size(src), FileAccess.get_sha256(src)])
	if files.is_empty() or files.size() > MAX_FILES:
		return {}
	var out := {"id": id, "name": String(m.get("name", id)), "version": String(m.get("version", "")), "folder": folder, "files": files}
	_manifests[id] = out
	return out


static func _size(path: String) -> int:
	var f := FileAccess.open(path, FileAccess.READ)
	return f.get_length() if f != null else 0
