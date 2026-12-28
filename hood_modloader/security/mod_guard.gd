extends RefCounted
## Mod Guard: checks every mod BEFORE any of its code is loaded (static initialisers run on load, so
## scanning comes first). Engine-only (runs in the loader's early phase).
##
##   blocked   - ships native/executable files (.exe .dll .bat .ps1 .gdextension ...). Never loaded.
##   ask       - its code can do something a game mod normally never needs (run programs, use the
##               network, reach files outside the game's data, hide code, load unchecked packs...).
##               It stays OFF until the player allows it in the MODS window. The permission is tied to
##               the exact content (SHA-256): if the mod changes, it has to be allowed again.
##   ok        - nothing risky found. Loads normally.
##
## This is a strong filter, not a sandbox: GDScript has no sandbox. Only install mods from people you trust.

const BINARY_RES_EXT := ["res", "scn"]
const CODE_TEXT_EXT := ["gd", "tscn", "tres", "json", "cfg"]
const NATIVE_EXT := ["exe", "dll", "so", "dylib", "gdextension", "bat", "cmd", "ps1", "psm1", "vbs", "vbe", "js",
	"jse", "wsf", "wsh", "msi", "msp", "scr", "com", "pif", "jar", "lnk", "hta", "cpl", "reg", "sys", "sh", "app",
	"apk", "py", "pyw", "appref-ms"]
const SKIP_EXT := ["md", "txt", "png", "jpg", "jpeg", "webp", "svg", "ogg", "mp3", "wav", "fbx", "glb", "gltf",
	"obj", "ttf", "otf", "import", "uid", "html", "htm", "css", "gdshader", "gdshaderinc", "shader"]
const MAX_SCAN_BYTES := 8 * 1024 * 1024

## Permission -> what it means for the player.
const PERMS := {
	"processes": "run programs or open files and links on your PC",
	"network": "connect to the internet or to other computers",
	"files": "read or write files outside the game's data folder",
	"hidden_code": "hide or build code at runtime (common trick of malware)",
	"tamper": "change the game's startup files or the loader's own settings",
	"packs": "load a .pck pack whose content cannot be checked",
}
const PERMS_ES := {
	"processes": "ejecutar programas o abrir archivos y enlaces en tu PC",
	"network": "conectarse a internet o a otros ordenadores",
	"files": "leer o escribir archivos fuera de la carpeta de datos del juego",
	"hidden_code": "esconder o generar código mientras se ejecuta (truco típico de virus)",
	"tamper": "cambiar los archivos de arranque del juego o los ajustes del loader",
	"packs": "cargar un paquete .pck que no se puede revisar",
}

## [permission, regex] checked on code (comments removed).
const RULES := [
	["processes", "\\bOS\\s*\\.\\s*(execute|execute_with_pipe|create_process|create_instance|kill|shell_open|shell_show_in_file_manager|set_restart_on_exit)\\b"],
	["network", "\\b(HTTPRequest|HTTPClient|StreamPeerTCP|StreamPeerTLS|TCPServer|PacketPeerUDP|UDPServer|PacketPeerDTLS|DTLSServer|WebSocketPeer|WebSocketMultiplayerPeer|WebRTCPeerConnection|WebRTCMultiplayerPeer|WebRTCDataChannel|ENetConnection|ENetMultiplayerPeer|ENetPacketPeer|JavaScriptBridge)\\b|\\bIP\\s*\\.\\s*resolve_hostname"],
	["files", "\\bOS\\s*\\.\\s*(get_environment|set_environment|unset_environment|get_system_dir|get_executable_path|move_to_trash|get_cache_dir|get_config_dir|get_data_dir|read_string_from_stdin|read_buffer_from_stdin)\\b"],
	["files", "\"(?:[A-Za-z]:[\\\\/]|\\\\\\\\|~[\\\\/]|/(?:Users|home|etc|usr|var|tmp|private|Library|System|bin|opt|mnt)\\b)"],
	["files", "(?i)%(appdata|localappdata|userprofile|temp|tmp|windir|systemroot|systemdrive|programdata|programfiles|homepath|homedrive|public|comspec|onedrive|username)%|\\$env:|\\.\\.[\\\\/]"],
	["files", "globalize_path\\s*\\(\\s*\"res://"],
	["hidden_code", "\\bExpression\\b|\\bGDScript\\s*\\.\\s*new\\b|\\.\\s*source_code\\b|\\b(str_to_var|bytes_to_var_with_objects|dict_to_inst|inst_to_dict)\\b|\\ballow_objects\\b|\\bMarshalls\\b|\\bEngine\\s*\\.\\s*get_singleton\\b|\\bClassDB\\s*\\.\\s*(instantiate|class_call_static)\\b"],
	["packs", "\\b(load_resource_pack|mount_pack|PCKPacker|ZIPPacker)\\b"],
	["tamper", "override\\.cfg|trust\\.json|mod_states\\.json|disabled_patches|hood_modloader/|\\bengine\\.cfg|\\bsettings\\.cfg|project\\.binary"],
]

