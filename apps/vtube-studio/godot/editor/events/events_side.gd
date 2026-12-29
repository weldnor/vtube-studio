class_name EventsSide
extends VBoxContainer
## The side panel of the "Events" tab: what the camera sees and the microphone hears, the test of the event and what has
## worked lately.

const NOTHING_YET := "Nothing has started yet."

var hotkeys_card := NoticeCard.new()
var meter := StrengthMeter.new()
var test_button := Button.new()
var reset_button := Button.new()
var recent := AppTheme.label(NOTHING_YET, 13, 400, AppTheme.TEXT_DIM)

var _model: ProjectModel
var _show: LiveShow
var _event := ""
var _live := VBoxContainer.new()
var _live_note := AppTheme.label("", 13, 400, AppTheme.TEXT_DIM)


func _init(model: ProjectModel, show: LiveShow) -> void:
	_model = model
	_show = show
	add_theme_constant_override("separation", 14)
	add_child(hotkeys_card)
	_live.add_theme_constant_override("separation", 6)
	_live.add_child(AppTheme.label("Live", 17, 600))
	_live.add_child(meter)
	_live_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_live.add_child(_live_note)
	add_child(_live)

	var line := HBoxContainer.new()
	test_button.text = "Test"
	test_button.tooltip_text = "Do the actions now, on air, without the cause"
	test_button.pressed.connect(func() -> void: _show.events.test(_event))
	reset_button.text = "Reset"
	reset_button.tooltip_text = "Take back everything that events and scripts have changed, and start the scripts again"
	reset_button.pressed.connect(func() -> void: _show.reset())
	for button: Button in [test_button, reset_button]:
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.custom_minimum_size.y = 40
		line.add_child(button)
	add_child(line)
	add_child(AppTheme.label("Recent", 17, 600))
	recent.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(recent)
	_show.events.recent_changed.connect(_show_recent)
	show_event("")
	show_hotkeys()


func show_event(id: String) -> void:
	_event = id
	test_button.disabled = not can_test(id)
	_show_live()


## Whether the event has no mistakes and there is something to do it with.
func can_test(id: String) -> bool:
	var is_broken := _model.event_problems.any(
		func(problem: EventChecker.Problem) -> bool: return problem.event == id
	)
	return id != "" and not is_broken and _model.working != null


## Why the global keys do not work, if some event wants them.
func show_hotkeys() -> void:
	hotkeys_card.visible = _show.hotkeys.error != ""
	hotkeys_card.show_notice(
		"Keys don't work in other apps",
		_show.hotkeys.error + "\nThey still work while this window is active."
	)


func _process(_delta: float) -> void:
	if is_visible_in_tree():
		_show_live()


func _show_live() -> void:
	var trigger := _model.events.trigger(_event)
	var type := str(trigger.get("type"))
	var analysis: String = EventRegistry.TRIGGERS.get(type, {}).get("analysis", "")
	_live.visible = analysis != ""
	if analysis == "":
		return
	var is_face_found := _show.tracking.is_face_found
	meter.visible = analysis in ["expression", "hands", "voice"]
	if meter.visible:
		# The file may lack a field, or have a wrong one.
		var complete := {"type": type}
		var fields: Dictionary = EventRegistry.TRIGGERS[type]["fields"]
		for field: String in fields:
			var value: Variant = trigger.get(field, fields[field]["default"])
			var is_good := ParamSpec.check(fields[field], value) == ""
			complete[field] = value if is_good else fields[field]["default"]
		meter.show_strength(_show.events.strength(complete), complete["level"])
	var note := "Your face is visible." if is_face_found else "No face is visible."
	var seen := "see your face"
	if analysis == "hands":
		note = _hands_note()
		seen = "see your hands"
	elif analysis == "voice":
		var error := _show.tracking.voice_error
		note = error if error != "" else "Say something: the bar is the loudness of your voice."
		seen = "hear your voice"
	if not is_same(_model.events.value(_event, "enabled"), true):
		note = "Turn the event on to %s here." % seen
	_live_note.text = note


func _hands_note() -> String:
	var left := _show.tracking.number("hand_left_seen") > 0.0
	var right := _show.tracking.number("hand_right_seen") > 0.0
	if left and right:
		return "Both hands are visible."
	if left or right:
		return "Your %s hand is visible." % ("left" if left else "right")
	return "No hand is visible."


func _show_recent() -> void:
	var lines: PackedStringArray = []
	for item: Dictionary in _show.events.recent:
		lines.append("%s  %s: %s" % [item["time"], item["title"], item["text"]])
	recent.text = "\n".join(lines) if not lines.is_empty() else NOTHING_YET
