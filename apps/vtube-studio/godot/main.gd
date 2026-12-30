class_name Main
extends Control
## The application: shows the start screen or the editor, guards unsaved changes and brings
## the project back after a crash.
##
## Arguments, all after `--`: --project=<file> opens a project and starts its outputs,
## --restart tells that the previous run crashed, --tracker-port=, --output-port=,
## --mcp-port= lets the MCP server edit the open project, without it no port is opened,
## --hotkeys-port= and --hotkeys-request= lead to the global keys, see `HotkeysLink`,
## --voice-port= and --voice-request= lead to the voice changer, see `VoiceLink`,
## --noise-port= and --noise-request= lead to the noise removal, see `DenoiseLink`,
## --settings=<file> is the settings file of the application, shared with the launcher,
## --app-version= is the version with the commit, see `app_version`.

const EXIT_BAD_PROJECT := 2  # the same code in vtube_launcher
## Upper limit of the main loop. Higher than the camera rate, so that a frame waits less.
const LOOP_FPS := 144
## The specification allows to lose at most 30 seconds of edits.
const RECOVERY_S := 10.0

## Where the application keeps its own files; tests use another folder.
var data_dir := "user://"
var session: Session
var editor: EditorScreen
var start: StartScreen
## Without --settings, the file is in `data_dir`.
var settings_file := ""
var settings: AppSettings
## The open settings window, or null.
var settings_window: SettingsWindow
## The launcher adds the commit to the number, without the launcher there is only the number.
var app_version: String = ProjectSettings.get_setting("application/config/version")
## The ports and MCP of this run, see `SettingsWindow`.
var running := {}

var _camera := ""  # the name of the camera that works now
var _run_file := ""  # which project is open now, to find it after a crash
var _recovered: Dictionary = {}  # the state in the recovery copy
var _recovered_outputs: Dictionary = {}


func _ready() -> void:
	if session == null:  # tests set it up themselves
		_start()
	apply_setting("interface_scale")  # `setup` may run before the window exists


func _start() -> void:
	var options := parse_arguments(OS.get_cmdline_user_args())
	app_version = options.get("app-version", app_version)
	get_tree().auto_accept_quit = false
	# Latency matters more than tearing in a preview, and vsync would also slow the output.
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = LOOP_FPS
	settings_file = options.get("settings", "")
	setup(int(options.get("tracker-port", 7710)), int(options.get("output-port", 7711)))
	if options.has("hotkeys-port") and options.has("hotkeys-request"):
		editor.live_show.use_hotkeys(int(options["hotkeys-port"]), options["hotkeys-request"])
	if options.has("voice-port") and options.has("voice-request"):
		editor.live_show.use_voice(int(options["voice-port"]), options["voice-request"])
	if options.has("noise-port") and options.has("noise-request"):
		editor.live_show.use_noise(int(options["noise-port"]), options["noise-request"])
	running["mcp"] = options.has("mcp-port")
	if options.has("mcp-port"):
		running["mcp_port"] = int(options["mcp-port"])
		_start_control(int(options["mcp-port"]))
	open_at_start(options)


## A project after a crash, from the command line or the last one, or the start screen.
func open_at_start(options: Dictionary) -> void:
	var crashed := crashed_project() if options.has("restart") else ""
	if crashed != "" and restore_after_crash(crashed):
		return
	if options.has("project"):
		_open_from_command_line(options["project"])
	elif settings.get_value("open_last_project"):
		open_last_project()


## Returns whether a project was opened.
func open_last_project() -> bool:
	for path in ProjectLibrary.recent(_recent_file()):
		if FileAccess.file_exists(path):
			_open_and_offer(path)
			return editor.visible
	return false


