extends CanvasLayer
## Loading screen while joining a server: real steps instead of a bar that only creeps.
##   mods ready (here) -> connected -> mods checked with the server -> city ready -> my character
## Shown from Net.join_started until my character is in the world (or the join fails / is cancelled).
## Covers the game's own join card, so it has its own CANCEL (Net.give_up_join, the same the game's button does).

const STEPS := ["Mods ready", "Connecting to the server", "Checking mods with the server", "Getting the city ready",
	"Waiting for your character"]
const MODS := 0
const LINK := 1
const CHECK := 2
const CITY := 3

var loader
var _done := []
var _active := false
var _t := 0.0
var _root: Control
var _title: Label
var _rows: Array[Label] = []
var _bar_fill: ColorRect
var _mods_line: Label
var _note: Label
# the server's mods I lack: offer, then download progress (mod_download.gd)
var _offer_box: VBoxContainer
var _offer_text: Label
var _asked := false
var _deciding := false        # the offer is on screen: the player hasn't chosen yet
var _downloading := false
var _dl := Vector2i.ZERO      # bytes done, total
var _in_world := false        # my character arrived while the offer/download was on


func _init(core) -> void:
	loader = core
	layer = 120
	visible = false


func _ready() -> void:
	_build()
	Net.join_started.connect(_begin)
	Net.connection_failed.connect(func(_r: String) -> void: _end())
	Net.session_ended.connect(func(_r: String) -> void: _end())
	multiplayer.connected_to_server.connect(func() -> void: _step(LINK))
	if loader.hood != null:
		loader.hood.world_ready.connect(func(_w: Node) -> void: _step(CITY))
		loader.hood.player_ready.connect(func(_p: Node) -> void: _finish())
	if loader.net != null:
		loader.net.status_changed.connect(_on_net_status)
	if loader.downloads != null:
		loader.downloads.offered.connect(_on_offered)
		loader.downloads.progress.connect(func(done: int, total: int) -> void:
			_dl = Vector2i(done, total)
			_note.text = loader.tr_text("Downloading mods: %s of %s") % [loader.downloads.size_text(done), loader.downloads.size_text(total)])
		loader.downloads.finished.connect(_on_download_finished)
	set_process(false)


func _begin() -> void:
	_done = [false, false, false, false, false]
	_active = true
	_t = 0.0
	_asked = false
	_deciding = false
	_downloading = false
	_in_world = false
	_dl = Vector2i.ZERO
	_offer_box.visible = false
	var server := ""
	if loader.servers != null:
		server = String(loader.servers.joining_name)
	_title.text = (loader.tr_text("Joining %s") % server) if server != "" else loader.tr_text("Joining the server")
	var on: Array = loader.mods.filter(func(m: Dictionary) -> bool: return bool(m.get("enabled", true)))
	var names := PackedStringArray()
	for m in on:
		names.append(String(m.get("name", m.get("id", "?"))))
	_mods_line.text = (loader.tr_text("Mods: %s") % ", ".join(names)) if not names.is_empty() else loader.tr_text("No mods")
	_note.text = ""
	_step(MODS)   # they were loaded when the game started
	visible = true
	set_process(true)


func _on_net_status() -> void:
	if not _active or loader.net.host_info.is_empty():
		return
	if not loader.net.diff_is_empty(loader.net.last_diff):
		_note.text = loader.tr_text("Your mods differ from the server's: %s") % loader.net.diff_text(loader.net.last_diff, loader.tr_text)
	_step(CHECK)
	if loader.downloads != null and not _asked:
		_asked = true
		var ids: Array = loader.downloads.wanted()
		if not ids.is_empty():
			loader.downloads.ask(ids)   # the answer (sizes) comes back as "offered"


func _on_offered(rows: Array, total: int) -> void:
	if not _active:
		return
	var lines := PackedStringArray([loader.tr_text("This server uses mods you don't have:")])
	for r in rows:
		lines.append("•  %s %s  (%s)" % [r["name"], r["version"], loader.downloads.size_text(int(r["total"]))])
	_offer_text.text = "\n".join(lines)
	_offer_box.visible = true
	_download()   # not optional: the server's mods or no server (CANCEL leaves)


func _download() -> void:
	_deciding = false
	_downloading = true
	loader.downloads.start()


func _on_download_finished(ok: bool, why: String) -> void:
	if ok:
		if loader.downloads.restarting:
			_note.text = loader.tr_text("Mods downloaded. Restarting to load them...")
		else:
			_downloading = false   # loaded in place: the join goes on
			_note.text = loader.tr_text("Server mods updated: %s") % ""
		return
	_note.text = loader.tr_text("Download failed: %s") % why
	await get_tree().create_timer(4.0, true).timeout
	_downloading = false
	_leave(loader.tr_text("Download failed: %s") % why)   # without the server's mods there is no joining


