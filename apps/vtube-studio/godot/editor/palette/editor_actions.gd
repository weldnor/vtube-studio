class_name EditorActions
extends RefCounted
## All that `CommandPalette` offers. The buttons of the header and the keys that work on every tab take
## their actions from here too.

const SOURCE := "palette"  # of the changes on the air, see `Commands`

## For the buttons, and for the keys that work on every tab.
var start_screen: EditorAction
var undo: EditorAction
var redo: EditorAction
var open: EditorAction
var save: EditorAction
var settings: EditorAction
var performance: EditorAction
var go_to: EditorAction
var show_commands: EditorAction
var add_node: EditorAction
var mute: EditorAction
var frame: EditorAction

var _screen: EditorScreen
var _session: Session
var _model: ProjectModel
var _graph: GraphView
var _scene: SceneEditor
var _everywhere: Array[EditorAction] = []  # their keys work on every tab


func _init(screen: EditorScreen, session: Session) -> void:
	_screen = screen
	_session = session
	_model = screen.model
	_graph = screen.graph
	_scene = screen.scene
	start_screen = EditorAction.new("Back to the start screen", screen.start_screen_requested.emit)
	undo = EditorAction.new("Undo", _undo.bind(false), "Ctrl+Z").when(
		func() -> bool: return _is_posing() or _model.can_undo()
	)
	redo = EditorAction.new("Redo", _undo.bind(true), "Ctrl+Shift+Z").when(
		func() -> bool: return _is_posing() or _model.can_redo()
	)
	open = EditorAction.new("Open another project...", screen.open_requested.emit)
	save = EditorAction.new("Save the project and its scripts", screen.save, "Ctrl+S")
	settings = EditorAction.new("Settings of the application", screen.settings_requested.emit, "Ctrl+,")
	performance = EditorAction.new(
		"Show or hide FPS and latency over the preview", screen.toggle_performance, "F3"
	)
	go_to = EditorAction.new("Go to...", screen.open_palette.bind(false), "Ctrl+P").found_by("find search")
	show_commands = EditorAction.new("Command palette...", screen.open_palette.bind(true), "Ctrl+Shift+P")
	add_node = EditorAction.new(
		"Add node...", func() -> void: _graph.open_menu(_graph.size / 4.0), "Shift+A"
	)
	mute = EditorAction.new("Mute or unmute the selected nodes", _graph.toggle_mute, "M").when(
		func() -> bool: return _graph.visible and not _graph.mutable_selection().is_empty()
	)
	frame = EditorAction.new(
		"Put a frame around the selected nodes", _graph.frame_selected, "Ctrl+J"
	).when(_has_nodes)
	_everywhere = [save, performance, go_to, show_commands]


## The action that a key starts on every tab, or null.
func for_key(event: InputEventKey) -> EditorAction:
	var name := KeyNames.from_event(event).replace("Cmd", "Ctrl")
	for action in _everywhere:
		if action.keys == name and event.is_command_or_control_pressed() == ("Ctrl" in name):
			return action
	return null


## Scenes, objects, nodes, events and scripts of the project.
func places() -> Array[EditorAction]:
	var result: Array[EditorAction] = []
	var scripts := {}  # full path -> as it is in the project
	for scene in _model.scenes.ids():
		var title := _model.scenes.title(scene)
		result.append(EditorAction.new(title, _screen.open_scene.bind(scene)).described("Scene"))
		_note_script(_model.scenes.value(scene, "script"), scripts)
		for data: Dictionary in _model.scenes.objects(scene):
			var type := str(data.get("type"))
			var color: Color = AppTheme.OBJECT_COLORS.get(type, AppTheme.TEXT_DIM)
			var action := EditorAction.new(
				_model.scenes.object_title(scene, data["id"]), _show_object.bind(scene, data["id"])
			)
			result.append(action.described("Object in %s" % title, AppTheme.color_swatch(color)))
			_note_script(data.get("script"), scripts)
	for id in _model.node_ids():
		var type := _model.node_type(id)
		var is_known := NodeRegistry.TYPES.has(type)
		var action := EditorAction.new(NodeRegistry.title(type) if is_known else type, _show_node.bind(id))
		action.described(
			"Node %s" % id, AppTheme.swatch(NodeRegistry.TYPES[type]["category"]) if is_known else null
		)
		result.append(action)
	for id in _model.events.ids():
		var action := EditorAction.new(_model.events.title(id), _show_event.bind(id))
		result.append(action.described("Event, %s" % EventsEditor.cause(_model.events.trigger(id))))
	for path: String in scripts:
		var action := EditorAction.new(path.get_file(), _show_script.bind(path))
		var icon := AppTheme.script_icon(AppTheme.FILE_COLORS["script"])
		result.append(action.described("Script %s" % scripts[path], icon))
	return result


