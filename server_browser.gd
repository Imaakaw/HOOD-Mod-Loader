extends RefCounted
## SERVERS menu for a self-hosted public directory plus the existing saved ENet address list.

const FILE := "user://hood_mods/servers.json"
const DIRECTORY_FILE := "user://hood_mods/server_directory_url.txt"
const WINDOW := &"hood_servers"

var loader
var hood
var _status: Label
var _search_edit: LineEdit
var _directory_edit: LineEdit
var _server_list: VBoxContainer
var _filter_button: Button
var _sort_button: Button
var _available_only := false
var _sort_by_players := false
var _directory_panel: VBoxContainer
var _manual_panel: VBoxContainer
var _manual_address: LineEdit
var _manual_port: LineEdit
var _manual_name: LineEdit
var _http: HTTPRequest
var _http_busy := false
var _public_servers: Array = []


func _init(core) -> void:
	loader = core
	hood = core.hood
	_http = HTTPRequest.new()
	_http.timeout = 15.0
	loader.add_child(_http)
	_http.request_completed.connect(_on_directory_completed)
	hood.ui.add_menu_button("SERVERS", func() -> void: hood.ui.toggle(WINDOW), "loader", false, "PlayRow")
	var browser_width := clampf(float(DisplayServer.window_get_size().x) - 64.0, 520.0, 920.0)
	hood.ui.window(WINDOW, "Servers", _build, {"width": browser_width})
	Net.connection_failed.connect(func(reason: String) -> void:
		_say(_t("Could not connect: %s") % reason, true))


func servers() -> Array:
	if not FileAccess.file_exists(FILE):
		return []
	var data = JSON.parse_string(FileAccess.get_file_as_string(FILE))
	var out: Array = []
	if data is Array:
		for row in data:
			if row is Dictionary and String(row.get("address", "")) != "":
				out.append({"name": String(row.get("name", "")), "address": String(row["address"]),
					"port": int(row.get("port", Net.DEFAULT_PORT))})
	return out


func _save(rows: Array) -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(FILE.get_base_dir()))
	var f := FileAccess.open(FILE, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(rows, "\t"))


func _build(box: VBoxContainer, _w: Node) -> void:
	var ui = hood.ui
	var toolbar := HBoxContainer.new()
	toolbar.add_theme_constant_override("separation", 6)
	_search_edit = _edit("Search or enter IP:port")
	_search_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	toolbar.add_child(_search_edit)
	_filter_button = ui.button("FILTER", _toggle_filter, UIThemeLegacy.FONT_MD)
	_filter_button.tooltip_text = _t("Hide full servers")
	_sort_button = ui.button("SORT", _toggle_sort, UIThemeLegacy.FONT_MD)
	_sort_button.tooltip_text = _t("Sort by players")
	toolbar.add_child(_filter_button)
	toolbar.add_child(_sort_button)
	toolbar.add_child(ui.button("REFRESH", _refresh_directory, UIThemeLegacy.FONT_MD))
	box.add_child(toolbar)
	_search_edit.text_changed.connect(func(_text: String) -> void: _fill_server_list())
	_search_edit.text_submitted.connect(func(value: String) -> void: _join_search_query(value))

	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 430)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box.add_child(scroll)
	_server_list = VBoxContainer.new()
	_server_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_server_list.add_theme_constant_override("separation", 5)
	scroll.add_child(_server_list)

	var tools := HBoxContainer.new()
	tools.add_theme_constant_override("separation", 8)
	tools.add_child(ui.button("Directory URL", _toggle_directory_panel, UIThemeLegacy.FONT_MD))
	tools.add_child(ui.button("ADD SERVER", _toggle_manual_panel, UIThemeLegacy.FONT_MD))
	box.add_child(tools)

	_directory_panel = VBoxContainer.new()
	_directory_panel.visible = false
	_directory_panel.add_theme_constant_override("separation", 5)
	var directory_line := HBoxContainer.new()
	directory_line.add_theme_constant_override("separation", 6)
	_directory_edit = _edit("Directory URL")
	_directory_edit.text = _read_directory_url()
	_directory_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	directory_line.add_child(_directory_edit)
	directory_line.add_child(ui.button("REFRESH", _refresh_directory, UIThemeLegacy.FONT_MD))
	_directory_panel.add_child(directory_line)
	box.add_child(_directory_panel)

	_manual_panel = VBoxContainer.new()
	_manual_panel.visible = false
	_manual_panel.add_theme_constant_override("separation", 5)
	var address_line := HBoxContainer.new()
	address_line.add_theme_constant_override("separation", 6)
	_manual_address = _edit("Address (IP or name)")
	_manual_address.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_manual_port = _edit(str(Net.DEFAULT_PORT))
	_manual_port.text = str(Net.DEFAULT_PORT)
	_manual_port.custom_minimum_size.x = 90
	address_line.add_child(_manual_address)
	address_line.add_child(_manual_port)
	_manual_panel.add_child(address_line)
	_manual_name = _edit("Server name (optional)")
	_manual_panel.add_child(_manual_name)
	var manual_buttons := HBoxContainer.new()
	manual_buttons.add_theme_constant_override("separation", 8)
	manual_buttons.add_child(ui.button("JOIN", _join_manual, UIThemeLegacy.FONT_MD))
	manual_buttons.add_child(ui.button("SAVE", _save_manual_server, UIThemeLegacy.FONT_MD))
	_manual_panel.add_child(manual_buttons)
	_manual_address.text_submitted.connect(func(_text: String) -> void: _join_manual())
	box.add_child(_manual_panel)

	_status = ui.text("", true)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_status)
	_fill_server_list()
	if _read_directory_url() != "":
		_refresh_directory()