## Names that must not appear inside strings (hidden calls like call("exe" + "cute")).
const HIDDEN_NAMES := ["execute", "create_process", "create_instance", "shell_open", "execute_with_pipe",
	"get_environment", "HTTPRequest", "HTTPClient", "StreamPeerTCP", "PacketPeerUDP", "WebSocketPeer",
	"load_resource_pack", "move_to_trash", "Expression", "GDScript", "source_code", "get_singleton"]

static var _regexes := {}

const FILE_CACHE_MAX_ENTRIES := 2048
const FILE_CACHE_MAX_COST := 32 * 1024 * 1024
const FILE_CACHE_MAX_ENTRY_COST := 128 * 1024
const FILE_CACHE_SCHEMA := 1
const FILE_CACHE_RELATIVE_PATH := "hood_modloader/scan_cache_v1.json"
const FILE_CACHE_MAGIC := "HML_GUARD_CACHE_V1"
const FILE_CACHE_MAX_DISK_BYTES := 32 * 1024 * 1024

# Our cache, not something a mod gets to ship. The checksum catches corruption,
# not code already running as this OS user. This isn't a sandbox.
# Cache raw file findings only; never cache approvals, verdicts or declared permissions.
static var _file_cache: Dictionary = {}
static var _file_cache_cost := 0
static var _file_cache_stamp := ""
static var _file_cache_bound := false
static var _file_cache_disabled := false
static var _file_cache_dirty := false
static var _file_cache_saved_order := PackedStringArray()
static var _file_cache_disk_path := ""


## Scans a mod folder. Returns {verdict, findings:[{perm, file, line, text}], perms, undeclared, hash}.
static func scan_dir(dir_path: String, declared: Array) -> Dictionary:
	var files: PackedStringArray = []
	_walk(dir_path, "", files)
	files.sort()
	var findings: Array = []
	var hc := HashingContext.new()
	hc.start(HashingContext.HASH_SHA256)
	var cache_stamp := _file_cache_signature()
	for rel in files:
		var bytes := FileAccess.get_file_as_bytes(dir_path.path_join(rel))
		hc.update(rel.to_utf8_buffer())
		hc.update(bytes)
		_scan_file_cached(rel, bytes, findings, cache_stamp)
	_save_file_cache(cache_stamp)
	return _result(findings, declared, hc.finish().hex_encode())


## Scans a .zip mod without mounting it.
static func scan_zip(zip_path: String, declared: Array) -> Dictionary:
	var findings: Array = []
	var zr := ZIPReader.new()
	if zr.open(zip_path) != OK:
		findings.append({"perm": "blocked", "file": zip_path.get_file(), "line": 0, "text": "cannot open the zip"})
		return _result(findings, declared, "")
	var hc := HashingContext.new()
	hc.start(HashingContext.HASH_SHA256)
	var names := zr.get_files()
	names.sort()
	var cache_stamp := _file_cache_signature()
	for rel in names:
		if rel.ends_with("/"):
			continue
		var bytes := zr.read_file(rel)
		hc.update(rel.to_utf8_buffer())
		hc.update(bytes)
		_scan_file_cached(rel, bytes, findings, cache_stamp)
	zr.close()
	_save_file_cache(cache_stamp)
	return _result(findings, declared, hc.finish().hex_encode())


## A .pck cannot be listed without mounting it: it always needs the player's OK.
static func scan_pck(pck_path: String, declared: Array) -> Dictionary:
	var bytes := FileAccess.get_file_as_bytes(pck_path)
	var findings := [{"perm": "packs", "file": pck_path.get_file(), "line": 0, "text": "packed .pck, contents not checked"}]
	return _result(findings, declared, _sha(bytes) if bytes.size() > 0 else "")


