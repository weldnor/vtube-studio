class_name TrackingPanel
extends VBoxContainer
## The channels as they are now and the calibration. The tracker works for this panel only while it is
## open.

## Whether the values are on the screen.
signal watched_changed(is_watched: bool)
## The same for the group "Hands": the tracker looks for hands only while it is unfolded.
signal hands_watched_changed(is_watched: bool)
## The same for the group "Voice" and the microphone.
signal voice_watched_changed(is_watched: bool)

const NOTE := "Look at the monitor with a calm face, then set the pose. It is remembered for this camera."
const DONE := "This is the neutral pose now."

var title := Button.new()
var neutral_button := Button.new()
var reset_button := Button.new()
var detailed_button := Button.new()
var hands_button := Button.new()
var voice_button := Button.new()
var voice_note := AppTheme.label("", 13, 400, AppTheme.ERROR_LINE)
var face := AppTheme.label("", 13, 400, AppTheme.TEXT_DIM)
var message := AppTheme.label(NOTE, 13, 400, AppTheme.TEXT_DIM)
## Channel -> ChannelMeter.
var meters: Dictionary = {}

var _tracking: Tracking
var _content := VBoxContainer.new()
var _groups: Dictionary = {}  # group -> GridContainer
var _numbers: Dictionary = {}  # channel -> Label
var _is_watched := false
var _are_hands_watched := false
var _is_voice_watched := false


func _init(tracking: Tracking) -> void:
	_tracking = tracking
	add_theme_constant_override("separation", 10)
	title.toggle_mode = true
	title.alignment = HORIZONTAL_ALIGNMENT_LEFT
	title.tooltip_text = "What the camera and the microphone know about you"
	title.toggled.connect(open)
	add_child(title)
	_content.add_theme_constant_override("separation", 8)
	add_child(_content)
	_content.add_child(face)
	var line := HBoxContainer.new()
	neutral_button.text = "Set neutral pose"
	neutral_button.pressed.connect(
		func() -> void:
			var error := _tracking.set_neutral()
			_tell(error if error != "" else DONE, error != "")
	)
	reset_button.text = "Reset"
	reset_button.tooltip_text = "Forget the neutral pose of this camera"
	reset_button.pressed.connect(
		func() -> void:
			_tracking.reset_neutral()
			_tell(NOTE, false)
	)
	for button: Button in [neutral_button, reset_button]:
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.custom_minimum_size.y = 36
		line.add_child(button)
	_content.add_child(line)
	message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	message.custom_minimum_size.x = 200
	_content.add_child(message)
	for group in Tracking.GROUPS:
		var grid := GridContainer.new()
		grid.columns = 3
		grid.add_theme_constant_override("h_separation", 8)
		_groups[group] = grid
		var folded := {"Voice": voice_button, "Hands": hands_button, "Detailed": detailed_button}
		if folded.has(group):
			var button: Button = folded[group]
			button.toggle_mode = true
			button.alignment = HORIZONTAL_ALIGNMENT_LEFT
			button.toggled.connect(func(is_open: bool) -> void: _unfold(group, button, is_open))
			_content.add_child(button)
			_unfold(group, button, false)
		else:
			_content.add_child(AppTheme.label(group, 14, 600))
		if group == "Voice":
			_content.add_child(voice_note)
		_content.add_child(grid)
	voice_button.tooltip_text = "Opens the microphone while it is unfolded"
	voice_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	voice_note.custom_minimum_size.x = 200
	voice_note.visible = false
	for name in Tracking.names():
		_add_channel(name)
	open(false)


func open(is_open: bool) -> void:
	title.set_pressed_no_signal(is_open)
	title.text = ("▾ " if is_open else "▸ ") + "Tracking"
	_content.visible = is_open
	_tell(NOTE, false)
	_watch()


func _notification(what: int) -> void:
	if what in [NOTIFICATION_VISIBILITY_CHANGED, NOTIFICATION_ENTER_TREE, NOTIFICATION_EXIT_TREE]:
		_watch()


func _process(_delta: float) -> void:
	if not _is_watched:
		return
	face.text = "Your face is visible." if _tracking.number("face") > 0.0 else "No face is visible."
	voice_note.text = _tracking.voice_error
	voice_note.visible = _is_voice_watched and voice_note.text != ""
	reset_button.disabled = _tracking.neutral.is_empty()
	for name: String in meters:
		var meter: ChannelMeter = meters[name]
		if not meter.is_visible_in_tree():
			continue
		var value := _tracking.number(name)
		meter.show_channel(name, value)
		_numbers[name].text = "%.0f" % value if Tracking.describe(name)["max"] >= 10.0 else "%.2f" % value


func _add_channel(name: String) -> void:
	var grid: GridContainer = _groups[Tracking.describe(name)["group"]]
	var label := AppTheme.label(Tracking.title(name), 13)
	label.mouse_filter = Control.MOUSE_FILTER_STOP
	label.tooltip_text = "tracking.%s: %s" % [name, Tracking.describe(name).get("about", "from 0 to 1")]
	grid.add_child(label)
	var meter := ChannelMeter.new()
	meters[name] = meter
	grid.add_child(meter)
	var number := AppTheme.label("", 13, 400, AppTheme.TEXT_DIM)
	number.custom_minimum_size.x = 38
	number.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_numbers[name] = number
	grid.add_child(number)


func _unfold(group: String, button: Button, is_open: bool) -> void:
	button.text = ("▾ " if is_open else "▸ ") + group
	_groups[group].visible = is_open
	_watch()


func _tell(text: String, is_error: bool) -> void:
	message.text = text
	message.add_theme_color_override(
		"font_color", AppTheme.ERROR_LINE if is_error else AppTheme.TEXT_DIM
	)


func _watch() -> void:
	var is_watched := title.button_pressed and is_inside_tree() and is_visible_in_tree()
	if is_watched != _is_watched:
		_is_watched = is_watched
		watched_changed.emit(is_watched)
	var are_hands_watched := is_watched and hands_button.button_pressed
	if are_hands_watched != _are_hands_watched:
		_are_hands_watched = are_hands_watched
		hands_watched_changed.emit(are_hands_watched)
	var is_voice_watched := is_watched and voice_button.button_pressed
	if is_voice_watched != _is_voice_watched:
		_is_voice_watched = is_voice_watched
		voice_note.visible = false
		voice_watched_changed.emit(is_voice_watched)
