extends Node
## Dedicated server administration: groups, commands and the in-game admin panel (F9).
##
## Groups (saved by player ACCOUNT on the server, user://hood_mods/server_groups.json; a new name keeps the group):
##   setgroup <player | #id | account> admin|mod|none
##   admin = everything; mod = players only (kick, heal, announce).
## Commands come from the server's console window (type and Enter), the local web panel (hood_server.commands next
## to server.exe) and the F9 panel of a player in the admin/mod group. All run here, on the server, and every one
## is checked again against the sender's group. The web panel reads hood_server.status.json (written every 2 s).
##
## Mods without restarting: every 3 s the server looks at its mods folder. A new mod starts, a removed one stops, a
## changed one restarts (once the copy has finished: the same picture twice in a row). Then every player online gets
## the new list and downloads / loads / stops the same mods without restarting either (mod_download.gd).

const GROUPS_FILE := "user://hood_mods/server_groups.json"
const GROUPS := ["admin", "mod"]
const MOD_COMMANDS := ["help", "players", "kick", "heal", "announce"]
const KEY := KEY_F9
const HELP := """Commands (player = name, #id or account; use "quotes" for names with spaces):
  players | status | mods | groups | help
  setgroup <player> admin|mod|none     who may open the F9 admin panel
  kick <player> | heal <player> | announce <text>
  money <player> <amount> | give <player> <item id> [count] | car <player> <vehicle id>
  items [filter] | cars                lists for give / car (mods included)
  restart <mod> | stop <mod> | start <mod> | refresh (look for new mods)
  time <hour 0-24> | save | shutdown"""

var loader
var server            # server_mode.gd
var _groups := {}     # account -> {"group": "admin", "name": "last known name"}
var _cmd_path := ""
var _status_path := ""
var _poll := 0.0
var _status_in := 0.0
var _started := 0
var _stdin: Thread
var _stdin_mutex := Mutex.new()
var _stdin_lines: Array = []
var _mods_seen := {}       # top-level entry of mods/ -> signature, as last applied
var _mods_last := {}       # the previous look (a change is applied when two looks in a row agree)
var _mods_in := 3.0
var _mods_looked := false  # an empty folder is a real first picture too

# player side (F9 panel)
var _ui: CanvasLayer
var _root: Control
var _out: Label
var _who: ItemList
var _items: ItemList
var _cars: ItemList
var _search: LineEdit
var _count: SpinBox
var _money: LineEdit
var _announce: LineEdit
var _cmd: LineEdit
var _hour: HSlider
var _my_group := ""
var _was_cinematic := false
var _admin_only: Array[Control] = []
var _tabs: TabContainer
var _built_locale := ""


func _init(core, server_mode) -> void:
	loader = core
	server = server_mode
	name = "HoodServerAdmin"
	process_mode = Node.PROCESS_MODE_ALWAYS


func _ready() -> void:
	if server.launch_requested():
		_groups = loader._read_json(GROUPS_FILE, {})
		_cmd_path = server._server_files_dir.path_join("hood_server.commands")
		_status_path = server._server_files_dir.path_join("hood_server.status.json")
		DirAccess.remove_absolute(_cmd_path)   # commands left from before this start are not run
		_started = Time.get_ticks_msec()
		_start_stdin()
	elif DisplayServer.get_name() != "headless":
		_build_ui()


# ================================================================================================ server side

func _active() -> bool:
	return server._active and Net.is_server()


func _process(delta: float) -> void:
	if not _active():
		return
	_cheats_off()
	_stdin_mutex.lock()
	var typed := _stdin_lines
	_stdin_lines = []
	_stdin_mutex.unlock()
	for line in typed:
		_print_out(run(String(line)))
	_poll -= delta
	if _poll <= 0.0:
		_poll = 0.5
		_take_web_commands()
	_status_in -= delta
	if _status_in <= 0.0:
		_status_in = 2.0
		_write_status()
	_mods_in -= delta
	if _mods_in <= 0.0 and loader.console != null:
		_mods_in = 3.0
		_watch_mods()


# ------------------------------------------------------------------------------------------------ mods folder

func _mods_root() -> String:
	return String(loader.game_dir).path_join("mods")