func setup(tracker_port: int, output_port: int) -> void:
	theme = AppTheme.get_theme()
	if settings_file == "":
		settings_file = data_dir.path_join("settings.json")
	settings = AppSettings.open(settings_file)
	for warning in settings.warnings:
		push_warning("settings: " + warning)
	running = {
		"tracker_port": tracker_port,
		"output_port": output_port,
		"mcp": settings.get_value("mcp"),
		"mcp_port": settings.get_value("mcp_port"),
	}
	_run_file = data_dir.path_join("open-project-%d.json" % tracker_port)
	session = Session.new(tracker_port, output_port)
	add_child(session)
	editor = EditorScreen.new(session)
	editor.start_screen_requested.connect(func() -> void: guard_changes(show_start))
	editor.open_requested.connect(
		func() -> void: Dialogs.choose_project(self, func(path: String) -> void: open(path))
	)
	add_child(editor)
	editor.settings_requested.connect(show_settings)
	start = StartScreen.new(_recent_file(), app_version)
	start.project_chosen.connect(func(path: String) -> void: open(path))
	start.settings_requested.connect(show_settings)
	add_child(start)
	editor.visible = false
	session.cameras_listed.connect(
		func(cameras: Array) -> void:
			if settings_window != null:
				settings_window.show_cameras(cameras)
	)
	session.camera_opened.connect(
		func(camera: String) -> void:
			_camera = camera
			apply_setting("neutral_poses")
	)
	editor.live_show.tracking.neutral_changed.connect(_save_neutral)
	editor.model.files.thumbnails.folder = data_dir.path_join("thumbnails")
	editor.scene.bottom.state_changed.connect(
		func() -> void:
			var error := settings.set_value("bottom_panel", editor.scene.bottom.state())
			if error != "":
				push_warning("settings: " + error)  # not worth a window during a call
	)
	settings.changed.connect(apply_setting)
	editor.outputs.audio_delay_chosen.connect(
		func(delay: float) -> void:
			var error := settings.set_value("audio_delay", delay)
			if error != "":
				Dialogs.show_message(self, error)
	)
	editor.outputs.video_delay_chosen.connect(
		func(delay: float) -> void:
			var error := settings.set_value("video_delay", delay)
			if error != "":
				Dialogs.show_message(self, error)
	)
	editor.captures.sound_toggled.connect(
		func(on: bool) -> void:
			var error := settings.set_value("record_sound", on)
			if error != "":
				Dialogs.show_message(self, error)
	)
	editor.graph.microphone_chosen.connect(
		func(choice: String) -> void:
			var error := settings.set_value("microphone", choice)
			if error != "":
				editor.graph.set_microphone(settings.get_value("microphone"))
				Dialogs.show_message(self, error)
	)
	session.audio_delay_changed.connect(
		func() -> void:
			editor.outputs.show_audio_delay(session.audio_delay, session.measured_delay)
	)
	for key: String in [
		"audio_delay", "video_delay", "record_sound", "interface_scale", "camera", "microphone", "virtual_camera", "projects_folder", "captures_folder",
		"bottom_panel"
	]:
		apply_setting(key)
	session.output_changed.connect(func(_id: String) -> void: write_recovery())
	var timer := Timer.new()
	timer.wait_time = RECOVERY_S
	timer.autostart = true
	timer.timeout.connect(write_recovery)
	add_child(timer)


## Settings that work at once; the others are read when they are needed or at the next start.
func apply_setting(key: String) -> void:
	var value: Variant = settings.get_value(key)
	match key:
		"interface_scale":
			if is_inside_tree():
				get_window().content_scale_factor = value
		"camera":
			session.set_camera_override(value)
			editor.graph.set_camera_override(value)
		"microphone":
			editor.live_show.microphone.choice = value
			editor.graph.set_microphone(value)
		"virtual_camera":
			session.set_virtual_camera(value)
		"record_sound":
			session.record_sound = value
			editor.captures.show_record_sound(value)
		"audio_delay":
			session.set_audio_delay(value)
		"video_delay":
			session.set_video_delay(value)
			editor.outputs.show_video_delay(value)
		"projects_folder":
			start.show_folder(value)
		"captures_folder":
			session.captures_folder = value if value != "" else AppSettings.default_captures_folder()
		"bottom_panel":
			editor.scene.bottom.restore(value)
		"neutral_poses":
			editor.live_show.tracking.neutral = value.get(_camera, {})


## The calibration belongs to the camera on this computer, not to the project.
func _save_neutral() -> void:
	var poses: Dictionary = settings.get_value("neutral_poses").duplicate()
	var neutral := editor.live_show.tracking.neutral
	if neutral.is_empty():
		poses.erase(_camera)
	else:
		poses[_camera] = neutral
	var error := settings.set_value("neutral_poses", poses)
	if error != "":
		Dialogs.show_message(self, error)


