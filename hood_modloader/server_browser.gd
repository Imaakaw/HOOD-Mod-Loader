extends RefCounted
## SERVERS (main menu, under PLAY): a server browser. Tabs ALL / RECENT / FAVORITES, a search box (type an
## IP:port and press Enter to join it directly), FILTER (all / not full / with players), SORT (players / name),
## and one row per server: emblem, name and message, tags, players. Click selects, double-click joins.
## Public servers come from a self-hosted directory (server_directory/, see SERVER.md); favorites are kept in
## user://hood_mods/servers.json and the last servers joined in servers_recent.json. Joining is the game's own
## Net.join_game (the same as PLAY > JOIN).

const FILE := "user://hood_mods/servers.json"
const RECENT_FILE := "user://hood_mods/servers_recent.json"
const DIRECTORY_FILE := "user://hood_mods/server_directory_url.txt"
const WINDOW := &"hood_servers"
const RECENT_MAX := 12
const LAN_PORT := 27099          # dedicated servers on this network announce themselves here (server_mode.gd)
const LAN_FORGET_MS := 8000      # gone from the list 8 s after its last announcement
const TABS := ["ALL", "RECENT", "FAVORITES"]
const FILTERS := ["All servers", "Not full", "With players"]
const SORTS := ["By players", "By name"]

var loader
var hood
var _tab := 0
var _filter := 0
var _sort := 0
var _public: Array = []
## The official public list: a plain file in the loader's GitHub repo (api/servers, same format as a directory's
## /api/servers). Always shown in ALL, whatever directory the player set.
const OFFICIAL_LIST := "https://raw.githubusercontent.com/Imaakaw/HOOD-Mod-Loader/main/api/servers"
var _official: Array = []
var _http_official: HTTPRequest
var _selected := {}
var _http: HTTPRequest
var _http_busy := false
var joining_name := ""           # the server being joined, for the loading screen (join_screen.gd)
var last_target := {}            # {address, port, name} of the last join: after a mod download the game rejoins it
const PENDING := "user://hood_mods/pending_join.json"   # written by mod_download.gd before it restarts the game
var _lan_in := PacketPeerUDP.new()
var _lan_tried := false
var _lan := {}                   # "server id:port" -> what it announced + address + "seen" msec
# widgets of the open window
var _tab_buttons: Array = []
var _search: LineEdit
var _filter_button: Button
var _sort_button: Button
var _list: VBoxContainer
var _status: Label
var _join_button: Button
var _picked: Label
var _add_panel: VBoxContainer
var _add_address: LineEdit
var _add_port: LineEdit
var _add_name: LineEdit
var _url_panel: HBoxContainer
var _url_edit: LineEdit


func _init(core) -> void:
	loader = core
	hood = core.hood
	_http = HTTPRequest.new()
	_http.timeout = 15.0
	loader.add_child(_http)
	_http.request_completed.connect(_on_directory)
	_http_official = HTTPRequest.new()
	_http_official.timeout = 15.0
	loader.add_child(_http_official)
	_http_official.request_completed.connect(func(result: int, code: int, _h: PackedStringArray, body: PackedByteArray) -> void:
		var parsed = JSON.parse_string(body.get_string_from_utf8()) if result == HTTPRequest.RESULT_SUCCESS and code == 200 else null
		if parsed is Dictionary and parsed.get("servers") is Array:
			_official = (parsed["servers"] as Array).slice(0, 200)
			_fill())
	_http_official.request(OFFICIAL_LIST)
	hood.ui.add_menu_button("SERVERS", func() -> void: hood.ui.toggle(WINDOW), "loader", false, "PlayRow")
	var wide: float = loader.get_viewport().get_visible_rect().size.x
	hood.ui.window(WINDOW, "Servers", _build, {"width": clampf(wide - 64.0, 640.0, 980.0)})
	Net.connection_failed.connect(func(reason: String) -> void: _say(_t("Could not connect: %s") % reason, true))
	var poll := Timer.new()
	poll.wait_time = 0.5
	poll.autostart = true
	loader.add_child(poll)
	poll.timeout.connect(_poll_lan)
	_resume_pending.call_deferred()