func _fill_server_list() -> void:
	if _server_list == null or not is_instance_valid(_server_list):
		return
	for child in _server_list.get_children():
		child.queue_free()
	var query: String = _search_edit.text.strip_edges().to_lower() if _search_edit != null else ""
	_server_list.add_child(hood.ui.text_label("Public servers", UIThemeLegacy.FONT_MD, UIThemeLegacy.ACCENT))
	var public_rows: Array = _public_servers.duplicate()
	public_rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if _sort_by_players:
			var a_players := int(a.get("players", 0))
			var b_players := int(b.get("players", 0))
			if a_players != b_players:
				return a_players > b_players
		return String(a.get("name", "")).to_lower() < String(b.get("name", "")).to_lower())
	var public_count := 0
	for public_row: Dictionary in public_rows:
		var public_address := String(public_row.get("address", "")).strip_edges()
		var public_port := int(public_row.get("port", 0))
		if public_address == "" or public_port < 1 or public_port > 65535:
			continue
		var public_players := int(public_row.get("players", 0))
		var public_max := int(public_row.get("max_players", 0))
		if _available_only and public_max > 0 and public_players >= public_max:
			continue
		var public_title := String(public_row.get("name", "")).strip_edges()
		if public_title == "":
			public_title = _endpoint(public_address, public_port)
		var public_motd := String(public_row.get("motd", "")).strip_edges()
		var game_version := String(public_row.get("game_version", "")).strip_edges()
		var mod_version := String(public_row.get("loader_version", "")).strip_edges()
		if not _matches_filter(query, public_title, public_address, public_motd + " " + game_version + " " + mod_version):
			continue
		var public_tags := PackedStringArray(["PUBLIC"])
		if game_version != "":
			public_tags.append("HOOD " + game_version)
		if mod_version != "":
			public_tags.append("v" + mod_version)
		var public_endpoint := _endpoint(public_address, public_port)
		var public_subtitle := public_motd
		if public_subtitle != "":
			public_subtitle += "  |  "
		public_subtitle += public_endpoint
		var player_text: String = _t("Players: %d/%d") % [public_players, public_max]
		_add_server_card(public_title, public_subtitle, public_tags, player_text, public_motd,
			_join.bind(public_address, public_port))
		public_count += 1
	if public_count == 0:
		var public_empty := "No public servers found."
		if _read_directory_url() == "" and query == "":
			public_empty = "Set a directory URL, then press REFRESH."
		_server_list.add_child(hood.ui.text(_t(public_empty), true))

	_server_list.add_child(hood.ui.rule())
	_server_list.add_child(hood.ui.text_label("Saved servers", UIThemeLegacy.FONT_MD, UIThemeLegacy.ACCENT))
	var saved_rows := servers()
	var saved_count := 0
	for i in saved_rows.size():
		var saved_row: Dictionary = saved_rows[i]
		var saved_address := String(saved_row.get("address", "")).strip_edges()
		var saved_port := int(saved_row.get("port", Net.DEFAULT_PORT))
		var saved_endpoint := _endpoint(saved_address, saved_port)
		var saved_title := String(saved_row.get("name", "")).strip_edges()
		if saved_title == "":
			saved_title = saved_endpoint
		if not _matches_filter(query, saved_title, saved_address, ""):
			continue
		_add_server_card(saved_title, saved_endpoint, PackedStringArray(["SAVED"]), "", "",
			_join.bind(saved_address, saved_port), i)
		saved_count += 1
	if saved_count == 0:
		_server_list.add_child(hood.ui.text(_t("No saved servers."), true))


