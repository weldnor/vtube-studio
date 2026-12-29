class_name CommandPalette
extends PopupPanel
## A search field over the editor. Finds places of the project, and commands when the text begins with ">".

const COMMANDS := ">"
const LIST_SIZE := Vector2(620, 380)
const KEYS_WIDTH := 104
const MARGIN := 24.0  # of the window around the palette

var search := LineEdit.new()
var list := Tree.new()
var nothing := AppTheme.label("", 14, 400, AppTheme.TEXT_DIM)

var _no_icon := AppTheme.icon(12, 12, "")  # keeps the titles in line
var _get_places: Callable
var _get_commands: Callable
var _places: Array[EditorAction] = []
var _commands: Array[EditorAction] = []


## Both return Array[EditorAction]. They are asked every time the palette opens.
func _init(get_places: Callable, get_commands: Callable) -> void:
	_get_places = get_places
	_get_commands = get_commands
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	add_child(box)
	search.placeholder_text = "Go to a scene, an object, a node, an event or a script. Type > for commands"
	search.custom_minimum_size.y = 40
	search.text_changed.connect(func(_text: String) -> void: _fill())
	search.text_submitted.connect(func(_text: String) -> void: _choose(list.get_selected()))
	search.gui_input.connect(_on_search_input)
	box.add_child(search)
	list.columns = 3
	list.hide_root = true
	list.select_mode = Tree.SELECT_ROW
	list.focus_mode = Control.FOCUS_NONE  # the keyboard stays in the search field
	list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	list.set_column_expand_ratio(0, 3)
	list.set_column_clip_content(0, true)
	list.set_column_expand_ratio(1, 2)
	list.set_column_clip_content(1, true)
	list.set_column_expand(2, false)
	list.add_theme_constant_override("item_margin", 0)
	list.add_theme_constant_override("inner_item_margin_left", 6)
	list.add_theme_constant_override("inner_item_margin_right", 6)
	list.item_mouse_selected.connect(
		func(_at: Vector2, button: int) -> void:
			if button == MOUSE_BUTTON_LEFT:
				_choose.call_deferred(list.get_selected())  # not inside of the event of the list
	)
	# The list and the message take the same place, so the palette keeps its size.
	var content := MarginContainer.new()
	content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	nothing.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	content.add_child(list)
	content.add_child(nothing)
	box.add_child(content)
	list.custom_minimum_size = LIST_SIZE


## In the middle of the upper part of `area`, a control of the window.
func open(area: Control, with_commands: bool) -> void:
	_places = _get_places.call()
	_commands = _get_commands.call()
	search.text = COMMANDS if with_commands else ""
	_fill()
	var room := area.size - Vector2(MARGIN, MARGIN) * 2.0
	list.custom_minimum_size = LIST_SIZE.min(Vector2(room.x, room.y - 100.0)).max(Vector2(240, 120))
	var place := Vector2((area.size.x - list.custom_minimum_size.x) / 2.0, MARGIN * 2.0)
	reset_size()
	popup(Rect2i(Vector2i(area.get_screen_transform() * place), Vector2i.ZERO))
	search.grab_focus()
	search.edit()
	search.caret_column = search.text.length()


## What is in the list now, the best first.
func shown() -> Array[EditorAction]:
	var result: Array[EditorAction] = []
	for item in list.get_root().get_children() if list.get_root() != null else []:
		result.append(item.get_metadata(0))
	return result


## Those that fit the text, the best first. The same ones keep their order.
static func find(actions: Array[EditorAction], text: String) -> Array[EditorAction]:
	var found: Array = []
	for i in actions.size():
		var distance := actions[i].distance(text)
		if distance >= 0:
			found.append([distance, i])
	found.sort()
	var result: Array[EditorAction] = []
	for pair: Array in found:
		result.append(actions[pair[1]])
	return result


func _fill() -> void:
	var with_commands := search.text.begins_with(COMMANDS)
	var text := search.text.trim_prefix(COMMANDS)
	list.set_column_custom_minimum_width(2, KEYS_WIDTH if with_commands else 0)
	list.clear()
	var root := list.create_item()
	for action in find(_commands if with_commands else _places, text):
		_add(root, action)
	list.visible = root.get_child_count() > 0
	nothing.visible = not list.visible
	nothing.text = "No matching commands. Try another word." if with_commands else (
		"Nothing in the project has this name. Type > to find a command."
	)
	if list.visible:
		root.get_first_child().select(0)
		list.scroll_to_item(root.get_first_child())


func _add(root: TreeItem, action: EditorAction) -> void:
	var item := list.create_item(root)
	item.set_metadata(0, action)
	item.set_text(0, action.title)
	item.set_text_overrun_behavior(0, TextServer.OVERRUN_TRIM_ELLIPSIS)
	item.set_icon(0, action.icon if action.icon != null else _no_icon)
	item.set_text(1, action.note)
	item.set_text_overrun_behavior(1, TextServer.OVERRUN_TRIM_ELLIPSIS)
	item.set_text(2, "On air" if action.is_live else EditorAction.keys_text(action.keys))
	for column: int in [1, 2]:
		item.set_text_alignment(column, HORIZONTAL_ALIGNMENT_RIGHT)
		item.set_custom_color(column, AppTheme.TEXT_DIM)
	if action.is_live:
		item.set_custom_color(2, AppTheme.LIVE_TEXT)
		item.set_tooltip_text(2, "Changes the picture or the sound of the running outputs at once")


func _on_search_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		search.accept_event()
		hide()
		return
	for step: Array in [["ui_down", 1], ["ui_up", -1], ["ui_page_down", 8], ["ui_page_up", -8]]:
		if event.is_action_pressed(step[0], true):
			_move_selection(step[1])
			search.accept_event()
			return


## One step goes around the ends, a longer one stops there.
func _move_selection(step: int) -> void:
	if not list.visible:
		return
	var items := list.get_root().get_children()
	var index := items.find(list.get_selected()) + step
	index = posmod(index, items.size()) if absi(step) == 1 else clampi(index, 0, items.size() - 1)
	items[index].select(0)
	list.scroll_to_item(items[index])


func _choose(item: TreeItem) -> void:
	if item == null or not list.visible:
		return
	var action: EditorAction = item.get_metadata(0)
	hide()
	# After the focus is back in the window: some commands give it to a field.
	action.run.call_deferred()