## The game restarted after downloading a server's mods: join that server again once the menu is up (10 min at most).
func _resume_pending() -> void:
	if not FileAccess.file_exists(PENDING):
		return
	var d = JSON.parse_string(FileAccess.get_file_as_string(PENDING))
	DirAccess.remove_absolute(PENDING)
	if not d is Dictionary or Time.get_unix_time_from_system() - float(d.get("at", 0)) > 600.0:
		return
	var tree: SceneTree = loader.get_tree()
	for i in 120:
		await tree.create_timer(0.5).timeout
		var menu := UIManager.find_window(&"main_menu")
		if menu != null and menu.is_open and tree.root.find_child("BootIntro", true, false) == null:
			break
	await tree.create_timer(1.0).timeout
	loader.log_info("downloads: joining %s again with the new mods" % String(d.get("name", "")))
	_join({"name": String(d.get("name", "")), "address": String(d.get("address", "")),
		"port": int(d.get("port", Net.DEFAULT_PORT))})


# ------------------------------------------------------------------------------------------------ window

func _build(box: VBoxContainer, _w: Node) -> void:
	var ui = hood.ui
	box.add_theme_constant_override("separation", 8)
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 6)
	_tab_buttons.clear()
	for i in TABS.size():
		var b: Button = ui.button(TABS[i], _set_tab.bind(i), UIThemeLegacy.FONT_MD)
		_tab_buttons.append(b)
		bar.add_child(b)
	_search = _edit("Search, or type an IP:port and press Enter")
	_search.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_search.text_changed.connect(func(_s: String) -> void: _fill())
	_search.text_submitted.connect(_join_typed)
	bar.add_child(_search)
	_filter_button = ui.button("", _next_filter, UIThemeLegacy.FONT_MD)
	_sort_button = ui.button("", _next_sort, UIThemeLegacy.FONT_MD)
	bar.add_child(_filter_button)
	bar.add_child(_sort_button)
	bar.add_child(ui.button("REFRESH", _refresh, UIThemeLegacy.FONT_MD))
	box.add_child(bar)

	var frame := PanelContainer.new()
	frame.add_theme_stylebox_override("panel", _style(UIThemeLegacy.BG, 0))
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 400)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	frame.add_child(scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 0)
	scroll.add_child(_list)
	box.add_child(frame)

	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 8)
	_picked = _label("", UIThemeLegacy.FONT_MD, UIThemeLegacy.TEXT_DIM)
	_picked.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_picked.clip_text = true
	foot.add_child(_picked)
	foot.add_child(ui.button("ADD SERVER", func() -> void: _add_panel.visible = not _add_panel.visible, UIThemeLegacy.FONT_MD))
	foot.add_child(ui.button("DIRECTORY", func() -> void: _url_panel.visible = not _url_panel.visible, UIThemeLegacy.FONT_MD))
	_join_button = ui.button("JOIN", _join_selected, UIThemeLegacy.FONT_LG)
	foot.add_child(_join_button)
	box.add_child(foot)

	_add_panel = VBoxContainer.new()
	_add_panel.visible = false
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 6)
	_add_address = _edit("Address (IP or name)")
	_add_address.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_add_port = _edit(str(Net.DEFAULT_PORT))
	_add_port.text = str(Net.DEFAULT_PORT)
	_add_port.custom_minimum_size.x = 90
	_add_name = _edit("Server name (optional)")
	_add_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.add_child(_add_address)
	line.add_child(_add_port)
	line.add_child(_add_name)
	line.add_child(ui.button("SAVE", _save_added, UIThemeLegacy.FONT_MD))
	_add_panel.add_child(line)
	box.add_child(_add_panel)

	_url_panel = HBoxContainer.new()
	_url_panel.visible = false
	_url_panel.add_theme_constant_override("separation", 6)
	_url_edit = _edit("Directory URL")
	_url_edit.text = _read_text(DIRECTORY_FILE)
	_url_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_url_panel.add_child(_url_edit)
	_url_panel.add_child(ui.button("REFRESH", _refresh, UIThemeLegacy.FONT_MD))
	box.add_child(_url_panel)

	_status = _label("", UIThemeLegacy.FONT_SM, UIThemeLegacy.TEXT_DIM)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_status)
	_set_tab(_tab)
	if _read_text(DIRECTORY_FILE) != "":
		_refresh()


