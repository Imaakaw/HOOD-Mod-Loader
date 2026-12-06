extends SceneTree

const Preloader := preload("res://hood_modloader/preload_assets.gd")


func _initialize() -> void:
	call_deferred("run")


func run() -> void:
	var core: GDScript = load("res://hood_modloader/mod_loader.gd")
	var loader: Node = core.new()
	# The old flag cannot activate a built-in splash; the real intro patch remains usable.
	assert(OS.get_cmdline_user_args().has("--hood-splash"))
	assert(not loader.splash_wanted())
	assert(not FileAccess.file_exists("res://hood_modloader/splash/splash.gd"))
	var patches: Array = preload("res://hood_modloader/core_patches.gd").list()
	var source := "extends Node\nvar _done = false\nvar _timeline = null\nvar finishes = 0\nfunc _finish():\n\t_done = true\n\tfinishes += 1\nfunc skip(instant):\n\t_finish()\n"
	var intro_patches := 0
	for patch in patches:
		if patch.get("script") == "res://scripts/ui/boot_intro.gd":
			var result: Dictionary = preload("res://hood_modloader/script_patcher.gd").apply_patch(source, patch)
			assert(result["ok"])
			source = result["source"]
			intro_patches += 1
	assert(intro_patches == 2)
	var intro_script := GDScript.new()
	intro_script.source_code = source
	assert(intro_script.reload() == OK)
	root.get_node("HoodModLoader").splash_target = loader
	var container := Node.new()
	root.add_child(container)
	var intro: Node = intro_script.new()
	container.add_child(intro)
	intro._finish()
	assert(intro.finishes == 1 and container.get_child_count() == 1)
	assert(not loader.register_splash(Callable()))
	loader.dedicated_launch = true
	assert(not loader.register_splash(func(): return Node.new()))
	loader.dedicated_launch = false
	assert(loader.register_splash(func():
		var splash := Node.new()
		splash.add_user_signal("finished")
		return splash))
	assert(not loader.register_splash(func(): return Node.new()))
	var previous_game_dir: String = loader.game_dir
	loader.game_dir = ProjectSettings.globalize_path("user://")
	assert(DirAccess.make_dir_recursive_absolute("user://mods") == OK)
	var disabled := FileAccess.open("user://mods/NO_SPLASH", FileAccess.WRITE)
	assert(disabled != null)
	disabled.close()
	assert(not loader.splash_wanted())
	assert(DirAccess.remove_absolute("user://mods/NO_SPLASH") == OK)
	loader.game_dir = previous_game_dir
	assert(loader.splash_wanted())
	var with_splash: Node = intro_script.new()
	container.add_child(with_splash)
	with_splash._finish()
	assert(with_splash.finishes == 0)
	var screen := container.get_node_or_null("HoodModLoaderSplash")
	assert(screen != null)
	screen.emit_signal("finished")
	screen.emit_signal("finished")
	assert(with_splash.finishes == 1)
	var skipped: Node = intro_script.new()
	container.add_child(skipped)
	skipped.skip(true)
	assert(skipped.finishes == 1 and container.get_child_count() == 4)
	container.free()
	root.get_node("HoodModLoader").splash_target = null
	var calls := []
	loader._run_mod_start({"id": "profile_fixture"}, "late", func(): calls.append("started"))
	assert(calls == ["started"])
	loader.free()

	var warmup := Preloader.new()
	root.add_child(warmup)
	warmup.start()
	warmup._process(0.0)
	assert(warmup._active.is_empty() and warmup._next == 0)
	warmup._t0 -= Preloader.WARMUP_DELAY_MS
	warmup._process(0.0)
	assert(warmup._active.get_file() == "a.tscn")
	assert(warmup._next == 1 and warmup._kept.is_empty())
	var deadline := Time.get_ticks_msec() + 5000
	while warmup.is_processing() and Time.get_ticks_msec() < deadline:
		await process_frame
	assert(not warmup.is_processing())
	assert(warmup._kept.size() == 2)
	assert(warmup._kept.all(func(resource): return resource is PackedScene))
	assert(warmup._kept[1].resource_path.get_file() == "b.tscn")
	warmup.start()
	assert(not warmup.is_processing())
	print("PASS: optional splash hook, startup profiling and sequential resource warmup")
	quit(0)