func _add_server_card(title: String, subtitle: String, tags: PackedStringArray, player_text: String,
		tooltip: String, join_action: Callable, remove_index: int = -1) -> void:
	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(0, 66)
	var card_style := StyleBoxFlat.new()
	card_style.bg_color = Color(0.075, 0.09, 0.075, 0.98)
	card_style.border_color = Color(0.19, 0.23, 0.19, 1.0)
	card_style.border_width_bottom = 1
	card_style.content_margin_left = 8
	card_style.content_margin_right = 8
	card_style.content_margin_top = 4
	card_style.content_margin_bottom = 4
	card.add_theme_stylebox_override("panel", card_style)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	card.add_child(row)

	var emblem := PanelContainer.new()
	emblem.custom_minimum_size = Vector2(40, 40)
	var emblem_style := StyleBoxFlat.new()
	emblem_style.bg_color = Color(0.18, 0.2, 0.14, 1.0)
	emblem_style.content_margin_left = 0
	emblem_style.content_margin_right = 0
	emblem_style.content_margin_top = 0
	emblem_style.content_margin_bottom = 0
	emblem_style.corner_radius_top_left = 3
	emblem_style.corner_radius_top_right = 3
	emblem_style.corner_radius_bottom_left = 3
	emblem_style.corner_radius_bottom_right = 3
	emblem.add_theme_stylebox_override("panel", emblem_style)
	var emblem_label := Label.new()
	emblem_label.text = "H" if title.is_empty() else title.substr(0, 1).to_upper()
	emblem_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	emblem_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	emblem_label.add_theme_font_size_override("font_size", 18)
	emblem_label.add_theme_color_override("font_color", UIThemeLegacy.ACCENT)
	emblem.add_child(emblem_label)
	row.add_child(emblem)

	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_theme_constant_override("separation", 1)
	var title_label := Label.new()
	title_label.text = title
	title_label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	title_label.clip_text = true
	title_label.add_theme_font_size_override("font_size", UIThemeLegacy.FONT_MD)
	title_label.add_theme_color_override("font_color", UIThemeLegacy.ACCENT)
	var subtitle_label := Label.new()
	subtitle_label.text = subtitle
	subtitle_label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	subtitle_label.clip_text = true
	subtitle_label.add_theme_font_size_override("font_size", 13)
	subtitle_label.add_theme_color_override("font_color", UIThemeLegacy.TEXT_DIM)
	info.add_child(title_label)
	info.add_child(subtitle_label)
	var tag_row := HBoxContainer.new()
	tag_row.add_theme_constant_override("separation", 5)
	for tag in tags:
		tag_row.add_child(_tag_chip(tag))
	info.add_child(tag_row)
	row.add_child(info)

	if player_text != "":
		var stats := VBoxContainer.new()
		stats.alignment = BoxContainer.ALIGNMENT_CENTER
		stats.custom_minimum_size.x = 112
		var count_label := Label.new()
		count_label.text = player_text
		count_label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		count_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		count_label.add_theme_font_size_override("font_size", 13)
		count_label.add_theme_color_override("font_color", UIThemeLegacy.TEXT)
		stats.add_child(count_label)
		row.add_child(stats)
	if remove_index >= 0:
		row.add_child(hood.ui.button("REMOVE", _remove_saved.bind(remove_index), UIThemeLegacy.FONT_MD))
	row.add_child(hood.ui.button("JOIN", join_action, UIThemeLegacy.FONT_MD))
	if tooltip != "":
		card.tooltip_text = tooltip + "  |  " + subtitle
	_server_list.add_child(card)