## Out of the server, whether the join is still going or my character is already in.
func _leave(reason: String) -> void:
	_end()
	if _in_world:
		Net.leave(reason)
	else:
		Net.give_up_join(reason)


func _step(i: int) -> void:
	if not _active:
		return
	for k in i + 1:   # a later step means the earlier ones are done too
		_done[k] = true
	_draw()


## My character is in the world: full bar for a moment, then away.
func _finish() -> void:
	if not _active:
		return
	for k in _done.size():
		_done[k] = true
	_draw()
	_in_world = true
	if _deciding or _downloading:
		return   # stays up until the player chooses / the download ends
	await get_tree().create_timer(0.6, true).timeout
	if not (_deciding or _downloading):
		_end()


func _end() -> void:
	_active = false
	visible = false
	set_process(false)
	if loader.servers != null:
		loader.servers.joining_name = ""


func _process(delta: float) -> void:
	_t += delta
	_draw()


func _draw() -> void:
	var dots := ".".repeat(int(_t * 2.0) % 4)
	var current := _done.find(false)
	for k in _rows.size():
		var mark := "✓" if _done[k] else ("›" if k == current else "·")
		_rows[k].text = "%s  %s%s" % [mark, loader.tr_text(STEPS[k]), dots if k == current else ""]
		_rows[k].add_theme_color_override("font_color", UIThemeLegacy.ACCENT if k == current
			else (UIThemeLegacy.TEXT if _done[k] else UIThemeLegacy.TEXT_MUTED))
	var n := _done.count(true)
	# each step is a fifth of the bar; the current one creeps forward so the bar never looks stuck
	var part := (float(n) + (clampf(_t * 0.04, 0.0, 0.8) if current >= 0 else 0.0)) / float(_rows.size())
	if _downloading and _dl.y > 0:
		part = float(_dl.x) / float(_dl.y)   # while downloading the bar is the download
	_bar_fill.anchor_right = clampf(part, 0.0, 1.0)


func _build() -> void:
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP   # nothing under it gets clicks while it is up
	add_child(_root)
	var bg := ColorRect.new()
	bg.color = Color(UIThemeLegacy.BG, 0.97)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(bg)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(center)
	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(520, 0)
	box.add_theme_constant_override("separation", 10)
	center.add_child(box)
	_title = _label("", UIThemeLegacy.FONT_LG, UIThemeLegacy.ACCENT)
	_title.add_theme_font_override("font", UIThemeLegacy.font_title())
	box.add_child(_title)
	for k in STEPS.size():
		var row := _label("", UIThemeLegacy.FONT_MD, UIThemeLegacy.TEXT_MUTED)
		_rows.append(row)
		box.add_child(row)
	var bar := ColorRect.new()
	bar.color = UIThemeLegacy.PANEL_LIGHT
	bar.custom_minimum_size = Vector2(0, 8)
	box.add_child(bar)
	_bar_fill = ColorRect.new()
	_bar_fill.color = UIThemeLegacy.ACCENT
	_bar_fill.anchor_bottom = 1.0
	_bar_fill.anchor_right = 0.0
	bar.add_child(_bar_fill)
	_mods_line = _label("", UIThemeLegacy.FONT_SM, UIThemeLegacy.TEXT_DIM)
	box.add_child(_mods_line)
	_note = _label("", UIThemeLegacy.FONT_SM, Color(1, 0.7, 0.35))
	box.add_child(_note)
	_offer_box = VBoxContainer.new()
	_offer_box.visible = false
	_offer_text = _label("", UIThemeLegacy.FONT_SM, UIThemeLegacy.TEXT)
	_offer_box.add_child(_offer_text)
	box.add_child(_offer_box)
	var cancel := Button.new()
	cancel.text = loader.tr_text("CANCEL")
	UIThemeLegacy.apply_text_button(cancel, UIThemeLegacy.FONT_MD)
	cancel.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	cancel.pressed.connect(func() -> void:
		if loader.downloads != null:
			loader.downloads.active = false   # a running download stops with the session
		_downloading = false
		_leave(loader.tr_text("You cancelled the join.")))
	box.add_child(cancel)


func _button(text: String, on_press: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	UIThemeLegacy.apply_text_button(b, UIThemeLegacy.FONT_MD)
	b.pressed.connect(on_press)
	return b


func _label(text: String, size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED   # server and mod names must stay as they are
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_font_override("font", UIThemeLegacy.font_body())   # the game's own type
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l
