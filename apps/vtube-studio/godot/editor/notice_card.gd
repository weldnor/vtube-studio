class_name NoticeCard
extends PanelContainer
## A problem and what to do about it, on a light red card.

var text := Label.new()
var button := Button.new()
## Opens the page of `show_page`.
var page_button := Button.new()
## Tests replace it, so that no browser is opened.
var open_page: Callable = OS.shell_open

var _title := AppTheme.label("", 17, 600, AppTheme.ERROR_TEXT_DARK)
var _page := ""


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
	var buttons := HFlowContainer.new()
	buttons.add_theme_constant_override("h_separation", 8)
	buttons.add_theme_constant_override("v_separation", 8)
	column.add_child(buttons)
	button.text = action
	button.visible = action != ""
	button.theme_type_variation = "ErrorButton"
	button.custom_minimum_size.y = 40
	button.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	buttons.add_child(button)
	page_button.visible = false
	page_button.theme_type_variation = "ErrorButton"
	page_button.custom_minimum_size.y = 40
	page_button.pressed.connect(func() -> void: open_page.call(_page))
	buttons.add_child(page_button)
	buttons.visible = action != ""


## A button that opens an address in the browser. An empty address takes it away.
func show_page(address: String, action: String = "") -> void:
	_page = address
	page_button.text = action
	page_button.tooltip_text = address
	page_button.visible = address != ""
	page_button.get_parent().visible = button.visible or page_button.visible


func show_notice(title: String, content: String) -> void:
	_title.text = title
	text.text = content
	text.visible = content != ""
