extends Control
class_name JuicyWindow

var window_id: StringName
var is_open := false
var pauses_game := false
var blocks_gameplay := true
var exclusive := false
var panel_path: NodePath
var _panel: Node


func _ready() -> void:
	_panel = get_node_or_null(panel_path)
	UIManager.register_window(self)
	if has_method("_on_ready_configured"):
		call("_on_ready_configured")


func open() -> void:
	is_open = true
	if has_method("_on_before_open"):
		call("_on_before_open")


func close() -> void:
	is_open = false
	if has_method("_on_before_close"):
		call("_on_before_close")
