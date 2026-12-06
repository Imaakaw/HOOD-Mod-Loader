extends Node
## Fetch only the expected asset bytes; reuse verified copies across runs.
signal completed(logo: PackedByteArray, song: PackedByteArray)

const CACHE := "user://hood_cache/splash"
const MAX_LOGO := 4 * 1024 * 1024
const MAX_SONG := 8 * 1024 * 1024
const TIMEOUT := 8.0

var _pending := 0
var _results := {}


func start(config: Dictionary) -> void:
	_pending = 2
	_start_asset(config, "logo", "png", MAX_LOGO)
	_start_asset(config, "song", "mp3", MAX_SONG)


func _start_asset(config: Dictionary, kind: String, ext: String, limit: int) -> void:
	var url := String(config.get(kind + "_url", ""))
	if url.is_empty() and config.has(kind):
		# Retain compatibility with old splash.json files using local assets.
		var path := "res://hood_modloader/splash/" + String(config[kind])
		if FileAccess.file_exists(path):
			var file := FileAccess.open(path, FileAccess.READ)
			if file != null and file.get_length() <= limit:
				_done(kind, file.get_buffer(file.get_length()))
				return
		_done(kind, PackedByteArray())
		return
	_get_asset(kind, url, String(config.get(kind + "_sha256", "")), ext, limit)


func _get_asset(kind: String, url: String, digest: String, ext: String, limit: int) -> void:
	if digest.length() != 64 or not digest.is_valid_hex_number() or url.is_empty():
		_done(kind, PackedByteArray())
		return
	digest = digest.to_lower()
	var cache_path := CACHE.path_join(digest + "." + ext)
	var cache := _read_checked(cache_path, digest, limit)
	if not cache.is_empty():
		_done(kind, cache)
		return
	var request := HTTPRequest.new()
	request.timeout = TIMEOUT
	request.use_threads = true
	request.body_size_limit = limit
	add_child(request)
	request.request_completed.connect(_on_response.bind(request, kind, digest, cache_path, limit), CONNECT_ONE_SHOT)
	var err := request.request(url)
	if err != OK:
		request.queue_free()
		_done(kind, PackedByteArray())


func _on_response(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray,
		request: HTTPRequest, kind: String, digest: String, cache_path: String, limit: int) -> void:
	request.queue_free()
	if result != HTTPRequest.RESULT_SUCCESS or code != 200 or body.is_empty() or body.size() > limit or _hash(body) != digest:
		_done(kind, PackedByteArray())
		return
	# The bytes remain usable for this run even if the cache cannot be written.
	if DirAccess.make_dir_recursive_absolute(CACHE) == OK:
		var temp := cache_path + "." + Crypto.new().generate_random_bytes(8).hex_encode() + ".tmp"
		var file := FileAccess.open(temp, FileAccess.WRITE)
		if file != null:
			file.store_buffer(body)
			file.flush()
			var ok := file.get_error() == OK
			file.close()
			if ok:
				DirAccess.rename_absolute(temp, cache_path)
			DirAccess.remove_absolute(temp)
	_done(kind, body)


func _done(kind: String, bytes: PackedByteArray) -> void:
	_results[kind] = bytes
	_pending -= 1
	if _pending == 0:
		completed.emit(_results["logo"], _results["song"])


static func _read_checked(path: String, digest: String, limit: int) -> PackedByteArray:
	if not FileAccess.file_exists(path):
		return PackedByteArray()
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() <= 0 or file.get_length() > limit:
		return PackedByteArray()
	var bytes := file.get_buffer(file.get_length())
	return bytes if _hash(bytes) == digest else PackedByteArray()


static func _hash(bytes: PackedByteArray) -> String:
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	context.update(bytes)
	return context.finish().hex_encode()