func _scan_mods() -> Dictionary:
	var out := {}
	var root := _mods_root()
	var d := DirAccess.open(root)
	if d == null:
		return out
	for sub in d.get_directories():
		if not sub.begins_with("."):
			out[sub] = loader.console._signature(root.path_join(sub))
	for f in d.get_files():
		if f.get_extension().to_lower() in ["zip", "pck"]:
			out[f] = FileAccess.get_modified_time(root.path_join(f))
	return out


func _watch_mods() -> void:
	var now := _scan_mods()
	if not _mods_looked:
		_mods_looked = true
		_mods_seen = now   # first look: what the server started with
		_mods_last = now
		return
	var same_as_last := now == _mods_last
	_mods_last = now
	if now == _mods_seen or not same_as_last:
		return   # nothing new, or still being copied
	var old := _mods_seen
	_mods_seen = now
	var report := PackedStringArray()
	var root := _mods_root()
	for k in old:
		if not now.has(k):
			for m in loader.mods.duplicate():
				if String(m.get("_source", "")) == root.path_join(k):
					loader.console.stop_mod(m["id"])
					loader.mods.erase(m)
					_forget_files(m["id"])
					report.append("%s removed: stopped" % m["id"])
	for k in now:
		if old.has(k) and old[k] != now[k]:
			for m in loader.mods:
				if String(m.get("_source", "")) == root.path_join(k) and m.get("_state") == "loaded":
					_forget_files(m["id"])
					var why: String = loader._needs_restart(m, true, true)
					report.append(("%s changed: restart the server to apply it (%s)" % [m["id"], why]) if why != ""
						else ("%s updated: %s" % [m["id"], loader.console.reload_mod(m["id"])]))
	if now.keys().any(func(k): return not old.has(k)):
		for id in loader.refresh_mods():
			var m: Dictionary = loader.mods.filter(func(x): return x["id"] == id)[0]
			if not bool(m.get("enabled", true)):
				report.append("%s added (off in its mod.json: start %s)" % [id, id])
				continue
			var why: String = loader._needs_restart(m, true, true)
			report.append(("%s added: restart the server to run it (%s)" % [id, why]) if why != ""
				else ("%s added: %s" % [id, loader.console.reload_mod(id)]))
	for r in report:
		_console("mods folder: " + r)
	if not report.is_empty():
		_broadcast_mods()


## Players online get the server's new mod list (they download / load / stop what changed, no restart).
func _broadcast_mods() -> void:
	if loader.net != null and Net.is_server():
		loader.net.broadcast("loader", "mods_changed", loader.net.my_info())


func _forget_files(id: String) -> void:
	if loader.downloads != null:
		loader.downloads._manifests.erase(id)   # the files players download are listed again


## The game's own cheat menu answers any player when the build is a debug one (the server's is): off here, so
## money, items and cars only come from this panel.
func _cheats_off() -> void:
	var dev := _dev_tools()
	if dev != null and bool(dev.get("cheats_enabled")):
		dev.set("cheats_enabled", false)
		_console("the game's cheat menu is off on this server (players can't give themselves money or items)")


func _dev_tools() -> Node:
	for n in get_tree().root.get_children():
		var s: Script = n.get_script()
		if s != null and s.resource_path.ends_with("autoload/dev_tools.gd"):
			return n
	return null


func _console(text: String) -> void:
	print("%s [Admin] %s" % [Time.get_time_string_from_system(), text])


func _print_out(text: String) -> void:
	for l in text.split("\n"):
		_console(l)


func _start_stdin() -> void:
	if OS.has_method("get_stdin_type"):
		var t := int(OS.call("get_stdin_type"))
		if t != OS.STD_HANDLE_CONSOLE and t != OS.STD_HANDLE_PIPE:
			return
	_stdin = Thread.new()
	_stdin.start(func() -> void:
		while true:
			var line := OS.read_string_from_stdin(1024).strip_edges()
			if line == "":
				OS.delay_msec(100)
				continue
			_stdin_mutex.lock()
			_stdin_lines.append(line)
			_stdin_mutex.unlock())


