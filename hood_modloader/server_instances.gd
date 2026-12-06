extends RefCounted
## Stages verified archives separately for each server. Does not execute or install mods.

const CACHE := "user://hood_mods/server_downloads"
const INSTANCES := "user://hood_mods/server_instances"
const MAX_ARCHIVES := 16
const MAX_ARCHIVE_BYTES := 16 * 1024 * 1024
const MAX_TOTAL_BYTES := 64 * 1024 * 1024
const MAX_RECORD_BYTES := 8192


static func prepare(base: String, server_id: String, record_path: String) -> Dictionary:
	var hash_pattern := RegEx.create_from_string("^[a-f0-9]{64}$")
	if RegEx.create_from_string("^[A-Za-z0-9_-]{1,64}$").search(server_id) == null:
		return _error()
	var cache := CACHE.path_join(base.sha256_text()).path_join(server_id.sha256_text())
	var record_hash := record_path.get_file().get_basename()
	if hash_pattern.search(record_hash) == null or record_path != cache.path_join("generations").path_join(record_hash + ".json"):
		return _error()
	if not _safe_dir(cache.path_join("generations"), false) or _is_link(record_path):
		return _error()
	var record_file := FileAccess.open(record_path, FileAccess.READ)
	if record_file == null or record_file.get_length() > MAX_RECORD_BYTES:
		return _error()
	var encoded := record_file.get_as_text()
	record_file.close()
	if encoded.sha256_text() != record_hash:
		return _error()
	var record = JSON.parse_string(encoded)
	if not record is Dictionary or record.get("schema_version") != 1 or record.get("directory_sha256") != base.sha256_text() or record.get("server_id") != server_id:
		return _error()
	var packages = record.get("packages")
	if not packages is Array or packages.is_empty() or packages.size() > MAX_ARCHIVES:
		return _error()
	var sizes := {}
	var total := 0
	for package in packages:
		if not package is Dictionary or not package.get("sha256") is String:
			return _error()
		var hash: String = package["sha256"]
		var size = package.get("size")
		if hash_pattern.search(hash) == null or sizes.has(hash) or not (size is int or size is float):
			return _error()
		if size < 1 or size > MAX_ARCHIVE_BYTES or size != int(size):
			return _error()
		sizes[hash] = int(size)
		total += int(size)
		if total > MAX_TOTAL_BYTES or not _matches(cache.path_join(hash + ".zip"), int(size), hash):
			return _error()
	var parent := INSTANCES.path_join(base.sha256_text()).path_join(server_id.sha256_text()).path_join("generations")
	if not _safe_dir(parent, true):
		return _error()
	var destination := parent.path_join(record_hash)
	if DirAccess.dir_exists_absolute(destination) or _is_link(destination) or FileAccess.file_exists(destination):
		return {"ok": true, "folder": destination} if _verify(destination, encoded, sizes) else _error()
	# Incomplete staging directories are never used as generations.
	var staging := parent.path_join(".staging-" + Crypto.new().generate_random_bytes(16).hex_encode())
	if _is_link(staging) or DirAccess.dir_exists_absolute(staging) or FileAccess.file_exists(staging):
		return _error()
	if not _safe_dir(staging.path_join("mods"), true):
		return _error()
	for hash: String in sizes:
		var source := cache.path_join(hash + ".zip")
		var bytes := FileAccess.get_file_as_bytes(source)
		var digest := HashingContext.new()
		if bytes.size() != sizes[hash] or digest.start(HashingContext.HASH_SHA256) != OK or digest.update(bytes) != OK or digest.finish().hex_encode() != hash:
			return _error()
		var file := FileAccess.open(staging.path_join("mods").path_join(hash + ".zip"), FileAccess.WRITE)
		if file == null:
			return _error()
		file.store_buffer(bytes)
		var write_error := file.get_error()
		file.close()
		if write_error != OK:
			return _error()
	var manifest := FileAccess.open(staging.path_join("manifest.json"), FileAccess.WRITE)
	if manifest == null:
		return _error()
	manifest.store_string(encoded)
	var write_error := manifest.get_error()
	manifest.close()
	if write_error != OK or not _verify(staging, encoded, sizes):
		return _error()
	if DirAccess.rename_absolute(staging, destination) != OK:
		return _error()
	if not _verify(destination, encoded, sizes):
		return _error()
	return {"ok": true, "folder": destination}


static func _verify(folder: String, encoded: String, sizes: Dictionary) -> bool:
	if not _safe_dir(folder.path_join("mods"), false):
		return false
	var manifest := folder.path_join("manifest.json")
	if _is_link(manifest):
		return false
	var manifest_file := FileAccess.open(manifest, FileAccess.READ)
	if manifest_file == null or manifest_file.get_length() != encoded.to_utf8_buffer().size() or manifest_file.get_as_text() != encoded:
		return false
	manifest_file.close()
	var root := DirAccess.open(folder)
	if root == null:
		return false
	root.include_hidden = true
	var entries := root.get_files()
	var dirs := root.get_directories()
	if entries.size() != 1 or entries[0] != "manifest.json" or dirs.size() != 1 or dirs[0] != "mods":
		return false
	var mods := DirAccess.open(folder.path_join("mods"))
	if mods == null:
		return false
	mods.include_hidden = true
	if not mods.get_directories().is_empty() or mods.get_files().size() != sizes.size():
		return false
	for hash: String in sizes:
		if not _matches(folder.path_join("mods").path_join(hash + ".zip"), sizes[hash], hash):
			return false
	return true


static func _matches(path: String, size: int, hash: String) -> bool:
	if _is_link(path):
		return false
	var file := FileAccess.open(path, FileAccess.READ)
	return file != null and file.get_length() == size and FileAccess.get_sha256(path) == hash


## Create/check each component from user:// and reject links before entering it.
static func _safe_dir(path: String, create: bool) -> bool:
	if not path.begins_with("user://"):
		return false
	var current := "user://"
	for component in path.trim_prefix("user://").split("/", false):
		if component == "." or component == "..":
			return false
		var dir := DirAccess.open(current)
		if dir == null or dir.is_link(component):
			return false
		var next := current.path_join(component)
		if not DirAccess.dir_exists_absolute(next):
			if not create or dir.make_dir(component) != OK:
				return false
		if dir.is_link(component):
			return false
		current = next
	return true


static func _is_link(path: String) -> bool:
	var parent := DirAccess.open(path.get_base_dir())
	return parent == null or parent.is_link(path.get_file())


static func _error() -> Dictionary:
	return {"ok": false, "error": "Could not prepare the verified server mod instance"}
