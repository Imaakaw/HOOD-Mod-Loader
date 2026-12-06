extends SceneTree


func _initialize() -> void:
	call_deferred("run")


func run() -> void:
	var loader = load("res://hood_modloader/mod_loader.gd").new()
	var mods: Array[Dictionary] = [
		{"id": "dependent", "priority": -10, "dependencies": ["base"]},
		{"id": "base", "priority": 10},
		{"id": "missing", "dependencies": ["absent"]},
		{"id": "transitive", "dependencies": ["missing"]},
		{"id": "invalid", "dependencies": "base"},
		{"id": "bad_element", "dependencies": [42]},
		{"id": "invalid_child", "dependencies": ["bad_element"]},
		{"id": "cycle_a", "dependencies": ["cycle_b"]},
		{"id": "cycle_b", "dependencies": ["cycle_a"]},
		{"id": "cycle_child", "dependencies": ["cycle_a"]},
	]
	var ordered: Array = loader._sorted(mods)
	assert(ordered.map(func(m): return m.id) == ["base", "dependent"])
	assert(mods[2]._state == "error: missing dependency absent")
	assert(mods[3]._state == "error: unresolved dependency missing")
	assert(mods[4]._state.contains("dependencies must be"))
	assert(mods[5]._state.contains("dependencies must be"))
	assert(mods[6]._state == "error: unresolved dependency bad_element")
	for index in [7, 8, 9]:
		assert(mods[index]._state.contains("dependency cycle"))
	loader.free()
	print("PASS: dependency ordering and failure propagation")
	quit(0)