## Everything that can be done now.
func commands() -> Array[EditorAction]:
	var all: Array[EditorAction] = []
	all.append_array(_of_outputs())
	all.append_array(_of_project())
	all.append_array(_of_graph())
	all.append_array(_of_scene())
	all.append_array(_of_events())
	all.append_array(_on_air())
	return all.filter(func(action: EditorAction) -> bool: return action.is_available())


func _of_outputs() -> Array[EditorAction]:
	var has_enabled := func() -> bool: return not _session.enabled_outputs().is_empty()
	var can_start := func() -> bool: return not _screen.start_button.disabled and not has_enabled.call()
	var result: Array[EditorAction] = [
		EditorAction.new("Start all outputs", _screen.toggle_all_outputs).when(can_start).live(),
		EditorAction.new("Stop all outputs", _screen.toggle_all_outputs).when(has_enabled).live(),
	]
	for id: String in Session.OUTPUTS:
		var is_on := id in _session.enabled_outputs()
		var action := EditorAction.new(
			("Turn off: %s" if is_on else "Turn on: %s") % Session.OUTPUTS[id],
			_screen.toggle_output.bind(id, not is_on)
		)
		var source := "AudioOutput" if id == Session.VIRTUAL_MICROPHONE else "Output"
		result.append(action.when(func() -> bool: return is_on or _has_node(source)).live())
	var is_recording := _session.is_recording()
	result.append_array([
		EditorAction.new(
			"Stop the recording" if is_recording else "Record a video",
			_screen.toggle_recording.bind(not is_recording)
		).when(func() -> bool: return is_recording or _has_node("Output")),
		EditorAction.new("Take a photo", _session.take_photo).when(_has_node.bind("Output")),
		EditorAction.new(
			"Open the folder with photos and videos", _screen.captures.folder_requested.emit
		),
	])
	return result


func _of_project() -> Array[EditorAction]:
	var tabs := EditorScreen.Tab
	return [
		save, undo, redo, go_to,
		EditorAction.new("Show the pipeline", _screen.show_tab.bind(tabs.PIPELINE)).found_by("tab graph nodes"),
		EditorAction.new("Show the scene", _screen.show_tab.bind(tabs.SCENE)).found_by("tab objects"),
		EditorAction.new("Show the events", _screen.show_tab.bind(tabs.EVENTS)).found_by("tab"),
		EditorAction.new("Show the assets", _show_assets).found_by("files library tab"),
		performance, open,
		EditorAction.new(EditorScreen.EXPORT_PROJECT, _screen.export_project).found_by("zip archive"),
		EditorAction.new(
			"Show the project in its folder", func() -> void: _model.files.show_file(_model.path)
		),
		settings, start_screen,
	]


