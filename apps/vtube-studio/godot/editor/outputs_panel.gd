class_name OutputsPanel
extends VBoxContainer
## The outputs of the application with a switch for each, and the errors of their devices.

signal output_toggled(id: String, on: bool)
signal retry_requested(id: String)
signal install_requested(id: String)

const STATE_TEXTS: Dictionary = {
	Session.OutputState.OFF: "Off",
	Session.OutputState.STARTING: "Starting...",
	Session.OutputState.ON: "Live",
	Session.OutputState.FAILED: "Error",
}
## Lines under the title of an output, what it is for.
const HINTS: Dictionary = {
	Session.BROWSER_SOURCE:
	"Keeps transparent places. In OBS, add a Browser source with the link of this output.",
}


class Row:
	extends VBoxContainer
	var card := NoticeCard.new("", "Check again")
	## Only when the application can install what is missing.
	var install := Button.new()
	var device := AppTheme.label("", 13, 400, AppTheme.TEXT_DIM)
	var state := AppTheme.label("", 13, 500)
	var switch := CheckButton.new()
	## Only for an output with a link.
	var copy := Button.new()


## Id from `Session.OUTPUTS` -> Row.
var rows: Dictionary = {}

var _empty := AppTheme.label(
	"Add an Output node to send the picture to other applications.", 14, 400, AppTheme.TEXT_DIM
)


func _init() -> void:
	add_theme_constant_override("separation", 8)
	add_child(AppTheme.label("Outputs", 17, 600))
	_empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_empty)
	for id: String in Session.OUTPUTS:
		rows[id] = _create_row(id)


## Without a picture, that is without an `Output` node, nothing can be turned on.
func show_available(has_picture: bool) -> void:
	_empty.visible = not has_picture
	for row: Row in rows.values():
		row.switch.disabled = not has_picture


func show_output(id: String, output: Session.Output) -> void:
	var row: Row = rows[id]
	var is_failed := output.state == Session.OutputState.FAILED
	row.switch.set_pressed_no_signal(output.state != Session.OutputState.OFF)
	row.state.text = STATE_TEXTS[output.state]
	var is_bright := is_failed or output.state == Session.OutputState.ON
	row.state.add_theme_color_override(
		"font_color", AppTheme.LIVE_TEXT if is_bright else AppTheme.TEXT_DIM
	)
	row.device.text = output.device
	row.device.visible = output.device != "" and output.state == Session.OutputState.ON
	row.copy.visible = row.device.visible and id == Session.BROWSER_SOURCE
	row.card.visible = output.error != ""
	var is_installing := output.installing != ""
	row.card.show_notice(
		"%s doesn't work" % Session.OUTPUTS[id], output.installing if is_installing else output.error
	)
	row.card.button.visible = not is_installing
	row.install.visible = output.installable != "" and not is_installing
	row.install.text = "Install %s" % output.installable


func _create_row(id: String) -> Row:
	var row := Row.new()
	row.add_theme_constant_override("separation", 10)
	row.card.visible = false
	row.card.button.pressed.connect(func() -> void: retry_requested.emit(id))
	row.card.add_button(row.install)
	row.install.tooltip_text = "Downloads it and asks for the rights of an administrator"
	row.install.pressed.connect(func() -> void: install_requested.emit(id))
	row.add_child(row.card)
	var line := HBoxContainer.new()
	line.custom_minimum_size.y = 48
	line.add_theme_constant_override("separation", 12)
	row.add_child(line)
	var names := VBoxContainer.new()
	names.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	names.alignment = BoxContainer.ALIGNMENT_CENTER
	names.add_theme_constant_override("separation", 0)
	names.add_child(AppTheme.label(Session.OUTPUTS[id], 14, 600))
	row.device.clip_text = true
	names.add_child(row.device)
	line.add_child(names)
	row.copy.text = "Copy link"
	row.copy.visible = false
	row.copy.pressed.connect(func() -> void: DisplayServer.clipboard_set(row.device.text))
	line.add_child(row.copy)
	line.add_child(row.state)
	row.switch.tooltip_text = "Turn this output on or off"
	row.switch.toggled.connect(func(on: bool) -> void: output_toggled.emit(id, on))
	line.add_child(row.switch)
	if HINTS.has(id):
		var hint := AppTheme.label(HINTS[id], 13, 400, AppTheme.TEXT_DIM)
		hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		row.add_child(hint)
	var border := ColorRect.new()
	border.color = AppTheme.LINE
	border.custom_minimum_size.y = 1
	row.add_child(border)
	add_child(row)
	return row
