class_name VoicePanel
extends ProcessPanel
## What the "Voice changer" node says about its model and the buttons for it.

const RIGHTS := "Use the voice of another person only with their consent."
const UNCHANGED := "The voice is not changed."
const SILENT := "The others hear nothing yet."
const LESS_CLEAR := "This model makes languages other than English and Chinese less clear."
const MEANVC2 := "meanvc2"
const TRY_HINT := (
	"Record a phrase and hear it in the new voice. Only you hear it: nothing is sent to other applications."
)
const OUTPUT_IS_ON := "Turn off the virtual microphone and the recording first"
const NOT_READY := "The voice changer is not ready"
const CONVERTING := "Changing the voice..."

var try_button := Button.new()
var delay_text: Label
var delay_button := Button.new()

var _delay_box := VBoxContainer.new()


func _init(width: float) -> void:
	super(width)
	_add_button(self, try_button)
	try_button.pressed.connect(func() -> void: action_requested.emit(SoundPanel.Action.TRY))
	_delay_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_delay_box.add_theme_constant_override("separation", 6)
	add_child(_delay_box)
	delay_text = _add_text(_delay_box, width, AppTheme.TEXT_DIM)
	_add_button(_delay_box, delay_button)
	delay_button.tooltip_text = "Hold the picture of the virtual camera back, so that it fits the voice"
	delay_button.pressed.connect(func() -> void: action_requested.emit(SoundPanel.Action.SET_DELAY))
	_add_text(self, width, AppTheme.TEXT_DIM).text = RIGHTS
	show_try(false, 0.0, false, "")
	show_delay(0.0)


func _status_of(state: String, about: Dictionary) -> String:
	match state:
		VoiceLink.NO_SAMPLE:
			return "Link a “Sound file” with a recording of the new voice to “sample”."
		VoiceLink.LEARNING:
			return "Learning your voice: say a few words."
	return super(state, about)


func _notes_of(state: String, about: Dictionary) -> PackedStringArray:
	var notes: PackedStringArray = []
	if state in [VoiceLink.STARTING, VoiceLink.LOADING, VoiceLink.LEARNING]:
		notes.append(SILENT)
	elif state not in [VoiceLink.OFF, VoiceLink.WORKING]:
		notes.append(UNCHANGED)
	if state in [VoiceLink.LEARNING, VoiceLink.WORKING] and about.get("is_short", false):
		notes.append(
			"The recording has only %d s of speech. With 10-30 s the voice is closer." % int(about.get("speech_s", 0))
		)
	if about.get("model") == MEANVC2 and state != VoiceLink.FAILED:
		notes.append(LESS_CLEAR)
	return notes


## `why_not` tells why the button cannot be used, or is empty.
func show_try(is_recording: bool, seconds: float, is_playing: bool, why_not: String) -> void:
	try_button.text = "Try it"
	if is_recording:
		try_button.text = "Stop and listen " + SoundPanel.time_text(seconds)
	elif is_playing:
		try_button.text = "Stop"
	elif why_not == CONVERTING:
		try_button.text = CONVERTING
	try_button.theme_type_variation = "StopButton" if is_recording else ""
	try_button.disabled = why_not != "" and not is_recording and not is_playing
	try_button.tooltip_text = why_not if try_button.disabled else TRY_HINT


## 0 when the picture has not to wait for the voice.
func show_delay(delay_ms: float) -> void:
	_delay_box.visible = delay_ms > 0.0
	delay_text.text = "The voice is later than the picture. The lips will fit with a video delay of %d ms." % delay_ms
	delay_button.text = "Set video delay to %d ms" % delay_ms
