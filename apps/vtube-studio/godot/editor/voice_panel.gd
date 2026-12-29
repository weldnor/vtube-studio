class_name VoicePanel
extends VBoxContainer
## What the "Voice changer" node says about its model and the buttons for it. Keeps no state of its own:
## `SoundNodes` shows it and hears the buttons.

signal action_requested(action: SoundPanel.Action)

const RIGHTS := "Use the voice of another person only with their consent."
const UNCHANGED := "The voice is not changed."
const SILENT := "The others hear nothing yet."
const LESS_CLEAR := "This model makes languages other than English and Chinese less clear."
const MEANVC2 := "meanvc2"
const MEGABYTE := 1e6
const TRY_HINT := (
	"Record a phrase and hear it in the new voice. Only you hear it: nothing is sent to other applications."
)
const OUTPUT_IS_ON := "Turn off the virtual microphone and the recording first"
const NOT_READY := "The voice changer is not ready"
const CONVERTING := "Changing the voice..."

var status: Label
var details: Label
var progress := ProgressBar.new()
## "Download" or "Try again".
var button := Button.new()
var try_button := Button.new()
var delay_text: Label
var delay_button := Button.new()

var _action := SoundPanel.Action.DOWNLOAD
var _delay_box := VBoxContainer.new()


func _init(width: float) -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_constant_override("separation", 6)
	status = _add_text(self, width, AppTheme.TEXT)
	progress.show_percentage = false
	progress.max_value = 1.0
	progress.step = 0.0
	progress.custom_minimum_size.y = 6
	progress.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(progress)
	details = _add_text(self, width, AppTheme.TEXT_DIM)
	button.theme_type_variation = "PrimaryButton"
	_add_button(self, button)
	button.pressed.connect(func() -> void: action_requested.emit(_action))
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
	show_voice(VoiceLink.OFF, {}, NAN)
	show_try(false, 0.0, false, "")
	show_delay(0.0)


## `state` and `about` are those of `VoiceLink`; the latency is NAN when it is not known.
func show_voice(state: String, about: Dictionary, latency_ms: float) -> void:
	var title := str(about.get("title", ""))
	var text := ""
	var more: PackedStringArray = []
	var bytes := float(about.get("bytes", 0))
	match state:
		VoiceLink.OFF:
			text = SoundPanel.MUTED
		VoiceLink.STARTING, VoiceLink.LOADING:
			text = "Getting ready..."
			more.append(SILENT)
		VoiceLink.CONSENT:
			text = "%s has to be downloaded once." % title
			more.append(UNCHANGED)
		VoiceLink.DOWNLOADING:
			var done := float(about.get("done", 0))
			text = "Downloading %s, %d of %d MB" % [title, int(done / MEGABYTE), megabytes(bytes)]
			more.append(UNCHANGED)
			progress.value = done / maxf(bytes, 1.0)
		VoiceLink.NO_SAMPLE:
			text = "Link a “Sound file” with a recording of the new voice to “sample”."
			more.append(UNCHANGED)
		VoiceLink.LEARNING:
			text = "Learning your voice: say a few words."
			more.append(SILENT)
		VoiceLink.WORKING:
			text = "%s works" % title
			if not is_nan(latency_ms):
				text += ", %d ms late" % (roundi(latency_ms / 10.0) * 10)
		_:
			text = str(about.get("message", "The voice changer does not work."))
			more.append(UNCHANGED)
	if state in [VoiceLink.LEARNING, VoiceLink.WORKING] and about.get("is_short", false):
		more.append(
			"The recording has only %d s of speech. With 10-30 s the voice is closer." % int(about.get("speech_s", 0))
		)
	if about.get("model") == MEANVC2 and state != VoiceLink.FAILED:
		more.append(LESS_CLEAR)
	status.text = text
	details.text = "\n".join(more)
	details.visible = details.text != ""
	progress.visible = state == VoiceLink.DOWNLOADING
	button.visible = state in [VoiceLink.CONSENT, VoiceLink.FAILED]
	if state == VoiceLink.CONSENT:
		_action = SoundPanel.Action.DOWNLOAD
		button.text = "Download %d MB" % megabytes(bytes)
	elif state == VoiceLink.FAILED:
		_action = SoundPanel.Action.RETRY
		button.text = "Try again"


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


static func megabytes(bytes: float) -> int:
	return ceili(bytes / MEGABYTE)


static func _add_text(parent: Control, width: float, color: Color) -> Label:
	var label := AppTheme.label("", 13, 400, color)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.custom_minimum_size.x = width
	parent.add_child(label)
	return label


static func _add_button(parent: Control, added: Button) -> void:
	added.add_theme_font_size_override("font_size", 13)
	parent.add_child(added)
