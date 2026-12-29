class_name SceneEditor
extends HSplitContainer
## The "Scene" tab: the tree of objects and the views. The inspector is made here too, but the
## window puts it into its side panel. Shows a copy of the scene that runs only while the tab is
## open, so nothing here can get on the air besides the changes of the project.

const FRAME_MS := 33
const HINT_3D := (
	"Right button with WASD to fly, middle button to orbit, F to frame the selection, Ctrl to snap"
)
const HINT_POSE := (
	"Click a joint, then turn it with the circles, Ctrl to snap. The hips can be moved too: W and E"
)
const LONG_AGO := -1

var edit: SceneEdit
var pose: PoseEdit
var still := StillFrame.new()
var panel: SceneTreePanel
var inspector: SceneInspector
var tracking_panel: TrackingPanel
var view_3d: SceneView3D
var view_2d: SceneView2D
## The copy, or null while the tab is closed.
var runtime: SceneRuntime
var code: ScriptView
var mode_buttons: Dictionary = {}  # is it 2D -> Button
var script_button: Button
var tool_buttons: Dictionary = {}  # Gizmo.Tool -> Button
var live_button := Button.new()
var refresh_button := Button.new()
## Under the view in every mode.
var bottom := BottomPanel.new()
var assets: AssetsPanel
## Animations of the copy, the air has its own.
var play_button := Button.new()

var _tracking: Tracking
var _links: LinkHost
var _scene: Dictionary = {}  # what the copy shows, without the links
var _linked: Dictionary = {}  # what the links have given to the copy
var _held: Dictionary = {}  # the channels that a drag has stopped
var _is_flat_mode := false
var _is_script_mode := false  # the code is shown instead of the 3D or 2D view
var _next_frame_ms := LONG_AGO
var _tools := HBoxContainer.new()
var _state := AppTheme.label("", 13, 400, AppTheme.TEXT_DIM)
var _footer := PanelContainer.new()
var _hint := AppTheme.label(HINT_3D, 13, 400, AppTheme.TEXT_DIM)
var _message := AppTheme.label("", 13, 400, AppTheme.ERROR_LINE)
var _load_error := ""
var _avatar_state: Array = []  # of the selected object, and errors of all: they come later
var _refused := ""
var _size := Vector2i(1280, 720)
var _fov := 63.0


## Without `scripts` nothing runs, for tests of the editor alone.
func _init(
	model: ProjectModel, scripts: ScriptHost = null, tracking: Tracking = null
) -> void:
	_tracking = tracking if tracking != null else Tracking.new()
	_links = LinkHost.new(_tracking)
	tracking_panel = TrackingPanel.new(_tracking)
	if scripts == null:
		scripts = ScriptHost.new()
	edit = SceneEdit.new(model)
	edit.get_tracked = func() -> Dictionary: return runtime.tracked_places() if runtime != null else {}
	pose = PoseEdit.new(edit)
	panel = SceneTreePanel.new(edit, scripts)
	code = ScriptView.new(edit, scripts)
	assets = AssetsPanel.new(edit)
	bottom.add_tab("Assets", assets)
	inspector = SceneInspector.new(edit, _tracking, pose)
	inspector.pose_edit_requested.connect(edit_pose)
	inspector.get_clips = _clips
	inspector.get_avatar = _avatar
	inspector.script_edit_requested.connect(open_script)
	inspector.script_new_requested.connect(
		func() -> void:
			show_script()
			code.create()
	)
	inspector.script_choose_requested.connect(code.choose_file)
	panel.script_requested.connect(
		func(object: String) -> void:
			edit.select(object)
			open_script()
	)
	scripts.state_changed.connect(func() -> void: panel.refresh.call_deferred())
	view_3d = SceneView3D.new(edit, still, pose)
	view_3d.get_avatar = _avatar
	pose.changed.connect(_on_pose_changed)
	view_2d = SceneView2D.new(edit)
	add_theme_constant_override("separation", 4)
	add_child(panel)
	add_child(_create_center())
	edit.changed.connect(_on_selection)
	edit.refused.connect(
		func(reason: String) -> void:
			_refused = reason
			_show_message()
	)
	model.scenes_changed.connect(refresh)
	model.graph_changed.connect(refresh)
	model.params_changed.connect(func(_ids: PackedStringArray) -> void: refresh())
	still.taken.connect(_show_still)
	show_mode(false)
	show_live(true)
	show_tool(Gizmo.Tool.MOVE)