## The manifest of a zip mod (read without mounting).
static func zip_manifest(zip_path: String) -> Dictionary:
	var zr := ZIPReader.new()
	if zr.open(zip_path) != OK:
		return {}
	var out := {}
	for rel in zr.get_files():
		if rel.get_file() == "mod.json":
			var bytes := zr.read_file(rel)
			var parsed = JSON.parse_string(bytes.get_string_from_utf8()) if _valid_utf8(bytes) else null
			if parsed is Dictionary:
				out = parsed
			break
	zr.close()
	return out


static func perm_text(perm: String, spanish: bool) -> String:
	return String((PERMS_ES if spanish else PERMS).get(perm, perm))


# ------------------------------------------------------------------ internals

static func _sha(bytes: PackedByteArray) -> String:
	var hc := HashingContext.new()
	hc.start(HashingContext.HASH_SHA256)
	hc.update(bytes)
	return hc.finish().hex_encode()


static func _reset_file_cache(stamp: String) -> void:
	_file_cache.clear()
	_file_cache_cost = 0
	_file_cache_stamp = stamp
	_file_cache_dirty = true


# Check the engine and implementation on first use. If the files change mid-launch,
# we might still be running the old script. Why trust that cache?
# Stop reading/writing it until the next process starts.
static func _file_cache_signature() -> String:
	if _file_cache_disabled:
		return ""
	var scanner := FileAccess.get_sha256("res://hood_modloader/security/mod_guard.gd")
	var parser := FileAccess.get_sha256("res://hood_modloader/gdc_source.gd")
	var resource_parser := "none"
	var resource_path := "res://hood_modloader/security/resource_scan.gd"
	if FileAccess.file_exists(resource_path):
		resource_parser = FileAccess.get_sha256(resource_path)
	if scanner.is_empty() or parser.is_empty() or resource_parser.is_empty():
		_file_cache_disabled = true
		_reset_file_cache("")
		return ""
	var engine := Engine.get_version_info()
	var stamp := JSON.stringify([FILE_CACHE_SCHEMA, scanner, parser, resource_parser,
		engine.get("string", ""), engine.get("hash", "")]).sha256_text()
	if not _file_cache_bound:
		_file_cache_bound = true
		_file_cache_disk_path = _resolve_file_cache_path()
		_reset_file_cache(stamp)
		_load_file_cache(stamp)
	elif stamp != _file_cache_stamp:
		_file_cache_disabled = true
		_reset_file_cache("")
		return ""
	if _file_cache_cost < 0 or _file_cache_cost > FILE_CACHE_MAX_COST or _file_cache.size() > FILE_CACHE_MAX_ENTRIES:
		_reset_file_cache(stamp)
	return stamp


static func _absolute_cache_path(path: String) -> String:
	var normalized := path.replace("\\", "/").simplify_path()
	if not normalized.is_absolute_path() or normalized.begins_with("res://") or normalized.begins_with("user://"):
		return ""
	return normalized.trim_suffix("/")


static func _cache_path_under(path: String, root: String) -> bool:
	if OS.get_name() == "Windows":
		path = path.to_lower()
		root = root.to_lower()
	return path == root or path.begins_with(root + "/")


# Don't follow existing symlinks or reparse points, even if the path looks right.
# We can create missing child directories ourselves.
static func _cache_path_has_link(path: String) -> bool:
	var current := path
	while not current.is_empty():
		var parent := current.get_base_dir()
		if parent.is_empty() or parent == current:
			break
		var dir := DirAccess.open(parent)
		if dir != null and dir.is_link(current.get_file()):
			return true
		current = parent
	return false


# Classic mods can put files in the game dir and user://. Use the OS cache instead.
# No mod-supplied path bits or overlap. If that isn't safe, just use memory.
static func _resolve_file_cache_path() -> String:
	var base := _absolute_cache_path(OS.get_cache_dir())
	var game := _absolute_cache_path(OS.get_executable_path().get_base_dir())
	var user := _absolute_cache_path(ProjectSettings.globalize_path("user://"))
	var project := _absolute_cache_path(ProjectSettings.globalize_path("res://"))
	if base.is_empty() or game.is_empty() or user.is_empty() or not DirAccess.dir_exists_absolute(base):
		return ""
	var path := base.path_join(FILE_CACHE_RELATIVE_PATH)
	var folder := path.get_base_dir()
	var roots: Array[String] = [game, user]
	if not project.is_empty():
		roots.append(project)
	for root in roots:
		if _cache_path_under(folder, root) or _cache_path_under(root, folder):
			return ""
	if _cache_path_has_link(path):
		return ""
	return path


