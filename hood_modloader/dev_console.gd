extends CanvasLayer
## Developer console + hot reload of mods.
##
## Console: the key under Esc (º / ` / ²). Shows the loader's and the game's log live (errors in red, with the
## mod file and line) and runs commands:
##   help | mods | reload [mod] | dev on|off | clear
##   or any expression: hood.items.give("pistol", 5)   player.global_position   hood.effects.screen("colors", 10)
##
## Hot reload ("dev on", or a file mods/HOOD_DEV): save any file of a loaded mod and that mod restarts in place
## within a second, without restarting the game. Mod Guard checks the new code first. What the mod registered
## through `hood` is forgotten and registered again; nodes it made elsewhere: free them in func _mod_unload()
## or hand them to hood.track(node, mod.id).

const ModGuard := preload("res://hood_modloader/security/mod_guard.gd")
const DEV_FLAG := "user://hood_mods/dev_mode"
const MAX_LINES := 500
const WATCH_EXT := ["gd", "json", "tscn", "tres", "gdshader", "png", "glb", "gltf", "ogg", "wav"]


## Every log line of the engine (any thread) lands here; the console takes them on the main thread.
class LogTap extends Logger:
	var mutex := Mutex.new()
	var pending: Array = []   # [text, kind]  kind: 0 message, 1 warning, 2 error

	func _log_message(message: String, error: bool) -> void:
		mutex.lock()
		pending.append([message.strip_edges(false, true), 2 if error else 0])
		mutex.unlock()

	func _log_error(function: String, file: String, line: int, code: String, rationale: String, _editor_notify: bool,
			error_type: int, script_backtraces: Array[ScriptBacktrace]) -> void:
		var where := "%s:%d" % [file, line]
		for bt in script_backtraces:   # engine errors name a .cpp file: the GDScript frame says more
			if file.get_extension() in ["cpp", "h"] and bt != null and bt.get_frame_count() > 0:
				where = "%s:%d in %s()" % [bt.get_frame_file(0), bt.get_frame_line(0), bt.get_frame_function(0)]
				break
		var text := "%s  (%s)" % [rationale if rationale != "" else "%s: %s" % [function, code], where]
		mutex.lock()
		pending.append([text, 1 if error_type == ERROR_TYPE_WARNING else 2])
		mutex.unlock()


var loader
var _tap: LogTap
var _box: Control
var _out: RichTextLabel
var _in: LineEdit
var _history := PackedStringArray()
var _hist_at := 0
var _was_cinematic := false
var _stamps := {}          # mod id -> signature of its files (also mods that failed: they come back once fixed)
var _watch_in := 1.0
var _dev := false
var _log_file: FileAccess   # dedicated server: every line also goes to hood_server.log (the web panel reads it)


## Copies every log line to `path` (emptied first).
func log_to(path: String) -> void:
	_log_file = FileAccess.open(path, FileAccess.WRITE)


func _init(core) -> void:
	loader = core
	name = "HoodDevConsole"
	layer = 127
	process_mode = Node.PROCESS_MODE_ALWAYS


func _ready() -> void:
	_tap = LogTap.new()
	OS.add_logger(_tap)
	_build()
	set_dev(FileAccess.file_exists(DEV_FLAG) or FileAccess.file_exists(loader.game_dir.path_join("mods/HOOD_DEV"))
		or OS.get_cmdline_user_args().has("--hood-dev") or OS.get_cmdline_args().has("--hood-dev"), false)
	_say("[b]HOOD Mod Loader %s[/b] console. [color=#9cf]help[/color] for commands." % loader.display_version(), "")


func _exit_tree() -> void:
	if _tap != null:
		OS.remove_logger(_tap)


# ------------------------------------------------------------------------------------------------ UI

func _build() -> void:
	_box = Control.new()
	_box.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_box.anchor_bottom = 0.45
	_box.visible = false
	add_child(_box)
	var bg := ColorRect.new()
	bg.color = Color(0.03, 0.03, 0.05, 0.9)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_box.add_child(bg)
	var col := VBoxContainer.new()
	col.set_anchors_preset(Control.PRESET_FULL_RECT)
	col.offset_left = 10
	col.offset_right = -10
	col.offset_top = 6
	col.offset_bottom = -6
	_box.add_child(col)
	var mono := SystemFont.new()
	mono.font_names = PackedStringArray(["Consolas", "Cascadia Mono", "Courier New", "monospace"])
	_out = RichTextLabel.new()
	_out.bbcode_enabled = true
	_out.scroll_following = true
	_out.selection_enabled = true
	_out.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_out.add_theme_font_override("normal_font", mono)
	_out.add_theme_font_size_override("normal_font_size", 14)
	_out.add_theme_font_size_override("bold_font_size", 14)
	col.add_child(_out)
	_in = LineEdit.new()
	_in.placeholder_text = "hood.items.give(\"pistol\", 1)   |   help"
	_in.add_theme_font_override("font", mono)
	_in.text_submitted.connect(_run)
	_in.gui_input.connect(_history_keys)
	col.add_child(_in)


func is_open() -> bool:
	return _box.visible


