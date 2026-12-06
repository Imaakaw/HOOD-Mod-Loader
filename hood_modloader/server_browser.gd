extends RefCounted
## SERVERS menu for a self-hosted public directory plus the existing saved ENet address list.

const ServerFavorites := preload("res://hood_modloader/server_favorites.gd")
const ServerDownloads := preload("res://hood_modloader/server_downloads.gd")
const ServerDirectory := preload("res://hood_modloader/server_directory.gd")
const SandboxLaunch := preload("res://hood_modloader/sandbox_launch.gd")
const NetSync := preload("res://hood_modloader/net_sync.gd")
const FILE := "user://hood_mods/servers.json"
const DIRECTORY_FILE := "user://hood_mods/server_directory_url.txt"
const WINDOW := &"hood_servers"
const UNKNOWN_MODS := "Mods were downloaded but their active versions cannot be checked."
const DIFFERENT_MODS := "Mods were downloaded but are not active or do not match."

var loader
var hood
var _status: Label
var _search_edit: LineEdit
var _directory_edit: LineEdit
var _server_list: VBoxContainer
var _filter_button: Button
var _sort_button: Button
var _mode_button: Button
var _favorites_button: Button
var _favorites_only := false
var _selected_mode := ""
var _available_only := false
var _sort_by_players := false
var _directory_panel: VBoxContainer
var _manual_panel: VBoxContainer
var _manual_address: LineEdit
var _manual_port: LineEdit
var _manual_name: LineEdit
var _http: HTTPRequest
var _http_busy := false
var _directory_request_base := ""
var _listed_directory_base := ""
var _downloads: ServerDownloads
var _join_pending := false
var _public_servers: Array = []
var _wide_layout := true
var _isolated_destination: Dictionary = {}


func _init(core) -> void:
	loader = core
	hood = core.hood
	_http = HTTPRequest.new()
	_http.timeout = 15.0
	loader.add_child(_http)
	_http.request_completed.connect(_on_directory_completed)
	_downloads = ServerDownloads.new()
	loader.add_child(_downloads)
	hood.ui.add_menu_button("SERVERS", func() -> void: hood.ui.toggle(WINDOW), "loader", false, "PlayRow")
	hood.ui.on_node("MainMenu", _compact_main_menu)
	var viewport_size: Vector2 = loader.get_viewport().get_visible_rect().size
	_wide_layout = viewport_size.x >= 760.0
	var browser_width := minf(viewport_size.x - 48.0, 880.0)
	hood.ui.window(WINDOW, "Servers", _build, {"width": browser_width})
	Net.connection_failed.connect(func(reason: String) -> void:
		var message := _t("Could not connect: %s") % reason
		if SandboxLaunch.is_guest() and not is_instance_valid(_status):
			hood.ui.toast(message, 2, 8.0)
		else:
			_say(message, true))
	if SandboxLaunch.is_guest():
		loader.mods_loaded.connect(func(_mods: Array) -> void:
			_isolated_destination = SandboxLaunch.take_destination(loader.game_dir)
			if not _isolated_destination.is_empty():
				hood.ui.on_node("MainMenu", _on_isolated_menu), CONNECT_ONE_SHOT)


# An extra native row makes the menu taller than the game's screen. Compact
# the rows themselves so the container lays them out at their new height.
func _compact_main_menu(menu: Node) -> void:
	var play := menu.get_node_or_null(^"%PlayRow") as Control
	var quit := menu.get_node_or_null(^"%QuitRow") as Control
	if play == null or quit == null or play.get_parent() != quit.get_parent():
		return
	var rows := play.get_parent()
	if rows.has_meta(&"hood_servers_compacted") or rows.get_node_or_null(^"ModRow_SERVERS") == null:
		return
	rows.set_meta(&"hood_servers_compacted", true)
	if rows is BoxContainer:
		var spacing: int = rows.get_theme_constant("separation")
		rows.add_theme_constant_override("separation", mini(spacing, 0))
	for index in range(play.get_index(), quit.get_index() + 1):
		_compact_menu_control(rows.get_child(index))


