class_name EditorScreen
extends VBoxContainer
## The window of an open project: a header, the node graph, the scene or the events, and a side panel.
## The panel has the preview, and under it the outputs and the performance, or the inspector.
## Connects the `ProjectModel` that is edited with the `Session` that runs.

signal start_screen_requested
signal open_requested
signal settings_requested

enum Tab { PIPELINE, SCENE, EVENTS }

const SIDE_WIDTH := 400
const MIN_SIDE_WIDTH := 340  # in a small window
const MAX_TITLE := 32  # letters
## The header is full at the smallest window: a wider gap would push the last buttons out.
const HEADER_GAP := 7
const LOG := "Log"
const EXPORT_PROJECT := "Export project..."
## What stops working without the result of an analysis.
const ANALYSES: Dictionary = {
	"mask": "The person mask", "pose": "Face tracking", "expression": "Expression tracking",
	"hands": "Hand tracking",
}
const MAX_NAMES := 3  # of files in a message

var model := ProjectModel.new()
var graph := GraphView.new()
var preview := TextureRect.new()
var start_button: Button
var settings_button: Button
var mute_button: Button
var frame_button: Button
var scene: SceneEditor
var live_show: LiveShow
var events: EventsEditor
var events_side: EventsSide
var frame := FramePanel.new(model)
var outputs := OutputsPanel.new()
var format := FormatPanel.new()
var captures := CapturesPanel.new()
var performance := PerformancePanel.new()
var pipeline_tab: Button
var scene_tab: Button
var events_tab: Button
## What went out of the events together with a deleted object.
var cleaned := AppTheme.label("", 13, 400, AppTheme.LIVE_TEXT)
## Why the picture is not up to date.
var notice := NoticeCard.new("", "Show")
var eyedropper := Eyedropper.new()
var actions: EditorActions
var palette: CommandPalette
var app_log := AppLog.new()
var log_panel := LogPanel.new(app_log)
## With the tabs "Assets", only for the scene, and "Log".
var bottom: BottomPanel
var import_card := ImportCard.new()
## The buttons of the sound nodes.
var sounds := SoundNodes.new(graph, model)
## Where the user holds the mouse, in points of the graph. Godot asks the system for it, so it is right also
## while files are dragged and the window hears no moves.
var pointer: Callable = graph.get_local_mouse_position

var _session: Session
var _log_sources: LogSources
var _seen_errors := 0  # of the log, that were there while it was open
## The name of the project, with a menu.
var project_menu := MenuButton.new()
## A dot after the name of the project.
var unsaved := AppTheme.label("●", 13, 400, AppTheme.METER_LOUD)
var record_button: Button
var _show_problem := Callable()  # opens the place of what `notice` tells about
var _status := AppTheme.label("", 14, 400, AppTheme.TEXT_DIM)
var _pipeline := VBoxContainer.new()  # panels of the Pipeline tab
var _undo: Button
var _redo: Button
var _overlay := Label.new()
var _hint := AppTheme.label("Add an Output node to see the picture.", 14, 400, AppTheme.TEXT_DIM)
var _caption := AppTheme.label("", 13, 400, AppTheme.TEXT_DIM)
var _format := AppTheme.label("", 13, 400, AppTheme.TEXT_DIM)
var _next_stats_ms := 0
var _question: AcceptDialog  # about a file whose name is taken
var _dropped: Array[ProjectFiles.Item] = []  # the files that came last from the file manager
var _skipped_files: PackedStringArray = []  # that came with them
var _skipped_reason := ""  # empty: a scene does not take them
var _skipped: Dictionary = {}  # node id -> error, the running graph works without these nodes
var _failed_node := ""  # the node with the last error of the running graph


func _init(session: Session) -> void:
	_session = session
	live_show = LiveShow.new(session)
	add_child(live_show)
	add_child(sounds)
	sounds.folder = func() -> String: return session.captures_folder
	session.project_closed.connect(sounds.forget)  # before `LiveShow` stops the sound
	scene = SceneEditor.new(model, live_show.scripts, live_show.tracking)
	events = EventsEditor.new(model, live_show.events)
	events_side = EventsSide.new(model, live_show)
	actions = EditorActions.new(self, session)
	palette = CommandPalette.new(actions.places, actions.commands)
	add_child(palette)
	set_anchors_preset(Control.PRESET_FULL_RECT)
	add_theme_constant_override("separation", 0)
	add_child(model)
	add_child(_create_header())
	var split := HSplitContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split.add_theme_constant_override("separation", 4)
	add_child(split)
	graph.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	graph.custom_minimum_size.x = 480
	var tabs := MarginContainer.new()
	tabs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tabs.add_child(graph)
	tabs.add_child(scene)
	tabs.add_child(events)
	tabs.add_child(import_card)
	# The panel of the scene editor serves all tabs here.
	tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tabs.clip_contents = true
	bottom = scene.bottom
	bottom.get_parent().remove_child(bottom)
	bottom.add_tab(LOG, log_panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 0)
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_child(tabs)
	column.add_child(bottom)
	split.add_child(column)
	split.add_child(_create_side())
	split.split_offset = MIN_SIDE_WIDTH - SIDE_WIDTH  # as much wider, if there is room
	show_tab(Tab.PIPELINE)
	show_stats({"fps": 0.0, "total": {}, "stages": {}})


