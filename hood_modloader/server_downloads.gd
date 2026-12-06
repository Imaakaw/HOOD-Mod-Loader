extends HTTPRequest
## Downloads only explicitly published ZIPs to a cache outside the loader's mod roots.
## The directory provides the manifest over the same origin as the listing.

const CACHE := "user://hood_mods/server_downloads"
const MAX_ARCHIVES := 16
const MAX_ARCHIVE_BYTES := 16 * 1024 * 1024
const MAX_TOTAL_BYTES := 64 * 1024 * 1024
const MAX_MANIFEST_BYTES := 8192


func _init() -> void:
	timeout = 20.0
	max_redirects = 0
	accept_gzip = false


## Returns {ok, count, folder} or {ok: false, error}. It does not install or execute packages.
func prepare(base: String, server_id: String) -> Dictionary:
	var id_pattern := RegEx.create_from_string("^[A-Za-z0-9_-]{1,64}$")
	var hash_pattern := RegEx.create_from_string("^[a-f0-9]{64}$")
	if id_pattern.search(server_id) == null:
		return _error("Invalid shared mod server ID")
	# Do not allow the listing to supply or redirect to another URL.
	var url := base.trim_suffix("/") + "/api/servers/" + server_id + "/mods"
	var response := await _request_bytes(url, MAX_MANIFEST_BYTES)
	if response.is_empty():
		return _error("Could not read the server mod manifest")
	var manifest = JSON.parse_string(response.get_string_from_utf8())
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
	if not sizes.is_empty() and DirAccess.make_dir_recursive_absolute(folder) != OK:
		return _error("Could not create the server mod cache")
	for hash: String in sizes:
		var destination := folder.path_join(hash + ".zip")
		if _matches(destination, sizes[hash], hash):
			continue
		var bytes := await _request_bytes(url + "/" + hash, sizes[hash])
		if bytes.size() != sizes[hash]:
			return _error("A server mod could not be downloaded at the expected size")
		var hashing := HashingContext.new()
		if hashing.start(HashingContext.HASH_SHA256) != OK or hashing.update(bytes) != OK or hashing.finish().hex_encode() != hash:
			return _error("A server mod failed its SHA-256 check")
		var temporary := destination + "." + Crypto.new().generate_random_bytes(8).hex_encode() + ".part"
		var file := FileAccess.open(temporary, FileAccess.WRITE)
		if file == null:
			return _error("Could not write the server mod cache")
		file.store_buffer(bytes)
		file.close()
		if not _matches(temporary, sizes[hash], hash) or DirAccess.rename_absolute(temporary, destination) != OK:
			DirAccess.remove_absolute(temporary)
			return _error("Could not save the verified server mod")
	return {"ok": true, "count": sizes.size(), "folder": folder}


func _request_bytes(url: String, limit: int) -> PackedByteArray:
	body_size_limit = limit
	if request(url) != OK:
		return PackedByteArray()
	var response: Array = await request_completed
	if response[0] != RESULT_SUCCESS or response[1] != 200:
		return PackedByteArray()
	return response[3]


static func _matches(path: String, size: int, hash: String) -> bool:
	var file := FileAccess.open(path, FileAccess.READ)
	return file != null and file.get_length() == size and FileAccess.get_sha256(path) == hash


static func _error(message: String) -> Dictionary:
	return {"ok": false, "error": message}