static func _cache_integer(value: Variant) -> bool:
	if not (value is int or value is float):
		return false
	var number := float(value)
	return is_finite(number) and number >= 0.0 and number <= 2147483647.0 and number == floor(number)


static func _cache_digest(value: String) -> bool:
	return value.length() == 64 and _regex("^[0-9a-f]{64}$").search(value) != null


# Check the file identity first. Cached paths are just strings to compare, never files to open.
static func _cache_relative_path(stamp: String, key: String) -> String:
	var prefix := stamp + ":"
	if not key.begins_with(prefix) or key.length() <= prefix.length() + 65:
		return ""
	if not _cache_digest(key.substr(prefix.length(), 64)) or key[prefix.length() + 64] != ":":
		return ""
	var rel := key.substr(prefix.length() + 65)
	return rel if rel.length() <= 4096 else ""


static func _decode_cached_findings(rel: String, value: Variant) -> Variant:
	if not value is Array or value.size() > FILE_CACHE_MAX_ENTRY_COST / 512:
		return null
	var rows: Array = []
	for f in value:
		if not f is Dictionary or f.size() != 4 or not f.get("perm") is String or not f.get("file") is String \
				or not f.get("text") is String or not _cache_integer(f.get("line")):
			return null
		if f["file"] != rel or (f["perm"] != "blocked" and not PERMS.has(f["perm"])):
			return null
		rows.append({"perm": f["perm"], "file": rel, "line": int(f["line"]), "text": f["text"]})
	return rows


# Validate the whole bounded cache before using any entries. Missing, broken or wrong version? Cold scan.
static func _load_file_cache(stamp: String) -> void:
	if _file_cache_disk_path.is_empty():
		return
	var f := FileAccess.open(_file_cache_disk_path, FileAccess.READ)
	if f == null:
		return
	if f.get_length() > FILE_CACHE_MAX_DISK_BYTES:
		return
	var text := f.get_as_text()
	var prefix := FILE_CACHE_MAGIC + "\n"
	if not text.begins_with(prefix) or text.length() <= prefix.length() + 65:
		return
	var checksum := text.substr(prefix.length(), 64)
	if not _cache_digest(checksum) or text[prefix.length() + 64] != "\n":
		return
	var payload := text.substr(prefix.length() + 65)
	if payload.sha256_text() != checksum:
		return
	var data: Variant = JSON.parse_string(payload)
	if not data is Dictionary or data.size() != 3 or not _cache_integer(data.get("schema")) \
			or int(data["schema"]) != FILE_CACHE_SCHEMA or data.get("stamp") != stamp or not data.get("entries") is Array:
		return
	var entries: Array = data["entries"]
	if entries.size() > FILE_CACHE_MAX_ENTRIES:
		return
	var restored: Dictionary = {}
	var total := 0
	for entry in entries:
		if not entry is Dictionary or entry.size() != 2 or not entry.get("key") is String:
			return
		var key: String = entry["key"]
		var rel := _cache_relative_path(stamp, key)
		if rel.is_empty() or restored.has(key):
			return
		var rows: Variant = _decode_cached_findings(rel, entry.get("findings"))
		if rows == null:
			return
		var cost := _file_cache_entry_cost(key, rows)
		total += cost
		if cost > FILE_CACHE_MAX_ENTRY_COST or total > FILE_CACHE_MAX_COST:
			return
		restored[key] = {"findings": rows, "cost": cost}
	_file_cache = restored
	_file_cache_cost = total
	_file_cache_saved_order = PackedStringArray(restored.keys())
	_file_cache_dirty = false


