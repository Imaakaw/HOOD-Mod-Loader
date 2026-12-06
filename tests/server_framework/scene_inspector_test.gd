extends SceneTree

const Inspector := preload("res://hood_modloader/scene_inspector.gd")

class FakeLoader:
	const VERSION := "test"
	var net = null
	var autotr = null
	var mods := []
	var instances := {}
	var patch_failures := []
	var game_dir := "user://"
	func tr_text(text: String, _flag := false) -> String: return text
	func foreign_autoloads() -> PackedStringArray: return []
	func get_fingerprint() -> String: return "test"

class FakeHood extends Node:
	var loader := FakeLoader.new()
	func t(text: String) -> String: return text
	func log_error(_text: String) -> void: pass

func _initialize() -> void:
	call_deferred("run")

func wait_search(inspector: Inspector) -> void:
	var deadline := Time.get_ticks_msec() + 10000
	while inspector.is_processing() and Time.get_ticks_msec() < deadline:
		await process_frame
	assert(not inspector.is_processing())

func run() -> void:
	var hood := FakeHood.new()
	root.add_child(hood)
	var ui = load("res://hood_modloader/api/ui.gd").new(hood)
	var box := VBoxContainer.new()
	root.add_child(box)
	ui._build_mods_window(box, null)
	var open_button: Button
	for child in box.get_children():
		if child is Button and child.text == "SCENE INSPECTOR":
			open_button = child
	assert(open_button != null)
	open_button.pressed.emit()
	var window = root.get_node("UIManager").find_window(&"hood_scene_inspector")
	assert(window != null and window.is_open)
	var inspector: Inspector = ui._inspector
	assert(inspector != null and inspector._search != null)
	var fixture := InspectorSpecialTarget.new()
	fixture.name = "InspectorTarget"
	fixture.position = Vector3(3, 2, 1)
	fixture.add_to_group("fixture_group")
	root.add_child(fixture)
	inspector._search.text = "inspectorTARGET"
	inspector.start_search()
	await wait_search(inspector)
	assert(inspector._list.item_count >= 1)
	var target_index := -1
	for i in inspector._list.item_count:
		if int(inspector._list.get_item_metadata(i)) == fixture.get_instance_id():
			target_index = i
	assert(target_index >= 0)
	inspector._list.item_selected.emit(target_index)
	assert(inspector._details.text.contains("InspectorTarget"))
	assert(inspector._details.text.contains("Node3D"))
	assert(inspector._details.text.contains("InspectorSpecialTarget"))
	assert(inspector._details.text.contains("fixture_group"))
	assert(inspector._details.text.contains("(3.0, 2.0, 1.0)"))
	inspector._search.text = "InspectorSpecialTarget"
	inspector.start_search()
	await wait_search(inspector)
	assert(inspector._list.item_count == 1)
	target_index = 0
	fixture.free()
	inspector._list.item_selected.emit(target_index)
	assert(inspector._details.text.contains("no longer available"))
	inspector._search.text = "x"
	inspector.start_search()
	assert(not inspector.is_processing() and inspector._list.item_count == 0)
	for i in 250:
		var n := Node.new()
		n.name = "BulkProbe%d" % i
		root.add_child(n)
	inspector._search.text = "BulkProbe"
	inspector.start_search()
	await wait_search(inspector)
	assert(inspector._list.item_count == Inspector.MAX_RESULTS)
	assert(inspector._status.text.contains("Limit reached"))
	inspector._search.text = "Node"
	inspector.start_search()
	assert(inspector.is_processing())
	window.close()
	assert(not inspector.is_processing() and inspector._pending.is_empty())
	assert(inspector._status.text == "Search stopped.")
	window.queue_free()
	box.queue_free()
	hood.queue_free()
	ui._windows.clear()
	ui._node_hooks.clear()
	ui._menu_buttons.clear()
	ui = null
	await process_frame
	print("PASS: scene inspector search, selection, limits and cancellation")
	quit(0)