func _compact_menu_control(node: Node) -> void:
	if node is Control:
		var control := node as Control
		control.custom_minimum_size.y *= 0.75
		if control is Button or control is Label:
			var font_size := control.get_theme_font_size("font_size")
			if font_size > 0:
				control.add_theme_font_size_override("font_size", maxi(1, roundi(font_size * 0.75)))
		if control is BoxContainer:
			var spacing := control.get_theme_constant("separation")
			control.add_theme_constant_override("separation", mini(spacing, 0))
	for child in node.get_children():
		_compact_menu_control(child)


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
	toolbar.add_theme_constant_override("separation", 12)
	_search_edit = _edit("Search or enter IP:port")
	_search_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_child(_search_edit)
	_filter_button = ui.button("FILTER", _toggle_filter, UIThemeLegacy.FONT_MD)
	_filter_button.tooltip_text = _t("Hide full servers")
	_sort_button = ui.button("SORT", _toggle_sort, UIThemeLegacy.FONT_MD)
	_sort_button.tooltip_text = _t("Sort by players")
	toolbar.add_child(_filter_button)
	toolbar.add_child(_sort_button)
	_mode_button = ui.button("MODE: ALL", _cycle_mode, UIThemeLegacy.FONT_MD)
	_mode_button.tooltip_text = _t("Filter servers by mode")
	_favorites_button = ui.button("FAVORITES", _toggle_favorites_only, UIThemeLegacy.FONT_MD)
	_favorites_button.tooltip_text = _t("Show only favorite servers")
	if _wide_layout:
		toolbar.add_child(_mode_button)
		toolbar.add_child(_favorites_button)
	toolbar.add_child(ui.button("REFRESH", _refresh_directory, UIThemeLegacy.FONT_MD))
	box.add_child(toolbar)
	if not _wide_layout:
		var mode_row := HBoxContainer.new()
		mode_row.add_child(_mode_button)
		mode_row.add_child(_favorites_button)
		box.add_child(mode_row)
	_search_edit.text_changed.connect(func(_text: String) -> void: _fill_server_list())
	_search_edit.text_submitted.connect(func(value: String) -> void: _join_search_query(value))

	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, clampf(loader.get_viewport().get_visible_rect().size.y - 400.0, 120.0, 340.0))
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box.add_child(scroll)
	_server_list = VBoxContainer.new()
	_server_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_server_list.add_theme_constant_override("separation", 1)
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
	if _directory_edit.text != "":
		_refresh_directory(false)


func _fill_server_list() -> void:
	if _server_list == null or not is_instance_valid(_server_list):
		return
	for child in _server_list.get_children():
		child.queue_free()
	var query: String = _search_edit.text.strip_edges().to_lower() if _search_edit != null else ""
	var loaded := ServerFavorites.read()
	var favorites: Array = loaded.get("items", [])
	if not loaded["ok"]:
		_server_list.add_child(hood.ui.text(_t("Could not read favorites. Check your local files."), true))
		if _favorites_only:
			return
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
		var id = public_row.get("id")
		var identity := ServerFavorites.identity(_listed_directory_base, id) if id is String else {}
		var is_favorite := ServerFavorites.contains(favorites, identity)
		if _favorites_only and not is_favorite:
			continue
		var server_mode := ServerDirectory.mode(public_row.get("mode"))
		if _selected_mode != "" and server_mode != _selected_mode:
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
		if server_mode != "":
			public_tags.append(ServerDirectory.mode_label(server_mode))
		if game_version != "":
			public_tags.append("HOOD " + game_version)
		if mod_version != "":
			public_tags.append("v" + mod_version)
		var public_endpoint := _endpoint(public_address, public_port)
		var public_subtitle := public_motd
		if public_subtitle != "":
			public_subtitle += "  |  "
		public_subtitle += public_endpoint
		var player_text := "%d/%d" % [public_players, public_max]
		_add_server_card(public_title, public_subtitle, public_tags, player_text, public_motd,
			_join_public.bind(public_address, public_port, String(public_row.get("id", "")),
				public_row.get("shared_mods", false) == true, _listed_directory_base,
				public_row.get("mod_requirements")), -1,
			_toggle_favorite.bind(_listed_directory_base, id) if not identity.is_empty() else Callable(), is_favorite)
		public_count += 1
	if public_count == 0:
		var public_empty := "No favorite servers currently listed." if _favorites_only else "No public servers found."
		if not _favorites_only and _read_directory_url() == "" and query == "":
			public_empty = "Set a directory URL, then press REFRESH."
		_server_list.add_child(hood.ui.text(_t(public_empty), true))

	if _favorites_only:
		return
	_server_list.add_child(hood.ui.rule())
	_server_list.add_child(hood.ui.text_label("Saved servers", UIThemeLegacy.FONT_MD, UIThemeLegacy.ACCENT))
	var saved_rows := servers()
	var saved_count := 0
	for i in saved_rows.size():
		if _selected_mode != "":
			continue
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
		_server_list.add_child(hood.ui.text(_t("Saved servers have no mode.") if _selected_mode != "" else _t("No saved servers."), true))


