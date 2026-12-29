class_name OutputsPanel
extends VBoxContainer
## The outputs of the application with a switch for each, and the errors of their devices.

signal output_toggled(id: String, on: bool)
signal retry_requested(id: String)
## In ms, or `Session.AUTO_DELAY`.
signal audio_delay_chosen(delay: float)
## In ms.
signal video_delay_chosen(delay: float)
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
	Session.VIRTUAL_MICROPHONE:
	"Sends the sound of the Voice output node, also your voice, while it is on. In Zoom, choose the microphone named above.",
}

## Pages of the programs that an output may need -> the button in its error. The output process puts the
## address into the error only when the program is missing, see `INSTRUCTIONS` in audio_device.py.
const PAGES: Dictionary = {
	"https://vb-audio.com/Cable/": "Open the VB-CABLE page",
	"https://existential.audio/blackhole/": "Open the BlackHole page",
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


## Of the virtual microphone, so that the voice matches the lips.
var delay_field := SpinBox.new()
var auto_delay := CheckBox.new()
## Of the virtual camera, for a voice that is later than the picture.
var video_delay_field := SpinBox.new()
## Id from `Session.OUTPUTS` -> Row.
var rows: Dictionary = {}

var _empty := AppTheme.label(
	"Add an Output or a Voice output node to send the picture or the sound to other applications.", 14, 400, AppTheme.TEXT_DIM
)


func _init() -> void:
	add_theme_constant_override("separation", 8)
	add_child(AppTheme.label("Outputs", 17, 600))
	_empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_empty)
	for id: String in Session.OUTPUTS:
		rows[id] = _create_row(id)
	_add_video_delay(rows[Session.VIRTUAL_CAMERA])
	_add_delay(rows[Session.VIRTUAL_MICROPHONE])


## Without its node, `Output` or `AudioOutput`, an output cannot be turned on.
func show_available(has_picture: bool, has_sound: bool) -> void:
	_empty.visible = not has_picture and not has_sound
	for id: String in rows:
		rows[id].switch.disabled = not (has_sound if id == Session.VIRTUAL_MICROPHONE else has_picture)


## `measured` is the one that "Automatic" takes.
func show_audio_delay(chosen: float, measured: float) -> void:
	var is_auto := chosen < 0.0
	auto_delay.set_pressed_no_signal(is_auto)
	auto_delay.text = "Automatic (%d ms)" % roundi(measured)
	delay_field.editable = not is_auto
	delay_field.set_value_no_signal(measured if is_auto else chosen)


func show_video_delay(delay: float) -> void:
	video_delay_field.set_value_no_signal(delay)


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
	row.card.button.visible = not is_installing
	row.install.visible = output.installable != "" and not is_installing
	row.install.text = "Install %s" % output.installable
	row.card.show_notice(
		"%s doesn't work" % Session.OUTPUTS[id], output.installing if is_installing else output.error
	)
	var page := ""
	for address: String in PAGES:
		if id == Session.VIRTUAL_MICROPHONE and address in output.error:
			page = address
	row.card.show_page(page, PAGES.get(page, ""))


func _add_video_delay(row: Row) -> void:
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 12)
	var title := AppTheme.label("Video delay", 13)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.add_child(title)
	video_delay_field.max_value = Session.MAX_VIDEO_DELAY_MS
	video_delay_field.suffix = "ms"
	video_delay_field.tooltip_text = "Holds the picture back when the voice is later. The preview is not delayed"
	video_delay_field.value_changed.connect(
		func(value: float) -> void: video_delay_chosen.emit(value)
	)
	line.add_child(video_delay_field)
	row.add_child(line)
	row.move_child(line, -2)  # above the border


func _add_delay(row: Row) -> void:
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 12)
	var title := AppTheme.label("Audio delay", 13)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.add_child(title)
	auto_delay.tooltip_text = "The time that the picture takes longer than the sound"
	auto_delay.toggled.connect(
		func(is_auto: bool) -> void:
			audio_delay_chosen.emit(Session.AUTO_DELAY if is_auto else delay_field.value)
	)
	line.add_child(auto_delay)
	delay_field.max_value = Session.MAX_AUDIO_DELAY_MS
	delay_field.suffix = "ms"
	delay_field.value_changed.connect(func(value: float) -> void: audio_delay_chosen.emit(value))
	line.add_child(delay_field)
	row.add_child(line)
	row.move_child(line, -2)  # above the border
	show_audio_delay(Session.AUTO_DELAY, 0.0)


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
