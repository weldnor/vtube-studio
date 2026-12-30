class_name ProcessPanel
extends VBoxContainer
## What a node says about the model in its process, and the button for it. Keeps no state of its own:
## `SoundNodes` shows it and hears the buttons.

signal action_requested(action: SoundPanel.Action)

const MEGABYTE := 1e6

var status: Label
var details: Label
var progress := ProgressBar.new()
## "Download" or "Try again".
var button := Button.new()

var _action := SoundPanel.Action.DOWNLOAD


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
	show_state(ProcessLink.OFF, {}, NAN)


## `state` and `about` are those of the `ProcessLink`; the latency is NAN when it is not known.
func show_state(state: String, about: Dictionary, latency_ms: float) -> void:
	var bytes := float(about.get("bytes", 0))
	status.text = _status_of(state, about)
	if state == ProcessLink.WORKING and not is_nan(latency_ms):
		status.text += ", %d ms late" % (roundi(latency_ms / 10.0) * 10)
	details.text = "\n".join(_notes_of(state, about))
	details.visible = details.text != ""
	progress.visible = state == ProcessLink.DOWNLOADING
	progress.value = float(about.get("done", 0)) / maxf(bytes, 1.0)
	button.visible = state in [ProcessLink.CONSENT, ProcessLink.FAILED]
	if state == ProcessLink.CONSENT:
		_action = SoundPanel.Action.DOWNLOAD
		button.text = "Download %d MB" % megabytes(bytes)
	elif state == ProcessLink.FAILED:
		_action = SoundPanel.Action.RETRY
		button.text = "Try again"


func _status_of(state: String, about: Dictionary) -> String:
	var title := str(about.get("title", ""))
	match state:
		ProcessLink.OFF:
			return SoundPanel.MUTED
		ProcessLink.STARTING, ProcessLink.LOADING:
			return "Getting ready..."
		ProcessLink.CONSENT:
			return "%s has to be downloaded once." % title
		ProcessLink.DOWNLOADING:
			var done := int(float(about.get("done", 0)) / MEGABYTE)
			return "Downloading %s, %d of %d MB" % [title, done, megabytes(float(about.get("bytes", 0)))]
		ProcessLink.WORKING:
			return "%s works" % title
	return str(about.get("message", "This node does not work."))


## What it means for the sound.
func _notes_of(_state: String, _about: Dictionary) -> PackedStringArray:
	return []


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
