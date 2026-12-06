extends Node
var local_player = null
var _windows := {}
func toast(_text, _kind = 0, _seconds = 3.0): pass
func register_window(window: Node) -> void: _windows[window.window_id] = window
func find_window(id: StringName) -> JuicyWindow: return _windows.get(id) as JuicyWindow
func open(id: StringName) -> void:
	if find_window(id) != null: find_window(id).open()
func close(id: StringName) -> void:
	if find_window(id) != null: find_window(id).close()