func _ready() -> void:
	sounds.update = live_show.run_sound
	sounds.is_sending = _session.is_sending_sound
	sounds.advised_delay = _session.advised_video_delay
	sounds.video_delay_requested.connect(outputs.video_delay_chosen.emit)
	sounds.start(live_show.sound, live_show.voice, live_show.noise)
	sounds.files_added.connect(func(items: Array[ProjectFiles.Item]) -> void: _dropped = items)
	sounds.recorded.connect(func(path: String) -> void: captures.show_captured(path, ""))
	_log_sources = LogSources.new(app_log, self, _session)
	model.opened.connect(live_show.clear)  # also when it is the same file again
	model.opened.connect(scene.code.clear)
	scene.code.unsaved_changed.connect(_show_state)
	scene.code.reset_requested.connect(live_show.reset)
	model.graph_changed.connect(_run)
	model.params_changed.connect(func(_ids: PackedStringArray) -> void: _run())
	model.scenes_changed.connect(_run)
	model.events_changed.connect(func() -> void: live_show.apply_events(model.working))
	model.changed.connect(func() -> void: cleaned.visible = false)
	model.changed.connect(_show_state)
	model.changed.connect(import_card.clear)
	model.opened.connect(import_card.clear)
	model.files.ask = _ask_about_file
	model.files.busy_changed.connect(_show_import)
	model.files.finished.connect(_on_files_finished)
	model.files.failed.connect(func(text: String) -> void: import_card.show_message(text, false))
	model.files.file_replaced.connect(_on_file_replaced)
	import_card.cancel_requested.connect(model.files.cancel)
	import_card.undo_requested.connect(model.undo)
	get_window().files_dropped.connect(drop_files)
	model.events_cleaned.connect(
		func(text: String) -> void:
			cleaned.text = text + " Undo brings everything back."
			cleaned.visible = true
	)
	graph.tracking = live_show.tracking
	graph.edit(model)
	# After the graph has made its nodes: the running passes may already have pictures for them.
	model.graph_changed.connect(_show_picture)
	graph.scene_requested.connect(open_scene)
	notice.button.pressed.connect(func() -> void: _show_problem.call())
	graph.pick_requested.connect(_start_pick)
	graph.selection_changed.connect(_show_mute)
	graph.selection_changed.connect(_show_frame)
	graph.frame_rename_requested.connect(
		func(id: String) -> void:
			graph.select_only([], [id])
			frame.start_renaming.call_deferred()  # after the click that asked for it
	)
	scene.edit.edit_started.connect(graph.follow_drag)
	events.edit_started.connect(graph.follow_drag)
	events.selection_changed.connect(func() -> void: events_side.show_event(events.selected))
	live_show.shown_changed.connect(_show_picture)
	live_show.sound_error_changed.connect(_show_output.bind(Session.VIRTUAL_MICROPHONE))
	live_show.hotkeys_changed.connect(events_side.show_hotkeys)
	_session.packet_received.connect(scene.receive)
	scene.tracking_panel.watched_changed.connect(
		func(is_watched: bool) -> void: live_show.is_watched = is_watched
	)
	scene.tracking_panel.hands_watched_changed.connect(
		func(is_watched: bool) -> void: live_show.are_hands_watched = is_watched
	)
	scene.tracking_panel.voice_watched_changed.connect(
		func(is_watched: bool) -> void: live_show.is_voice_watched = is_watched
	)
	frame.edit_started.connect(graph.follow_drag)
	format.format_chosen.connect(_change_format)
	outputs.output_toggled.connect(toggle_output)
	captures.record_toggled.connect(toggle_recording)
	captures.photo_requested.connect(_session.take_photo)
	captures.folder_requested.connect(func() -> void: captures.open_folder(_session.captures_folder))
	_session.captured.connect(captures.show_captured)
	outputs.retry_requested.connect(func(id: String) -> void: toggle_output(id, true))
	outputs.install_requested.connect(_session.install_driver)
	_session.picture_replaced.connect(_show_picture)
	_session.output_changed.connect(_on_output_changed)
	_session.tracker_error_changed.connect(_show_tracker_error)
	_session.cameras_listed.connect(graph.set_cameras)
	_session.cameras_listed.connect(events.set_cameras)