func _set_tab(i: int) -> void:
	_tab = i
	for k in _tab_buttons.size():
		(_tab_buttons[k] as Button).add_theme_color_override("font_color",
			UIThemeLegacy.ACCENT if k == i else UIThemeLegacy.TEXT_DIM)
	_fill()


func _next_filter() -> void:
	_filter = (_filter + 1) % FILTERS.size()
	_fill()


func _next_sort() -> void:
	_sort = (_sort + 1) % SORTS.size()
	_fill()


# ------------------------------------------------------------------------------------------------ list

## Every server the current tab shows: {name, motd, address, port, players, max, tags}, deduplicated by address.
func _rows() -> Array:
	var out: Array = []
	var seen := {}
	var favs := {}
	for f in _read_list(FILE):
		favs[_key(f)] = true
	var sources: Array
	match _tab:
		1: sources = _read_list(RECENT_FILE)
		2: sources = _read_list(FILE)
		_: sources = _lan.values() + _official + _public + _read_list(FILE)
	for s in sources:
		var row := _row_from(s)
		if row.is_empty() or seen.has(_key(row)):
			continue
		seen[_key(row)] = true
		row["fav"] = favs.has(_key(row))
		out.append(row)
	var q := _search.text.strip_edges().to_lower() if is_instance_valid(_search) else ""
	out = out.filter(func(r: Dictionary) -> bool:
		if q != "" and not ("%s %s %s %s" % [r["name"], r["motd"], r["address"], " ".join(r["tags"])]).to_lower().contains(q):
			return false
		if _filter == 1 and r["max"] > 0 and r["players"] >= r["max"]:
			return false
		return _filter != 2 or r["players"] > 0)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if _sort == 0 and a["players"] != b["players"]:
			return a["players"] > b["players"]
		return String(a["name"]).to_lower() < String(b["name"]).to_lower())
	return out


func _row_from(s: Variant) -> Dictionary:
	if not s is Dictionary:
		return {}
	var address := _bare(String(s.get("address", "")))
	var port := int(s.get("port", Net.DEFAULT_PORT))
	if address == "" or port < 1 or port > 65535:
		return {}
	var tags := PackedStringArray()
	if bool(s.get("lan", false)):
		tags.append("LAN")
	if String(s.get("game_version", "")) != "":
		tags.append("HOOD " + String(s["game_version"]))
	if String(s.get("loader_version", "")) != "":
		tags.append("loader " + String(s["loader_version"]))
	var name := String(s.get("name", "")).strip_edges()
	return {"name": name if name != "" else _endpoint(address, port), "motd": String(s.get("motd", "")).strip_edges(),
		"address": address, "port": port, "players": int(s.get("players", -1)), "max": int(s.get("max_players", 0)),
		"tags": tags}


func _fill() -> void:
	if _list == null or not is_instance_valid(_list):
		return
	_filter_button.text = _t("FILTER") + ": " + _t(FILTERS[_filter])
	_sort_button.text = _t("SORT") + ": " + _t(SORTS[_sort])
	for c in _list.get_children():
		c.queue_free()
	var rows := _rows()
	if rows.is_empty():
		var empty := _label(_t(["No public servers found. Set a DIRECTORY or ADD SERVER.", "No recent servers.",
			"No favorite servers yet: press the star on a server."][_tab]), UIThemeLegacy.FONT_MD, UIThemeLegacy.TEXT_MUTED)
		empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		empty.custom_minimum_size = Vector2(0, 80)
		empty.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_list.add_child(empty)
	for i in rows.size():
		_list.add_child(_server_row(rows[i], i))
	_show_selected()


