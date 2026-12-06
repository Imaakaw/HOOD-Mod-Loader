extends SceneTree

const Preloader := preload("res://hood_modloader/preload_assets.gd")


func _initialize() -> void:
	call_deferred("run")


func run() -> void:
	var core: GDScript = load("res://hood_modloader/mod_loader.gd")
	var loader: Node = core.new()
	assert(not loader.splash_wanted())
	assert(not core._splash_requested([], "user://"))
	assert(core._splash_requested(["--hood-splash"], "user://"))
	assert(not core._splash_requested(["--hood-splash", "--no-splash"], "user://"))
	assert(DirAccess.make_dir_recursive_absolute("user://mods") == OK)
	var stop := FileAccess.open("user://mods/NO_SPLASH", FileAccess.WRITE)
	assert(stop != null)
	stop.close()
	assert(not core._splash_requested(["--hood-splash"], "user://"))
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
	print("PASS: splash opt-in, startup profiling and sequential resource warmup")
	quit(0)
