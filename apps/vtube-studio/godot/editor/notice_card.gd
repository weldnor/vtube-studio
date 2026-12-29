class_name NoticeCard
extends PanelContainer
## A problem and what to do about it, on a light red card.

var text := Label.new()
var button := Button.new()

var _title := AppTheme.label("", 17, 600, AppTheme.ERROR_TEXT_DARK)


## Without `action` the card has no button.
func _init(title: String = "", action: String = "") -> void:
	add_theme_stylebox_override("panel", AppTheme.box(AppTheme.ERROR_FILL, 8, 16, 16))
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	add_child(column)
	_title.text = title
	_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(_title)
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text.add_theme_color_override("font_color", AppTheme.ERROR_TEXT_DARK)
	column.add_child(text)
	button.text = action
	button.visible = action != ""
	button.theme_type_variation = "ErrorButton"
	button.custom_minimum_size.y = 40
	button.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	column.add_child(button)


func show_notice(title: String, content: String) -> void:
	_title.text = title
	text.text = content
	text.visible = content != ""