func _add_server_card(title: String, subtitle: String, tags: PackedStringArray, player_text: String,
		tooltip: String, join_action: Callable, remove_index: int = -1,
		favorite_action: Callable = Callable(), is_favorite := false) -> void:
	var card := PanelContainer.new()
	var card_style := StyleBoxFlat.new()
	card_style.bg_color = Color(0.055, 0.065, 0.055, 0.96)
	card_style.border_color = Color(0.23, 0.25, 0.19, 1.0)
	card_style.border_width_bottom = 1
	card_style.content_margin_left = 8
	card_style.content_margin_right = 8
	card_style.content_margin_top = 5
	card_style.content_margin_bottom = 5
	card.add_theme_stylebox_override("panel", card_style)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	card.add_child(row)

	var emblem := PanelContainer.new()
	emblem.custom_minimum_size = Vector2(32, 32)
	emblem.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var emblem_style := StyleBoxFlat.new()
	emblem_style.bg_color = Color(0.16, 0.17, 0.12, 1.0)
	emblem_style.border_color = Color(0.35, 0.32, 0.20, 1.0)
	emblem_style.set_border_width_all(1)
	emblem.add_theme_stylebox_override("panel", emblem_style)
	var emblem_label := Label.new()
	emblem_label.text = "H" if title.is_empty() else title.substr(0, 1).to_upper()
	emblem_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	emblem_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	emblem_label.add_theme_font_override("font", UIThemeLegacy.font_title())
	emblem_label.add_theme_font_size_override("font_size", 16)
	emblem_label.add_theme_color_override("font_color", UIThemeLegacy.ACCENT)
	emblem.add_child(emblem_label)
	row.add_child(emblem)

	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	info.add_theme_constant_override("separation", 0)
	var title_label := Label.new()
	title_label.text = title
	title_label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	title_label.clip_text = true
	title_label.add_theme_font_override("font", UIThemeLegacy.font_title())
	title_label.add_theme_font_size_override("font_size", UIThemeLegacy.FONT_MD)
	title_label.add_theme_color_override("font_color", UIThemeLegacy.TEXT)
	var subtitle_label := Label.new()
	subtitle_label.text = subtitle
	subtitle_label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	subtitle_label.clip_text = true
	subtitle_label.add_theme_font_size_override("font_size", 13)
	subtitle_label.add_theme_color_override("font_color", UIThemeLegacy.TEXT_DIM)
	info.add_child(title_label)
	info.add_child(subtitle_label)
	row.add_child(info)

	var tag_row := HBoxContainer.new()
	tag_row.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	tag_row.add_theme_constant_override("separation", 4)
	for tag in tags:
		tag_row.add_child(_tag_chip(tag))
	if _wide_layout:
		row.add_child(tag_row)
	else:
		info.add_child(tag_row)
	if player_text != "":
		var count_label := Label.new()
		count_label.text = player_text
		count_label.tooltip_text = _t("Players: %d/%d") % [int(player_text.get_slice("/", 0)), int(player_text.get_slice("/", 1))]
		count_label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		count_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		count_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		count_label.add_theme_font_size_override("font_size", 14)
		count_label.add_theme_color_override("font_color", UIThemeLegacy.ACCENT)
		row.add_child(count_label)
	if favorite_action.is_valid():
		var favorite_button: Button = hood.ui.button("FAV *" if is_favorite else "FAV", favorite_action, UIThemeLegacy.FONT_MD)
		favorite_button.tooltip_text = _t("Remove favorite") if is_favorite else _t("Add favorite")
		row.add_child(favorite_button)
	if remove_index >= 0:
		row.add_child(hood.ui.button("REMOVE", _remove_saved.bind(remove_index), UIThemeLegacy.FONT_MD))
	row.add_child(hood.ui.button("JOIN", join_action, UIThemeLegacy.FONT_MD))
	card.tooltip_text = subtitle if tooltip == "" else tooltip + "  |  " + subtitle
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
	var translated := _t(value)
	label.text = translated if translated.length() <= 14 else translated.substr(0, 13) + "…"
	chip.tooltip_text = translated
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


