class_name NoticeCard
extends PanelContainer
## A problem and what to do about it, on a light red card.

var text := Label.new()
var button := Button.new()

var _column := VBoxContainer.new()
var _title := AppTheme.label("", 17, 600, AppTheme.ERROR_TEXT_DARK)


## Without `action` the card has no button.
func _init(title: String = "", action: String = "") -> void:
	add_theme_stylebox_override("panel", AppTheme.box(AppTheme.ERROR_FILL, 8, 16, 16))
	_column.add_theme_constant_override("separation", 10)
	add_child(_column)
	_title.text = title
	_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_column.add_child(_title)
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text.add_theme_color_override("font_color", AppTheme.ERROR_TEXT_DARK)
	_column.add_child(text)
	button.visible = action != ""
	add_button(button, action)


func add_button(added: Button, action: String = "") -> void:
	added.text = action
	added.theme_type_variation = "ErrorButton"
	added.custom_minimum_size.y = 40
	added.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_column.add_child(added)


func show_notice(title: String, content: String) -> void:
	_title.text = title
	text.text = content
	text.visible = content != ""
