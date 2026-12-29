class_name ScriptField
extends VBoxContainer
## The script of an object or of the scene in the inspector.

const NONE := "None"
const CHOOSE_FILE := "Choose file..."
const SHOW_IN_FOLDER := "Show in folder"

## A path from the project folder, or an empty text.
signal value_edited(value: String)
signal new_requested
signal choose_requested
signal show_requested
signal edit_requested

var list := OptionButton.new()
var new_button := Button.new()
var edit_button := Button.new()

var _values: Array = []  # of every item, a Callable does something else
var _value := ""


func _init() -> void:
	add_theme_constant_override("separation", 6)
	var line := HBoxContainer.new()
	var title := AppTheme.label("Script", 13)
	title.custom_minimum_size.x = 96
	line.add_child(title)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.custom_minimum_size.x = 110
	list.add_theme_font_size_override("font_size", 13)
	list.fit_to_longest_item = false
	list.clip_text = true
	list.item_selected.connect(_on_selected)
	line.add_child(list)
	list.set_drag_forwarding(Callable(), _can_drop_data, _drop_data)
	add_child(line)
	var buttons := HBoxContainer.new()
	new_button.text = "New script"
	new_button.tooltip_text = "Make a file in the folder “scripts” of the project"
	new_button.pressed.connect(new_requested.emit)
	edit_button.text = "Edit"
	edit_button.tooltip_text = "Open the code"
	edit_button.pressed.connect(edit_requested.emit)
	for button: Button in [new_button, edit_button]:
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		buttons.add_child(button)
	add_child(buttons)


## `files` are the scripts in the project folder.
func show_value(value: String, files: PackedStringArray) -> void:
	_value = value
	list.clear()
	_values.clear()
	_add(NONE, "")
	for file in files:
		_add(file, file)
	if value not in _values:
		_add("%s (not found)" % value, value)
	list.select(_values.find(value))
	list.tooltip_text = value
	list.add_separator()
	_values.append(Callable())
	_add(CHOOSE_FILE, choose_requested.emit)
	_add(SHOW_IN_FOLDER, show_requested.emit)
	list.set_item_disabled(list.item_count - 1, value == "")
	edit_button.disabled = value == ""


## A script from the panel "Assets".
func _can_drop_data(_at: Vector2, data: Variant) -> bool:
	return data is Dictionary and data.has("asset") and Assets.kind_of(data["asset"]) == "script"


func _drop_data(_at: Vector2, data: Variant) -> void:
	if data["asset"] != _value:
		value_edited.emit.call_deferred(data["asset"])


func _add(text: String, value: Variant) -> void:
	list.add_item(text)
	_values.append(value)


func _on_selected(index: int) -> void:
	var value: Variant = _values[index]
	list.select(_values.find(_value))  # a new file may need time, or be refused
	if value is Callable:
		if value.is_valid():
			value.call()
	elif value != _value:
		value_edited.emit(value)