## Returns errors that make the file impossible to open; then the old project stays.
func open_project(path: String) -> PackedStringArray:
	var errors := model.load_file(path)
	if errors.is_empty():
		show_tab(Tab.PIPELINE)
		_show_all()
		graph.fit.call_deferred()
		graph.grab_focus()
		_session.request_cameras()
	return errors


func show_tab(tab: Tab) -> void:
	graph.visible = tab == Tab.PIPELINE
	bottom.set_available("Assets", tab == Tab.SCENE)
	scene.visible = tab == Tab.SCENE
	events.visible = tab == Tab.EVENTS
	_pipeline.visible = tab == Tab.PIPELINE
	scene.inspector.get_parent().visible = tab == Tab.SCENE
	events_side.visible = tab == Tab.EVENTS
	pipeline_tab.set_pressed_no_signal(tab == Tab.PIPELINE)
	scene_tab.set_pressed_no_signal(tab == Tab.SCENE)
	events_tab.set_pressed_no_signal(tab == Tab.EVENTS)


func open_scene(id: String) -> void:
	show_tab(Tab.SCENE)
	if id in model.scenes.ids():
		scene.edit.open(id)


## Names of the files with changes that are not saved: the project and its scripts.
func unsaved_files() -> PackedStringArray:
	var result: PackedStringArray = [model.path.get_file()] if model.is_modified() else []
	for path in scene.code.unsaved():
		result.append(path.get_file())
	return result


## Saves the project and all scripts. Returns an error text, or an empty string.
func save() -> String:
	var error := model.save()
	if error == "":
		error = scene.code.save_all()
	if error != "":
		Dialogs.show_message(self, error)
	_show_state()
	return error


## Turns one output on or off. Errors on the way to the outputs block it.
func toggle_output(id: String, on: bool) -> void:
	if not on:
		_session.stop_output(id)
	elif _can_start():
		_session.start_output(id)
	_show_output(id)


## Errors on the way to the outputs block only the start.
func toggle_recording(on: bool) -> void:
	if not on:
		_session.stop_output(Session.RECORDING)
	elif _can_start():
		_session.start_output(Session.RECORDING)
	_show_recording()


## Without questions: a project with errors keeps its outputs off, the errors are on the nodes.
func start_outputs_if_working() -> void:
	if model.working != null and _failed_node == "":
		_session.start_all_outputs()
		_show_state()


func toggle_all_outputs() -> void:
	if not _session.enabled_outputs().is_empty():
		_session.stop_all_outputs()
	elif _can_start():
		_session.start_all_outputs()


## Another size or rate opens the running outputs again, and a call may lose the camera.
func _change_format(new_size: Vector2i, fps: int) -> void:
	var change := func() -> void:
		var error := model.set_output_format(new_size, fps)
		if error != "":
			Dialogs.show_message(self, error)
	var consequences := _session.reopening_text()
	if consequences == "":
		change.call()
		return
	var text := "Change the format to %d×%d at %d fps?\n%s"
	Dialogs.confirm(
		self, text % [new_size.x, new_size.y, fps, consequences], "Change", change
	)


## `stats` come from `Session.take_stats`.
func show_stats(stats: Dictionary) -> void:
	performance.show_stats(stats)
	_overlay.text = performance.summary.text


## Files from the file manager. They become objects of the scene that is shown; over the graph sounds
## become its nodes.
func drop_files(paths: PackedStringArray) -> void:
	if not is_visible_in_tree():
		return
	if graph.visible and _drop_sounds(paths):
		return
	if not scene.visible:
		import_card.show_message("Open the “Scene” tab to add files.", false)
		return
	if scene.edit.scene == "":
		import_card.show_message("Add a scene first, then drop files on it.", false)
		return
	var fits: PackedStringArray = []
	_skipped_files.clear()
	_skipped_reason = ""
	for path in paths:
		if Assets.kind_of(path) in ["", "lut", "pose"]:
			_skipped_files.append(path.get_file())
		else:
			fits.append(path)
	if fits.is_empty():
		import_card.show_message(_skipped_text(), false)
		return
	scene.edit.add_files(
		fits, func(items: Array[ProjectFiles.Item]) -> void: _dropped = items
	)


## Returns false when there are no sounds among the files.
func _drop_sounds(paths: PackedStringArray) -> bool:
	var found: PackedStringArray = []
	var others: PackedStringArray = []
	for path in paths:
		if Assets.kind_of(path) == "sound":
			found.append(path)
		else:
			others.append(path.get_file())
	if found.is_empty():
		return false
	_skipped_files = others
	_skipped_reason = "open the “Scene” tab to add other files."
	var at: Vector2 = pointer.call()
	if not Rect2(Vector2.ZERO, graph.size).has_point(at):
		at = graph.size / 2.0
	sounds.add_files(found, graph.to_graph(at))
	return true