func _take_web_commands() -> void:
	if not FileAccess.file_exists(_cmd_path):
		return
	var work := _cmd_path + ".work"
	if DirAccess.rename_absolute(_cmd_path, work) != OK:
		return
	var text := FileAccess.get_file_as_string(work)
	DirAccess.remove_absolute(work)
	for line in text.split("\n"):
		if line.strip_edges() != "":
			_console("(web panel) > " + line.strip_edges())
			_print_out(run(line.strip_edges()))


func _write_status() -> void:
	var players := []
	for id in _peer_ids():
		players.append({"id": id, "name": Net.peer_name(id), "group": group_of(id), "account": _account(id),
			"ping": int((Net.peers.get(id, {}) as Dictionary).get("ping", 0))})
	var mods := []
	for m in loader.mods:
		mods.append({"id": m["id"], "name": m.get("name", m["id"]), "version": m.get("version", "?"),
			"state": m.get("_state", "?"), "workshop": m.has("_workshop")})
	var st := {"name": server._server_name, "port": server._port, "max_players": server._max_players,
		"players": players, "mods": mods, "loader": loader.display_version(),
		"uptime": int((Time.get_ticks_msec() - _started) / 1000), "fps": Engine.get_frames_per_second(),
		"memory_mb": int(OS.get_static_memory_usage() / 1048576), "time_of_day": GameState.time_of_day,
		"groups": _groups, "updated": Time.get_unix_time_from_system()}
	var f := FileAccess.open(_status_path + ".tmp", FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify(st))
	f.close()
	DirAccess.rename_absolute(_status_path + ".tmp", _status_path)


# ------------------------------------------------------------------------------------------------ groups

func _peer_ids() -> Array:
	var ids := []
	for k in Net.peers.keys():
		var id := int(k)
		if id > NetUtil.SERVER_ID and bool((Net.peers[k] as Dictionary).get("ready", false)):
			ids.append(id)
	ids.sort()
	return ids


func _account(peer: int) -> String:
	return String((Net.peers.get(peer, {}) as Dictionary).get("account_id", ""))


func group_of(peer: int) -> String:
	var acc := _account(peer)
	if acc == "" or acc.begins_with("local:"):
		return ""
	return String((_groups.get(acc, {}) as Dictionary).get("group", ""))


## A player by #id, id, exact name, account, or the start of a name when only one player matches.
func _find(who: String) -> int:
	var key := who.strip_edges().trim_prefix("#")
	if key.is_valid_int() and int(key) in _peer_ids():
		return int(key)
	var starts := []
	for id in _peer_ids():
		var nm := Net.peer_name(id)
		if nm.to_lower() == key.to_lower() or _account(id) == key:
			return id
		if nm.to_lower().begins_with(key.to_lower()):
			starts.append(id)
	return starts[0] if starts.size() == 1 else 0


func _set_group(who: String, group: String) -> String:
	group = group.to_lower()
	if not (group in GROUPS or group == "none"):
		return "group must be admin, mod or none"
	var acc := ""
	var shown := who
	var peer := _find(who)
	if peer != 0:
		acc = _account(peer)
		shown = Net.peer_name(peer)
	elif who.contains(":"):
		acc = who   # an account id (steam:7656...), also for players who are offline
	if acc == "":
		return "no player '%s' online (use their name while they play, or their account id)" % who
	if acc.begins_with("local:"):
		return "%s has no account id this server can trust (start the game through Steam)" % shown
	if group == "none":
		_groups.erase(acc)
	else:
		_groups[acc] = {"group": group, "name": shown}
	loader._write_text(GROUPS_FILE, JSON.stringify(_groups, "\t"))
	if peer != 0:
		_rpc_panel.rpc_id(peer, group_of(peer), _players_rows())
	return "%s (%s) is now %s" % [shown, acc, group if group != "none" else "a normal player"]


func _players_rows() -> Array:
	var rows := []
	for id in _peer_ids():
		rows.append([id, Net.peer_name(id), group_of(id)])
	return rows


# ------------------------------------------------------------------------------------------------ commands

static func _split(line: String) -> PackedStringArray:
	var out := PackedStringArray()
	var cur := ""
	var quoted := false
	var any := false
	for ch in line:
		if ch == "\"":
			quoted = not quoted
			any = true
		elif ch == " " and not quoted:
			if any or cur != "":
				out.append(cur)
			cur = ""
			any = false
		else:
			cur += ch
	if any or cur != "":
		out.append(cur)
	return out