func show_settings() -> void:
	if settings_window != null:
		settings_window.grab_focus()
		return
	settings_window = SettingsWindow.new(settings, running, app_version)
	settings_window.show_cameras(session.cameras)
	settings_window.visibility_changed.connect(
		func() -> void:
			if not settings_window.visible:
				settings_window.queue_free()
				settings_window = null
	)
	add_child(settings_window)
	var height := mini(860, int(get_viewport_rect().size.y) - 40)
	settings_window.popup_centered(Vector2i(SettingsWindow.WIDTH, maxi(height, 420)))
	session.request_cameras()


func _unhandled_key_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	var is_comma := key.keycode == KEY_COMMA and key.is_command_or_control_pressed()
	if key.pressed and not key.echo and is_comma:
		show_settings()
		get_viewport().set_input_as_handled()


func _start_control(port: int) -> void:
	var commands := ControlCommands.new(editor.model)
	commands.is_open = func() -> bool: return editor.visible
	commands.runtime_errors = editor.graph.runtime_errors
	commands.save = editor.save
	var control := ControlServer.new(commands)
	add_child(control)
	var error := control.listen(port)
	if error != "":
		printerr(error)
		Dialogs.show_message(self, error + " The rest works as usual.")


## Arguments look like --name=value.
static func parse_arguments(arguments: PackedStringArray) -> Dictionary:
	var options := {}
	for argument in arguments:
		var parts := argument.trim_prefix("--").split("=", true, 1)
		options[parts[0]] = parts[1] if parts.size() > 1 else ""
	return options


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		guard_changes(quit)


func quit() -> void:
	forget_run()
	get_tree().quit()


func show_start() -> void:
	editor.model.files.close()
	forget_run()
	session.close_project()
	editor.visible = false
	start.refresh()
	start.visible = true
	get_window().title = "vtube-studio"


## Asks about everything that the user could lose, then opens the project.
func open(path: String) -> void:
	guard_changes(func() -> void: _confirm_mode(path, func() -> void: _open_and_offer(path)))


## Runs the action now, or after the user has decided about the unsaved changes.
func guard_changes(action: Callable) -> void:
	if not editor.visible or editor.unsaved_files().is_empty():
		action.call()
		return
	Dialogs.choose(
		self,
		"Save the changes in '%s'?" % "', '".join(editor.unsaved_files()),
		"Save",
		func() -> void:
			if editor.save() == "":
				action.call(),
		"Don't save",
		action
	)


## Another size or rate reopens the virtual camera, and a call may lose it.
func _confirm_mode(path: String, action: Callable) -> void:
	var current := session.project
	if current != null and session.reopening_text() != "":
		var loader := ProjectLoader.new()
		var data := loader.parse(FileAccess.get_file_as_string(path))
		var next := loader.read_output(data, path) if not data.is_empty() else null
		if next != null and (next.size != current.size or next.fps != current.fps):
			var text := "This project has another output format: %s instead of %s.\n%s"
			text = text % [_mode(next), _mode(current), session.reopening_text()]
			Dialogs.confirm(self, text, "Open project", action)
			return
	action.call()


static func _mode(project: Project) -> String:
	return "%dx%d at %d FPS" % [project.size.x, project.size.y, project.fps]


func _open_and_offer(path: String) -> void:
	var copy := _crash_copy(path)
	var errors := _open(path)
	if not errors.is_empty():
		Dialogs.show_message(self, "Cannot open '%s':\n%s" % [path, "\n".join(errors)])
		return
	_offer_recovery(copy)
	if settings.get_value("start_outputs"):
		editor.start_outputs_if_working()