func _skipped_text() -> String:
	if _skipped_files.is_empty():
		return ""
	return "Skipped %s: %s" % [
		_names(_skipped_files), _skipped_reason if _skipped_reason != "" else _scene_formats()
	]


func _scene_formats() -> String:
	var extensions: PackedStringArray = []
	for kind: String in ["model", "avatar", "image", "sound", "script"]:
		extensions.append_array(PackedStringArray(Assets.extensions_of(kind)))
	return "the format is not supported. A scene takes .%s." % ", .".join(extensions)


## "a.glb, b.png and c.png"
static func _names(files: PackedStringArray) -> String:
	if files.size() > MAX_NAMES:
		return "%s and %d more" % [", ".join(files.slice(0, MAX_NAMES)), files.size() - MAX_NAMES]
	if files.size() < 2:
		return "".join(files)
	return "%s and %s" % [", ".join(files.slice(0, -1)), files[-1]]


func _show_import() -> void:
	import_card.show_status(model.files.status())
	if is_instance_valid(_question) and not model.files.is_asking():
		_question.queue_free()  # another project was opened


func _ask_about_file(conflict: ProjectFiles.Conflict, on_answer: Callable) -> void:
	_question = Dialogs.file_conflict(self, conflict, on_answer)


## A file of the project that was only chosen says nothing.
func _on_files_finished(items: Array[ProjectFiles.Item], has_changed: bool) -> void:
	var is_dropped := is_same(items, _dropped)
	var names: PackedStringArray = []
	var folders: PackedStringArray = []
	var lines: PackedStringArray = []
	var is_new := has_changed
	for item in items:
		if item.error != "" and is_dropped:
			lines.append(item.error)
		if item.path == "" or not is_dropped and not item.is_copied:
			continue
		names.append(item.path.get_file())
		var target := item.path.get_slice("/", 0) + "/"
		if item.is_copied and target not in folders:
			folders.append(target)
		is_new = is_new or not item.is_replaced
	if not names.is_empty():
		var text := "%s %s." % ["Added" if is_new else "Updated", _names(names)]
		if not folders.is_empty():
			text += " Copied to %s." % " and ".join(folders)
		lines.insert(0, text)
	if is_dropped and not _skipped_files.is_empty():
		lines.append(_skipped_text())
	if not lines.is_empty():
		import_card.show_message("\n".join(lines), has_changed)


## The model checks itself after this and the project is applied again.
func _on_file_replaced(path: String) -> void:
	_session.live.forget_file(path)
	if scene.runtime != null:
		scene.runtime.reload(path)


func _process(_delta: float) -> void:
	if log_panel.is_visible_in_tree() or app_log.error_count < _seen_errors:
		_seen_errors = app_log.error_count
	bottom.show_count(LOG, app_log.error_count - _seen_errors)
	if model.files.is_busy():
		import_card.show_status(model.files.status())
	if _session.is_recording():
		_show_recording()  # the time goes on
	var now := Time.get_ticks_msec()
	if now < _next_stats_ms:
		return
	if _next_stats_ms > 0:
		var stats := _session.take_stats((now - _next_stats_ms) / 1000.0 + 1.0)
		show_stats(stats)
		if _session.project != null:
			_log_stats(stats)
	_next_stats_ms = now + 1000


## Before the controls: a click on a picture of a node must not select the node.
func _input(event: InputEvent) -> void:
	if eyedropper.handle(event):
		get_viewport().set_input_as_handled()


## The color goes in as if the user had chosen it on the node: one step of the history.
func _start_pick(id: String, key: String) -> void:
	var targets: Array[TextureRect] = [preview]
	for view: NodeView in graph.views.values():
		if view.picture != null:
			targets.append(view.picture)
	eyedropper.start(
		targets,
		func(color: Color) -> void:
			if graph.views.has(id) and graph.views[id].params.has(key):
				graph.views[id].params[key].value_edited.emit("#" + color.to_html(false))
	)


func _unhandled_key_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if not key.pressed or key.echo or not is_visible_in_tree():
		return
	var action := actions.for_key(key)
	if action != null:
		action.run.call()
		get_viewport().set_input_as_handled()


func toggle_performance() -> void:
	_overlay.visible = not _overlay.visible


## Finds places of the project, or commands.
func open_palette(with_commands: bool) -> void:
	if not Input.get_mouse_button_mask():  # not in the middle of a drag
		palette.open(self, with_commands)


static func _log_stats(stats: Dictionary) -> void:
	var line := "stats: fps=%.1f" % stats["fps"]
	for name: String in stats["stages"]:
		line += " %s=%s" % [name, LatencyStats.text(stats["stages"][name])]
	print(line, " total=", LatencyStats.text(stats["total"]))


