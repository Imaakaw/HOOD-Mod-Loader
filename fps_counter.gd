extends CanvasLayer
## FPS counter: a small frame-rate readout in the top-right corner, over everything (menus included).
## Switched on and off with "Show FPS" in the game's own SETTINGS (added under VSync by a core patch) and
## remembered in user://hood_mods/settings.json ("show_fps"). Off by default.

const SETTINGS := "user://hood_mods/settings.json"
const REFRESH := 0.25

var loader
var enabled := false
var _label: Label
var _acc := 0.0


func _ready() -> void:
	name = "HoodFps"
	layer = 127
	process_mode = Node.PROCESS_MODE_ALWAYS
	_label = Label.new()
	_label.name = "Fps"
	_label.anchor_left = 1.0
	_label.anchor_right = 1.0
	_label.offset_left = -120.0
	_label.offset_right = -10.0
	_label.offset_top = 6.0
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_label.add_theme_font_size_override("font_size", 16)
	_label.add_theme_constant_override("outline_size", 5)
	_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	add_child(_label)
	enabled = bool(_read().get("show_fps", false))
	visible = enabled
	_update()


func set_enabled(on: bool) -> void:
	enabled = on
	visible = on
	var s := _read()
	s["show_fps"] = on
	DirAccess.make_dir_recursive_absolute(SETTINGS.get_base_dir())
	var f := FileAccess.open(SETTINGS, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(s, "\t"))
	if loader != null:
		loader.log_info("FPS counter " + ("on" if on else "off"))
	_update()


func _process(delta: float) -> void:
	if not enabled:
		return
	_acc += delta
	if _acc >= REFRESH:
		_acc = 0.0
		_update()


func _update() -> void:
	var fps := int(round(Engine.get_frames_per_second()))
	_label.text = "%d FPS" % fps
	var c := Color(0.45, 1.0, 0.45)
	if fps < 30:
		c = Color(1.0, 0.4, 0.35)
	elif fps < 55:
		c = Color(1.0, 0.85, 0.3)
	_label.add_theme_color_override("font_color", c)


func _read() -> Dictionary:
	if not FileAccess.file_exists(SETTINGS):
		return {}
	var d = JSON.parse_string(FileAccess.get_file_as_string(SETTINGS))
	return d if d is Dictionary else {}