# Write a complete snapshot, then atomically replace the old cache. No verdicts, approvals or trust records.
static func _save_file_cache(stamp: String) -> void:
	if stamp.is_empty() or _file_cache_signature() != stamp:
		return
	if _file_cache_disk_path.is_empty() or _resolve_file_cache_path() != _file_cache_disk_path:
		return
	var order := PackedStringArray(_file_cache.keys())
	if not _file_cache_dirty and order == _file_cache_saved_order:
		return
	var entries: Array = []
	for key in order:
		var rel := _cache_relative_path(stamp, key)
		var entry: Variant = _file_cache[key]
		if rel.is_empty() or not _valid_file_cache_entry(rel, key, entry):
			_reset_file_cache(stamp)
			return
		entries.append({"key": key, "findings": entry["findings"]})
	var payload := JSON.stringify({"schema": FILE_CACHE_SCHEMA, "stamp": stamp, "entries": entries})
	var text := FILE_CACHE_MAGIC + "\n" + payload.sha256_text() + "\n" + payload
	if text.to_utf8_buffer().size() > FILE_CACHE_MAX_DISK_BYTES:
		return
	if DirAccess.make_dir_recursive_absolute(_file_cache_disk_path.get_base_dir()) != OK:
		return
	var temp := _file_cache_disk_path + ".tmp.%d.%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	var f := FileAccess.open(temp, FileAccess.WRITE)
	if f == null:
		return
	f.store_string(text)
	f.flush()
	var error := f.get_error()
	f.close()
	if error != OK or DirAccess.rename_absolute(temp, _file_cache_disk_path) != OK:
		DirAccess.remove_absolute(temp)
		return
	_file_cache_saved_order = order
	_file_cache_dirty = false


# Count the dictionary/key/UTF-32 overhead too, not just the raw data.
static func _file_cache_entry_cost(key: String, rows: Array) -> int:
	var cost := 256 + key.length() * 4
	for f: Dictionary in rows:
		cost += 512 + (String(f["perm"]).length() + String(f["file"]).length() + String(f["text"]).length()) * 4
		if cost > FILE_CACHE_MAX_ENTRY_COST:
			return cost
	return cost


static func _valid_file_cache_entry(rel: String, key: String, entry: Variant) -> bool:
	if not entry is Dictionary:
		return false
	if not entry.get("cost") is int or not entry.get("findings") is Array:
		return false
	var rows: Array = entry["findings"]
	for f in rows:
		if not f is Dictionary or not f.get("perm") is String or not f.get("file") is String \
				or not f.get("text") is String or not f.get("line") is int:
			return false
		if f["file"] != rel or int(f["line"]) < 0 or (f["perm"] != "blocked" and not PERMS.has(f["perm"])):
			return false
	var cost := int(entry["cost"])
	return cost <= FILE_CACHE_MAX_ENTRY_COST and cost <= _file_cache_cost and cost == _file_cache_entry_cost(key, rows)


static func _scan_file_cached(rel: String, bytes: PackedByteArray, findings: Array, cache_stamp: String) -> void:
	# Even cheap/ignored file types still need the old scan path and magic checks.
	var ext := rel.get_extension().to_lower()
	if cache_stamp.is_empty() or rel.length() > 4096 or ext in NATIVE_EXT or ext in SKIP_EXT or ext == "pck" \
			or (bytes.size() > MAX_SCAN_BYTES and not ext in BINARY_RES_EXT):
		_scan_file(rel, bytes, findings)
		return
	# Full path matters here (lang/config files), not just the extension.
	var key := cache_stamp + ":" + _sha(bytes) + ":" + rel
	if _file_cache.has(key):
		var entry: Variant = _file_cache[key]
		if _valid_file_cache_entry(rel, key, entry):
			# Dicts keep insertion order, so put the cache hit back at the newest end.
			_file_cache.erase(key)
			_file_cache[key] = entry
			findings.append_array((entry["findings"] as Array).duplicate(true))
			return
		_reset_file_cache(cache_stamp)
	var scanned: Array = []
	_scan_file(rel, bytes, scanned)
	findings.append_array(scanned)
	var cost := _file_cache_entry_cost(key, scanned)
	if cost > FILE_CACHE_MAX_ENTRY_COST:
		return
	while _file_cache.size() >= FILE_CACHE_MAX_ENTRIES or _file_cache_cost + cost > FILE_CACHE_MAX_COST:
		if _file_cache.is_empty():
			_reset_file_cache(cache_stamp)
			break
		var oldest: Variant = _file_cache.keys()[0]
		var evicted: Variant = _file_cache[oldest]
		if not evicted is Dictionary or not evicted.get("cost") is int or int(evicted["cost"]) <= 0 \
				or int(evicted["cost"]) > _file_cache_cost:
			_reset_file_cache(cache_stamp)
			break
		_file_cache_cost -= int(evicted["cost"])
		_file_cache.erase(oldest)
	_file_cache[key] = {"findings": scanned.duplicate(true), "cost": cost}
	_file_cache_cost += cost
	_file_cache_dirty = true


