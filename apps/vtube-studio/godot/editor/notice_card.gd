class_name NoticeCard
extends PanelContainer
## A problem and what to do about it, on a light red card.

var text := Label.new()
var button := Button.new()
## Shows the whole text instead of its beginning.
var details_button := Button.new()
## Opens the page of `show_page`.
var page_button := Button.new()
## Tests replace it, so that no browser is opened.
var open_page: Callable = OS.shell_open

var _title := AppTheme.label("", 17, 600, AppTheme.ERROR_TEXT_DARK)
var _page := ""
var _short := ""
var _full := ""
var _is_open := false  # the user reads the details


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
	details_button.visible = false
	details_button.theme_type_variation = "ErrorButton"
	details_button.custom_minimum_size.y = 40
	details_button.pressed.connect(
		func() -> void:
			_is_open = not _is_open
			_show_text()
	)
	buttons.add_child(details_button)
	buttons.visible = action != ""


## The first sentence of an error, enough to know what is wrong.
static func beginning(content: String) -> String:
	var line := content.strip_edges().get_slice("\n", 0)
	return line.get_slice(". ", 0).trim_suffix(".") + "." if ". " in line else line


## The text of the main button. An empty one takes it away.
func show_action(action: String) -> void:
	button.text = action
	button.visible = action != ""
	_show_buttons()


## A button that opens an address in the browser. An empty address takes it away.
func show_page(address: String, action: String = "") -> void:
	_page = address
	page_button.text = action
	page_button.tooltip_text = address
	page_button.visible = address != ""
	_show_buttons()


## With `short`, the rest of the text is behind the button "Details".
func show_notice(title: String, content: String, short: String = "") -> void:
	_title.text = title
	_full = content
	_short = short if short != "" else content
	_show_text()


func _show_text() -> void:
	var has_more := _short != _full
	_is_open = _is_open and has_more
	text.text = _full if _is_open else _short
	text.visible = text.text != ""
	details_button.visible = has_more
	details_button.text = "Hide details" if _is_open else "Details"
	_show_buttons()


func _show_buttons() -> void:
	button.get_parent().visible = button.visible or page_button.visible or details_button.visible