## Runs one command line. by_peer = the player who sent it from the F9 panel (0 = server console / web panel).
func run(line: String, by_peer := 0) -> String:
	var a := _split(line.strip_edges())
	if a.is_empty():
		return ""
	var c := a[0].to_lower()
	if by_peer != 0:
		var g := group_of(by_peer)
		if g == "" or (g == "mod" and not c in MOD_COMMANDS):
			return "you can't use '%s'" % c
		_console("%s (%s) > %s" % [Net.peer_name(by_peer), g, line])
	var dev := _dev_tools()
	if dev == null and c in ["time", "kick", "heal", "money", "give", "car"]:
		return "the game's tools were not found on this server"
	match c:
		"help":
			return HELP
		"players":
			var rows := PackedStringArray()
			for id in _peer_ids():
				rows.append("#%d  %s  [%s]  %s" % [id, Net.peer_name(id), group_of(id) if group_of(id) != "" else "-", _account(id)])
			return ("%d player(s)\n%s" % [rows.size(), "\n".join(rows)]) if not rows.is_empty() else "no players"
		"status":
			return "%s | %s | %d/%d players | up %d min | %d fps" % [server._server_name, loader.display_version(),
				_peer_ids().size(), server._max_players, (Time.get_ticks_msec() - _started) / 60000, Engine.get_frames_per_second()]
		"groups":
			var rows := PackedStringArray()
			for acc in _groups:
				rows.append("%s  %s  (%s)" % [_groups[acc]["group"], _groups[acc].get("name", "?"), acc])
			return "\n".join(rows) if not rows.is_empty() else "no groups yet: setgroup <player> admin"
		"setgroup":
			return _set_group(a[1], a[2]) if a.size() >= 3 else "setgroup <player> admin|mod|none"
		"mods":
			var rows := PackedStringArray()
			for m in loader.mods:
				rows.append("%s  v%s  [%s]" % [m["id"], m.get("version", "?"), m.get("_state", "?")])
			return "\n".join(rows)
		"restart", "start", "stop":
			if a.size() < 2:
				return "%s <mod id>" % c
			_forget_files(a[1])
			if c == "restart":
				var st: String = loader.console.reload_mod(a[1]) if loader.console != null else "no console"
				_broadcast_mods()
				return "%s: %s" % [a[1], st]
			var why: String = loader.set_mod_enabled(a[1], c == "start", true)
			_broadcast_mods()
			return "%s: %s" % [a[1], ("started" if c == "start" else "stopped") if why == "" else why]
		"refresh":
			var added: PackedStringArray = loader.refresh_mods()
			return ("new mods: %s (start <mod> to run one)" % ", ".join(added)) if not added.is_empty() else "no new mods"
		"save":
			var ok := SaveGame.save_now()
			if ok:
				SaveGame._autosave_acc = 0.0
			return "world saved" if ok else "could not save the world"
		"shutdown":
			return "saving and shutting down" if server._stop_dedicated("admin command") else "could not shut down"
		"time":
			if a.size() < 2 or not a[1].is_valid_float():
				return "time <hour 0-24>"
			dev.call("_execute", &"set_time", [clampf(float(a[1]) / 24.0, 0.0, 0.999)], NetUtil.SERVER_ID)
			return "time set to %s:00" % a[1]
		"announce":
			var text := line.strip_edges().substr(c.length()).strip_edges().replace("\n", " ").substr(0, 180)
			if text == "":
				return "announce <text>"
			_rpc_announce.rpc(text)
			return "announced: " + text
		"items":
			var f := a[1].to_lower() if a.size() > 1 else ""
			var rows := PackedStringArray()
			for id in loader.hood.items.all_ids():
				var it: ItemData = ItemDB.get_item(id)
				if f == "" or String(id).contains(f) or it.display_name.to_lower().contains(f):
					rows.append("%s  (%s)%s" % [id, it.display_name, "  weapon" if it.is_weapon() else ""])
			rows.sort()
			return "%d item(s)\n%s" % [rows.size(), "\n".join(rows.slice(0, 60))]
		"cars":
			var rows := PackedStringArray()
			for r in CarDealerCatalog.ROWS:
				rows.append("%s  (%s)" % [r["id"], r["name"]])
			return "\n".join(rows)
		"kick", "heal", "money", "give", "car":
			if a.size() < 2:
				return HELP
			var p := _find(a[1])
			if p == 0:
				return "no player '%s' online" % a[1]
			var who := Net.peer_name(p)
			match c:
				"kick":
					Net.kick(p)
					return "kicked " + who
				"heal":
					dev.call("_execute", &"heal", [], p)
					dev.call("_execute", &"fill_needs", [], p)
					return "healed " + who
				"money":
					if a.size() < 3 or not a[2].is_valid_int() or int(a[2]) <= 0:
						return "money <player> <amount>"
					dev.call("_execute", &"money", [mini(int(a[2]), 10000000)], p)
					return "gave $%d to %s" % [int(a[2]), who]
				"give":
					if a.size() < 3 or ItemDB.get_item(StringName(a[2])) == null:
						return "no item '%s' (see: items <filter>)" % (a[2] if a.size() > 2 else "")
					var n := clampi(int(a[3]) if a.size() > 3 and a[3].is_valid_int() else 1, 1, 9999)
					dev.call("_execute", &"item", [StringName(a[2]), n], p)
					return "gave %d x %s to %s" % [n, a[2], who]
				"car":
					var scene := ""
					for r in CarDealerCatalog.ROWS:
						if a.size() > 2 and (String(r["id"]) == a[2] or String(r["name"]).to_lower() == a[2].to_lower()):
							scene = String(r["scene"])
					if scene == "":
						return "no vehicle '%s' (see: cars)" % (a[2] if a.size() > 2 else "")
					dev.call("_execute", &"vehicle", [scene], p)
					return "spawned %s next to %s" % [a[2], who]
	return "unknown command '%s' (help)" % c


