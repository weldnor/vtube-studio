class_name AddNodeMenu
extends PopupPanel
## The list of node types by category, with a search field.

signal type_chosen(type: String)

var _search := LineEdit.new()
var _list := ItemList.new()
var _nothing := AppTheme.label("No matching nodes. Try another word.")
var _can_add: Callable


func _init() -> void:
	var box := VBoxContainer.new()
	add_child(box)
	box.add_theme_constant_override("separation", 8)
	box.add_child(AppTheme.label("Find a node", 13, 400, AppTheme.TEXT_DIM))
	_search.placeholder_text = "For example, blur"
	_search.custom_minimum_size.y = 40
	_search.text_changed.connect(func(_text: String) -> void: _fill())
	_search.text_submitted.connect(func(_text: String) -> void: _choose_selected())
	_search.gui_input.connect(_on_search_input)
	box.add_child(_search)
	_list.custom_minimum_size = Vector2(280, 0)
	_list.auto_height = true
	_list.item_clicked.connect(
		func(index: int, _at: Vector2, button: int) -> void:
			if button == MOUSE_BUTTON_LEFT:
				_choose(index)
	)
	box.add_child(_list)
	box.add_child(_nothing)


## `can_add` tells whether the project may have one more node of a type.
func open(at: Vector2i, can_add: Callable) -> void:
	_can_add = can_add
	_search.clear()
	_fill()
	popup(Rect2i(at, Vector2i.ZERO))
	_search.grab_focus()
	_search.edit()


## Types that can be chosen now, in the order of the list.
func available_types() -> PackedStringArray:
	var result: PackedStringArray = []
	for i in _list.item_count:
		if _list.is_item_selectable(i):
			result.append(_list.get_item_metadata(i))
	return result


func _fill() -> void:
	_list.clear()
	var category := ""
	for type in NodeRegistry.search(_search.text):
		var spec: Dictionary = NodeRegistry.TYPES[type]
		if spec["category"] != category:
			category = spec["category"]
			var header := _list.add_item(category, null, false)
			_list.set_item_custom_fg_color(header, AppTheme.TEXT_DIM)
		var index := _list.add_item(
				NodeRegistry.title(type), AppTheme.swatch(spec["category"])
			)
		_list.set_item_metadata(index, type)
		if not _can_add.call(type):
			_list.set_item_selectable(index, false)
			_list.set_item_disabled(index, true)
			_list.set_item_tooltip(index, "The project already has this node")
	_list.visible = _list.item_count > 0
	_nothing.visible = not _list.visible
	_move_selection(1)
	size = Vector2i.ZERO  # shrink to the content


func _on_search_input(event: InputEvent) -> void:
	for action: String in ["ui_down", "ui_up"]:
		if event.is_action_pressed(action, true):
			_move_selection(1 if action == "ui_down" else -1)
			_search.accept_event()


func _move_selection(step: int) -> void:
	var selected := _list.get_selected_items()
	var index := selected[0] + step if not selected.is_empty() else 0
	while index >= 0 and index < _list.item_count:
		if _list.is_item_selectable(index):
			_list.select(index)
			_list.ensure_current_is_visible()
			return
		index += step


func _choose_selected() -> void:
	var selected := _list.get_selected_items()
	if not selected.is_empty():
		_choose(selected[0])


func _choose(index: int) -> void:
	if not _list.is_item_selectable(index):
		return
	hide()
	type_chosen.emit(_list.get_item_metadata(index))
