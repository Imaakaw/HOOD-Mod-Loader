extends HTTPRequest
## Downloads only explicitly published ZIPs to a cache outside the loader's mod roots.
## The directory provides the manifest over the same origin as the listing.

const ServerInstances := preload("res://hood_modloader/server_instances.gd")

const CACHE := "user://hood_mods/server_downloads"
const MAX_ARCHIVES := 16
const MAX_ARCHIVE_BYTES := 16 * 1024 * 1024
const MAX_TOTAL_BYTES := 64 * 1024 * 1024
const MAX_MANIFEST_BYTES := 8192


func _init() -> void:
	timeout = 20.0
	max_redirects = 0
	accept_gzip = false


## Returns {ok, count, folder, generation, instance} or {ok: false, error}. It does not install or execute packages.
## Set stage_instance to false when only the verified download is needed.
func prepare(base: String, server_id: String, stage_instance := true) -> Dictionary:
	var id_pattern := RegEx.create_from_string("^[A-Za-z0-9_-]{1,64}$")
	var hash_pattern := RegEx.create_from_string("^[a-f0-9]{64}$")
	if id_pattern.search(server_id) == null:
		return _error("Invalid shared mod server ID")
	# Do not allow the listing to supply or redirect to another URL.
	var url := base.trim_suffix("/") + "/api/servers/" + server_id + "/mods"
	var response := await _request_bytes(url, MAX_MANIFEST_BYTES)
	if not response["ok"]:
		return _error(_manifest_error(response))
	var manifest = JSON.parse_string((response["body"] as PackedByteArray).get_string_from_utf8())
	if not manifest is Dictionary or manifest.get("schema_version") != 1:
		return _error("Invalid server mod manifest")
	var packages = manifest.get("packages")
	if not packages is Array or packages.size() > MAX_ARCHIVES:
		return _error("Invalid server mod list")
	var sizes := {}
	var total := 0
	for item in packages:
		if not item is Dictionary or not item.get("sha256") is String:
			return _error("Invalid server mod entry")
		var hash: String = item["sha256"]
		var size = item.get("size")
		if hash_pattern.search(hash) == null or sizes.has(hash) or not (size is int or size is float):
			return _error("Invalid server mod entry")
		if size < 1 or size > MAX_ARCHIVE_BYTES or size != int(size):
			return _error("Invalid server mod size")
		sizes[hash] = int(size)
		total += int(size)
		if total > MAX_TOTAL_BYTES:
			return _error("Server mod download exceeds the size limit")
	var folder := CACHE.path_join(base.sha256_text()).path_join(server_id.sha256_text())
	if not sizes.is_empty() and not ServerInstances._safe_dir(folder, true):
		return _error("Could not create the server mod cache")
	for hash: String in sizes:
		var destination := folder.path_join(hash + ".zip")
		if ServerInstances._is_link(destination):
			return _error("Could not write the server mod cache")
		if _matches(destination, sizes[hash], hash):
			continue
		var download := await _request_bytes(url + "/" + hash, sizes[hash])
		var bytes: PackedByteArray = download["body"]
		if not download["ok"] or bytes.size() != sizes[hash]:
			return _error("A server mod could not be downloaded at the expected size")
		var hashing := HashingContext.new()
		if hashing.start(HashingContext.HASH_SHA256) != OK or hashing.update(bytes) != OK or hashing.finish().hex_encode() != hash:
			return _error("A server mod failed its SHA-256 check")
		var temporary := destination + "." + Crypto.new().generate_random_bytes(8).hex_encode() + ".part"
		if ServerInstances._is_link(temporary) or FileAccess.file_exists(temporary):
			return _error("Could not write the server mod cache")
		var file := FileAccess.open(temporary, FileAccess.WRITE)
		if file == null:
			return _error("Could not write the server mod cache")
		file.store_buffer(bytes)
		file.close()
		if not _matches(temporary, sizes[hash], hash) or DirAccess.rename_absolute(temporary, destination) != OK:
			DirAccess.remove_absolute(temporary)
			return _error("Could not save the verified server mod")
	var generation := ""
	var instance := ""
	if not sizes.is_empty():
		generation = _record_generation(folder, base, server_id, sizes)
		if generation == "":
			return _error("Could not record the verified server mod list")
		if stage_instance:
			var staged := ServerInstances.prepare(base, server_id, generation)
			if not staged["ok"]:
				return staged
			instance = staged["folder"]
	return {"ok": true, "count": sizes.size(), "folder": folder, "generation": generation, "instance": instance}


