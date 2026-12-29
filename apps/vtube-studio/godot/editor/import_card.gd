class_name ImportCard
extends PanelContainer
## A card over the bottom of the tabs: how the import goes, and what it has done.

signal cancel_requested
signal undo_requested

const WIDTH := 420

var cancel := Button.new()
var undo := Button.new()
var close := Button.new()

var _title := AppTheme.label("", 14, 600)
var _detail := AppTheme.label("", 13, 400, AppTheme.TEXT_DIM)
var _progress := ProgressBar.new()
var _message := ""  # stays under the progress of the next import


func _init() -> void:
	var style := AppTheme.box(AppTheme.PANEL, 8, 16, 12)
	style.border_color = AppTheme.LINE
	style.set_border_width_all(1)
	add_theme_stylebox_override("panel", style)
	custom_minimum_size.x = WIDTH
	size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	size_flags_vertical = Control.SIZE_SHRINK_END
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 10)
	add_child(line)
	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	line.add_child(column)
	for label: Label in [_title, _detail]:
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.custom_minimum_size.x = 200
		column.add_child(label)
	_progress.show_percentage = false
	_progress.max_value = 1.0
	_progress.step = 0.0
	_progress.custom_minimum_size.y = 6
	column.add_child(_progress)
	cancel.text = "Cancel"
	cancel.pressed.connect(cancel_requested.emit)
	undo.text = "Undo"
	undo.pressed.connect(undo_requested.emit)
	close.text = "×"
	close.tooltip_text = "Hide the message"
	close.pressed.connect(clear)
	for button: Button in [cancel, undo, close]:
		button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		line.add_child(button)
	clear()


## `status` is from `ProjectFiles.status`. Without it, the last message is shown again.
func show_status(status: Dictionary) -> void:
	var is_busy := not status.is_empty()
	visible = is_busy or _message != ""
	cancel.visible = is_busy
	close.visible = not is_busy
	if not is_busy:
		_title.text = _message
		_title.visible = true
		_detail.visible = false
		_progress.visible = false
		return
	undo.visible = false
	_title.text = status["title"]
	_detail.text = status["detail"]
	_detail.visible = true
	_progress.visible = status["progress"] >= 0.0
	_progress.value = maxf(status["progress"], 0.0)


func show_message(text: String, can_undo: bool) -> void:
	_message = text
	show_status({})
	undo.visible = can_undo


func clear() -> void:
	_message = ""
	undo.visible = false
	show_status({})


func text() -> String:
	return _title.text if visible else ""