## Shows the edited project in the picture and in the running outputs.
func _run() -> void:
	var error := live_show.apply(model.working)
	if _output_node() == "":
		# Also when other errors hold the last picture: nothing says any more what to send.
		_session.stop_picture()
	for id: String in _skipped:
		graph.set_runtime_error(id, "")
	_skipped = _session.live.skipped
	for id: String in _skipped:
		graph.set_runtime_error(id, _skipped[id].trim_prefix("node '%s': " % id))
	if _failed_node != "":
		graph.set_runtime_error(_failed_node, "")
	_failed_node = _session.live.failed_node
	if error != "":
		graph.set_runtime_error(_failed_node, error.trim_prefix("node '%s': " % _failed_node))
	_show_tracker_error()
	_show_picture()


func _can_start() -> bool:
	if model.working != null and _failed_node == "":
		return true
	var nodes := model.node_errors.keys()
	if _failed_node != "":
		nodes.append(_failed_node)
	var where := "" if nodes.is_empty() else " in: %s" % ", ".join(nodes)
	Dialogs.show_message(self, "Fix the errors of the project first%s." % where)
	return false


func _show_all() -> void:
	_show_tracker_error()
	_show_picture()
	_show_state()


func _show_state() -> void:
	var title := model.path.get_file().get_basename()
	project_menu.text = title if title.length() <= MAX_TITLE else title.left(MAX_TITLE - 1) + "…"
	project_menu.tooltip_text = model.path
	unsaved.visible = not unsaved_files().is_empty()
	unsaved.tooltip_text = "Unsaved changes: %s" % ", ".join(unsaved_files())
	_undo.disabled = not model.can_undo()
	_redo.disabled = not model.can_redo()
	_show_mute()
	frame.refresh()
	var shown := model.output_format()
	format.show_format(shown.size, int(shown.fps))
	outputs.show_available(_output_node() != "", _node_of("AudioOutput") != "")
	for id: String in outputs.rows:
		_show_output(id)
	var is_on := not _session.enabled_outputs().is_empty()
	start_button.text = "Stop all" if is_on else "Start all"
	start_button.theme_type_variation = "StopButton" if is_on else "PrimaryButton"
	start_button.disabled = _output_node() == "" and _node_of("AudioOutput") == ""
	captures.show_available(_output_node() != "", _node_of("AudioOutput") != "")
	_show_recording()
	_show_note()


## The recording on its panel and in the header, and what the viewers get. The header is on every tab.
func _show_recording() -> void:
	var recording := _session.output(Session.RECORDING)
	captures.show_recording(recording)
	var is_recording := _session.is_recording()
	record_button.text = "REC " + CapturesPanel.time_text(recording) if is_recording else "Record"
	record_button.tooltip_text = "Stop the recording" if is_recording else "Record a video"
	record_button.theme_type_variation = "StopButton" if is_recording else ""
	record_button.disabled = captures.record_button.disabled and not is_recording
	var live: PackedStringArray = []
	var starting: PackedStringArray = []
	var failed: PackedStringArray = []
	for id: String in Session.OUTPUTS:
		match _session.output(id).state:
			Session.OutputState.ON:
				live.append(Session.OUTPUTS[id])
			Session.OutputState.STARTING:
				starting.append(Session.OUTPUTS[id])
			Session.OutputState.FAILED:
				failed.append(Session.OUTPUTS[id])
	var parts: PackedStringArray = []
	if recording.state == Session.OutputState.FAILED:
		parts.append("The video is not recorded")
	for title in failed:
		parts.append("%s doesn't work" % title)
	if not live.is_empty():
		parts.append("Live: %s" % ", ".join(live))
	elif not starting.is_empty():
		parts.append("Starting...")
	_status.text = ". ".join(parts) if not parts.is_empty() else "Outputs are off"
	_status.tooltip_text = _status.text
	_status.add_theme_color_override(
		"font_color", AppTheme.TEXT_DIM if parts.is_empty() else AppTheme.LIVE_TEXT
	)


func _show_mute() -> void:
	mute_button.disabled = graph.mutable_selection().is_empty()
	mute_button.text = "Unmute" if graph.is_selection_muted() else "Mute"


func _show_frame() -> void:
	frame_button.disabled = graph.selected_ids().is_empty()
	var ids := graph.selected_frames()
	var is_alone := ids.size() == 1 and graph.selected_ids().is_empty()
	frame.show_frame(ids[0] if is_alone else "")


