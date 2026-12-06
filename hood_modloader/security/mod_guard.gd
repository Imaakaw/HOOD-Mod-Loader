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


## Scans a mod folder. Returns {verdict, findings:[{perm, file, line, text}], perms, undeclared, hash}.
static func scan_dir(dir_path: String, declared: Array) -> Dictionary:
	var files: PackedStringArray = []
	_walk(dir_path, "", files)
	files.sort()
	var findings: Array = []
	var hc := HashingContext.new()
	hc.start(HashingContext.HASH_SHA256)
	for rel in files:
		var bytes := FileAccess.get_file_as_bytes(dir_path.path_join(rel))
		hc.update(rel.to_utf8_buffer())
		hc.update(bytes)
		_scan_file(rel, bytes, findings)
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
	for rel in names:
		if rel.ends_with("/"):
			continue
		var bytes := zr.read_file(rel)
		hc.update(rel.to_utf8_buffer())
		hc.update(bytes)
		_scan_file(rel, bytes, findings)
	zr.close()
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
	elif ext in BINARY_RES_EXT:
		text = bytes.get_string_from_ascii()   # embedded script sources show up as plain text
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