func _server_row(r: Dictionary, i: int) -> Control:
	var base := UIThemeLegacy.PANEL if i % 2 == 0 else UIThemeLegacy.BG
	var selected := not _selected.is_empty() and _key(_selected) == _key(r)
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.add_theme_stylebox_override("panel", _style(UIThemeLegacy.PANEL_LIGHT if selected else base, 3 if selected else 0))
	panel.mouse_entered.connect(func() -> void:
		if _key(_selected) != _key(r):
			panel.add_theme_stylebox_override("panel", _style(UIThemeLegacy.PANEL_HOVER, 0)))
	panel.mouse_exited.connect(func() -> void:
		if _key(_selected) != _key(r):
			panel.add_theme_stylebox_override("panel", _style(base, 0)))
	panel.gui_input.connect(func(e: InputEvent) -> void:
		var click := e as InputEventMouseButton
		if click != null and click.pressed and click.button_index == MOUSE_BUTTON_LEFT:
			_selected = r
			if click.double_click:
				_join(r)
			else:
				_fill())
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 12)
	panel.add_child(line)

	var emblem := PanelContainer.new()
	emblem.custom_minimum_size = Vector2(38, 38)
	emblem.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	emblem.add_theme_stylebox_override("panel", _style(Color.from_hsv(float(absi(hash(r["name"])) % 360) / 360.0, 0.55, 0.55), 0, 6))
	var letter := _label(String(r["name"]).left(1).to_upper(), UIThemeLegacy.FONT_LG, UIThemeLegacy.TEXT)
	letter.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	letter.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	emblem.add_child(letter)
	line.add_child(emblem)

	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_theme_constant_override("separation", 0)
	var title := _label(r["name"], UIThemeLegacy.FONT_MD, UIThemeLegacy.TEXT)
	title.add_theme_font_override("font", UIThemeLegacy.font_title())
	title.clip_text = true
	info.add_child(title)
	var motd := _label(r["motd"] if r["motd"] != "" else _endpoint(r["address"], r["port"]), UIThemeLegacy.FONT_SM,
		UIThemeLegacy.TEXT_DIM)
	motd.clip_text = true
	info.add_child(motd)
	line.add_child(info)

	var tags := HBoxContainer.new()
	tags.custom_minimum_size.x = 190
	tags.add_theme_constant_override("separation", 4)
	tags.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	for tag in r["tags"]:
		var chip := PanelContainer.new()
		chip.add_theme_stylebox_override("panel", _style(Color(0, 0, 0, 0.35), 0, 3, 6))
		chip.add_child(_label(tag, UIThemeLegacy.FONT_SM, UIThemeLegacy.TEXT_DIM))
		tags.add_child(chip)
	line.add_child(tags)

	var count := _label("%d/%d" % [r["players"], r["max"]] if r["players"] >= 0 else "-", UIThemeLegacy.FONT_MD,
		UIThemeLegacy.TEXT if r["players"] < 0 or r["max"] <= 0 or r["players"] < r["max"] else Color(1, 0.45, 0.35))
	count.custom_minimum_size.x = 70
	count.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	if r["players"] > 0 and (r["max"] <= 0 or r["players"] < r["max"]):
		count.add_theme_color_override("font_color", Color(0.55, 0.95, 0.6))
	line.add_child(count)

	var star := Button.new()
	star.flat = true
	star.text = "★" if r["fav"] else "☆"
	star.focus_mode = Control.FOCUS_NONE
	star.add_theme_font_size_override("font_size", UIThemeLegacy.FONT_LG)
	star.add_theme_color_override("font_color", UIThemeLegacy.ACCENT if r["fav"] else UIThemeLegacy.TEXT_MUTED)
	star.tooltip_text = _t("Favorite")
	star.pressed.connect(_toggle_favorite.bind(r))
	line.add_child(star)
	return panel


func _show_selected() -> void:
	if _picked == null or not is_instance_valid(_picked):
		return
	if _selected.is_empty():
		_picked.text = _t("Select a server, then press JOIN (or double-click it).")
		_join_button.disabled = true
	else:
		_picked.text = "%s  ·  %s" % [_selected["name"], _endpoint(_selected["address"], _selected["port"])]
		_join_button.disabled = false


# ------------------------------------------------------------------------------------------------ actions

func _toggle_favorite(r: Dictionary) -> void:
	var favs := _read_list(FILE)
	var kept := favs.filter(func(f) -> bool: return _key(f) != _key(r))
	if kept.size() == favs.size():
		kept.append({"name": r["name"], "address": r["address"], "port": r["port"]})
	_write_list(FILE, kept)
	_fill()