func _toggle_favorites_only() -> void:
	_favorites_only = not _favorites_only
	_favorites_button.text = _t("FAVORITES") + (" *" if _favorites_only else "")
	_favorites_button.tooltip_text = _t("Show all servers") if _favorites_only else _t("Show only favorite servers")
	_fill_server_list()


func _toggle_favorite(base: String, id: String) -> void:
	var result := ServerFavorites.toggle(base, id)
	if not result["ok"]:
		_say(_t("Could not save favorites. Check your local files."), true)
		return
	_fill_server_list()


func _cycle_mode() -> void:
	var modes: Array = [""] + ServerDirectory.MODES
	var index := (modes.find(_selected_mode) + 1) % modes.size()
	_selected_mode = modes[index]
	var name := _t("ALL") if _selected_mode == "" else _t(ServerDirectory.mode_label(_selected_mode))
	_mode_button.text = _t("MODE") + ": " + name
	_fill_server_list()


func _toggle_sort() -> void:
	_sort_by_players = not _sort_by_players
	_sort_button.text = _t("SORT") + (" *" if _sort_by_players else "")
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


func _refresh_directory(remember := true) -> void:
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
	if remember:
		_save_directory_url(base)
	if _http_busy:
		_say(_t("Loading public servers..."), false)
		return
	_http_busy = true
	_directory_request_base = base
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
	_listed_directory_base = _directory_request_base
	# Old HOOD-only directories do not send game_id.
	_public_servers = rows.filter(func(row) -> bool:
		if not row is Dictionary:
			return false
		var game_id = row.get("game_id", ServerDirectory.GAME_ID)
		return game_id is String and game_id == ServerDirectory.GAME_ID)
	_fill_server_list()
	_say(_t("Servers found: %d") % _public_servers.size(), false)


func _read_directory_url() -> String:
	if not FileAccess.file_exists(DIRECTORY_FILE):
		return ServerDirectory.default_url()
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

func _join_public(address: String, port: int, id: String, has_downloads: bool, base: String, requirements = null) -> void:
	if _join_pending:
		return
	if not has_downloads:
		_join(address, port)
		return
	_join_pending = true
	var dialog := ConfirmationDialog.new()
	dialog.name = "HoodServerModDownload"
	dialog.title = _t("Download server mods?")
	dialog.dialog_text = _t("Download the server mods? Downloaded files are not installed yet.")
	if OS.get_name() == "Windows" and not SandboxLaunch.is_guest():
		dialog.dialog_text = _t("Download server mods? If needed, HOOD will open Windows Sandbox with networking. Continue only if you trust this server.")
	dialog.ok_button_text = _t("Download")
	dialog.cancel_button_text = _t("Cancel")
	loader.add_child(dialog)
	dialog.canceled.connect(func() -> void:
		_join_pending = false
		dialog.queue_free(), CONNECT_ONE_SHOT)
	dialog.confirmed.connect(func() -> void:
		dialog.queue_free()
		_download_and_join(address, port, id, base, requirements), CONNECT_ONE_SHOT)
	dialog.popup_centered()