@rpc("authority", "call_local", "reliable")
func _rpc_announce(text: String) -> void:
	if DisplayServer.get_name() != "headless":
		UIManager.toast(loader.tr_text("Admin: %s") % text, UIManager.ToastKind.INFO, 6.0)


# ------------------------------------------------------------------------------------------------ panel <-> server

@rpc("any_peer", "call_remote", "reliable")
func _rpc_hello() -> void:
	if not _active():
		return
	var p := multiplayer.get_remote_sender_id()
	_rpc_panel.rpc_id(p, group_of(p), _players_rows() if group_of(p) != "" else [])


@rpc("any_peer", "call_remote", "reliable")
func _rpc_cmd(line: String) -> void:
	if not _active():
		return
	var p := multiplayer.get_remote_sender_id()
	var out := run(line.substr(0, 300), p)
	_rpc_reply.rpc_id(p, out, _players_rows() if group_of(p) != "" else [])


@rpc("authority", "call_remote", "reliable")
func _rpc_panel(group: String, players: Array) -> void:
	_my_group = group
	if _root == null or not _root.visible:
		return
	if group == "":
		_close()
		UIManager.toast(loader.tr_text("No admin access on this server. The owner types in the server console: setgroup \"%s\" admin") % Net.local_player_name, UIManager.ToastKind.ERROR, 8.0)
		return
	for c in _admin_only:
		c.visible = group == "admin"
	_tabs.current_tab = 0 if group == "admin" else 2   # a mod only has the Server tab
	_fill_players(players)
	_out.text = loader.tr_text("Group: %s") % group


@rpc("authority", "call_remote", "reliable")
func _rpc_reply(text: String, players: Array) -> void:
	if _out != null:
		_out.text = text
	_fill_players(players)


# ================================================================================================ player side (F9)

func _input(e: InputEvent) -> void:
	if _root == null or not (e is InputEventKey and e.pressed and not e.echo):
		return
	var k := (e as InputEventKey).keycode
	if k == KEY or (k == KEY_ESCAPE and _root.visible):
		var focus := get_viewport().gui_get_focus_owner()
		if not _root.visible and (UIManager.is_chat_composing() or focus is LineEdit or focus is TextEdit):
			return
		if _root.visible:
			_close()
		elif Net.is_online() and not Net.is_server():
			_open()
		get_viewport().set_input_as_handled()