func _save_added() -> void:
	var address := _bare(_add_address.text)
	if address == "":
		_say(_t("Enter an address first."), true)
		return
	var port := _port(_add_port.text)
	if address.count(":") == 1:   # "1.2.3.4:27015" typed in the address box
		port = _port(address.get_slice(":", 1))
		address = address.get_slice(":", 0)
	var row := {"name": _add_name.text.strip_edges(), "address": address, "port": port}
	var favs := _read_list(FILE).filter(func(f) -> bool: return _key(f) != _key(row))
	favs.append(row)
	_write_list(FILE, favs)
	_add_address.clear()
	_add_name.clear()
	_add_panel.visible = false
	_set_tab(2)


func _join_selected() -> void:
	if not _selected.is_empty():
		_join(_selected)


## Enter in the search box: an address (IP, IP:port, [IPv6]:port) joins it directly.
func _join_typed(value: String) -> void:
	var s := _bare(value)
	var port := Net.DEFAULT_PORT
	var address := s
	if s.begins_with("[") and s.find("]") > 0:
		address = s.substr(1, s.find("]") - 1)
		if s.find("]:") > 0:
			port = _port(s.substr(s.find("]:") + 2))
	elif s.count(":") == 1:
		address = s.get_slice(":", 0)
		port = _port(s.get_slice(":", 1))
	if address.is_valid_ip_address() or s.count(".") >= 1 and not s.contains(" "):
		_join({"name": "", "address": address, "port": port})


func _join(r: Dictionary) -> void:
	var address := String(r["address"]).strip_edges()
	if address == "":
		_say(_t("Enter an address first."), true)
		return
	var recent := _read_list(RECENT_FILE).filter(func(f) -> bool: return _key(f) != _key(r))
	recent.push_front({"name": String(r.get("name", "")), "address": address, "port": int(r["port"])})
	_write_list(RECENT_FILE, recent.slice(0, RECENT_MAX))
	var who := String(GameConfig.player_name).strip_edges()
	_say(_t("Connecting to %s...") % _endpoint(address, int(r["port"])), false)
	joining_name = String(r.get("name", "")).strip_edges()
	if joining_name == "":
		joining_name = _endpoint(address, int(r["port"]))
	last_target = {"address": address, "port": int(r["port"]), "name": joining_name}
	if not Net.join_game(address, int(r["port"]), who if who != "" else "Tenant"):
		_say(_t("Could not connect: %s") % Net.last_error, true)


# ------------------------------------------------------------------------------------------------ directory

func _refresh() -> void:
	var base := (_url_edit.text if _url_edit != null and is_instance_valid(_url_edit) else _read_text(DIRECTORY_FILE)) \
		.strip_edges().trim_suffix("/")
	if base == "":
		_say(_t("Set a directory URL, then press REFRESH."), false)
		if _url_panel != null:
			_url_panel.visible = true
		return
	if not base.begins_with("https://") and not _is_local_http(base):
		_say(_t("Public directory URLs must use HTTPS."), true)
		return
	_write_text(DIRECTORY_FILE, base)
	if _http_busy:
		return
	_http_busy = true
	_say(_t("Loading public servers..."), false)
	if _http.request(base + "/api/servers", PackedStringArray(["Accept: application/json"])) != OK:
		_http_busy = false
		_say(_t("Could not reach the directory: %s") % base, true)