func toggle() -> void:
	_box.visible = not _box.visible
	if _box.visible:
		_was_cinematic = UIManager.cinematic
		UIManager.set_cinematic(true)   # the game stops reading movement keys and shows the mouse
		_in.grab_focus.call_deferred()
	else:
		_in.release_focus()
		UIManager.set_cinematic(_was_cinematic)


func _input(e: InputEvent) -> void:
	if not (e is InputEventKey and e.pressed and not e.echo):
		return
	var k := e as InputEventKey
	var esc := k.keycode == KEY_ESCAPE
	if not (k.physical_keycode == KEY_QUOTELEFT or (esc and is_open())):
		return
	var focus := get_viewport().gui_get_focus_owner()
	if not is_open() and (UIManager.is_chat_composing() or focus is LineEdit or focus is TextEdit):
		return   # typing somewhere else: let the key through
	toggle()
	get_viewport().set_input_as_handled()


func _history_keys(e: InputEvent) -> void:
	if not (e is InputEventKey and e.pressed) or _history.is_empty():
		return
	var key := (e as InputEventKey).keycode
	if key == KEY_UP or key == KEY_DOWN:
		_hist_at = clampi(_hist_at + (-1 if key == KEY_UP else 1), 0, _history.size())
		_in.text = _history[_hist_at] if _hist_at < _history.size() else ""
		_in.caret_column = _in.text.length()
		_in.accept_event()


static func _esc(s: String) -> String:
	return s.replace("[", "[lb]")


func _say(bbcode: String, color := "#ddd") -> void:
	_out.append_text(("[color=%s]%s[/color]\n" % [color, bbcode]) if color != "" else bbcode + "\n")
	if _out.get_paragraph_count() > MAX_LINES:
		_out.remove_paragraph(0)


# ------------------------------------------------------------------------------------------------ every frame

func _process(delta: float) -> void:
	_tap.mutex.lock()
	var lines := _tap.pending
	_tap.pending = []
	_tap.mutex.unlock()
	for l in lines:
		var text := String(l[0])
		if text == "":
			continue
		if _log_file != null:
			_log_file.store_line(text)
		match int(l[1]):
			2:
				_say(_esc(text), "#ff6b6b")
			1:
				_say(_esc(text), "#ffcc66")
			_:
				_say(_esc(text), "#8fc7ff" if text.begins_with("[ModLoader]") else "#bbb")
	if _log_file != null and not lines.is_empty():
		_log_file.flush()
	if _dev:
		_watch_in -= delta
		if _watch_in <= 0.0:
			_watch_in = 1.0
			_watch()


# ------------------------------------------------------------------------------------------------ commands

func _run(line: String) -> void:
	line = line.strip_edges()
	_in.clear()
	if line == "":
		return
	if _history.is_empty() or _history[-1] != line:
		_history.append(line)
	_hist_at = _history.size()
	_say("> " + _esc(line), "#777")
	var word := line.get_slice(" ", 0)
	var arg := line.substr(word.length()).strip_edges()
	match word:
		"help":
			_say("help | mods | reload [mod] (no name: every mod) | dev on|off (hot reload) | clear\n" +
				"Anything else runs as an expression. Names you can use: hood, player, loader, world, tree.\n" +
				"Examples: hood.items.give(\"pistol\", 1)   player.global_position   hood.effects.screen(\"colors\", 10)\n" +
				"Up/Down: history. The key under Esc or Esc closes.", "#9cf")
		"clear":
			_out.clear()
		"mods":
			for m in loader.mods:
				_say("%s  %s v%s  [%s]%s" % [m["id"], _esc(String(m.get("name", ""))), m.get("version", "?"),
					_esc(String(m.get("_state", "?"))), "  (workshop)" if m.has("_workshop") else ""],
					"#9f9" if m.get("_state") == "loaded" else "#aaa")
		"reload":
			var ids: Array = [arg] if arg != "" else _reloadable()
			for id in ids:
				_report(String(id), reload_mod(String(id)))
		"dev":
			set_dev(arg != "off")
		_:
			_eval(line)


func _eval(line: String) -> void:
	var ex := Expression.new()
	if ex.parse(line, PackedStringArray(["hood", "player", "loader", "world", "tree"])) != OK:
		_say(_esc(ex.get_error_text()), "#ff6b6b")
		return
	var hood = loader.hood
	var result = ex.execute([hood, hood.player() if hood != null else null, loader,
		hood.world.current if hood != null else null, get_tree()], self, false)
	if ex.has_execute_failed():
		_say(_esc(ex.get_error_text() if ex.get_error_text() != "" else "failed"), "#ff6b6b")
	elif result != null:
		_say("= " + _esc(str(result)), "#9f9")


func _report(id: String, state: String) -> void:
	_say("%s: %s" % [id, _esc(state)], "#9f9" if state == "loaded" else "#ff6b6b")