func _show_picture() -> void:
	var runner := _session.live.runner
	var node := runner.project.find_type("Output") if runner != null else null
	preview.texture = runner.input_texture(node) if node != null else null
	graph.show_pictures(runner.effects if runner != null else {})
	# The mirror is a parameter of the node, so it changes without new passes.
	var current := _session.project.find_type("Output") if _session.project != null else null
	preview.flip_h = current != null and current.params["mirror_preview"]
	_caption.text = "Preview, mirrored" if preview.flip_h else "Preview"
	var project := _session.project
	_format.text = "%d×%d, %d fps" % [project.size.x, project.size.y, project.fps] if project else ""
	_show_note()


func _show_note() -> void:
	# Other errors are only marked on their nodes: the picture is live.
	var is_broken := model.working == null or _failed_node != ""
	_hint.visible = not is_broken and model.working.find_type("Output") == null
	var has_bad_events := not model.event_problems.is_empty()
	notice.visible = is_broken or _session.tracker_error != "" or has_bad_events
	if not notice.visible:
		return
	if is_broken:
		_show_broken()
	elif _session.tracker_error != "":
		_show_tracker_problem()
	else:
		var problems := model.event_problems
		var lines := PackedStringArray(problems.map(func(problem: Variant) -> String: return str(problem)))
		notice.show_notice("Some events don't work", "\n".join(lines), _short(lines))
		notice.show_action("Show the event")
		var event: String = problems[0].event
		_show_problem = show_event.bind(event)


func _show_broken() -> void:
	var lines: PackedStringArray = []
	for error in model.errors:
		# The rest is shown on the nodes.
		if not error.begins_with("node ") and not error.begins_with("link "):
			lines.append(error)
	var intro := "This is the last working picture. Fix what is marked in red."
	notice.show_notice(
		"The project has errors", "\n".join(PackedStringArray([intro]) + lines),
		intro if lines.is_empty() else intro + "\n" + _short(lines)
	)
	var nodes := model.node_errors.keys()
	var id: String = _failed_node if _failed_node != "" else (nodes[0] if not nodes.is_empty() else "")
	notice.show_action("Show the node" if id != "" else "")
	_show_problem = show_node.bind(id)


## The camera first: without it, the effects do not matter.
func _show_tracker_problem() -> void:
	var lines: PackedStringArray = []
	if _session.camera_error != "":
		lines.append(_session.camera_error)
	for analysis: String in _session.analysis_errors:
		lines.append("%s doesn't work. %s" % [
			ANALYSES.get(analysis, analysis), _session.analysis_errors[analysis]
		])
	var has_camera := _session.camera_error == ""
	notice.show_notice(
		"Some effects don't work" if has_camera else "No picture from the camera",
		"\n".join(lines), _short(lines)
	)
	notice.show_action("" if has_camera else "Choose a camera")
	_show_problem = show_node.bind(_node_of("CameraSource"))


## The first problem in one sentence, and how many there are besides it.
static func _short(lines: PackedStringArray) -> String:
	if lines.is_empty():
		return ""
	var result := NoticeCard.beginning(lines[0])
	return result if lines.size() == 1 else "%s\nAnd %d more." % [result, lines.size() - 1]


func show_log() -> void:
	bottom.open(LOG)
	bottom.state_changed.emit()


func show_event(id: String) -> void:
	show_tab(Tab.EVENTS)
	events.select(id)


## Opens the first node of the type.
func show_node_of(type: String) -> void:
	show_node(_node_of(type))


## Opens the code of the script. The owner is a hint, as in `SceneEdit.select_script`.
func show_script_line(path: String, of_scene: String, object: String, line: int) -> void:
	if scene.edit.select_script(path, of_scene, object):
		show_tab(Tab.SCENE)
		scene.show_script()
		scene.code.refresh()
		scene.code.go_to(line)


## Opens the graph with the node in the middle.
func show_node(id: String) -> void:
	show_tab(Tab.PIPELINE)
	graph.show_node(id)


func _on_output_changed(_id: String) -> void:
	model.files.thumbnails.holds_models = (
		not _session.enabled_outputs().is_empty() or _session.is_recording()
	)
	_show_state()


func _show_output(id: String) -> void:
	outputs.show_output(id, _session.output(id))
	if id == Session.VIRTUAL_MICROPHONE:
		var sound := _node_of("AudioOutput")
		if graph.views.has(sound):
			var lines: PackedStringArray = [live_show.sound_error, _session.output(id).error]
			graph.set_runtime_error(sound, "\n".join(lines).strip_edges())
		return
	var node := _output_node()
	if not graph.views.has(node):
		return
	# The node sums up all outputs.
	var states: PackedStringArray = []
	var errors: PackedStringArray = []
	for each: String in Session.OUTPUTS:
		if each == Session.VIRTUAL_MICROPHONE:
			continue
		var output := _session.output(each)
		states.append("%s: %s" % [Session.OUTPUTS[each], OutputsPanel.STATE_TEXTS[output.state]])
		if output.error != "":
			errors.append(output.error)
	(graph.views[node] as NodeView).show_status("\n".join(states))
	graph.set_runtime_error(node, "\n".join(errors))


