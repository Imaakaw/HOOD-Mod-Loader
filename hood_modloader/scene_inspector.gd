extends Node
## Read-only scene search for mod authors. Nothing is scanned until explicitly requested.

const MAX_NODES := 20000
const MAX_RESULTS := 200
const NODES_PER_FRAME := 64
const BUDGET_USEC := 2000

var hood
var ui
var _search: LineEdit
var _list: ItemList
var _details: TextEdit
var _status: Label
var _pending: Array[int] = []
var _index := 0
var _query := ""
var _scanned := 0
var _limited := false
var _expand_id := 0
var _expand_index := 0


func _init(api, ui_api) -> void:
	hood = api
	ui = ui_api
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_process(false)


func build(box: VBoxContainer, _window: Node) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	box.add_child(row)
	_search = LineEdit.new()
	_search.placeholder_text = hood.t("Node name, class or path")
	_search.max_length = 100
	_search.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_search.text_submitted.connect(func(_text): start_search())
	row.add_child(_search)
	row.add_child(ui.button("SEARCH", start_search, UIThemeLegacy.FONT_MD))
	_status = ui.text("Enter at least two characters, then search.", true)
	box.add_child(_status)
	_list = ItemList.new()
	_list.custom_minimum_size = Vector2(0, 200)
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.item_selected.connect(_select)
	box.add_child(_list)
	_details = TextEdit.new()
	_details.editable = false
	_details.custom_minimum_size = Vector2(0, 150)
	_details.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_child(_details)


func on_open(_window: Node) -> void:
	if is_instance_valid(_search):
		_search.grab_focus()


func on_close(_window: Node) -> void:
	if is_processing() and is_instance_valid(_status):
		_status.text = hood.t("Search stopped.")
	_cancel()


func _cancel() -> void:
	set_process(false)
	_pending.clear()
	_index = 0
	_expand_id = 0
	_expand_index = 0


func start_search() -> void:
	_cancel()
	if not is_instance_valid(_search) or not is_instance_valid(_list):
		return
	_list.clear()
	_details.clear()
	_query = _search.text.strip_edges().to_lower()
	if _query.length() < 2:
		_status.text = hood.t("Enter at least two characters, then search.")
		return
	_scanned = 0
	_limited = false
	_pending.append(get_tree().root.get_instance_id())
	_status.text = hood.t("Searching...")
	set_process(true)


func _process(_delta: float) -> void:
	if not is_instance_valid(_list) or not is_instance_valid(_status):
		_cancel()
		return
	var end_time := Time.get_ticks_usec() + BUDGET_USEC
	var visited := 0
	while visited < NODES_PER_FRAME and Time.get_ticks_usec() < end_time:
		if _expand_id != 0:
			var parent = instance_from_id(_expand_id)
			if is_instance_valid(parent) and parent is Node and parent.is_inside_tree() and _expand_index < parent.get_child_count():
				if _pending.size() < MAX_NODES:
					_pending.append(parent.get_child(_expand_index).get_instance_id())
					_expand_index += 1
				else:
					_limited = true
					_expand_id = 0
				visited += 1
				continue
			_expand_id = 0
		if _index >= _pending.size():
			_finish_search()
			return
		var node = instance_from_id(_pending[_index])
		_index += 1
		visited += 1
		if not is_instance_valid(node) or not node is Node or not node.is_inside_tree():
			continue
		_scanned += 1
		var path := str(node.get_path())
		var type := node.get_class()
		var script := node.get_script() as Script
		var script_class := str(script.get_global_name()) if script != null else ""
		if path.to_lower().contains(_query) or type.to_lower().contains(_query) or script_class.to_lower().contains(_query):
			_list.add_item("%s  <%s>" % [path, type])
			_list.set_item_metadata(_list.item_count - 1, node.get_instance_id())
			if _list.item_count >= MAX_RESULTS:
				_limited = true
				_finish_search()
				return
		_expand_id = node.get_instance_id()
		_expand_index = 0


func _finish_search() -> void:
	var count := _list.item_count
	_cancel()
	_status.text = hood.t("%d result(s), %d nodes checked.") % [count, _scanned]
	if _limited:
		_status.text += " " + hood.t("Limit reached; refine the search.")


func _select(index: int) -> void:
	if not is_instance_valid(_list) or index < 0 or index >= _list.item_count:
		return
	var node = instance_from_id(int(_list.get_item_metadata(index)))
	if not is_instance_valid(node) or not node is Node or not node.is_inside_tree():
		_details.text = hood.t("Node is no longer available. Search again.")
		return
	var script := node.get_script() as Script
	var lines := PackedStringArray([
		hood.t("Path: %s") % str(node.get_path()),
		hood.t("Class: %s") % node.get_class(),
		hood.t("Script: %s") % (script.resource_path if script != null else "-"),
		hood.t("Children: %s") % str(node.get_child_count()),
		hood.t("Groups: %s") % ", ".join(PackedStringArray(node.get_groups())),
		hood.t("Processing: %s") % str(node.is_processing()),
		hood.t("Physics: %s") % str(node.is_physics_processing()),
	])
	if script != null and script.get_global_name() != &"":
		lines.append(hood.t("Script class: %s") % str(script.get_global_name()))
	if node is Node3D:
		lines.append(hood.t("Position: %s") % str(node.global_position))
	elif node is Node2D:
		lines.append(hood.t("Position: %s") % str(node.global_position))
	_details.text = "\n".join(lines)