func _open() -> void:
	if TranslationServer.get_locale() != _built_locale:   # the player changed language since: build it again in the new one
		_ui.free()
		_admin_only.clear()
		_build_ui()
	_root.visible = true
	_was_cinematic = UIManager.cinematic
	UIManager.set_cinematic(true)
	_out.text = loader.tr_text("Asking the server…")
	_fill_lists()
	_rpc_hello.rpc_id(NetUtil.SERVER_ID)


func _close() -> void:
	if _root != null and _root.visible:
		_root.visible = false
		UIManager.set_cinematic(_was_cinematic)


func _send(line: String) -> void:
	_out.text = "…"
	_rpc_cmd.rpc_id(NetUtil.SERVER_ID, line)


func _target() -> String:
	var sel := _who.get_selected_items()
	return "#%d" % int(_who.get_item_metadata(sel[0])) if not sel.is_empty() else "#%d" % multiplayer.get_unique_id()


func _fill_players(players: Array) -> void:
	if _who == null:
		return
	var keep := _target()
	_who.clear()
	for r in players:
		var i := _who.add_item("%s%s%s" % [r[1], "  [%s]" % r[2] if String(r[2]) != "" else "",
			"  " + loader.tr_text("(you)") if int(r[0]) == multiplayer.get_unique_id() else ""])
		_who.set_item_metadata(i, int(r[0]))
		if "#%d" % int(r[0]) == keep:
			_who.select(i)


func _fill_lists() -> void:
	_items.clear()
	var f := _search.text.strip_edges().to_lower()
	var ids := Array(loader.hood.items.all_ids())
	ids.sort()
	for id in ids:
		var it: ItemData = ItemDB.get_item(id)
		if it == null or (f != "" and not String(id).contains(f) and not it.display_name.to_lower().contains(f)):
			continue
		var i := _items.add_item("%s%s   %s" % ["[W] " if it.is_weapon() else "", tr(it.display_name), id])
		_items.set_item_metadata(i, String(id))
		if it.icon != null:
			_items.set_item_icon(i, it.icon)
	_cars.clear()
	for r in CarDealerCatalog.ROWS:
		var i := _cars.add_item("%s   (%s)" % [r["name"], r["id"]])
		_cars.set_item_metadata(i, String(r["id"]))