func _on_directory(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	_http_busy = false
	var parsed = JSON.parse_string(body.get_string_from_utf8()) if result == HTTPRequest.RESULT_SUCCESS and code == 200 else null
	if not parsed is Dictionary or not parsed.get("servers") is Array:
		_say(_t("Could not reach the directory: %s") % ("HTTP %d" % code), true)
		return
	_public = parsed["servers"]
	_say(_t("Servers found: %d") % _public.size(), false)
	_fill()


# ------------------------------------------------------------------------------------------------ local network

## Reads the announcements of dedicated servers on this network (and on this PC). The list redraws only when a
## server appears, leaves, or its player count changes.
func _poll_lan() -> void:
	if not _lan_in.is_bound():
		if _lan_tried:
			return   # the port is taken (another HOOD on this PC listens): that copy shows the list
		_lan_tried = true
		if _lan_in.bind(LAN_PORT) != OK:
			return
	var now := Time.get_ticks_msec()
	var changed := false
	while _lan_in.get_available_packet_count() > 0:
		var data = JSON.parse_string(_lan_in.get_packet().get_string_from_utf8())
		var ip := _lan_in.get_packet_ip()
		if not data is Dictionary or not data.get("info") is Dictionary:
			continue
		var info: Dictionary = (data["info"] as Dictionary).duplicate()
		var id := "%s:%d" % [String(info.get("id", ip)), int(info.get("port", 0))]
		var old: Dictionary = _lan.get(id, {})
		# the same server is heard twice from this PC (broadcast + 127.0.0.1): keep 127.0.0.1, it always works here
		info["address"] = "127.0.0.1" if ip == "127.0.0.1" or old.get("address", "") == "127.0.0.1" else ip
		info["lan"] = true
		info["seen"] = now
		changed = changed or old.is_empty() or old.get("address") != info["address"] \
			or int(old.get("players", -1)) != int(info.get("players", -1))
		_lan[id] = info
	for id in _lan.keys():
		if now - int(_lan[id]["seen"]) > LAN_FORGET_MS:
			_lan.erase(id)
			changed = true
	if changed:
		_fill()


# ------------------------------------------------------------------------------------------------ helpers

func _read_list(path: String) -> Array:
	var data = JSON.parse_string(_read_text(path)) if FileAccess.file_exists(path) else null
	return data if data is Array else []


func _write_list(path: String, rows: Array) -> void:
	_write_text(path, JSON.stringify(rows, "\t"))


func _read_text(path: String) -> String:
	return FileAccess.get_file_as_string(path).strip_edges() if FileAccess.file_exists(path) else ""


func _write_text(path: String, text: String) -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(path.get_base_dir()))
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f != null:
		f.store_string(text)


static func _key(r: Variant) -> String:
	return "%s:%d" % [_bare(String(r.get("address", ""))).to_lower(), int(r.get("port", Net.DEFAULT_PORT))] \
		if r is Dictionary else ""


func _say(text: String, bad: bool) -> void:
	if _status != null and is_instance_valid(_status):
		_status.text = text
		_status.add_theme_color_override("font_color", Color(1, 0.45, 0.35) if bad else UIThemeLegacy.TEXT_DIM)


func _label(text: String, size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_font_override("font", UIThemeLegacy.font_body())
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l


func _edit(hint: String) -> LineEdit:
	var e := LineEdit.new()
	e.placeholder_text = _t(hint)
	e.custom_minimum_size = Vector2(0, 34)
	e.add_theme_font_size_override("font_size", UIThemeLegacy.FONT_MD)
	e.add_theme_stylebox_override("normal", _style(UIThemeLegacy.BG, 0, 4, 10))
	e.add_theme_stylebox_override("focus", _style(UIThemeLegacy.PANEL_LIGHT, 0, 4, 10))
	return e


## Flat box; `accent_left` draws the gold bar of the selected row.
static func _style(color: Color, accent_left := 0, radius := 0, pad := 10) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = color
	s.set_corner_radius_all(radius)
	s.content_margin_left = pad
	s.content_margin_right = pad
	s.content_margin_top = 6
	s.content_margin_bottom = 6
	if accent_left > 0:
		s.border_width_left = accent_left
		s.border_color = UIThemeLegacy.ACCENT
	return s


static func _port(s: String) -> int:
	var p := s.strip_edges().to_int()
	return p if p > 0 and p < 65536 else Net.DEFAULT_PORT


## An address as people paste it ("http://1.2.3.4/", " host.com ") without the web parts: "1.2.3.4", "host.com".
static func _bare(address: String) -> String:
	var s := address.strip_edges()
	for scheme in ["http://", "https://", "udp://"]:
		if s.to_lower().begins_with(scheme):
			s = s.substr(scheme.length())
	return s.get_slice("/", 0)


static func _endpoint(address: String, port: int) -> String:
	return ("[%s]:%d" if address.contains(":") else "%s:%d") % [address, port]


static func _is_local_http(url: String) -> bool:
	return RegEx.create_from_string("^http://(?:localhost|127\\.0\\.0\\.1|\\[::1\\])(?::[0-9]+)?(?:/|$)").search(url) != null


func _t(s: String) -> String:
	return loader.tr_text(s)