## Brings everything in line with the project.
func refresh() -> void:
	_refused = ""
	edit.refresh()
	_refresh_view()
	panel.refresh()
	inspector.refresh()
	code.refresh()


## From the tracker. Frames are taken only while somebody looks at them. During a drag the picture
## stays: an object on the head must not run away from the mouse.
func receive(packet: Protocol.Packet) -> void:
	if runtime == null or still.is_live and (view_3d.is_dragging() or view_2d.is_dragging()):
		return
	still.receive(packet)
	_show_state()


## Follows the camera, or works on a still frame.
func show_live(is_live: bool) -> void:
	still.is_live = is_live
	live_button.set_pressed_no_signal(is_live)
	refresh_button.visible = not is_live and not _is_script_mode
	_show_state()


## Runs the animations of the copy from the beginning, or puts everything back to its place.
func show_playing(is_playing: bool) -> void:
	play_button.set_pressed_no_signal(is_playing)
	play_button.text = "Stop" if is_playing else "Play"
	if runtime != null:
		runtime.is_playing = is_playing
		_next_frame_ms = LONG_AGO


func show_mode(is_flat: bool) -> void:
	_is_flat_mode = is_flat
	_is_script_mode = false
	_show_view()


## The code of the selected object, or of the scene.
func show_script() -> void:
	_is_script_mode = true
	_show_view()


func open_script() -> void:
	show_script()
	code.focus_code.call_deferred()


## Shows the skeleton of the selected avatar instead of its fields.
func edit_pose() -> void:
	if _is_flat_mode or _is_script_mode:
		show_mode(false)
	show_tool(Gizmo.Tool.ROTATE)
	pose.open(_avatar())


func _on_pose_changed() -> void:
	view_3d.finish_drag_of_closed_pose()
	_show_hint()
	_next_frame_ms = LONG_AGO


func _show_hint() -> void:
	if _is_flat_mode:
		_hint.text = SceneView2D.HINT
	else:
		_hint.text = HINT_POSE if pose.is_open else HINT_3D


func _show_view() -> void:
	var is_flat := _is_flat_mode
	view_3d.activate(not is_flat and not _is_script_mode)
	view_2d.activate(is_flat and not _is_script_mode)
	code.visible = _is_script_mode
	code.bar.visible = _is_script_mode
	for control: Control in [_state, play_button, live_button]:
		control.visible = not _is_script_mode
	refresh_button.visible = not still.is_live and not _is_script_mode
	script_button.set_pressed_no_signal(_is_script_mode)
	if runtime != null:
		runtime.show_backdrop(is_flat)
	for key: bool in mode_buttons:
		mode_buttons[key].set_pressed_no_signal(key == is_flat and not _is_script_mode)
	_tools.visible = not is_flat and not _is_script_mode
	_hint.visible = not _is_script_mode
	_show_message()
	_show_hint()
	_next_frame_ms = LONG_AGO


func show_tool(tool: Gizmo.Tool) -> void:
	view_3d.set_tool(tool)
	for key: Gizmo.Tool in tool_buttons:
		tool_buttons[key].set_pressed_no_signal(key == tool)


func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED or what == NOTIFICATION_ENTER_TREE:
		if is_inside_tree() and is_visible_in_tree():
			_open()
		else:
			_close()
	elif what == NOTIFICATION_EXIT_TREE:
		_close()


func _process(_delta: float) -> void:
	if runtime == null or Time.get_ticks_msec() < _next_frame_ms:
		return
	if _is_script_mode:
		return
	_next_frame_ms = Time.get_ticks_msec() + FRAME_MS
	_watch_avatars()
	runtime.tracking = _tracking if still.is_live else null
	var is_dragging := view_3d.is_dragging() or view_2d.is_dragging()
	runtime.holds_avatars = is_dragging and not pose.is_open
	_show_posing()
	_follow_links()
	runtime.set_pose(still.pose, true)
	for side: String in still.hands:
		runtime.set_hand(side, still.hands[side], true)
	runtime.prepare()
	if _is_flat_mode:
		view_2d.render()
	else:
		view_3d.render()


## The copy of the character stands as the pose that is being made.
func _show_posing() -> void:
	if pose.is_open and not pose.fits():
		pose.leave()
	for object: SceneObject in runtime.objects.values():
		var avatar := object.content as SceneAvatar
		if avatar == null:
			continue
		var wanted := pose.motion() if pose.is_open and object.id == edit.selected else null
		if avatar.posing != wanted:
			avatar.posing = wanted