## Persist a content-addressed snapshot only after every cached ZIP is verified.
## It contains no credentials and is not an authorization to run downloaded code.
static func _record_generation(folder: String, base: String, server_id: String, sizes: Dictionary) -> String:
	var hashes := sizes.keys()
	hashes.sort()
	var packages: Array = []
	for hash: String in hashes:
		var size: int = sizes[hash]
		if not _matches(folder.path_join(hash + ".zip"), size, hash):
			return ""
		packages.append({"sha256": hash, "size": size})
	var record := {"schema_version": 1, "directory_sha256": base.sha256_text(),
		"server_id": server_id, "packages": packages}
	var encoded := JSON.stringify(record)
	var record_dir := folder.path_join("generations")
	if not ServerInstances._safe_dir(record_dir, true):
		return ""
	var destination := record_dir.path_join(encoded.sha256_text() + ".json")
	if ServerInstances._is_link(destination):
		return ""
	if FileAccess.file_exists(destination):
		return destination if FileAccess.get_file_as_string(destination) == encoded else ""
	var temporary := destination + "." + Crypto.new().generate_random_bytes(8).hex_encode() + ".part"
	if ServerInstances._is_link(temporary) or FileAccess.file_exists(temporary):
		return ""
	var file := FileAccess.open(temporary, FileAccess.WRITE)
	if file == null:
		return ""
	file.store_string(encoded)
	var error := file.get_error()
	file.close()
	if error != OK or FileAccess.get_file_as_string(temporary) != encoded:
		DirAccess.remove_absolute(temporary)
		return ""
	if DirAccess.rename_absolute(temporary, destination) != OK:
		DirAccess.remove_absolute(temporary)
		return ""
	return destination


func _request_bytes(url: String, limit: int) -> Dictionary:
	body_size_limit = limit
	var error := request(url)
	if error != OK:
		return {"ok": false, "status": 0, "result": -1, "body": PackedByteArray()}
	var response: Array = await request_completed
	return {"ok": response[0] == RESULT_SUCCESS and response[1] == 200,
		"result": response[0], "status": response[1], "body": response[3]}


static func _manifest_error(response: Dictionary) -> String:
	if int(response["result"]) != RESULT_SUCCESS:
		return "Could not reach the server mod directory. Check that it is running."
	if int(response["status"]) == 404:
		return "Server mod list is no longer available. Refresh the server list."
	if int(response["status"]) == 503:
		var details = JSON.parse_string((response["body"] as PackedByteArray).get_string_from_utf8())
		var code = details.get("code", "") if details is Dictionary else ""
		match code:
			"INVALID_NAME":
				return "A ZIP has an invalid name. Use letters, numbers, dots, underscores or hyphens."
			"INVALID_ZIP":
				return "A server ZIP is empty or invalid. Check the server console."
			"ARCHIVE_TOO_LARGE":
				return "A server ZIP exceeds the 16 MiB limit. Check the server console."
			"TOO_MANY_ARCHIVES":
				return "The server has more than 16 shared ZIP files."
			"TOTAL_TOO_LARGE":
				return "The shared ZIP files exceed the 64 MiB total limit."
		return "Server mods are unavailable. Check the server console and shared folder."
	return "Could not read the server mod manifest."


static func _matches(path: String, size: int, hash: String) -> bool:
	if not ServerInstances._safe_dir(path.get_base_dir(), false) or ServerInstances._is_link(path):
		return false
	var file := FileAccess.open(path, FileAccess.READ)
	return file != null and file.get_length() == size and FileAccess.get_sha256(path) == hash


static func _error(message: String) -> Dictionary:
	return {"ok": false, "error": message}
