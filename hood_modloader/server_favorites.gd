extends RefCounted
## Favorites identify a live directory entry, not a cached IP or a direct connection.

const ServerInstances := preload("res://hood_modloader/server_instances.gd")
const FILE := "user://hood_mods/server_favorites.json"
const BACKUP := FILE + ".backup"
const MAX_FAVORITES := 256
const MAX_BYTES := 65536


static func identity(base: String, id: String) -> Dictionary:
	var pattern := RegEx.create_from_string("^[A-Za-z0-9_-]{1,64}$")
	var directory := base.strip_edges().trim_suffix("/")
	if directory.is_empty() or pattern.search(id) == null:
		return {}
	return {"directory_sha256": directory.sha256_text(), "server_id": id}


static func read() -> Dictionary:
	var folder := FILE.get_base_dir()
	if not DirAccess.dir_exists_absolute(folder):
		return {"ok": true, "items": []}
	if not ServerInstances._safe_dir(folder, false) or ServerInstances._is_link(FILE) or ServerInstances._is_link(BACKUP):
		return {"ok": false}
	var path := FILE if FileAccess.file_exists(FILE) else BACKUP
	if not FileAccess.file_exists(path):
		if DirAccess.dir_exists_absolute(FILE) or DirAccess.dir_exists_absolute(BACKUP):
			return {"ok": false}
		return {"ok": true, "items": []}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() > MAX_BYTES:
		return {"ok": false}
	var content := file.get_as_text()
	file.close()
	var parser := JSON.new()
	if parser.parse(content) != OK:
		return {"ok": false}
	var parsed = parser.data
	if not parsed is Dictionary or parsed.get("schema_version") != 1 or not parsed.get("favorites") is Array:
		return {"ok": false}
	var entries: Array = parsed["favorites"]
	if entries.size() > MAX_FAVORITES:
		return {"ok": false}
	var hash_pattern := RegEx.create_from_string("^[a-f0-9]{64}$")
	var id_pattern := RegEx.create_from_string("^[A-Za-z0-9_-]{1,64}$")
	var result: Array = []
	for entry in entries:
		if not entry is Dictionary or not entry.get("directory_sha256") is String or not entry.get("server_id") is String:
			return {"ok": false}
		if hash_pattern.search(entry["directory_sha256"]) == null or id_pattern.search(entry["server_id"]) == null:
			return {"ok": false}
		var item := {"directory_sha256": entry["directory_sha256"], "server_id": entry["server_id"]}
		if contains(result, item):
			return {"ok": false}
		result.append(item)
	return {"ok": true, "items": result}


static func contains(items: Array, item: Dictionary) -> bool:
	if item.is_empty():
		return false
	for entry in items:
		if entry["directory_sha256"] == item["directory_sha256"] and entry["server_id"] == item["server_id"]:
			return true
	return false


static func toggle(base: String, id: String) -> Dictionary:
	var item := identity(base, id)
	var current := read()
	if item.is_empty() or not current["ok"]:
		return {"ok": false}
	var items: Array = current["items"]
	if contains(items, item):
		items = items.filter(func(entry): return entry["directory_sha256"] != item["directory_sha256"] or entry["server_id"] != item["server_id"])
	elif items.size() < MAX_FAVORITES:
		items.append(item)
	else:
		return {"ok": false}
	if not _write(items):
		return {"ok": false}
	return {"ok": true, "items": items}


static func _write(items: Array) -> bool:
	var folder := FILE.get_base_dir()
	if not ServerInstances._safe_dir(folder, true) or ServerInstances._is_link(FILE) or ServerInstances._is_link(BACKUP) \
			or DirAccess.dir_exists_absolute(FILE) or DirAccess.dir_exists_absolute(BACKUP):
		return false
	var temporary := FILE + "." + Crypto.new().generate_random_bytes(16).hex_encode() + ".part"
	if ServerInstances._is_link(temporary) or FileAccess.file_exists(temporary):
		return false
	var file := FileAccess.open(temporary, FileAccess.WRITE)
	if file == null:
		return false
	var content := JSON.stringify({"schema_version": 1, "favorites": items})
	file.store_string(content)
	var error := file.get_error()
	file.close()
	if error != OK or FileAccess.get_file_as_string(temporary) != content:
		DirAccess.remove_absolute(temporary)
		return false
	# Godot's Windows rename deletes an existing destination before moving.
	# Move the old file aside first, so a failed move can be recovered.
	if not FileAccess.file_exists(FILE) and FileAccess.file_exists(BACKUP):
		if DirAccess.rename_absolute(BACKUP, FILE) != OK:
			DirAccess.remove_absolute(temporary)
			return false
	if FileAccess.file_exists(FILE):
		if FileAccess.file_exists(BACKUP) and DirAccess.remove_absolute(BACKUP) != OK:
			DirAccess.remove_absolute(temporary)
			return false
		if DirAccess.rename_absolute(FILE, BACKUP) != OK:
			DirAccess.remove_absolute(temporary)
			return false
	if DirAccess.rename_absolute(temporary, FILE) != OK:
		if FileAccess.file_exists(BACKUP):
			DirAccess.rename_absolute(BACKUP, FILE)
		DirAccess.remove_absolute(temporary)
		return false
	if FileAccess.file_exists(BACKUP):
		DirAccess.remove_absolute(BACKUP)
	return true