func _of_graph() -> Array[EditorAction]:
	var result: Array[EditorAction] = [
		mute, frame,
		EditorAction.new("Take the selected nodes out of the frame", _graph.unframe_selected, "Alt+P")
			.when(_has_nodes),
		EditorAction.new("Duplicate the selected nodes", _graph.duplicate_selected, "Shift+D")
			.when(_has_nodes),
		EditorAction.new("Take the selected nodes out of the chain", _graph.detach_selected, "Alt+D")
			.when(_has_nodes),
		EditorAction.new("Delete the selected nodes", _graph.remove_selected, "X")
			.when(func() -> bool: return _has_nodes.call() or _has_frame()),
		EditorAction.new(
			"Rename the frame",
			func() -> void: _graph.frame_rename_requested.emit(_graph.selected_frames()[0]), "F2"
		).when(_has_frame),
		EditorAction.new("Fit the whole graph", _graph.fit).when(func() -> bool: return _graph.visible),
	]
	for type: String in NodeRegistry.TYPES:
		var spec: Dictionary = NodeRegistry.TYPES[type]
		var action := EditorAction.new("Add node: %s" % spec["title"], _add_node.bind(type))
		action.described("", AppTheme.swatch(spec["category"]))
		action.found_by("%s %s %s" % [type, spec["category"], spec.get("keywords", "")])
		result.append(action.when(_model.can_add.bind(type)))
	return result


func _of_scene() -> Array[EditorAction]:
	var edit := _scene.edit
	var has_object := func() -> bool:
		return _scene.visible and edit.selected != "" and not _scene.pose.is_open
	var result: Array[EditorAction] = [
		EditorAction.new("Show the 3D view", _scene.show_mode.bind(false)).when(_is_scene_shown),
		EditorAction.new("Show the 2D view", _scene.show_mode.bind(true)).when(_is_scene_shown),
		EditorAction.new("Show the script", _scene.open_script).when(_is_scene_shown).found_by("code lua"),
		_tool("Move", Gizmo.Tool.MOVE, "W"),
		_tool("Rotate", Gizmo.Tool.ROTATE, "E"),
		_tool("Scale", Gizmo.Tool.SCALE, "R"),
		EditorAction.new("Rename the object", _scene.panel.start_renaming, "F2").when(has_object),
		EditorAction.new("Duplicate the object", edit.duplicate_selected, "Shift+D").when(has_object),
		EditorAction.new("Delete the object", edit.remove_selected, "X").when(has_object),
		EditorAction.new("New scene", _add_scene).found_by("add"),
	]
	for choice in _scene.panel.add_choices():
		if choice.type == "" or edit.why_not_add(choice.type) != "":
			continue
		var action := EditorAction.new("Add object: %s" % choice.title, _add_object.bind(choice.run))
		var icon := AppTheme.color_swatch(AppTheme.OBJECT_COLORS[choice.type])
		result.append(action.described(SceneRegistry.title(choice.type), icon))
	return result


func _of_events() -> Array[EditorAction]:
	var events := _screen.events
	var has_event := func() -> bool: return events.visible and events.selected != ""
	return [
		EditorAction.new("Add event", _add_event).found_by("new"),
		EditorAction.new("Duplicate the event", events.duplicate_selected, "Shift+D").when(has_event),
		EditorAction.new("Delete the event", events.remove_selected, "X").when(has_event),
	]


## What the viewers see at once and the project does not keep.
func _on_air() -> Array[EditorAction]:
	var show := _screen.live_show
	var result: Array[EditorAction] = []
	if show.commands.base == null:
		return result
	for id in _model.events.ids():
		var action := EditorAction.new("Run event: %s" % _model.events.title(id), show.events.test.bind(id))
		action.described(EventsEditor.cause(_model.events.trigger(id))).found_by("test start")
		result.append(action.when(_screen.events_side.can_test.bind(id)).live())
	var shown := show.commands.shown_scenes()
	if show.commands.scene_node() != "":
		for scene in _model.scenes.ids():
			if scene not in shown:
				result.append(_try("Show scene: %s" % _model.scenes.title(scene), "",
					show.commands.show_scene.bind(SOURCE, scene)))
	var poses := _named(ModelLibrary.built_in_poses() + _model.files.list(Assets.POSE_EXTENSIONS))
	for scene in shown:
		for data: Dictionary in _model.scenes.objects(scene):
			var id: String = data["id"]
			var title := _model.scenes.object_title(scene, id)
			if data.get("type") == "avatar":
				for pose: Array in poses:
					result.append(_try("Play pose: %s" % pose[1], title,
						show.commands.play_pose.bind(scene, id, pose[0])))
			elif data.get("type") == "model":
				for clip in _clips(scene, id):
					result.append(_try("Play animation: %s" % clip, title,
						show.commands.play.bind(scene, id, clip)))
	for sound: Array in _named(_model.files.list(Assets.SOUND_EXTENSIONS)):
		result.append(_try("Play sound: %s" % sound[1], "", show.commands.play_sound.bind(sound[0], 0.0)))
	result.append(
		EditorAction.new("Reset what events, scripts and commands changed", show.reset).live()
	)
	return result