func _tag_chip(value: String) -> Control:
	var chip := PanelContainer.new()
	var chip_style := StyleBoxFlat.new()
	chip_style.bg_color = Color(0.16, 0.18, 0.16, 1.0)
	chip_style.content_margin_left = 5
	chip_style.content_margin_right = 5
	chip_style.content_margin_top = 1
	chip_style.content_margin_bottom = 1
	chip_style.corner_radius_top_left = 3
	chip_style.corner_radius_top_right = 3
	chip_style.corner_radius_bottom_left = 3
	chip_style.corner_radius_bottom_right = 3
	chip.add_theme_stylebox_override("panel", chip_style)
	var label := Label.new()
	label.text = _t(value)
	label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	label.add_theme_font_size_override("font_size", 11)
	label.add_theme_color_override("font_color", UIThemeLegacy.TEXT_DIM)
	chip.add_child(label)
	return chip


func _toggle_filter() -> void:
	_available_only = not _available_only
	_filter_button.text = _t("FILTER") + (" *" if _available_only else "")
	_filter_button.tooltip_text = _t("Show all servers") if _available_only else _t("Hide full servers")
	_fill_server_list()


func _toggle_sort() -> void:
	_sort_by_players = not _sort_by_players
	_sort_button.tooltip_text = _t("Sort by name") if _sort_by_players else _t("Sort by players")
	_fill_server_list()

func _matches_filter(query: String, title: String, address: String, extra: String) -> bool:
	return query == "" or (title + " " + address + " " + extra).to_lower().contains(query)


func _toggle_directory_panel() -> void:
	_directory_panel.visible = not _directory_panel.visible
	if _directory_panel.visible:
		_manual_panel.visible = false


func _toggle_manual_panel() -> void:
	_manual_panel.visible = not _manual_panel.visible
	if _manual_panel.visible:
		_directory_panel.visible = false


func _join_manual() -> void:
	_join(_manual_address.text, _port(_manual_port.text))


func _save_manual_server() -> void:
	var address := _manual_address.text.strip_edges()
	if address == "":
		_say(_t("Enter an address first."), true)
		return
	var port := _port(_manual_port.text)
	var rows := servers()
	for i in rows.size():
		var current: Dictionary = rows[i]
		if String(current.get("address", "")).strip_edges().to_lower() == address.to_lower() and int(current.get("port", Net.DEFAULT_PORT)) == port:
			rows[i] = {"name": _manual_name.text.strip_edges(), "address": address, "port": port}
			_save(rows)
			_manual_panel.visible = false
			_fill_server_list()
			return
	rows.append({"name": _manual_name.text.strip_edges(), "address": address, "port": port})
	_save(rows)
	_manual_address.clear()
	_manual_name.clear()
	_manual_panel.visible = false
	_fill_server_list()


func _remove_saved(index: int) -> void:
	var rows := servers()
	if index < 0 or index >= rows.size():
		return
	rows.remove_at(index)
	_save(rows)
	_fill_server_list()


