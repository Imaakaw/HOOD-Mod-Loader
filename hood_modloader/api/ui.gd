extends RefCounted
## hood.ui: change HOOD's own interfaces (main menu, HUD, phone, any window) so mods feel built in.
##
##   # run code on any game UI node as soon as it is ready (class_name, script path or "name:Node")
##   hood.ui.on_node("MainMenu", func(menu): menu.get_node("%CreditsRow").visible = false)
##   hood.ui.on_node("res://scripts/ui/hud.gd", func(hud): hud.add_child(my_label))
##   hood.ui.on_window(&"menu_settings", func(w): ...)          # any JuicyWindow by window_id
##
##   # native main-menu entry (same look, hover and sound as PLAY / SETTINGS)
##   hood.ui.add_menu_button("MY MOD", func(): hood.ui.open(&"mymod_window"), mod.id)
##
##   # native window (game theme, animation, Esc to close)
##   hood.ui.window(&"mymod_window", "My Mod", func(box: VBoxContainer, w):
##       box.add_child(hood.ui.text("Hello"))
##       box.add_child(hood.ui.button("Give cash", func(): GameState.add_money(100))), {"width": 420})
##   hood.ui.open(&"mymod_window")
##
##   hood.ui.add_hud(func() -> Control: return my_hud_widget)  # rebuilt with every HUD
##   hood.ui.toast("Saved!", 1)                                # 0 info, 1 good, 2 warn, 3 error
##
## Mods can also show a SETTINGS button in the MODS window: define
##   func _mod_settings(box: VBoxContainer, hood) -> void   in the mod's main script.

const HUD_SCRIPT := "res://scripts/ui/hud.gd"
const MODS_WINDOW := &"hood_mods"
const ModWindow := preload("res://hood_modloader/api/mod_window.gd")

var hood
var _node_hooks: Array = []     # [{match, cb}]
var _menu_buttons: Array = []   # [{label, cb, accent, mod, after}]
var _main_menu: Node
var _windows := {}              # id -> {title, build, opts}
var _hud_parts: Array = []      # [{make, mod}]


func _init(api) -> void:
	hood = api
	if not ResourceLoader.exists("res://scripts/ui/menu_mods_window.gd"):   # HOOD before 0.14.36: no MODS of its own
		add_menu_button("MODS", func() -> void: toggle(MODS_WINDOW), "loader")
	else:   # the game's MODS window gets a button to ours
		on_window(&"menu_mods", func(w: Node) -> void: _link_from_game_mods.call_deferred(w))
	window(MODS_WINDOW, "Mods", _build_mods_window, {"width": 520})
	on_node("MainMenu", _decorate_main_menu)
	on_node("MainMenu", _maybe_whats_new)
	on_node(HUD_SCRIPT, _decorate_hud)


func attach(tree: SceneTree) -> void:
	tree.node_added.connect(_on_node_added)
	# The boot scene (main menu included) is already in the tree when the mods start, so the hooks
	# registered so far must also look at what exists now.
	for h in _node_hooks:
		_scan(tree.root, h)
	if FileAccess.file_exists(hood.loader.game_dir.path_join("mods/HOOD_DUMP_UI")):
		tree.create_timer(12.0, true).timeout.connect(func() -> void: _dump_named(tree.root))


func _dump_named(n: Node) -> void:
	var s: Script = n.get_script()
	if s != null and (String(s.get_global_name()).contains("Menu") or s.resource_path.contains("menu")):
		hood.log_info("ui-find %s <%s> global=%s path=%s" % [n.get_path(), n.get_class(), s.get_global_name(), s.resource_path])
	for c in n.get_children():
		_dump_named(c)


# ------------------------------------------------------------- generic hooks

func on_node(match: String, callback: Callable) -> void:
	_node_hooks.append({"match": match, "cb": callback})
	var tree: SceneTree = hood.get_tree() if hood.is_inside_tree() else null
	if tree != null:
		_scan(tree.root, _node_hooks[-1])


func on_window(window_id: StringName, callback: Callable) -> void:
	on_node("JuicyWindow", func(w: Node) -> void:
		if StringName(w.get("window_id")) == window_id:
			callback.call(w))