## Id of the `Output` node, or an empty string.
func _output_node() -> String:
	return _node_of("Output")


## Id of the first node of the type, or an empty string.
func _node_of(type: String) -> String:
	for id in model.node_ids():
		if model.node_type(id) == type:
			return id
	return ""


func _show_tracker_error() -> void:
	for id in model.node_ids():
		if model.node_type(id) == "CameraSource":
			if id != _failed_node:
				graph.set_runtime_error(id, _session.tracker_error)
	_show_note()


func _create_header() -> Control:
	var header := PanelContainer.new()
	var style := AppTheme.box(AppTheme.PANEL, 0, 10, 8)
	style.border_color = AppTheme.EDGE
	style.border_width_bottom = 1
	header.add_theme_stylebox_override("panel", style)
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", HEADER_GAP)
	header.add_child(bar)
	var home := _add_button(bar, "vtube-studio", actions.start_screen.title, actions.start_screen.run)
	home.theme_type_variation = "TextButton"
	bar.add_child(AppTheme.label("/", 14, 400, AppTheme.TEXT_DIM))
	_setup_project_menu()
	bar.add_child(project_menu)
	unsaved.mouse_filter = Control.MOUSE_FILTER_STOP  # for the tooltip
	bar.add_child(unsaved)
	bar.add_child(VSeparator.new())
	pipeline_tab = _add_button(
		bar, "Pipeline", "How the video is processed", show_tab.bind(Tab.PIPELINE)
	)
	scene_tab = _add_button(
		bar, "Scene", "Objects, lights and cameras of the scenes", show_tab.bind(Tab.SCENE)
	)
	events_tab = _add_button(
		bar, "Events", "What happens by a key, a smile or a timer", show_tab.bind(Tab.EVENTS)
	)
	for tab: Button in [pipeline_tab, scene_tab, events_tab]:
		tab.toggle_mode = true
		tab.theme_type_variation = "ModeButton"
	bar.add_child(VSeparator.new())
	# Only icons: the header must fit into the smallest window.
	_undo = _add_button(bar, "", "Undo, %s" % actions.undo.keys, actions.undo.run)
	_undo.icon = AppTheme.undo_icon(false)
	_redo = _add_button(bar, "", "Redo, %s" % actions.redo.keys, actions.redo.run)
	_redo.icon = AppTheme.undo_icon(true)
	_add_graph_buttons()
	var space := Control.new()
	space.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(space)
	_status.clip_text = true
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status.size_flags_stretch_ratio = 4.0
	bar.add_child(_status)
	record_button = _add_button(
		bar, "Record", "", func() -> void: toggle_recording(not _session.is_recording())
	)
	_add_button(bar, "Save", actions.save.keys, actions.save.run)
	settings_button = _add_button(
		bar, "", "Settings of the application, Ctrl+,", actions.settings.run
	)
	settings_button.icon = AppTheme.gear_icon()
	start_button = _add_button(bar, "Start all", "Turn all outputs on or off", toggle_all_outputs)
	start_button.custom_minimum_size.x = 110
	return header


## Next to the zoom, above the nodes that they change.
func _add_graph_buttons() -> void:
	var bar := graph.get_menu_hbox()
	var add := _add_button(
		bar, "Add node", actions.add_node.keys, actions.add_node.run, actions.add_node.keys
	)
	mute_button = _add_button(
		bar, "Unmute", "Video or a mask goes through a muted node unchanged, M", actions.mute.run
	)
	frame_button = _add_button(
		bar, "Frame", "Put a frame around the selected nodes, Ctrl+J", actions.frame.run
	)
	frame_button.disabled = true
	var line := VSeparator.new()
	bar.add_child(line)
	var place := 0
	for control: Control in [add, mute_button, frame_button, line]:
		control.custom_minimum_size.y = 0
		bar.move_child(control, place)
		place += 1