func _build_ui() -> void:
	_built_locale = TranslationServer.get_locale()
	_ui = CanvasLayer.new()
	_ui.layer = 125
	add_child(_ui)
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.visible = false
	_ui.add_child(_root)
	var shade := ColorRect.new()
	shade.color = Color(0, 0, 0, 0.55)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(shade)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(center)
	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(980, 600)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.06, 0.07, 0.07, 0.97)
	sb.border_color = Color(0.91, 0.75, 0.4)
	sb.set_border_width_all(2)
	sb.set_content_margin_all(16)
	card.add_theme_stylebox_override("panel", sb)
	center.add_child(card)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	card.add_child(col)
	var title := Label.new()
	title.text = loader.tr_text("SERVER ADMIN  ·  F9 / Esc to close")
	title.add_theme_font_size_override("font_size", 22)
	title.add_theme_color_override("font_color", Color(0.91, 0.75, 0.4))
	col.add_child(title)
	var row := HBoxContainer.new()
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 14)
	col.add_child(row)
	# players (the target of every action; nobody selected = you)
	var left := VBoxContainer.new()
	left.custom_minimum_size = Vector2(300, 0)
	row.add_child(left)
	left.add_child(_label("PLAYERS (select one; none = you)"))
	_who = ItemList.new()
	_who.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED   # ids and player names stay as they are
	_who.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left.add_child(_who)
	var pb := HBoxContainer.new()
	left.add_child(pb)
	pb.add_child(_button("Heal", func() -> void: _send("heal " + _target())))
	pb.add_child(_button("Kick", func() -> void: _send("kick " + _target())))
	pb.add_child(_button("Refresh", func() -> void: _rpc_hello.rpc_id(NetUtil.SERVER_ID)))
	# tabs
	var tabs := TabContainer.new()
	_tabs = tabs
	tabs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(tabs)
	var give := VBoxContainer.new()
	tabs.add_child(give)
	tabs.set_tab_title(tabs.get_tab_count() - 1, loader.tr_text("Money & items"))   # translated titles may hold characters a node name can't
	_admin_only.append(give)
	var mrow := HBoxContainer.new()
	give.add_child(mrow)
	_money = LineEdit.new()
	_money.text = "1000"
	_money.custom_minimum_size = Vector2(140, 0)
	mrow.add_child(_money)
	mrow.add_child(_button("Give money", func() -> void: _send("money %s %s" % [_target(), _money.text.strip_edges()])))
	_search = LineEdit.new()
	_search.placeholder_text = loader.tr_text("Search items and weapons (mods included)…")
	_search.text_changed.connect(func(_t: String) -> void: _fill_lists())
	give.add_child(_search)
	_items = ItemList.new()
	_items.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED   # ids and player names stay as they are
	_items.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_items.fixed_icon_size = Vector2i(24, 24)
	give.add_child(_items)
	var irow := HBoxContainer.new()
	give.add_child(irow)
	_count = SpinBox.new()
	_count.min_value = 1
	_count.max_value = 9999
	_count.value = 1
	irow.add_child(_count)
	irow.add_child(_button("Give item", func() -> void:
		var sel := _items.get_selected_items()
		if not sel.is_empty():
			_send("give %s %s %d" % [_target(), _items.get_item_metadata(sel[0]), int(_count.value)])))
	var cars := VBoxContainer.new()
	tabs.add_child(cars)
	tabs.set_tab_title(tabs.get_tab_count() - 1, loader.tr_text("Vehicles"))   # translated titles may hold characters a node name can't
	_admin_only.append(cars)
	_cars = ItemList.new()
	_cars.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED   # ids and player names stay as they are
	_cars.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cars.add_child(_cars)
	cars.add_child(_button("Spawn next to the player", func() -> void:
		var sel := _cars.get_selected_items()
		if not sel.is_empty():
			_send("car %s %s" % [_target(), _cars.get_item_metadata(sel[0])])))
	var srv := VBoxContainer.new()
	tabs.add_child(srv)
	tabs.set_tab_title(tabs.get_tab_count() - 1, loader.tr_text("Server"))   # translated titles may hold characters a node name can't
	var arow := HBoxContainer.new()
	srv.add_child(arow)
	_announce = LineEdit.new()
	_announce.placeholder_text = loader.tr_text("Announcement for everyone")
	_announce.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	arow.add_child(_announce)
	arow.add_child(_button("Announce", func() -> void:
		if _announce.text.strip_edges() != "":
			_send("announce " + _announce.text)
			_announce.clear()))
	var trow := HBoxContainer.new()
	srv.add_child(trow)
	_admin_only.append(trow)
	_hour = HSlider.new()
	_hour.min_value = 0
	_hour.max_value = 24
	_hour.step = 1
	_hour.value = 12
	_hour.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	trow.add_child(_hour)
	trow.add_child(_button("Set hour", func() -> void: _send("time %d" % int(_hour.value))))
	var save := _button("Save world", func() -> void: _send("save"))
	srv.add_child(save)
	_admin_only.append(save)
	var crow := HBoxContainer.new()
	srv.add_child(crow)
	_admin_only.append(crow)
	_cmd = LineEdit.new()
	_cmd.placeholder_text = loader.tr_text("Server command (help)")
	_cmd.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_cmd.text_submitted.connect(func(t: String) -> void:
		_send(t)
		_cmd.clear())
	crow.add_child(_cmd)
	crow.add_child(_button("Run", func() -> void:
		_send(_cmd.text)
		_cmd.clear()))
	_out = Label.new()
	_out.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED   # server replies hold player names and item ids
	_out.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_out.custom_minimum_size = Vector2(0, 60)
	_out.add_theme_color_override("font_color", Color(0.6, 0.9, 0.6))
	col.add_child(_out)


func _label(t: String) -> Label:
	var l := Label.new()
	l.text = loader.tr_text(t)
	l.add_theme_color_override("font_color", Color(0.7, 0.75, 0.72))
	return l


func _button(t: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = loader.tr_text(t)
	b.pressed.connect(cb)
	return b
