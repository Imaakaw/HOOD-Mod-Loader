extends RefCounted
## hood.phone: the in-game phone (PhoneWindow). Add apps, replace what an existing app does, or edit
## any page after it is built.
##
##   hood.phone.add_app({
##       "id": "mymod_radio", "label": "Radio", "glyph": &"music",       # or "icon": Texture2D
##       "build": func(page: VBoxContainer, ui) -> void:
##           page.add_child(ui.title("RADIO"))
##           page.add_child(ui.button("Play", func(): print("play"))),
##       "on_open": func(page, phone): pass,    # optional
##       "on_close": func(page, phone): pass,   # optional
##       "on_back": func(page, phone) -> bool: return false,  # true = you handled Back
##   }, mod.id)
##   hood.phone.override_app(&"taxi", func(phone): print("my taxi app"))
##   hood.phone.on_built(func(phone, screen_root): phone._bank.add_child(Label.new()))
##   hood.phone.remove_app(&"map")
##   hood.phone.open("mymod_radio")
##
## Built-in app ids: jobs, bank, quests, map, messages, taxi.
## Glyphs (icons drawn by the game): gun bag cash card news person backpack crew friends house garage
## jobs bank quests map messages music truck leaf atm wrench trash taxi car key crosshair lock star
## rank phone contact shop save pizza workbench pistol globe bomb vest shirt gear paint engine pin
## grid couch bed chair table lamp stove gamepad ...

const PAGE_PREFIX := "mod:"

var hood
var apps := {}          # id -> definition
var overrides := {}     # existing app id -> Callable(phone)
var _built_cbs: Array[Callable] = []
var _pages := {}        # phone instance id -> {app id -> page}


func _init(api) -> void:
	hood = api


## The live app list (static var, editable): [{id, label, icon, glyph?}, ...]
func app_list() -> Array[Dictionary]:
	return PhoneWindow.APPS


func add_app(def: Dictionary, mod_id := "") -> bool:
	var id := String(def.get("id", ""))
	if id == "":
		hood.log_error("phone.add_app: needs an id", mod_id)
		return false
	var list := PhoneWindow.APPS
	if list.is_read_only():
		hood.log_error("phone feature unavailable (phone patch failed)", mod_id)
		return false
	def = def.duplicate()
	def["_mod"] = mod_id
	apps[id] = def
	remove_app(StringName(id))
	list.append({"id": StringName(id), "label": String(def.get("label", id)), "icon": null,
		"glyph": StringName(def.get("glyph", &"phone"))})
	hood.log_info("phone app '%s'" % def.get("label", id), mod_id)
	return true


func remove_app(id: StringName) -> void:
	var list := PhoneWindow.APPS
	for i in range(list.size() - 1, -1, -1):
		if StringName(list[i]["id"]) == id:
			list.remove_at(i)


## Pressing the app `id` (built-in or not) calls `callback(phone)` instead of the normal page.
func override_app(id: StringName, callback: Callable) -> void:
	overrides[String(id)] = callback


## callback(phone, screen_root) runs every time a phone screen is built (edit built-in pages here:
## phone._bank, phone._jobs, phone._taxi, phone._messages, phone._menu, phone._apps_box...).
func on_built(callback: Callable) -> void:
	_built_cbs.append(callback)


## Opens the phone on an app page (mod or built-in).
func open(id: String) -> void:
	UIManager._open_phone_page(StringName(id))


## The page Control of a mod app on the current phone (null if not built yet).
func page(app_id: String) -> Control:
	for pages: Dictionary in _pages.values():
		if pages.has(app_id) and is_instance_valid(pages[app_id]):
			return pages[app_id]
	return null


# ------------------------------------------------------------- hooks (called from the patched phone)

func _app_pressed(phone, id: StringName) -> bool:
	var key := String(id)
	if overrides.has(key):
		(overrides[key] as Callable).call(phone)
		return true
	if not apps.has(key):
		return false
	phone._set_page(StringName(PAGE_PREFIX + key))
	var pg := _page_of(phone, key)
	var cb: Callable = apps[key].get("on_open", Callable())
	if cb.is_valid() and pg != null:
		cb.call(pg, phone)
	return true