func _refresh_directory() -> void:
	if _directory_edit == null or not is_instance_valid(_directory_edit):
		return
	var base := _directory_edit.text.strip_edges().trim_suffix("/")
	if base == "":
		_directory_panel.visible = true
		_public_servers.clear()
		_fill_server_list()
		_say(_t("Set a directory URL, then press REFRESH."), false)
		return
	if not base.begins_with("https://") and not _is_local_http(base):
		_say(_t("Public directory URLs must use HTTPS."), true)
		return
	_save_directory_url(base)
	if _http_busy:
		_say(_t("Loading public servers..."), false)
		return
	_http_busy = true
	_say(_t("Loading public servers..."), false)
	var err := _http.request(base + "/api/servers", PackedStringArray(["Accept: application/json"]))
	if err != OK:
		_http_busy = false
		_say(_t("Could not reach the directory: %s") % str(err), true)


func _on_directory_completed(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	_http_busy = false
	if result != HTTPRequest.RESULT_SUCCESS or response_code != 200:
		_say(_t("Could not reach the directory: %s") % ("HTTP %d" % response_code), true)
		return
	var parsed = JSON.parse_string(body.get_string_from_utf8())
	if not (parsed is Dictionary):
		_say(_t("Could not read the server directory: %s") % "invalid response", true)
		return
	var rows = parsed.get("servers", [])
	if not (rows is Array):
		_say(_t("Could not read the server directory: %s") % "invalid response", true)
		return
	_public_servers = rows
	_fill_server_list()
	_say(_t("Servers found: %d") % _public_servers.size(), false)


func _read_directory_url() -> String:
	if not FileAccess.file_exists(DIRECTORY_FILE):
		return ""
	return FileAccess.get_file_as_string(DIRECTORY_FILE).strip_edges().trim_suffix("/")


func _save_directory_url(url: String) -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(DIRECTORY_FILE.get_base_dir()))
	var file := FileAccess.open(DIRECTORY_FILE, FileAccess.WRITE)
	if file != null:
		file.store_string(url)


func _join_search_query(value: String) -> void:
	var entered := value.strip_edges()
	if entered == "":
		return
	var address := entered
	var port := Net.DEFAULT_PORT
	if entered.begins_with("["):
		var close := entered.find("]")
		if close > 0:
			address = entered.substr(1, close - 1)
			if close + 1 < entered.length() and entered.substr(close + 1, 1) == ":":
				var bracket_port := entered.substr(close + 2).to_int()
				if bracket_port > 0 and bracket_port < 65536:
					port = bracket_port
	elif entered.count(":") == 1:
		var separator := entered.rfind(":")
		var typed_port := entered.substr(separator + 1).to_int()
		if typed_port > 0 and typed_port < 65536:
			address = entered.substr(0, separator)
			port = typed_port
	_join(address, port)

func _join(address: String, port: int) -> void:
	address = address.strip_edges()
	if address == "":
		_say(_t("Enter an address first."), true)
		return
	var who := String(GameConfig.player_name).strip_edges()
	if who == "":
		who = "Tenant"
	_say(_t("Connecting to %s...") % _endpoint(address, port), false)
	if not Net.join_game(address, port, who):
		_say(_t("Could not connect: %s") % Net.last_error, true)


func _say(text: String, bad: bool) -> void:
	if _status != null and is_instance_valid(_status):
		_status.text = text
		_status.add_theme_color_override("font_color", Color(1, 0.45, 0.35) if bad else UIThemeLegacy.TEXT_DIM)


func _edit(hint: String) -> LineEdit:
	var e := LineEdit.new()
	e.placeholder_text = _t(hint)
	e.custom_minimum_size = Vector2(0, 32)
	e.add_theme_font_size_override("font_size", UIThemeLegacy.FONT_MD)
	return e


static func _port(s: String) -> int:
	var p := s.strip_edges().to_int()
	return p if p > 0 and p < 65536 else Net.DEFAULT_PORT


static func _endpoint(address: String, port: int) -> String:
	var shown := address
	if address.contains(":") and not address.begins_with("["):
		shown = "[" + address + "]"
	return "%s:%d" % [shown, port]


static func _is_local_http(url: String) -> bool:
	var re := RegEx.new()
	re.compile("^http://(?:localhost|127\\.0\\.0\\.1|\\[::1\\])(?::[0-9]+)?(?:/|$)")
	return re.search(url) != null


func _t(s: String) -> String:
	return loader.tr_text(s)
