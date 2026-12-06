extends SceneTree

const Splash := preload("res://hood_modloader/splash/splash.gd")


func _initialize() -> void:
	call_deferred("run")


func run() -> void:
	var done := {"value": false}
	var screen := Splash.new()
	screen.finished.connect(func(): done.value = true)
	root.add_child(screen)
	var until := Time.get_ticks_msec() + 15000
	while screen._player == null and not done.value and Time.get_ticks_msec() < until:
		await process_frame
	assert(not done.value and screen._player != null and screen._player.stream is AudioStreamMP3)
	assert(screen._player.stream.data.size() > 0 and screen._player.stream.get_length() > 0)
	assert(screen._logo.texture != null)
	var key := InputEventKey.new()
	key.pressed = true
	key.keycode = KEY_SPACE
	screen._input(key)
	await create_timer(0.6).timeout
	assert(done.value)
	print("PASS: real URL splash image and audio loaded; skip resumes intro")
	quit(0)
