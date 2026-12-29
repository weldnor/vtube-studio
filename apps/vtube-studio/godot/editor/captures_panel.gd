class_name CapturesPanel
extends VBoxContainer
## Buttons that record a video and take a photo, and the last file they made.

signal record_toggled(on: bool)
signal photo_requested
signal sound_toggled(on: bool)
signal folder_requested

var record_button := Button.new()
var photo_button := Button.new()
var folder_button := Button.new()
var sound_switch := CheckButton.new()
## The current or the last file, or why there is none.
var status := AppTheme.label("MP4 and PNG", 13, 400, AppTheme.TEXT_DIM)
var card := NoticeCard.new()

var _is_recording := false
var _has_sound := false
var _last_file := ""


func _init() -> void:
	add_theme_constant_override("separation", 8)
	add_child(AppTheme.label("Photo and video", 17, 600))
	card.visible = false
	add_child(card)
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 8)
	add_child(buttons)
	record_button.tooltip_text = "Record what the outputs get to a video file"
	record_button.pressed.connect(func() -> void: record_toggled.emit(not _is_recording))
	photo_button.text = "Take photo"
	photo_button.tooltip_text = "Save the picture that the outputs get"
	photo_button.pressed.connect(photo_requested.emit)
	for button: Button in [record_button, photo_button]:
		button.custom_minimum_size.y = 40
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.size_flags_stretch_ratio = 1.0
		buttons.add_child(button)
	sound_switch.text = "Record the sound"
	sound_switch.toggled.connect(sound_toggled.emit)
	add_child(sound_switch)
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 12)
	add_child(line)
	status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	status.clip_text = true
	status.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	status.mouse_filter = Control.MOUSE_FILTER_PASS  # for the tooltip
	line.add_child(status)
	folder_button.text = "Open folder"
	folder_button.pressed.connect(folder_requested.emit)
	line.add_child(folder_button)
	show_recording(Session.Output.new())


## Without an `Output` node there is nothing to capture.
func show_available(has_picture: bool, has_sound: bool) -> void:
	_has_sound = has_sound
	_show_sound_switch()
	record_button.disabled = not has_picture
	photo_button.disabled = not has_picture


func show_recording(recording: Session.Output) -> void:
	_is_recording = recording.state in [Session.OutputState.STARTING, Session.OutputState.ON]
	record_button.text = "Stop " + time_text(recording) if _is_recording else "Record"
	record_button.theme_type_variation = "StopButton" if _is_recording else ""
	_show_sound_switch()
	card.visible = recording.error != ""
	card.show_notice("The video is not recorded", recording.error)
	if _is_recording and recording.device != "" and recording.device != _last_file:
		_show_file(recording.device, "")


func show_record_sound(on: bool) -> void:
	sound_switch.set_pressed_no_signal(on)


## The choice is for the whole file.
func _show_sound_switch() -> void:
	sound_switch.disabled = _is_recording or not _has_sound
	if not _has_sound:
		sound_switch.tooltip_text = "Add a Voice output node to record the sound"
	elif _is_recording:
		sound_switch.tooltip_text = "Can be changed after the recording"
	else:
		sound_switch.tooltip_text = "The video gets the sound of the Voice output node, also your voice"


## The end of a recording or of a photo. During a recording its file is still the one that matters.
func show_captured(path: String, error: String) -> void:
	if error != "":
		status.text = error
		status.tooltip_text = error
	else:
		_show_file(path, "Saved ")


## The last file selected in the file manager, or the folder.
func open_folder(folder: String) -> void:
	if FileAccess.file_exists(_last_file):
		OS.shell_show_in_file_manager(_last_file)
		return
	DirAccess.make_dir_recursive_absolute(folder)
	OS.shell_open(folder)


static func time_text(recording: Session.Output) -> String:
	if recording.state != Session.OutputState.ON:
		return "00:00"
	@warning_ignore("integer_division")
	var seconds := (Time.get_ticks_msec() - recording.started_ms) / 1000
	@warning_ignore("integer_division")
	var minutes := seconds / 60
	if minutes < 60:
		return "%02d:%02d" % [minutes, seconds % 60]
	@warning_ignore("integer_division")
	return "%d:%02d:%02d" % [minutes / 60, minutes % 60, seconds % 60]


func _show_file(path: String, before: String) -> void:
	_last_file = path
	status.text = before + path.get_file()
	status.tooltip_text = path