## Characters load in the background.
func _watch_avatars() -> void:
	var avatar := _avatar()
	var state := [
		avatar != null and avatar.is_loading(), avatar.model if avatar != null else null,
		runtime.load_errors(), _tracking.voice_error,
	]
	if state != _avatar_state:
		_avatar_state = state
		inspector.show_avatar()
		_show_message()


## On a still frame everything is at its saved place. A drag stops the channels, and the object moves
## only with the mouse.
func _follow_links() -> void:
	if not (view_3d.is_dragging() or view_2d.is_dragging()):
		_held = {}
	elif _held.is_empty():
		_held = _links.snapshot(_scene)
	var values := _links.evaluate(_scene, _held) if still.is_live and not _scene.is_empty() else {}
	if values != _linked:
		_linked = values
		runtime.set_temporary(values)


func _unhandled_key_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if not key.pressed or not is_visible_in_tree():
		return
	var focused := get_viewport().gui_get_focus_owner()
	if key.is_command_or_control_pressed() and key.keycode == KEY_Z:
		# A field undoes its own text.
		if focused is LineEdit and (focused as LineEdit).is_editing() or focused is TextEdit:
			return
		if pose.is_open:
			if key.shift_pressed:
				pose.redo()
			else:
				pose.undo()
		elif key.shift_pressed:
			edit.model.redo()
		else:
			edit.model.undo()
		get_viewport().set_input_as_handled()
		return
	if focused is LineEdit or focused is TextEdit or key.echo or view_3d.is_looking():
		return
	if focused != null and bottom.is_ancestor_of(focused):
		return  # the keys would change the object, not the chosen file
	var is_dragging := view_3d.is_dragging() or view_2d.is_dragging()
	var is_3d := not _is_flat_mode and not _is_script_mode
	match key.get_keycode_with_modifiers():
		_ when is_dragging:
			return
		KEY_ESCAPE when pose.is_open:
			pose.select("")
		KEY_X, KEY_DELETE, KEY_F2, KEY_MASK_SHIFT | KEY_D when pose.is_open:
			return  # they would change the avatar itself
		KEY_W when is_3d:
			show_tool(Gizmo.Tool.MOVE)
		KEY_E when is_3d:
			show_tool(Gizmo.Tool.ROTATE)
		KEY_R when is_3d:
			show_tool(Gizmo.Tool.SCALE)
		KEY_F when is_3d:
			view_3d.focus_selected()
		KEY_X, KEY_DELETE:
			edit.remove_selected()
		KEY_MASK_SHIFT | KEY_D:
			edit.duplicate_selected()
		KEY_F2:
			panel.start_renaming()
		_:
			return
	get_viewport().set_input_as_handled()


func _open() -> void:
	if runtime != null:
		return
	runtime = SceneRuntime.new()
	runtime.is_playing = play_button.button_pressed
	add_child(runtime, false, Node.INTERNAL_MODE_BACK)
	view_3d.open(runtime)
	view_2d.open(runtime)
	_linked = {}
	_show_view()
	refresh()
	_show_still()


func _close() -> void:
	if runtime == null:
		return
	view_3d.close()
	view_2d.close()
	runtime.queue_free()
	runtime = null


func _refresh_view() -> void:
	if runtime == null:
		return
	var project := edit.model.project
	if project != null:
		_size = project.size
		var camera := project.find_type("CameraSource")
		_fov = camera.params["fov"] if camera != null else _fov
	still.setup(_size, _fov)
	runtime.set_frame(_size, still.crop, _fov)
	_load_error = ""
	var scene: Dictionary = edit.model.checked_scenes.get(edit.scene, {})
	if scene.is_empty():
		var checker := SceneChecker.new()
		scene = checker.check([{"id": "", "camera": ""}], "").get("", {})
	if not scene.is_empty():
		_scene = SceneChecker.usable(scene, edit.model.scene_problems)
		_follow_links()
		_load_error = runtime.apply(_scene)
	_show_message()
	_next_frame_ms = LONG_AGO


func _show_still() -> void:
	if runtime != null:
		runtime.set_input(still.video, still.mask)
		runtime.set_frame(_size, still.crop, _fov)
		_next_frame_ms = LONG_AGO
	_show_state()


func _show_state() -> void:
	if still.is_waiting() and not still.is_figure:
		_state.text = "Waiting for a face..."
	elif still.is_figure:
		_state.text = "No picture from the camera yet"
	else:
		_state.text = "This view is not on air" if still.is_live else "Still frame, not on air"
	_state.tooltip_text = _state.text


