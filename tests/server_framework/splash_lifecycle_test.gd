extends SceneTree

const Splash := preload("res://hood_modloader/splash/splash.gd")
const CONFIG := "res://hood_modloader/splash/splash.json"


func write_config(content: String) -> void:
	var file := FileAccess.open(CONFIG, FileAccess.WRITE)
	assert(file != null)
	file.store_string(content)
	file.close()


func _initialize() -> void:
	call_deferred("run")


func run() -> void:
	var original := FileAccess.get_file_as_string(CONFIG)
	# No valid remote asset config: completion resumes the game without a stuck intro.
	write_config("{}")
	var called := {"done": false}
	var screen := Splash.new()
	screen.finished.connect(func(): called.done = true)
	root.add_child(screen)
	for _i in 30:
		if called.done:
			break
		await process_frame
	assert(called.done)
	# A player can skip while both requests are still pending.
	var config := {"logo_url": "http://127.0.0.1:1/logo", "logo_sha256": "a".repeat(64),
		"song_url": "http://127.0.0.1:1/song", "song_sha256": "b".repeat(64)}
	write_config(JSON.stringify(config))
	called.done = false
	screen = Splash.new()
	screen.finished.connect(func(): called.done = true)
	root.add_child(screen)
	var key := InputEventKey.new()
	key.pressed = true
	key.keycode = KEY_SPACE
	screen._input(key)
	await create_timer(0.6).timeout
	assert(called.done)
	write_config(original)
	print("PASS: splash failure and skip resume the intro")
	quit(0)