## `after`: name of the main menu row to go under (e.g. "PlayRow"); empty = just above QUIT.
func add_menu_button(label: String, callback: Callable, mod_id := "", accent := false, after := "") -> void:
	var entry := {"label": label, "cb": callback, "accent": accent, "mod": mod_id, "after": after}
	_menu_buttons.append(entry)
	# Mods can register their buttons after attach() has already decorated the live menu.
	if is_instance_valid(_main_menu) and _main_menu.has_meta(&"hood_decorated"):
		_add_menu_button(_main_menu, entry)


func add_hud(make: Callable, mod_id := "") -> void:
	_hud_parts.append({"make": make, "mod": mod_id})
	var hud: Node = UIManager.hud_node() if UIManager.has_method("hud_node") else null
	if hud != null:   # added while playing (hot reload): show it now
		_add_hud_part(hud, _hud_parts[-1])


func toast(text: String, kind := 0, seconds := 3.0) -> void:
	UIManager.toast(_t(text), kind, seconds)


# ------------------------------------------------------------- native windows

func window(id: StringName, title: String, build: Callable, opts := {}) -> void:
	_windows[id] = {"title": title, "build": build, "opts": opts}


func open(id: StringName) -> void:
	var w := _ensure(id)
	if w != null:
		UIManager.open(id)


func close(id: StringName) -> void:
	UIManager.close(id)


func toggle(id: StringName) -> void:
	var w := UIManager.find_window(id)
	if w != null and w.is_open:
		w.close()
	else:
		open(id)


func _ensure(id: StringName) -> JuicyWindow:
	var w := UIManager.find_window(id)
	if w != null:
		return w
	if not _windows.has(id):
		hood.log_error("ui.open: no window '%s' (register it with hood.ui.window)" % id)
		return null
	var def: Dictionary = _windows[id]
	var win := ModWindow.new()
	var opts: Dictionary = def["opts"].duplicate()
	if not opts.has("legacy"):
		opts["legacy"] = UIManager.local_player == null   # menu look in menus, game look in play
	win.setup(id, _t(String(def["title"])), def["build"], opts)
	_ui_parent().add_child(win)
	return win


## Where windows go: next to the open main menu / phone, else a top CanvasLayer.
func _ui_parent() -> Node:
	for anchor in [&"main_menu", &"phone"]:
		var w := UIManager.find_window(anchor)
		if w != null and w.get_parent() != null:
			return w.get_parent()
	var root: Node = hood.get_tree().root
	var layer := root.get_node_or_null(^"HoodUILayer")
	if layer == null:
		layer = CanvasLayer.new()
		layer.name = "HoodUILayer"
		layer.layer = 90
		root.add_child(layer)
	return layer


# ------------------------------------------------------------- style kit (game fonts/colours)

func title(s: String) -> Label:
	var l := text_label(s, UIThemeLegacy.FONT_LG, UIThemeLegacy.ACCENT)
	l.add_theme_font_override("font", UIThemeLegacy.font_title())
	return l


func text(s: String, dim := false) -> Label:
	return text_label(s, UIThemeLegacy.FONT_MD, UIThemeLegacy.TEXT_DIM if dim else UIThemeLegacy.TEXT)