## Takes as much place as a text with an arrow: the hovered background goes over the gaps.
func _setup_project_menu() -> void:
	project_menu.flat = false
	project_menu.focus_mode = Control.FOCUS_ALL
	project_menu.custom_minimum_size.y = 40
	project_menu.add_theme_font_override("font", AppTheme.font(500))
	for state: String in ["normal", "hover", "pressed", "hover_pressed"]:
		var style := AppTheme.box(Color.TRANSPARENT if state == "normal" else AppTheme.BUTTON, 6, 0, 6)
		style.expand_margin_left = HEADER_GAP - 2
		style.expand_margin_right = HEADER_GAP - 2
		project_menu.add_theme_stylebox_override(state, style)
	project_menu.icon = AppTheme.get_theme().get_icon("arrow", "OptionButton")
	project_menu.icon_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	project_menu.add_theme_constant_override("h_separation", 4)
	var popup := project_menu.get_popup()
	popup.add_item(EXPORT_PROJECT)
	popup.add_item(ParamControl.SHOW_IN_FOLDER)
	for action: EditorAction in [actions.go_to, actions.show_commands]:
		popup.add_item("%s  %s" % [action.title, EditorAction.keys_text(action.keys)])
	popup.add_item(actions.open.title)
	popup.index_pressed.connect(
		func(index: int) -> void:
			match index:
				0:
					export_project()
				1:
					model.files.show_file(model.path)
				2:
					actions.go_to.run.call_deferred()  # after the menu has closed
				3:
					actions.show_commands.run.call_deferred()
				4:
					actions.open.run.call()
	)


## What is on the screen goes into the archive, also when it is not saved.
func export_project() -> ExportDialog:
	model.end_gesture()
	var dialog := ExportDialog.new(ProjectExport.new(model, scene.code.unsaved_texts()))
	dialog.exported.connect(
		func(target: String) -> void: import_card.show_message("Exported %s." % target.get_file(), false)
	)
	dialog.owner_requested.connect(show_owner)
	add_child(dialog)
	dialog.popup_centered()
	return dialog


## Opens the place in the project that refers to a file.
func show_owner(usage: AssetUsage) -> void:
	if usage.event != "":
		show_tab(Tab.EVENTS)
		events.select(usage.event)
	elif usage.scene != "":
		open_scene(usage.scene)
		scene.edit.select(usage.object)
	else:
		show_tab(Tab.PIPELINE)
		graph.select_only([usage.node])


func _create_side() -> Control:
	var side := PanelContainer.new()
	side.custom_minimum_size.x = MIN_SIDE_WIDTH
	side.add_theme_stylebox_override("panel", AppTheme.box(AppTheme.PANEL, 0, 0, 0))
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 0)
	side.add_child(column)
	column.add_child(_create_preview())
	var caption := PanelContainer.new()
	caption.add_theme_stylebox_override("panel", AppTheme.box(AppTheme.PANEL_DARK, 0, 20, 9))
	var line := HBoxContainer.new()
	_caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.add_child(_caption)
	line.add_child(_format)
	caption.add_child(line)
	column.add_child(caption)

	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 16)
	cleaned.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	cleaned.visible = false
	content.add_child(cleaned)
	content.add_child(notice)
	var inspector := VBoxContainer.new()
	inspector.add_theme_constant_override("separation", 16)
	inspector.add_child(scene.inspector)
	inspector.add_child(scene.tracking_panel)
	content.add_child(inspector)
	content.add_child(events_side)
	_pipeline.add_theme_constant_override("separation", 16)
	_pipeline.add_child(frame)
	_pipeline.add_child(format)
	_pipeline.add_child(outputs)
	_pipeline.add_child(captures)
	_pipeline.add_child(performance)
	content.add_child(_pipeline)
	var scroll := AppTheme.scroll(content, 20, 16)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(scroll)
	return side


func _create_preview() -> Control:
	var area := ColorRect.new()
	area.color = AppTheme.EDGE
	area.custom_minimum_size.y = SIDE_WIDTH * 9.0 / 16.0
	area.resized.connect(
		func() -> void:
			# A wide panel must not push the outputs out of a low window.
			area.custom_minimum_size.y = minf(area.size.x * 9.0 / 16.0, size.y / 2.0)
	)
	preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	var material := ShaderMaterial.new()
	material.shader = preload("res://shaders/opaque.gdshader")
	preview.material = material
	preview.set_anchors_preset(Control.PRESET_FULL_RECT)
	area.add_child(preview)
	_hint.set_anchors_preset(Control.PRESET_FULL_RECT)
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	area.add_child(_hint)
	_overlay.add_theme_color_override("font_outline_color", Color.BLACK)
	_overlay.add_theme_constant_override("outline_size", 6)
	_overlay.visible = false
	_overlay.position = Vector2(16, 12)
	area.add_child(_overlay)
	return area


## `keys` are shown on the button after its text, dimmed.
static func _add_button(
	bar: Container, text: String, tooltip: String, action: Callable, keys: String = ""
) -> Button:
	var button := Button.new()
	button.text = text
	button.tooltip_text = tooltip
	button.custom_minimum_size.y = 40
	button.pressed.connect(action)
	if keys != "":
		var hint := AppTheme.label(keys, 14, 400, AppTheme.TEXT_DIM)
		hint.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		hint.offset_right = -14
		hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		button.add_child(hint)
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		var font := AppTheme.font()
		var width := font.get_string_size(text + "  " + keys, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
		button.custom_minimum_size.x = width + 30
	bar.add_child(button)
	return button