## Hot reload on/off ("dev on" / "dev off"); remembered.
func set_dev(on: bool, remember := true) -> void:
	_dev = on
	if remember:
		if on:
			DirAccess.make_dir_recursive_absolute(DEV_FLAG.get_base_dir())
			FileAccess.open(DEV_FLAG, FileAccess.WRITE).store_string("1")
		else:
			DirAccess.remove_absolute(DEV_FLAG)
		_say("hot reload " + ("ON: save a file of a loaded mod and it restarts by itself" if on else "OFF"), "#9cf")
	_stamps.clear()
	if on:
		for id in _reloadable():
			_stamps[id] = _signature(_mod(id)["_dir"])


# ------------------------------------------------------------------------------------------------ hot reload

func _mod(id: String) -> Dictionary:
	for m in loader.mods:
		if m["id"] == id:
			return m
	return {}


## Loaded mods with code of their own in a folder (not classic / Godot Mod Loader / replacement-only mods).
func _reloadable() -> Array:
	var out := []
	for m in loader.mods:
		if m.get("_state") == "loaded" and not m.has("_classic") and not m.has("_gml") \
				and loader.instances.has(m["id"]) and DirAccess.dir_exists_absolute(String(m.get("_dir", ""))):
			out.append(m["id"])
	return out


func _watch() -> void:
	var ids := _stamps.keys()
	for id in _reloadable():
		if not id in ids:
			ids.append(id)
	for id in ids:
		var m := _mod(id)
		if m.is_empty():
			continue
		var sig := _signature(m["_dir"])
		if _stamps.has(id) and _stamps[id] != sig:
			_say("%s changed: reloading" % id, "#9cf")
			var st := reload_mod(id)
			_report(id, st)
			if loader.hood != null:
				loader.hood.ui.toast("%s: %s" % [id, "reloaded" if st == "loaded" else st], 1 if st == "loaded" else 2)
		_stamps[id] = sig


func _signature(dir: String) -> int:
	var acc := 0
	var d := DirAccess.open(dir)
	if d == null:
		return 0
	for f in d.get_files():
		if f.get_extension().to_lower() in WATCH_EXT:
			acc = hash([acc, f, FileAccess.get_modified_time(dir.path_join(f))])
	for sub in d.get_directories():
		if not sub.begins_with("."):
			acc = hash([acc, sub, _signature(dir.path_join(sub))])
	return acc


## Stops a mod, reloads its files from disk and starts it again. Returns its new state ("loaded" or why not).
func reload_mod(id: String) -> String:
	var m := _mod(id)
	if m.is_empty():
		return "no mod with that id (see: mods)"
	if m.has("_classic") or m.has("_gml"):
		return "classic / Godot Mod Loader mods need a game restart"
	var dir := String(m["_dir"])
	var fresh: Dictionary = loader._read_manifest(dir.path_join("mod.json"))
	for k in fresh:   # an edited mod.json (version, name...) counts too; "enabled" stays the player's choice
		if k != "enabled" and k != "id" and not String(k).begins_with("_"):
			m[k] = fresh[k]
	var declared: Array = m.get("permissions", []) if m.get("permissions") is Array else []
	_stop(id)
	m["_guard"] = ModGuard.scan_dir(dir, declared)   # edited code is checked like new code
	m.erase("_guard_stop")
	m.erase("_state")
	loader._apply_guard(m)
	if m.has("_guard_stop"):
		m["_state"] = m["_guard_stop"]
		return m["_state"]
	var bad := _reload_files(dir)
	if bad != "":
		m["_state"] = "error: " + bad
		return m["_state"]
	loader.load_translations(dir, id)
	loader._init_mod(m)
	return String(m.get("_state", "?"))


## Stops a mod now (MODS window DISABLE): its node is freed and what it registered is forgotten.
func stop_mod(id: String) -> void:
	_stop(id)
	_stamps.erase(id)


func _stop(id: String) -> void:
	var inst = loader.instances.get(id)
	loader.instances.erase(id)
	if inst != null and is_instance_valid(inst):
		if inst.has_method("_mod_unload"):
			inst.call("_mod_unload")
		if inst is Node:
			if (inst as Node).get_parent() != null:
				(inst as Node).get_parent().remove_child(inst)
			(inst as Node).free()   # now, so every callback it left behind turns invalid at once
	if loader.hood != null:
		loader.hood.forget_mod(id)


## Scripts are reloaded in place (whoever holds them gets the new code); scenes and resources are re-read.
func _reload_files(dir: String) -> String:
	var d := DirAccess.open(dir)
	if d == null:
		return "folder not found"
	for f in d.get_files():
		var p := dir.path_join(f)
		var ext := f.get_extension().to_lower()
		if not ResourceLoader.has_cached(p):
			continue
		if ext == "gd":
			var s := load(p) as GDScript
			s.source_code = FileAccess.get_file_as_string(p)
			if s.reload(true) != OK:
				return "cannot compile " + f + " (the reason is in red above)"
		elif ext in ["tscn", "tres"]:
			ResourceLoader.load(p, "", ResourceLoader.CACHE_MODE_REPLACE)
	for sub in d.get_directories():
		if not sub.begins_with("."):
			var bad := _reload_files(dir.path_join(sub))
			if bad != "":
				return bad
	return ""