func text_label(s: String, size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = _t(s)
	l.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l


func button(s: String, on_press: Callable, size := UIThemeLegacy.FONT_LG) -> Button:
	var b := Button.new()
	b.text = _t(s)
	b.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	UIThemeLegacy.apply_text_button(b, size)
	b.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	b.pressed.connect(func() -> void:
		Sfx.play_ui(&"ui_menu_click", -12.0)
		on_press.call())
	return b


func rule() -> ColorRect:
	var r := ColorRect.new()
	r.color = Color(1, 1, 1, 0.16)
	r.custom_minimum_size = Vector2(0, 1)
	return r


# ------------------------------------------------------------- internals

func _on_node_added(n: Node) -> void:
	for h in _node_hooks:
		if _matches(n, h["match"]):
			_when_ready(n, h["cb"])


func _scan(n: Node, h: Dictionary) -> void:
	if _matches(n, h["match"]):
		_when_ready(n, h["cb"])
	for c in n.get_children():
		_scan(c, h)


static func _matches(n: Node, match: String) -> bool:
	if match.begins_with("name:"):
		return n.name == match.substr(5)
	var s: Script = n.get_script()
	while s != null:
		if s.resource_path == match or s.get_global_name() == StringName(match):
			return true
		s = s.get_base_script()
	return false


func _when_ready(n: Node, cb: Callable) -> void:
	if n.is_node_ready():
		cb.call_deferred(n)
	else:
		n.ready.connect(func() -> void: cb.call(n), CONNECT_ONE_SHOT)


func _decorate_main_menu(menu) -> void:
	_main_menu = menu
	if menu.has_meta(&"hood_decorated"):
		return
	menu.set_meta(&"hood_decorated", true)
	var template := menu.get_node_or_null(^"%CreditsRow") as Control
	var quit_row := menu.get_node_or_null(^"%QuitRow") as Control
	var credits_btn := menu.get_node_or_null(^"%CreditsButton") as Button
	hood.log_info("ui: main menu ready (row %s, quit %s, button %s)" % [template != null, quit_row != null, credits_btn != null])
	if template == null or quit_row == null:
		hood.log_error("ui: main menu layout changed, cannot add menu buttons")
		_dump(menu, 0, 4)
		return
	if FileAccess.file_exists(hood.loader.game_dir.path_join("mods/HOOD_DUMP_UI")):
		_dump(quit_row.get_parent(), 0, 3)
	for entry in _menu_buttons:
		_add_menu_button(menu, entry)
	_fit_menu.call_deferred(quit_row.get_parent())


## The main menu is drawn on the in-game monitor; the loader's extra rows (SERVERS, MODS) make it taller than that
## screen. Take back just the overflow: first from the gaps between rows, then from the rows' own height. The text
## size is never touched.
func _fit_menu(box: Control) -> void:
	if not is_instance_valid(box) or not box.get_parent() is Control:
		return
	await box.get_tree().process_frame
	var room := box.get_viewport().get_visible_rect().size.y - 8.0   # the monitor's screen, a little margin
	var need := box.get_combined_minimum_size().y
	var over := need - room
	if over <= 0.0:
		return
	var rows: Array[Control] = []
	for c in box.get_children():
		if c is Control and (c as Control).visible:
			rows.append(c)
	var sep := box.get_theme_constant("separation")
	var cut_gap := mini(sep, ceili(over / maxf(rows.size() - 1, 1)))
	box.add_theme_constant_override("separation", sep - cut_gap)
	over -= cut_gap * maxi(rows.size() - 1, 1)
	var tall := rows.filter(func(r: Control) -> bool: return r.get_combined_minimum_size().y >= 40.0)
	var cut_row := ceili(over / float(maxi(tall.size(), 1))) if over > 0.0 else 0
	if cut_row > 0:
		for r: Control in tall:
			_shorten(r, cut_row)
	hood.log_info("ui: main menu fitted to its screen (%.0f -> %.0f px of %.0f): gaps -%d px, rows -%d px" % [
		need, box.get_combined_minimum_size().y, room + 8.0, cut_gap, cut_row])


## Lower the minimum height of a menu row and of whatever inside it sets that height.
static func _shorten(n: Node, px: int) -> void:
	if n is Control and (n as Control).custom_minimum_size.y > px:
		(n as Control).custom_minimum_size.y -= px
	for c in n.get_children():
		_shorten(c, px)


func _add_menu_button(menu, entry: Dictionary) -> void:
	var template := menu.get_node_or_null(^"%CreditsRow") as Control
	var quit_row := menu.get_node_or_null(^"%QuitRow") as Control
	var credits_btn := menu.get_node_or_null(^"%CreditsButton") as Button
	if template == null or quit_row == null:
		hood.log_error("ui: main menu layout changed, cannot add menu button '%s'" % entry["label"])
		return
	var row := template.duplicate(Node.DUPLICATE_GROUPS | Node.DUPLICATE_SCRIPTS) as Control
	_strip(row)
	row.name = "ModRow_" + String(entry["label"]).validate_node_name()
	var btn: Button = null
	if credits_btn != null and template.is_ancestor_of(credits_btn):
		btn = row.get_node_or_null(template.get_path_to(credits_btn)) as Button
	if btn == null:
		btn = _first_button(row)
	if btn == null:
		hood.log_error("ui: no button inside the menu row template")
		_dump(template, 0, 3)
		row.free()
		return
	btn.text = _t(String(entry["label"]))
	btn.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	hood.track(row, String(entry.get("mod", "")))
	quit_row.get_parent().add_child(row)
	var under: Control = null
	if String(entry.get("after", "")) != "":
		under = menu.get_node_or_null("%" + String(entry["after"])) as Control
	if under != null and under.get_parent() == quit_row.get_parent():
		quit_row.get_parent().move_child(row, under.get_index() + 1)
	else:
		quit_row.get_parent().move_child(row, quit_row.get_index())
	menu._wire_row(row, btn, entry["cb"], entry["accent"])
	hood.log_info("ui: menu button '%s' added (%s)" % [entry["label"], row.get_path()])


## Writes a node subtree to the log (name, class, script, visible) - for finding things to mod.
func _dump(n: Node, depth: int, max_depth: int) -> void:
	var s: Script = n.get_script()
	var extra := ""
	if n is CanvasItem:
		extra += " visible=%s" % (n as CanvasItem).visible
	if n is Button:
		extra += " text=\"%s\"" % (n as Button).text
	elif n is Label:
		extra += " text=\"%s\"" % (n as Label).text
	hood.log_info("ui-dump %s%s <%s>%s%s" % ["  ".repeat(depth), n.name, n.get_class(),
		(" " + s.resource_path.get_file()) if s != null else "", extra])
	if depth < max_depth:
		for c in n.get_children():
			_dump(c, depth + 1, max_depth)


func _decorate_hud(hud: Node) -> void:
	for part in _hud_parts:
		_add_hud_part(hud, part)


func _add_hud_part(hud: Node, part: Dictionary) -> void:
	var c = (part["make"] as Callable).call()
	if c is Node:
		hood.track(c, String(part["mod"]))
		hud.add_child(c)


static func _strip(n: Node) -> void:
	n.unique_name_in_owner = false
	for c in n.get_children(true):
		if c.name == &"HoverBrackets":
			n.remove_child(c)
			c.free()
		else:
			_strip(c)


static func _first_button(n: Node) -> Button:
	if n is Button:
		return n
	for c in n.get_children():
		var b := _first_button(c)
		if b != null:
			return b
	return null


func _build_mods_window(box: VBoxContainer, _w: Node) -> void:
	var loader = hood.loader
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 340)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 12)
	scroll.add_child(list)
	var es := false
	var foreign: PackedStringArray = loader.foreign_autoloads()
	if not foreign.is_empty():
		list.add_child(text_label("WARNING: override.cfg runs scripts the loader does NOT check:", UIThemeLegacy.FONT_MD,
			Color(1, 0.6, 0.25)))
		for a in foreign:
			list.add_child(text("  " + a, true))
		list.add_child(rule())
	if loader.net != null:
		_multiplayer_block(list, loader.net)
		list.add_child(rule())
	if loader.autotr != null:
		_autotranslate_block(list, loader.autotr)
		list.add_child(rule())
	if loader.mods.is_empty():
		list.add_child(text("No mods installed. Put them in the mods folder.", true))
	for m: Dictionary in loader.mods:
		var card := VBoxContainer.new()
		card.add_theme_constant_override("separation", 2)
		var ok := String(m.get("_state", "")) == "loaded"
		var head := text_label("%s  v%s" % [m.get("name", m["id"]), m.get("version", "?")], UIThemeLegacy.FONT_LG,
			UIThemeLegacy.ACCENT if ok else UIThemeLegacy.TEXT_DIM)
		head.add_theme_font_override("font", UIThemeLegacy.font_title())
		card.add_child(head)
		card.add_child(text(_t("by %s") % m.get("author", "?"), true))
		if String(m.get("description", "")) != "":
			card.add_child(text(String(m["description"])))
		_guard_block(card, m, es)
		for c in loader.conflicts.get(String(m["id"]), []):   # two mods doing the same thing
			card.add_child(text_label("⚠ " + _t(String(c)), UIThemeLegacy.FONT_MD, Color(1, 0.75, 0.3)))
		var state := String(m.get("_state", "?"))
		if state == "disabled":
			card.add_child(text("Disabled", true))
		elif not ok and not m.has("_guard_stop"):
			card.add_child(text_label(state, UIThemeLegacy.FONT_MD, Color(1, 0.45, 0.4)))
		var actions := HBoxContainer.new()
		actions.add_theme_constant_override("separation", 18)
		card.add_child(actions)
		var mod_id := String(m["id"])
		var note := text("", true)
		var toggle := button("DISABLE" if loader.is_mod_enabled(mod_id) else "ENABLE", func() -> void: pass,
			UIThemeLegacy.FONT_MD)
		toggle.visible = String(m.get("_guard_state", "ok")) in ["ok", "approved"]
		toggle.pressed.connect(func() -> void:
			var on: bool = not loader.is_mod_enabled(mod_id)
			var why: String = loader.set_mod_enabled(mod_id, on)
			if why == "":   # applied now: redraw the list with the new state (SETTINGS button, colours...)
				toast((_t("%s enabled") if on else _t("%s disabled")) % m.get("name", mod_id), 1)
				_refresh_mods_window.call_deferred(box)
				return
			toggle.text = _t("DISABLE" if on else "ENABLE")
			note.text = _t("Restart HOOD to apply.") + "  (" + _t(why) + ")")
		actions.add_child(toggle)
		var inst: Object = loader.instances.get(m["id"])
		if inst != null and inst.has_method("_mod_settings"):
			var wid := StringName("hood_settings_" + mod_id)
			window(wid, _t("%s settings") % m.get("name", m["id"]), func(b: VBoxContainer, _x) -> void:
				inst.call("_mod_settings", b, hood))
			actions.add_child(button("SETTINGS", func() -> void: open(wid), UIThemeLegacy.FONT_MD))
		card.add_child(note)
		list.add_child(card)
		list.add_child(rule())
	box.add_child(button("OPEN MODS FOLDER", func() -> void:
		OS.shell_open(ProjectSettings.globalize_path(loader.game_dir.path_join("mods"))), UIThemeLegacy.FONT_MD))
	var foot := _t("HOOD Mod Loader %s  -  fingerprint %s") % [loader.display_version(), loader.get_fingerprint()]
	if not loader.patch_failures.is_empty():
		foot += "  -  " + _t("%d patch error(s), see logs/hood_modloader.log") % loader.patch_failures.size()
	box.add_child(text(foot, true))


