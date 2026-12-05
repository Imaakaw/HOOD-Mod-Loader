extends JuicyWindow
## A real HOOD window (JuicyWindow) built from code: registers itself with UIManager, gets the game's
## theme, open/close animation, sounds, Esc/Back handling. Created by hood.ui.window(...).

var title_text := ""
var width := 440.0
var legacy := true                 # menu look (title font, amber accent); false = in-game look
var build: Callable                # build(content: VBoxContainer, window)
var on_open: Callable
var on_close: Callable
var content: VBoxContainer


func setup(id: StringName, title: String, builder: Callable, opts := {}) -> void:
	window_id = id
	name = "ModWindow_" + String(id).validate_node_name()
	title_text = title
	build = builder
	width = float(opts.get("width", width))
	legacy = bool(opts.get("legacy", legacy))
	pauses_game = bool(opts.get("pauses_game", false))
	blocks_gameplay = bool(opts.get("blocks_gameplay", true))
	on_open = opts.get("on_open", Callable())
	on_close = opts.get("on_close", Callable())
	exclusive = false
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var backdrop := ColorRect.new()
	backdrop.name = "Backdrop"
	backdrop.color = Color(0, 0, 0, 0.55)
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(backdrop)
	var center := CenterContainer.new()
	center.name = "Center"
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	var panel := PanelContainer.new()
	panel.name = "Panel"
	panel.custom_minimum_size = Vector2(width, 0)
	center.add_child(panel)
	panel_path = ^"Center/Panel"


func uses_legacy_style() -> bool:
	return legacy


func _on_ready_configured() -> void:
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	_panel.add_child(col)
	var title := Label.new()
	title.text = title_text.to_upper()
	title.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	title.add_theme_font_override("font", UIThemeLegacy.font_title())
	title.add_theme_font_size_override("font_size", UIThemeLegacy.FONT_LG)
	title.add_theme_color_override("font_color", UIThemeLegacy.ACCENT)
	col.add_child(title)
	var rule := ColorRect.new()
	rule.color = Color(1, 1, 1, 0.16)
	rule.custom_minimum_size = Vector2(0, 1)
	col.add_child(rule)
	content = VBoxContainer.new()
	content.add_theme_constant_override("separation", 8)
	col.add_child(content)
	if build.is_valid():
		build.call(content, self)
	var back := Button.new()
	back.text = "BACK"
	back.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	UIThemeLegacy.apply_text_button(back, UIThemeLegacy.FONT_LG)
	back.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	back.pressed.connect(close)
	col.add_child(back)


func _on_before_open() -> void:
	if on_open.is_valid():
		on_open.call(self)


func _on_before_close() -> void:
	if on_close.is_valid():
		on_close.call(self)
