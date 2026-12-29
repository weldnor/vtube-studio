class_name AddNodeMenu
extends PopupPanel
## The list of node types with a search field and a tab for every category.

signal type_chosen(type: String)

## The tab with the nodes of all categories.
const ALL := ""
const LIST_SIZE := Vector2(280, 360)

var _search := LineEdit.new()
var _list := ItemList.new()
var _nothing := AppTheme.label("No matching nodes. Try another word.")
var _can_add: Callable
var _tabs: Dictionary[String, Button] = {}  # by category, in the order of the menu
var _tab := ALL


func _init() -> void:
	var box := VBoxContainer.new()
	add_child(box)
	box.add_theme_constant_override("separation", 8)
	box.add_child(AppTheme.label("Find a node", 13, 400, AppTheme.TEXT_DIM))
	_search.placeholder_text = "For example, blur"
	_search.custom_minimum_size.y = 40
	_search.text_changed.connect(func(_text: String) -> void: show_tab(ALL))
	_search.text_submitted.connect(func(_text: String) -> void: _choose_selected())
	_search.gui_input.connect(_on_search_input)
	box.add_child(_search)
	_list.custom_minimum_size = LIST_SIZE
	_list.focus_mode = Control.FOCUS_NONE  # the keyboard stays in the search field
	_list.item_clicked.connect(
		func(index: int, _at: Vector2, button: int) -> void:
			if button == MOUSE_BUTTON_LEFT:
				_choose(index)
	)
	var columns := HBoxContainer.new()
	columns.add_theme_constant_override("separation", 10)
	box.add_child(columns)
	var tabs := VBoxContainer.new()
	tabs.add_theme_constant_override("separation", 2)
	columns.add_child(tabs)
	_add_tab(tabs, ALL)
	for type: String in NodeRegistry.TYPES:
		if not _tabs.has(NodeRegistry.TYPES[type]["category"]):
			_add_tab(tabs, NodeRegistry.TYPES[type]["category"])
	# The list and the message take the same place, so the menu keeps its size.
	var content := MarginContainer.new()
	content.custom_minimum_size = LIST_SIZE
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_nothing.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	content.add_child(_list)
	content.add_child(_nothing)
	columns.add_child(content)


## `can_add` tells whether the project may have one more node of a type.
func open(at: Vector2i, can_add: Callable) -> void:
	_can_add = can_add
	_search.clear()
	show_tab(ALL)
	popup(Rect2i(at, Vector2i.ZERO))
	_search.grab_focus()
	_search.edit()


## Shows the found nodes of one category, or of every category for `ALL`.
func show_tab(category: String) -> void:
	_tab = category
	_fill()


## Types that can be chosen now, in the order of the list.
func available_types() -> PackedStringArray:
	var result: PackedStringArray = []
	for i in _list.item_count:
		if _list.is_item_selectable(i):
			result.append(_list.get_item_metadata(i))
	return result


func _add_tab(parent: Control, category: String) -> void:
	var button := Button.new()
	button.text = "All" if category == ALL else category
	if category != ALL:
		button.icon = AppTheme.swatch(category)
	button.theme_type_variation = "RowButton"
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.toggle_mode = true
	button.focus_mode = Control.FOCUS_NONE
	button.pressed.connect(show_tab.bind(category))
	parent.add_child(button)
	_tabs[category] = button


func _fill() -> void:
	_list.clear()
	_list.get_v_scroll_bar().value = 0
	for tab in _tabs:
		_tabs[tab].set_pressed_no_signal(tab == _tab)
		_tabs[tab].disabled = tab != ALL
	var category := ""
	for type in NodeRegistry.search(_search.text):
		var spec: Dictionary = NodeRegistry.TYPES[type]
		_tabs[spec["category"]].disabled = false
		if _tab != ALL and spec["category"] != _tab:
			continue
		if _tab == ALL and spec["category"] != category:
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


func _on_search_input(event: InputEvent) -> void:
	for action: String in ["ui_down", "ui_up"]:
		if event.is_action_pressed(action, true):
			_move_selection(1 if action == "ui_down" else -1)
			_search.accept_event()
	for action: String in ["ui_focus_next", "ui_focus_prev"]:
		if event.is_action_pressed(action, true, true):
			_move_tab(1 if action == "ui_focus_next" else -1)
			_search.accept_event()


## Goes to the next tab that has something to show, around the end too.
func _move_tab(step: int) -> void:
	var names := _tabs.keys()
	var index := names.find(_tab)
	for i in names.size():
		index = posmod(index + step, names.size())
		if not _tabs[names[index]].disabled:
			show_tab(names[index])
			return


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