## The game's own MODS window (official mods, Workshop): a button at its top opens this loader's (also F10).
func _link_from_game_mods(w: Node) -> void:
	if not is_instance_valid(w) or w.find_child("HoodLoaderLink", true, false) != null:
		return
	var boxes := w.find_children("*", "VBoxContainer", true, false)
	if boxes.is_empty():
		return
	var b := button(_t("HOOD MOD LOADER  ›"), func() -> void: toggle(MODS_WINDOW), UIThemeLegacy.FONT_MD)
	b.name = "HoodLoaderLink"
	(boxes[0] as Node).add_child(b)
	(boxes[0] as Node).move_child(b, 0)
	# its top line (os_tagline, set in its scene) says "applies after a restart": not true any more (mod_loader._native_live)
	if String(w.get("os_tagline")).contains("after a restart"):
		w.set("os_tagline", _t("Made by players. Turning one on or off applies right away."))
		if w.has_method("_refresh_top_bar"):
			w.call("_refresh_top_bar")


func _refresh_mods_window(box: VBoxContainer) -> void:
	if not is_instance_valid(box):
		return
	for c in box.get_children():
		box.remove_child(c)
		c.queue_free()
	_build_mods_window(box, null)


const GUARD_OK := Color(0.45, 0.85, 0.5)
const GUARD_WARN := Color(1, 0.75, 0.3)
const GUARD_BAD := Color(1, 0.4, 0.35)


