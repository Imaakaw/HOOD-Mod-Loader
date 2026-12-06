extends SceneTree

const Assets := preload("res://hood_modloader/splash/assets.gd")


func _initialize() -> void:
	call_deferred("run")


func fetch(config: Dictionary) -> Array:
	var node := Assets.new()
	root.add_child(node)
	var answer := {}
	node.completed.connect(func(logo, song): answer["data"] = [logo, song])
	node.start(config)
	var deadline := Time.get_ticks_msec() + 15000
	while not answer.has("data") and Time.get_ticks_msec() < deadline:
		await process_frame
	assert(answer.has("data"))
	node.queue_free()
	return answer["data"]


func run() -> void:
	var port := OS.get_environment("HOOD_SPLASH_TEST_PORT")
	var logo := "test-logo".to_utf8_buffer()
	var song := "test-song".to_utf8_buffer()
	var base := "http://127.0.0.1:" + port
	var config := {"logo_url": base + "/logo", "logo_sha256": Assets._hash(logo),
		"song_url": base + "/song", "song_sha256": Assets._hash(song)}
	var result := await fetch(config)
	assert(result[0] == logo and result[1] == song)
	assert(FileAccess.file_exists(Assets.CACHE.path_join(config.logo_sha256 + ".png")))
	assert(FileAccess.file_exists(Assets.CACHE.path_join(config.song_sha256 + ".mp3")))
	# Both files are reusable offline, and a modified cache must not be accepted.
	config.logo_url = "http://127.0.0.1:1/logo"
	config.song_url = "http://127.0.0.1:1/song"
	result = await fetch(config)
	assert(result[0] == logo and result[1] == song)
	var corrupt := FileAccess.open(Assets.CACHE.path_join(config.logo_sha256 + ".png"), FileAccess.WRITE)
	corrupt.store_string("corrupt")
	corrupt.close()
	result = await fetch(config)
	assert(result[0].is_empty() and result[1] == song)
	# A server returning bytes with the wrong digest cannot poison the cache.
	config.logo_url = base + "/logo"
	config.logo_sha256 = "0".repeat(64)
	result = await fetch(config)
	assert(result[0].is_empty() and result[1] == song)
	assert(not FileAccess.file_exists(Assets.CACHE.path_join(config.logo_sha256 + ".png")))
	var too_big := PackedByteArray()
	too_big.resize(Assets.MAX_LOGO + 1)
	config.logo_url = base + "/large"
	config.logo_sha256 = Assets._hash(too_big)
	result = await fetch(config)
	assert(result[0].is_empty() and result[1] == song)
	# Existing local configurations can still read their own assets.
	var local_logo := "res://hood_modloader/splash/legacy-logo.png"
	var local_song := "res://hood_modloader/splash/legacy-song.mp3"
	var file := FileAccess.open(local_logo, FileAccess.WRITE)
	file.store_buffer(logo)
	file.close()
	file = FileAccess.open(local_song, FileAccess.WRITE)
	file.store_buffer(song)
	file.close()
	result = await fetch({"logo": "legacy-logo.png", "song": "legacy-song.mp3"})
	assert(result[0] == logo and result[1] == song)
	DirAccess.remove_absolute(local_logo)
	DirAccess.remove_absolute(local_song)
	print("PASS: splash downloads, verified cache, offline reuse and corrupt data rejection")
	quit(0)