## `command` returns an error text, or an empty string.
func _try(title: String, note: String, command: Callable) -> EditorAction:
	var run := func() -> void:
		var error: String = command.call()
		if error != "":
			_screen.import_card.show_message(error, false)
	return EditorAction.new(title, run).described(note).live()


## [[path, title], ...]
static func _named(paths: PackedStringArray) -> Array:
	return Array(paths).map(func(path: String) -> Array: return [path, ModelLibrary.title(path)])


func _clips(scene: String, object: String) -> PackedStringArray:
	var runtime: SceneRuntime = _session.live.stage.runtimes.get(scene)
	var found: SceneObject = runtime.objects.get(object) if runtime != null else null
	return found.clips() if found != null else PackedStringArray()


func _tool(name: String, tool: Gizmo.Tool, keys: String) -> EditorAction:
	var button: Button = _scene.tool_buttons[tool]
	return EditorAction.new("%s tool" % name, _scene.show_tool.bind(tool), keys).when(
		button.is_visible_in_tree
	)


func _is_scene_shown() -> bool:
	return _scene.visible


func _is_posing() -> bool:
	return _scene.visible and _scene.pose.is_open


## A pose that is being made has steps of its own.
func _undo(is_redo: bool) -> void:
	if _is_posing():
		if is_redo:
			_scene.pose.redo()
		else:
			_scene.pose.undo()
	elif is_redo:
		_model.redo()
	else:
		_model.undo()


func _has_nodes() -> bool:
	return _graph.visible and not _graph.selected_ids().is_empty()


func _has_frame() -> bool:
	return _graph.visible and _graph.selected_frames().size() == 1


func _has_node(type: String) -> bool:
	return Array(_model.node_ids()).any(
		func(id: String) -> bool: return _model.node_type(id) == type
	)


func _add_node(type: String) -> void:
	_screen.show_tab(EditorScreen.Tab.PIPELINE)
	_graph.add_node(type, _graph.to_graph(_graph.size / 2.0))


func _add_object(add: Callable) -> void:
	_screen.show_tab(EditorScreen.Tab.SCENE)
	add.call()


func _add_scene() -> void:
	_screen.show_tab(EditorScreen.Tab.SCENE)
	_scene.edit.add_scene()


func _add_event() -> void:
	_screen.show_tab(EditorScreen.Tab.EVENTS)
	_screen.events.add_event()


func _show_assets() -> void:
	_screen.show_tab(EditorScreen.Tab.SCENE)
	_scene.bottom.open("Assets")


func _show_object(scene: String, id: String) -> void:
	_screen.open_scene(scene)
	_scene.edit.select(id)


func _show_node(id: String) -> void:
	_screen.show_tab(EditorScreen.Tab.PIPELINE)
	_graph.show_node(id)


func _show_event(id: String) -> void:
	_screen.show_tab(EditorScreen.Tab.EVENTS)
	_screen.events.select(id)


func _show_script(path: String) -> void:
	_screen.show_tab(EditorScreen.Tab.SCENE)
	if _scene.edit.select_script(path, "", ""):
		_scene.open_script()


func _note_script(value: Variant, scripts: Dictionary) -> void:
	if value is String and value != "":
		scripts[_model.files.resolve(value)] = value