static func _walk(root: String, rel: String, out: PackedStringArray) -> void:
	var dir := DirAccess.open(root.path_join(rel))
	if dir == null:
		return
	dir.include_hidden = true
	for f in dir.get_files():
		out.append(rel.path_join(f) if rel != "" else f)
	for d in dir.get_directories():
		_walk(root, rel.path_join(d) if rel != "" else d, out)


static func _scan_file(rel: String, bytes: PackedByteArray, findings: Array) -> void:
	var ext := rel.get_extension().to_lower()
	if ext in NATIVE_EXT:
		findings.append({"perm": "blocked", "file": rel, "line": 0, "text": "native or executable file (.%s)" % ext})
		return
	if bytes.size() >= 2 and bytes[0] == 0x4D and bytes[1] == 0x5A:   # "MZ": a Windows program, whatever its name
		findings.append({"perm": "blocked", "file": rel, "line": 0, "text": "Windows program disguised as .%s" % ext})
		return
	if ext == "pck":
		findings.append({"perm": "packs", "file": rel, "line": 0, "text": "packed .pck, contents not checked"})
		return
	if rel.get_file().to_lower() == "override.cfg":
		return   # a classic mod's own override.cfg: Godot never uses it from here; the loader checks the scripts it lists
	if ext in BINARY_RES_EXT:
		_scan_binary_resource(rel, bytes, findings)
		return
	if ext in SKIP_EXT or bytes.size() > MAX_SCAN_BYTES:
		return
	if ext == "json" and rel.get_base_dir().get_file() == "lang":
		return   # translation tables: plain text the loader only shows, never runs
	var text := ""
	if ext == "gdc":
		var d: Dictionary = preload("res://hood_modloader/gdc_source.gd").decompile_bytes(bytes)
		if not bool(d.get("ok", false)):
			findings.append({"perm": "hidden_code", "file": rel, "line": 0, "text": "compiled script that cannot be read"})
			return
		text = String(d.get("source", ""))
	else:
		if not _valid_utf8(bytes):
			# Preserve ASCII signatures in binary/unknown files. Code-bearing text with an invalid
			# encoding is also held for review, since the scanner cannot reliably interpret it.
			if ext in CODE_TEXT_EXT:
				var hint := "UTF-16 detected; save this file as UTF-8 and reload the mod" if is_utf16(bytes) else "code or configuration is not valid UTF-8"
				findings.append({"perm": "hidden_code", "file": rel, "line": 0, "text": hint})
			text = bytes.get_string_from_ascii()
		else:
			text = bytes.get_string_from_utf8()
		if ext == "json":
			text = _json_code(text)
	_scan_code(rel, text, findings)


# Read resource bytes, don't load objects just to decide whether they're safe.
# Incomplete/reviewed parses still get the old raw checks within the original scan budget.
# Incomplete ones also get a review finding.
static func _scan_binary_resource(rel: String, bytes: PackedByteArray, findings: Array) -> void:
	var parsed: Dictionary = preload("res://hood_modloader/security/resource_scan.gd").inspect(bytes)
	var decoded: Variant = parsed.get("text")
	var review: Variant = parsed.get("review")
	var complete: bool = parsed.get("ok", false) == true and decoded is String and review is Array
	if decoded is String and not decoded.is_empty():
		_scan_code(rel, decoded, findings)
	if review is Array:
		for reason in review:
			if reason is String and not reason.is_empty():
				findings.append({"perm": "hidden_code", "file": rel, "line": 0, "text": reason})
			else:
				complete = false
	if not complete:
		var reason_text := String(parsed.get("reason", ""))
		if reason_text.is_empty():
			reason_text = "invalid inspection result"
		findings.append({"perm": "hidden_code", "file": rel, "line": 0,
			"text": "binary resource inspection incomplete: " + reason_text})
	if bytes.size() <= MAX_SCAN_BYTES and (not complete or (review is Array and not review.is_empty())):
		_scan_code(rel, bytes.get_string_from_ascii(), findings)


## Only identify UTF-16 with a BOM. UTF-32 has an overlapping little-endian prefix.
static func is_utf16(bytes: PackedByteArray) -> bool:
	if bytes.size() < 2:
		return false
	if bytes.size() >= 4 and ((bytes[0] == 0xff and bytes[1] == 0xfe and bytes[2] == 0 and bytes[3] == 0) \
			or (bytes[0] == 0 and bytes[1] == 0 and bytes[2] == 0xfe and bytes[3] == 0xff)):
		return false
	return (bytes[0] == 0xff and bytes[1] == 0xfe) or (bytes[0] == 0xfe and bytes[1] == 0xff)