func _set_page(phone, id: StringName) -> void:
	var pages: Dictionary = _pages.get(phone.get_instance_id(), {})
	for app_id: String in pages:
		var pg: Control = pages[app_id]
		if not is_instance_valid(pg):
			continue
		var show := String(id) == PAGE_PREFIX + app_id
		if pg.visible and not show:
			var cb: Callable = apps.get(app_id, {}).get("on_close", Callable())
			if cb.is_valid():
				cb.call(pg, phone)
		pg.visible = show


func _built(phone, root: Control) -> void:
	var pages := {}
	for app_id: String in apps:
		var def: Dictionary = apps[app_id]
		var pg := VBoxContainer.new()
		pg.name = "ModApp_" + app_id.validate_node_name()
		pg.visible = false
		pg.add_theme_constant_override("separation", 8)
		root.add_child(pg)
		phone._fill_parent(pg)
		pages[app_id] = pg
		var build: Callable = def.get("build", Callable())
		if build.is_valid():
			build.call(pg, PhoneUI.new(phone))
		else:
			pg.add_child(PhoneUI.new(phone).title(String(def.get("label", app_id)).to_upper()))
		if def.get("icon") is Texture2D:
			_put_icon(phone, app_id, def["icon"])
	_pages[phone.get_instance_id()] = pages
	for cb in _built_cbs:
		cb.call(phone, root)


func _back(phone) -> bool:
	var current := String(phone._page)
	if not current.begins_with(PAGE_PREFIX):
		return false
	var app_id := current.substr(PAGE_PREFIX.length())
	var cb: Callable = apps.get(app_id, {}).get("on_back", Callable())
	if cb.is_valid() and bool(cb.call(_page_of(phone, app_id), phone)):
		return true
	phone._show_menu()
	return true


func _page_of(phone, app_id: String) -> Control:
	return _pages.get(phone.get_instance_id(), {}).get(app_id)


func _put_icon(phone, app_id: String, tex: Texture2D) -> void:
	var box: Node = phone._apps_box
	var btn: Node = box.get_node_or_null(NodePath("App_" + app_id)) if box != null else null
	if btn == null:
		return
	var rect := TextureRect.new()
	rect.texture = tex
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.offset_left = 14
	rect.offset_top = 14
	rect.offset_right = -14
	rect.offset_bottom = -14
	btn.add_child(rect)


## Small UI kit that matches the phone's look (wraps PhoneWindow's own helpers).
class PhoneUI:
	var phone

	func _init(p) -> void:
		phone = p

	func title(text: String) -> Control:
		var l: Label = phone._mono_label(HoodModLoader.tr_text(text, false), PhoneWindow.FONT_STATUS, PhoneWindow.DIM)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		return phone._padded(l, 8, 10, 8, 2)

	func label(text: String, size := 18, dim := false) -> Label:
		var l: Label = phone._mono_label(HoodModLoader.tr_text(text, false), size, PhoneWindow.DIM if dim else PhoneWindow.FG)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		return l

	func big(text: String) -> Label:
		var l := label(text, 28)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		return l

	func button(text: String, on_press: Callable) -> Button:
		var b: Button = phone._make_text_button(HoodModLoader.tr_text(text, false))
		b.pressed.connect(on_press)
		return b

	func padded(child: Control, left := 8, top := 4, right := 8, bottom := 4) -> MarginContainer:
		return phone._padded(child, left, top, right, bottom)

	## A scrolling column; add your rows to the returned VBoxContainer.
	func list(parent: Control) -> VBoxContainer:
		var scroll := ScrollContainer.new()
		scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		phone._style_scroll(scroll)
		parent.add_child(scroll)
		var col := VBoxContainer.new()
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		col.add_theme_constant_override("separation", 6)
		scroll.add_child(phone._padded(col, 10, 4, 10, 4))
		return col

	func back_hint() -> Control:
		var hint: Control = phone._padded(phone._back_hint(true), 8, 8, 8, 10)
		hint.size_flags_vertical = Control.SIZE_EXPAND_FILL
		return hint
