class_name SoundPanel
extends VBoxContainer
## The buttons of a "Sound file", "Sound preview" or "Sound recording" node. Keeps no state of its own:
## `SoundNodes` hears the buttons and shows what goes on.

## The last four are of a `VoicePanel`, two of them of every `ProcessPanel`.
enum Action { PLAY, LISTEN, RECORD, PLAY_TAKE, USE_TAKE, SHOW_TAKE, TRY, DOWNLOAD, RETRY, SET_DELAY }

signal action_requested(action: Action)

const TYPES: PackedStringArray = ["AudioFile", "AudioPreview", "AudioRecorder"]
const BAR_HEIGHT := 4.0
const MUTED := "The node is muted"
const NO_FILE := "Choose a file first"
const NO_INPUT := "Link a sound to the input first"
const PLAY_HINT := "Play the file into the graph. Only you hear it while no output uses the sound."
const LISTEN_HINT := (
	"Hear the sound of this place. Only you hear it: nothing changes for the outputs. It turns off "
	+ "“Listen” of another preview."
)
const RECORD_HINT := "Record the sound of this place to a WAV file in the folder for photos and videos"
const RECORD_FILE_HINT := (
	"Record your microphone without effects. The recording becomes the file of this node; the old file stays "
	+ "in the project."
)
const RECORDING := "The node is recording"

## The main button of the node.
var button := Button.new()
var time: Label  # only of a file
var record: Button  # only of a file
var wave: Waveform  # only of a preview
## Only of a recording.
var take: VBoxContainer
var take_name: Label
var play_take: Button
var use_take: Button
var show_take: Button

var _progress := 0.0
var _bar: Control


func _init(type: String) -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_constant_override("separation", 6)
	match type:
		"AudioFile":
			_create_file()
		"AudioPreview":
			wave = Waveform.new()
			add_child(wave)
			_add_button(self, button, Action.LISTEN)
			show_listening(false, "")
		"AudioRecorder":
			_add_button(self, button, Action.RECORD)
			_create_take()
			show_recording(false, 0.0, "")


## `why_not` tells why the button cannot be used, or is empty. `length` is 0 while it is not known.
func show_file(is_playing: bool, position_: float, length: float, why_not: String) -> void:
	_show_button(
		button, "Stop" if is_playing else "Play", "PrimaryButton" if is_playing else "", why_not, PLAY_HINT
	)
	time.text = "%s / %s" % [time_text(position_ * length), time_text(length)] if length > 0.0 else ""
	var progress := roundf(position_ * _bar.size.x)
	if progress != _progress:
		_progress = progress
		_bar.queue_redraw()


func show_listening(is_on: bool, why_not: String) -> void:
	_show_button(
		button, "Stop listening" if is_on else "Listen", "PrimaryButton" if is_on else "",
		"" if is_on else why_not, LISTEN_HINT
	)


func show_recording(is_on: bool, seconds: float, why_not: String) -> void:
	_show_button(
		record if record != null else button,
		"Stop " + time_text(seconds) if is_on else "Record", "StopButton" if is_on else "",
		"" if is_on else why_not, RECORD_FILE_HINT if record != null else RECORD_HINT
	)
	if play_take != null:
		play_take.disabled = is_on  # the recording would hear it


## The last recording, an empty path when there is none.
func show_taken(path: String, is_playing: bool) -> void:
	take.visible = path != ""
	take_name.text = path.get_file()
	take_name.tooltip_text = path
	play_take.text = "Stop" if is_playing else "Play"
	play_take.theme_type_variation = "PrimaryButton" if is_playing else ""


static func time_text(seconds: float) -> String:
	var whole := int(seconds)
	@warning_ignore("integer_division")
	var minutes := whole / 60
	if minutes < 60:
		return "%d:%02d" % [minutes, whole % 60]
	@warning_ignore("integer_division")
	return "%d:%02d:%02d" % [minutes / 60, minutes % 60, whole % 60]


static func _show_button(
	shown: Button, text: String, variation: String, why_not: String, hint: String
) -> void:
	shown.text = text
	shown.theme_type_variation = variation
	shown.disabled = why_not != ""
	shown.tooltip_text = why_not if why_not != "" else hint


func _create_file() -> void:
	var line := _line()
	_add_button(line, button, Action.PLAY)
	time = AppTheme.label("", 13, 400, AppTheme.TEXT_DIM)
	time.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	line.add_child(time)
	_bar = Control.new()
	_bar.custom_minimum_size.y = BAR_HEIGHT
	_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bar.draw.connect(
		func() -> void:
			_bar.draw_rect(Rect2(Vector2.ZERO, _bar.size), AppTheme.WINDOW)
			_bar.draw_rect(Rect2(0, 0, _progress, _bar.size.y), AppTheme.METER)
	)
	add_child(_bar)
	record = Button.new()
	_add_button(self, record, Action.RECORD)
	show_file(false, 0.0, 0.0, NO_FILE)
	show_recording(false, 0.0, "")


func _create_take() -> void:
	take = VBoxContainer.new()
	take.mouse_filter = Control.MOUSE_FILTER_IGNORE
	take.add_theme_constant_override("separation", 6)
	take.visible = false
	add_child(take)
	take_name = AppTheme.label("", 13, 400, AppTheme.TEXT_DIM)
	take_name.clip_text = true
	take_name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	take_name.mouse_filter = Control.MOUSE_FILTER_PASS  # for the tooltip
	take.add_child(take_name)
	var line := _line(take)
	play_take = Button.new()
	play_take.tooltip_text = "Hear the recording. Only you hear it."
	_add_button(line, play_take, Action.PLAY_TAKE)
	show_take = Button.new()
	show_take.text = "Show in folder"
	_add_button(line, show_take, Action.SHOW_TAKE)
	use_take = Button.new()
	use_take.text = "Use as a Sound file"
	use_take.tooltip_text = "Copy the recording to the project and add a Sound file node with it"
	_add_button(take, use_take, Action.USE_TAKE)


func _line(parent: Control = self) -> HBoxContainer:
	var line := HBoxContainer.new()
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.add_theme_constant_override("separation", 6)
	parent.add_child(line)
	return line


func _add_button(parent: Control, added: Button, action: Action) -> void:
	added.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	added.add_theme_font_size_override("font_size", 13)
	added.pressed.connect(func() -> void: action_requested.emit(action))
	parent.add_child(added)