## Mod Guard status of one mod in the MODS window (+ the button to allow it).
func _guard_block(card: VBoxContainer, m: Dictionary, es: bool) -> void:
	var loader = hood.loader
	var g: Dictionary = m.get("_guard", {})
	var state := String(m.get("_guard_state", "ok"))
	var mod_id := String(m["id"])
	match state:
		"ok":
			card.add_child(text_label("[OK] " + _t("Checked: uses nothing risky"),
				UIThemeLegacy.FONT_MD, GUARD_OK))
			return
		"blocked":
			card.add_child(text_label("[X] " + _t("BLOCKED: it ships executable files. It cannot be enabled."),
				UIThemeLegacy.FONT_MD, GUARD_BAD))
		"approved":
			card.add_child(text_label("[!] " + _t("Allowed by you. This mod can:"),
				UIThemeLegacy.FONT_MD, GUARD_WARN))
		_:
			card.add_child(text_label("[!] " + _t("STOPPED until you allow it. This mod can:"), UIThemeLegacy.FONT_MD,
				GUARD_BAD))
	var ModGuard = load("res://hood_modloader/security/mod_guard.gd")
	for p in g.get("perms", []):
		var tail := ""
		if p in g.get("undeclared", []):
			tail = "  (" + _t("not declared in its mod.json") + ")"
		card.add_child(text("  - " + _t(ModGuard.perm_text(p, false)) + tail))
	var shown := 0
	for f in g.get("findings", []):
		if shown >= 5:
			card.add_child(text("    ...", true))
			break
		card.add_child(text("    %s%s  %s" % [f["file"], (":%d" % int(f["line"])) if int(f["line"]) > 0 else "", f["text"]], true))
		shown += 1
	var note := text("", true)
	if state == "needs_approval":
		var allow := button("ALLOW (AT YOUR OWN RISK)", func() -> void: pass,
			UIThemeLegacy.FONT_MD)
		var armed := [false]
		allow.pressed.connect(func() -> void:
			if not armed[0]:
				armed[0] = true
				allow.text = _t("SURE? PRESS AGAIN")
				note.text = _t("Only if you trust its author. A mod with these permissions could harm your PC.")
				return
			if loader.approve_mod(mod_id):
				allow.disabled = true
				allow.text = _t("ALLOWED")
				note.text = _t("Restart HOOD to apply."))
		card.add_child(allow)
	elif state == "approved":
		card.add_child(button("REMOVE PERMISSION", func() -> void:
			loader.revoke_mod(mod_id)
			note.text = _t("Restart HOOD to apply."), UIThemeLegacy.FONT_MD))
	card.add_child(note)