static func _valid_utf8(bytes: PackedByteArray) -> bool:
	var i := 0
	while i < bytes.size():
		var first := int(bytes[i])
		if first < 0x80:
			i += 1
			continue
		var count := 0
		if first >= 0xc2 and first <= 0xdf:
			count = 2
		elif first >= 0xe0 and first <= 0xef:
			count = 3
		elif first >= 0xf0 and first <= 0xf4:
			count = 4
		else:
			return false
		if i + count > bytes.size():
			return false
		var second := int(bytes[i + 1])
		if second < 0x80 or second > 0xbf:
			return false
		if (first == 0xe0 and second < 0xa0) or (first == 0xed and second > 0x9f) \
				or (first == 0xf0 and second < 0x90) or (first == 0xf4 and second > 0x8f):
			return false
		for j in range(2, count):
			if bytes[i + j] < 0x80 or bytes[i + j] > 0xbf:
				return false
		i += count
	return true


## Patches in JSON carry GDScript inside strings: pull those strings out and scan them as code.
static func _json_code(src: String) -> String:
	var parser := JSON.new()
	if parser.parse(src) != OK or parser.data == null:
		return src
	var out := PackedStringArray()
	_collect_strings(parser.data, out)
	return "\n".join(out)


static func _collect_strings(v: Variant, out: PackedStringArray) -> void:
	if v is String:
		out.append(v)
	elif v is Array:
		for x in v:
			_collect_strings(x, out)
	elif v is Dictionary:
		for k in v:
			_collect_strings(v[k], out)


static func _regex(pattern: String) -> RegEx:
	if not _regexes.has(pattern):
		var re := RegEx.new()
		re.compile(pattern)
		_regexes[pattern] = re
	return _regexes[pattern]


static func _scan_code(rel: String, text: String, findings: Array) -> void:
	var lines := text.split("\n")
	var seen := {}
	for i in lines.size():
		var code := _strip_comment(lines[i])
		if code.strip_edges() == "":
			continue
		for rule in RULES:
			var m := _regex(String(rule[1])).search(code)
			if m != null:
				var key := "%s|%s" % [rule[0], m.get_string()]
				if seen.has(key):
					continue
				seen[key] = true
				findings.append({"perm": String(rule[0]), "file": rel, "line": i + 1, "text": m.get_string().strip_edges()})
		# hidden names: glue "a" + "b" string pieces, then look inside every string literal
		var glued := _regex("\"\\s*\\+\\s*\"").sub(code, "", true)
		for sm in _regex("\"((?:[^\"\\\\]|\\\\.)*)\"").search_all(glued):
			var s := sm.get_string(1)
			for hidden in HIDDEN_NAMES:
				if s.contains(hidden) and not seen.has("hidden|" + hidden):
					seen["hidden|" + hidden] = true
					findings.append({"perm": "hidden_code", "file": rel, "line": i + 1, "text": "\"%s\" inside a string" % hidden})
	if text.count("char(") > 12 or text.count("get_string_from_utf8") > 4:
		findings.append({"perm": "hidden_code", "file": rel, "line": 0, "text": "builds text from character codes"})


static func _strip_comment(line: String) -> String:
	var in_str := ""
	var i := 0
	while i < line.length():
		var c := line[i]
		if in_str != "":
			if c == "\\":
				i += 2
				continue
			if c == in_str:
				in_str = ""
		elif c == "\"" or c == "'":
			in_str = c
		elif c == "#":
			return line.substr(0, i)
		i += 1
	return line


static func _result(findings: Array, declared: Array, content_hash: String) -> Dictionary:
	var perms := []
	var blocked := false
	for f in findings:
		if f["perm"] == "blocked":
			blocked = true
		elif not f["perm"] in perms:
			perms.append(f["perm"])
	var undeclared := []
	for p in perms:
		if not p in declared:
			undeclared.append(p)
	var verdict := "blocked" if blocked else ("ask" if not perms.is_empty() else "ok")
	return {"verdict": verdict, "findings": findings, "perms": perms, "undeclared": undeclared, "hash": content_hash}