## Returns errors, then nothing changes.
func _open(path: String) -> PackedStringArray:
	path = path.simplify_path()
	var previous := editor.model.path if editor.visible else ""
	var errors := editor.open_project(path)
	if not errors.is_empty():
		return errors
	# The user has already decided about the changes of the previous project, even if it is the same.
	if previous != "":
		ProjectStore.clear_recovery(previous, _recovery_dir())
	_recovered = {}
	_recovered_outputs = {}
	editor.visible = true
	start.visible = false
	editor.graph.grab_focus()
	editor.graph.fit.call_deferred()
	get_window().title = "%s - vtube-studio" % path.get_file().get_basename()
	ProjectLibrary.add_recent(_recent_file(), path)
	ProjectStore.write(_run_file, JSON.stringify({"path": path}))
	return []


## Changes that a crash left. Read them before opening: running outputs start a new copy at once.
func _crash_copy(path: String) -> Dictionary:
	path = path.simplify_path()
	if editor.visible and editor.model.path == path:
		return {}  # the copy belongs to this run, and the user has decided about the changes
	return ProjectStore.load_recovery(path, _recovery_dir())


func _offer_recovery(copy: Dictionary) -> void:
	if copy.is_empty() or ProjectStore.to_text(copy["project"]) == editor.model.to_text():
		forget_recovery()
		write_recovery()  # outputs may go on from the previous project
		return
	Dialogs.choose(
		self,
		"vtube-studio was not closed properly. Restore the unsaved changes?",
		"Restore",
		func() -> void: editor.model.restore(copy["project"]),
		"Discard",
		func() -> void:
			forget_recovery()
			write_recovery()  # outputs may be running already
	)


## The project that was open when the application crashed, or an empty string.
func crashed_project() -> String:
	if not FileAccess.file_exists(_run_file):
		return ""
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(_run_file))
	return data["path"] if data is Dictionary and data.get("path") is String else ""


## Goes on without questions: the user may be in a call.
func restore_after_crash(path: String) -> bool:
	# Before opening: it starts a new copy.
	var copy := ProjectStore.load_recovery(path, _recovery_dir())
	if not _open(path).is_empty():
		return false
	if not copy.is_empty():
		if ProjectStore.to_text(copy["project"]) != editor.model.to_text():
			editor.model.restore(copy["project"])
		for id: Variant in copy["outputs"]:
			session.start_output(str(id), str(copy["outputs"][id]))
	return true


## Keeps the copy up to date while there is something to bring back after a crash.
func write_recovery() -> void:
	if not editor.visible:
		return
	var model := editor.model
	var outputs := session.output_channels()
	if not model.is_modified() and outputs.is_empty():
		if not _recovered.is_empty():
			forget_recovery()
		return
	if is_same(model.state(), _recovered) and outputs == _recovered_outputs:
		return
	var error := ProjectStore.save_recovery(model.path, model.state(), outputs, _recovery_dir())
	if error != "":
		printerr(error)
		return
	_recovered = model.state()
	_recovered_outputs = outputs


func forget_recovery() -> void:
	ProjectStore.clear_recovery(editor.model.path, _recovery_dir())
	_recovered = {}
	_recovered_outputs = {}


## After a normal end there is nothing to restore.
func forget_run() -> void:
	if editor.visible:
		forget_recovery()
	if FileAccess.file_exists(_run_file):
		DirAccess.remove_absolute(_run_file)


func _recent_file() -> String:
	return data_dir.path_join("recent.json")


func _recovery_dir() -> String:
	return data_dir.path_join("recovery")


## A project that cannot work because of errors ends the command, so that scripts can check it.
## Errors that do not touch the outputs are only printed.
func _open_from_command_line(path: String) -> void:
	var copy := _crash_copy(path)
	var errors := _open(path)
	var is_blocked := not errors.is_empty()
	if errors.is_empty():
		errors = editor.model.errors.duplicate()
		is_blocked = editor.model.working == null
		errors.append_array(PackedStringArray(session.live.skipped.values()))
	var failed := session.live.failed_node
	if not is_blocked and failed != "":
		is_blocked = true
		errors.append("node '%s': %s" % [failed, editor.graph.views[failed].error_text()])
	if not errors.is_empty():
		var title := "Cannot open the project '%s':" if is_blocked else "Errors in the project '%s':"
		printerr(title % path)
		for error in errors:
			printerr("  - ", error)
	if is_blocked:
		forget_run()
		get_tree().quit(EXIT_BAD_PROJECT)
		return
	_offer_recovery(copy)
	session.start_all_outputs()
