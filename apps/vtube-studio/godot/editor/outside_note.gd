class_name OutsideNote
extends PanelContainer
## Tells that a file is not in the folder of the project, on a card with a yellow edge.

## The user wants to have the file in the project.
signal copy_requested
signal show_requested

const TITLE := "The file is not in the project folder"
const TEXT := "On another computer the project will not find it."

var copy := Button.new()
var show_file := Button.new()

var _path := AppTheme.label("", 13, 400, AppTheme.TEXT_DIM)


func _init(width := 0.0) -> void:
	var color: Color = AppTheme.OBJECT_COLORS["light"]
	var style := AppTheme.box(AppTheme.NODE, 6, 12, 10)
	style.border_color = color
	style.set_border_width_all(1)
	add_theme_stylebox_override("panel", style)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 6)
	add_child(column)
	var text := AppTheme.label(TEXT, 13)
	for label: Label in [AppTheme.label(TITLE, 13, 600, color), text, _path]:
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.custom_minimum_size.x = width
		column.add_child(label)
	_path.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY  # a path may have no spaces
	var buttons := HFlowContainer.new()
	copy.text = "Copy to project"
	copy.theme_type_variation = "PrimaryButton"
	copy.pressed.connect(copy_requested.emit)
	show_file.text = "Show in folder"
	show_file.pressed.connect(show_requested.emit)
	for button: Button in [copy, show_file]:
		button.add_theme_font_size_override("font_size", 13)
		buttons.add_child(button)
	column.add_child(buttons)
	visible = false


## `value` is as in the project. The card is hidden for a file of the project.
func show_value(value: Variant, files: ProjectFiles) -> void:
	visible = value is String and files.is_outside(value)
	if visible:
		_path.text = value


func path() -> String:
	return _path.text if visible else ""