## Exact translation from the loader's and the mods' lang/*.json (no guessing on names or descriptions).
func _t(s: String) -> String:
	return hood.loader.tr_text(s, false)


# ------------------------------------------------------------- multiplayer status (MODS window)

func _multiplayer_block(list: VBoxContainer, net) -> void:
	var head := text_label("MULTIPLAYER", UIThemeLegacy.FONT_MD, UIThemeLegacy.ACCENT)
	head.add_theme_font_override("font", UIThemeLegacy.font_title())
	list.add_child(head)
	if not net.is_online():
		list.add_child(text("Not in a co-op session. When players join, their mods are compared with yours.", true))
	elif net.multiplayer.is_server():
		list.add_child(text(_t("You are the host. Players with HOOD Mod Loader: %d") % net.loader_peers.size()))
		for id in net.peer_diffs:
			var d: Dictionary = net.peer_diffs[id]
			var who := String(Net.peer_name(int(id)))
			if net.diff_is_empty(d):
				list.add_child(text_label("  [OK] %s: %s" % [who, _t("same mods")], UIThemeLegacy.FONT_MD, GUARD_OK))
			else:
				list.add_child(text_label("  [!] %s: %s" % [who, net.diff_text(d, _t)], UIThemeLegacy.FONT_MD, GUARD_WARN))
		for id in net.no_loader_peers:
			list.add_child(text_label("  [!] %s: %s" % [String(Net.peer_name(int(id))), _t("no HOOD Mod Loader")],
				UIThemeLegacy.FONT_MD, GUARD_WARN))
	elif net.host_without_loader:
		list.add_child(text_label(_t("The host doesn't use HOOD Mod Loader: your mods only work on your side."),
			UIThemeLegacy.FONT_MD, GUARD_WARN))
	elif net.host_info.is_empty():
		list.add_child(text("Waiting for the host...", true))
	else:
		list.add_child(text(_t("Connected to a host with HOOD Mod Loader %s.") % String(net.host_info.get("loader", "?"))))
		if net.diff_is_empty(net.last_diff):
			list.add_child(text_label("[OK] " + _t("Same mods as the host."), UIThemeLegacy.FONT_MD, GUARD_OK))
		else:
			list.add_child(text_label("[!] " + _t("Your mods differ from the host's: %s") % net.diff_text(net.last_diff, _t),
				UIThemeLegacy.FONT_MD, GUARD_WARN))
	var mode := button("", func() -> void: pass, UIThemeLegacy.FONT_MD)
	var paint := func() -> void:
		mode.text = _t("PLAYERS WITH DIFFERENT MODS: BLOCK" if net.block_mismatch else "PLAYERS WITH DIFFERENT MODS: WARN")
	paint.call()
	mode.pressed.connect(func() -> void:
		net.set_block_mismatch(not net.block_mismatch)
		paint.call())
	list.add_child(mode)