func _download_and_join(address: String, port: int, id: String, base: String, requirements = null) -> void:
	_say(_t("Downloading shared server mods…"), false)
	var result: Dictionary = await _downloads.prepare(base, id)
	if not result["ok"]:
		_join_pending = false
		loader.log_error("server mod preparation failed: " + str(result["error"]))
		_say(_t(result["error"]), true)
		return
	if int(result["count"]) > 0:
		loader.log_info("Verified shared server archives: " + ProjectSettings.globalize_path(result["folder"]))
	var problem := _requirements_problem(requirements, int(result["count"]))
	if problem == DIFFERENT_MODS and int(result["count"]) > 0 and OS.get_name() == "Windows" and not SandboxLaunch.is_guest():
		if not _valid_isolated_endpoint(address, port):
			_join_pending = false
			_say(_t("Use a server address reachable from Windows Sandbox. Loopback addresses stay inside the Sandbox."), true)
			return
		_say(_t("Starting Windows Sandbox…"), false)
		var launched := await SandboxLaunch.launch(loader.game_dir, result["instance"], {
			"server_id": id, "address": address, "port": port, "requirements": requirements,
		}, loader.get_tree())
		_join_pending = false
		if launched["ok"]:
			# Close the original client only after the helper requests Sandbox startup.
			loader.get_tree().quit()
		else:
			loader.log_info("Windows Sandbox launch failed: " + str(launched.get("details", "")))
			_say(_t(launched["message"]), true)
		return
	_join_pending = false
	if problem != "":
		_say(_t(problem), true)
		return
	_join(address, port)


func _on_isolated_menu(menu: Node) -> void:
	if menu is CanvasItem and not menu.is_visible_in_tree():
		if not menu.visibility_changed.is_connected(_on_isolated_visibility.bind(menu)):
			menu.visibility_changed.connect(_on_isolated_visibility.bind(menu))
		return
	_on_isolated_visibility.call_deferred(menu)


func _on_isolated_visibility(menu: Node) -> void:
	if not is_instance_valid(menu) or (menu is CanvasItem and not menu.is_visible_in_tree()):
		return
	var destination := _isolated_destination
	_isolated_destination = {}
	if destination.is_empty():
		return
	var problem := _join_isolated(destination)
	if problem != "":
		hood.ui.toast(_t(problem), 2, 8.0)


# A guest must have actually loaded the server's required mods before joining.
func _join_isolated(destination: Dictionary) -> String:
	var address = destination.get("address")
	var port = destination.get("port")
	if not address is String or not (port is int or port is float) or port < 1 or port > 65535 or port != int(port):
		return "Invalid isolated server destination."
	if not _valid_isolated_endpoint(address, int(port)):
		return "Invalid isolated server destination."
	var problem := _requirements_problem(destination.get("requirements"))
	if problem != "":
		return problem
	if not _join(address, int(port)):
		return "The isolated client could not connect. Open SERVERS to try again."
	return ""


static func _valid_isolated_endpoint(address: String, port: int) -> bool:
	return port >= 1 and port <= 65535 and address.is_valid_ip_address() \
		and not address.begins_with("127.") and address != "::1" and not address.contains("%")


func _requirements_problem(requirements: Variant, archive_count := 1) -> String:
	if not requirements is Dictionary or requirements.get("protocol") != 1 or not requirements.get("mods") is Dictionary:
		return UNKNOWN_MODS
	var remote: Dictionary = requirements["mods"]
	if remote.size() > 64 or loader.net == null:
		return UNKNOWN_MODS
	var required_count := 0
	var hash_pattern := RegEx.create_from_string("^[a-f0-9]{16}$")
	for id in remote:
		var row = remote[id]
		if not id is String or id.is_empty() or id.length() > 64 or not row is Dictionary \
				or not row.get("version") is String or not row.get("hash") is String or not row.get("mp") is String:
			return UNKNOWN_MODS
		if row["mp"] != "local":
			required_count += 1
			if hash_pattern.search(row["hash"]) == null:
				return UNKNOWN_MODS
	if required_count == 0 and archive_count > 0:
		return UNKNOWN_MODS
	var difference := NetSync.diff({"mods": remote}, loader.net.my_info())
	if not NetSync.diff_is_empty(difference):
		return DIFFERENT_MODS
	return ""


func _join(address: String, port: int) -> bool:
	if _join_pending:
		return false
	address = address.strip_edges()
	if address == "":
		_say(_t("Enter an address first."), true)
		return false
	var who := String(GameConfig.player_name).strip_edges()
	if who == "":
		who = "Tenant"
	_say(_t("Connecting to %s...") % _endpoint(address, port), false)
	if not Net.join_game(address, port, who):
		_say(_t("Could not connect: %s") % Net.last_error, true)
		return false
	return true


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
