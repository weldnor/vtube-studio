class_name LogSources
extends RefCounted
## Writes to `AppLog` what the parts of the application tell about themselves.

const ERROR := AppLog.Level.ERROR
const WARNING := AppLog.Level.WARNING
const INFO := AppLog.Level.INFO

var _log: AppLog
var _screen: EditorScreen
var _session: Session
var _camera_error := ""
var _analysis_errors := {}  # analysis -> text
var _states := {}  # output -> Session.OutputState


func _init(app_log: AppLog, screen: EditorScreen, session: Session) -> void:
	_log = app_log
	_screen = screen
	_session = session
	var show := screen.live_show
	show.scripts.entry_added.connect(_on_script)
	show.events.noted.connect(_on_event)
	show.hotkeys_changed.connect(_on_hotkeys)
	session.tracker_error_changed.connect(_on_tracker)
	session.output_changed.connect(_on_output)
	session.captured.connect(_on_captured)
	session.process_lost.connect(
		func(title: String) -> void:
			_log.add(WARNING, "App", "The %s process stopped, connecting again" % title)
	)
	screen.model.opened.connect(
		func() -> void: _log.add(INFO, "App", "Opened %s" % screen.model.path.get_file())
	)


func _on_script(entry: ScriptHost.Entry) -> void:
	var text := "%s: %s" % [entry.place(), entry.text]
	var target := _screen.show_script_line.bind(entry.path, entry.scene, entry.object, entry.line)
	# The order of what a script prints matters, so only the same line in a row is counted.
	_log.add(ERROR if entry.is_error else INFO, "Script", text, target, 1)


## An error without an event is of the sound, the microphone or a file, see `LiveShow`.
func _on_event(event: String, title: String, text: String, is_error: bool) -> void:
	if event == "":
		_log.add(ERROR if is_error else INFO, "Show", text)
		return
	_log.add(ERROR if is_error else INFO, "Event", "%s: %s" % [title, text], _screen.show_event.bind(event))


func _on_hotkeys() -> void:
	var error := _screen.live_show.hotkeys.error
	if error != "":
		_log.add(WARNING, "Event", "Keys don't work in other apps. %s" % error)


func _on_tracker() -> void:
	if _session.camera_error != _camera_error:
		_camera_error = _session.camera_error
		if _camera_error != "":
			_log.add(ERROR, "Camera", _camera_error, _screen.show_node_of.bind("CameraSource"))
		else:
			_log.add(INFO, "Camera", "The camera works")
	for analysis: String in _session.analysis_errors:
		var text: String = _session.analysis_errors[analysis]
		if _analysis_errors.get(analysis) != text:
			var title: String = EditorScreen.ANALYSES.get(analysis, analysis)
			_log.add(ERROR, "Camera", "%s doesn't work. %s" % [title, text])
	_analysis_errors = _session.analysis_errors.duplicate()


func _on_output(id: String) -> void:
	var output := _session.output(id)
	var before: Session.OutputState = _states.get(id, Session.OutputState.OFF)
	if output.state == before:
		return
	_states[id] = output.state
	var title: String = Session.OUTPUTS.get(id, "Recording")
	match output.state:
		Session.OutputState.ON:
			var device := ": %s" % output.device if output.device != "" else ""
			_log.add(INFO, "Output", "%s is on%s" % [title, device])
		Session.OutputState.FAILED:
			_log.add(ERROR, "Output", "%s doesn't work. %s" % [title, output.error],
				_screen.show_tab.bind(EditorScreen.Tab.PIPELINE))
		Session.OutputState.OFF:
			_log.add(INFO, "Output", "%s is off" % title)


func _on_captured(path: String, error: String) -> void:
	if error != "":
		_log.add(ERROR, "Output", error)
	else:
		_log.add(INFO, "Output", "Saved %s" % path)