# ------------------------------------------------------------- update notice (once, after an update)

const WHATS_NEW_WINDOW := &"hood_whats_new"
var _whats_new_checked := false


func _maybe_whats_new(_menu: Node) -> void:
	if _whats_new_checked:
		return
	_whats_new_checked = true
	var report: Dictionary = hood.loader.update_report()
	if report.is_empty():
		return
	# The menu exists before the game's intro starts, and the loader splash waits for SPACE: show the notice only
	# once the screen has been clear of both for a moment (and never before the intro had a chance to start).
	var tree: SceneTree = hood.get_tree()
	var clear_for := 0.0
	var waited := 0.0
	while waited < 600.0 and (waited < 3.0 or clear_for < 1.0):
		await tree.create_timer(0.25, true).timeout
		waited += 0.25
		var busy: bool = _loading_screen_up(tree) or tree.root.find_child("BootIntro", true, false) != null 			or tree.root.find_child("HoodModLoaderSplash", true, false) != null
		clear_for = 0.0 if busy else clear_for + 0.25
	window(WHATS_NEW_WINDOW, "What's new", _build_whats_new.bind(report), {"width": 560})
	open(WHATS_NEW_WINDOW)
	hood.loader.mark_versions_seen()


func _build_whats_new(box: VBoxContainer, _w: Node, report: Dictionary) -> void:
	var from := String(report.get("loader_from", ""))
	var to := String(report.get("loader_to", ""))
	if to == hood.loader.VERSION:
		to = hood.loader.display_version()   # "v0.9-Wave"; the number stays in the report
	if from == "" and not report.get("notes", []).is_empty():
		box.add_child(title(_t("HOOD Mod Loader %s is installed.") % to))
	elif from != "" and from != to:
		box.add_child(title(_t("HOOD Mod Loader was updated: %s → %s") % [from, to]))
	for line in report.get("notes", []):
		box.add_child(text("  • " + String(line)))
	if not report.get("mods_updated", []).is_empty():
		box.add_child(rule())
		box.add_child(text_label(_t("Mods updated:"), UIThemeLegacy.FONT_MD, UIThemeLegacy.ACCENT))
		for line in report["mods_updated"]:
			box.add_child(text("  • " + String(line)))
	if not report.get("mods_new", []).is_empty():
		box.add_child(rule())
		box.add_child(text_label(_t("New mods:"), UIThemeLegacy.FONT_MD, UIThemeLegacy.ACCENT))
		for line in report["mods_new"]:
			box.add_child(text("  • " + String(line)))


## The game's loading screen covers the menu while the city loads after the intro.
func _loading_screen_up(tree: SceneTree) -> bool:
	for n in tree.root.find_children("*", "LoadingScreen", true, false):
		if n is CanvasItem and (n as CanvasItem).is_visible_in_tree():
			return true
		if n.has_method("is_active") and bool(n.call("is_active")):
			return true
	return false


func _autotranslate_block(list: VBoxContainer, at) -> void:
	var b := button("", func() -> void: pass, UIThemeLegacy.FONT_MD)
	var note := text("", true)
	var paint := func() -> void:
		b.text = _t("AUTO-TRANSLATE MODS: ON" if at.enabled else "AUTO-TRANSLATE MODS: OFF")
		note.text = _t("Uses Google Translate for mod texts that have no translation in your language. Only the mods' texts are sent, never your data.")
	paint.call()
	b.pressed.connect(func() -> void:
		at.set_enabled(not at.enabled)
		paint.call())
	list.add_child(b)
	list.add_child(note)