func _show_message() -> void:
	var errors := PackedStringArray([_load_error] if _load_error != "" else [])
	if runtime != null:
		errors.append_array(runtime.load_errors())
	_message.text = _refused if _refused != "" else "\n".join(errors)
	_message.visible = _message.text != ""
	_footer.visible = _message.visible or not _is_script_mode


func _on_selection() -> void:
	_refused = ""
	_show_message()
	# The object must be visible in the view, a timer is in none.
	if SceneRegistry.TYPES.has(edit.type()) and not SceneRegistry.is_logic(edit.type()):
		if SceneRegistry.is_flat(edit.type()) != _is_flat_mode:
			_is_flat_mode = not _is_flat_mode
			_show_view()
	view_3d.finish_drag()
	if not pose.fits():
		pose.leave()
	_refresh_view()
	panel.refresh()
	inspector.refresh()
	code.refresh()


func _clips() -> PackedStringArray:
	var object: SceneObject = runtime.objects.get(edit.selected) if runtime != null else null
	return object.clips() if object != null else PackedStringArray()


func _avatar() -> SceneAvatar:
	var object: SceneObject = runtime.objects.get(edit.selected) if runtime != null else null
	return object.content as SceneAvatar if object != null else null


func _create_center() -> Control:
	var center := VBoxContainer.new()
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center.custom_minimum_size.x = 420
	center.add_theme_constant_override("separation", 0)
	var bar := PanelContainer.new()
	bar.add_theme_stylebox_override("panel", AppTheme.box(AppTheme.PANEL, 0, 10, 6))
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 4)
	bar.add_child(line)
	for is_flat: bool in [false, true]:
		var tooltip := "Images and texts over the frame" if is_flat else "Models, lights and cameras"
		mode_buttons[is_flat] = _add_mode(
			line, "2D" if is_flat else "3D", tooltip, func() -> void: show_mode(is_flat)
		)
	script_button = _add_mode(line, "Script", "The code of the selected object or scene", show_script)
	line.add_child(VSeparator.new())
	line.add_child(code.bar)
	_tools.add_theme_constant_override("separation", 4)
	line.add_child(_tools)
	for item: Array in [
		[Gizmo.Tool.MOVE, "Move", "W"], [Gizmo.Tool.ROTATE, "Rotate", "E"],
		[Gizmo.Tool.SCALE, "Scale", "R"],
	]:
		var tool: Gizmo.Tool = item[0]
		tool_buttons[tool] = _add_mode(
			_tools, item[1], "Key %s" % item[2],
			func() -> void: show_tool(tool)
		)
	_state.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_state.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_state.clip_text = true
	_state.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_state.mouse_filter = Control.MOUSE_FILTER_PASS  # for the tooltip
	line.add_child(_state)
	play_button.text = "Play"
	play_button.tooltip_text = "Try the animations here, not on air"
	play_button.toggle_mode = true
	play_button.theme_type_variation = "ModeButton"
	play_button.toggled.connect(show_playing)
	line.add_child(play_button)
	live_button.text = "Live camera"
	live_button.tooltip_text = "Show the camera as it moves. Turn off to work on a still frame"
	live_button.toggle_mode = true
	live_button.theme_type_variation = "ModeButton"
	live_button.toggled.connect(show_live)
	line.add_child(live_button)
	refresh_button.icon = AppTheme.refresh_icon()
	refresh_button.tooltip_text = "Take a new frame from the camera to work on"
	refresh_button.pressed.connect(
		func() -> void:
			still.request()
			_show_state()
	)
	line.add_child(refresh_button)
	center.add_child(bar)
	center.add_child(view_3d)
	center.add_child(view_2d)
	center.add_child(code)
	_footer.add_theme_stylebox_override("panel", AppTheme.box(AppTheme.PANEL_DARK, 0, 12, 7))
	var lines := VBoxContainer.new()
	for label: Label in [_message, _hint]:
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		lines.add_child(label)
	_footer.add_child(lines)
	center.add_child(_footer)
	center.add_child(bottom)
	return center


static func _add_mode(
	line: Container, text: String, tooltip: String, action: Callable
) -> Button:
	var button := Button.new()
	button.text = text
	button.tooltip_text = tooltip
	button.toggle_mode = true
	button.theme_type_variation = "ModeButton"
	button.pressed.connect(action)
	line.add_child(button)
	return button
