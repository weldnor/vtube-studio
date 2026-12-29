class_name GraphView
extends GraphEdit
## The node graph of a `ProjectModel`. Keeps no state of its own: every action becomes
## a command of the model, and the picture follows the signals of the model.

signal selection_changed
signal frame_rename_requested(id: String)
signal scene_requested(scene: String)
## A color parameter of a node wants the eyedropper.
signal pick_requested(id: String, key: String)
## A button of a sound node was pressed, see `SoundNodes`.
signal sound_requested(id: String, action: SoundPanel.Action)
## A Microphone node wants another microphone for the application, see `set_microphone`.
signal microphone_chosen(choice: String)

const FIT_MARGIN := 40.0
const DUPLICATE_OFFSET := Vector2(40, 40)
## Points of the knife path are at least this far apart.
const CUT_STEP := 4.0
## Room between a node put into a link and the next node, see `_make_room`.
const INSERT_MARGIN := 40.0
## How long the reason of a refused link is shown.
const REFUSAL_S := 4.0
const REFUSAL_WIDTH := 240.0
## Type of a port -> what comes out of it and where it cannot go.
const PORT_WORDS: Dictionary = {
	"video": ["A picture", "a video input"],
	"mask": ["A mask", "a mask input"],
	"audio": ["Sound", "an audio input"],
}

var model: ProjectModel
## Shows what the channels are now next to the links of parameters. Set it before `edit`.
var tracking := Tracking.new()
## Node id -> NodeView.
var views: Dictionary = {}
## Frame id -> FrameView.
var frames: Dictionary = {}
var menu := AddNodeMenu.new()

var _runtime_errors: Dictionary = {}  # node id -> text
var _sound_errors: Dictionary = {}  # node id -> text
var _cameras: Array = []
var _camera_override := ""
var _microphone := ""
var _names := 0
var _add_at := Vector2.ZERO
var _cursor := Vector2(-1, -1)
var _is_pressed := false  # the left mouse button
## The path of the knife while Ctrl and the right button are held, in points of this control.
var _cut := PackedVector2Array()
var _is_cutting := false
var _cut_line := Control.new()
## The link that the dragged node goes into when it is dropped, an item of `ProjectModel.links`,
## or empty. It is highlighted on the canvas.
var insert_link: Dictionary = {}
var _is_moving := false  # GraphEdit drags nodes
## Why the last link was refused, next to the place where it was dropped.
var refusal := PanelContainer.new()
## What a constant input says to a stream.
const NEEDS_FILE := "“%s” needs a “Sound file”: a whole recording, not a sound that goes on."

var _constant_links := ConstantLinks.new(constant_lines, connection_lines_thickness)
var _refusal_text := AppTheme.label("", 14)
var _refusal_timer := Timer.new()
var _no_insert := false  # Alt is held, as in Blender


func _init() -> void:
	focus_mode = Control.FOCUS_ALL
	minimap_enabled = false  # it covers nodes; the toolbar has a button for it
	show_arrange_button = false
	show_grid_buttons = false
	show_zoom_label = true
	grid_pattern = GraphEdit.GRID_PATTERN_DOTS
	snapping_enabled = false
	snapping_distance = 24
	connection_lines_thickness = 2.5
	connection_lines_antialiased = true
	var fit_button := Button.new()
	fit_button.text = "Fit"
	fit_button.tooltip_text = "Show the whole graph"
	fit_button.pressed.connect(fit)
	get_menu_hbox().add_child(fit_button)
	node_selected.connect(func(_node: Node) -> void: selection_changed.emit())
	node_deselected.connect(func(_node: Node) -> void: selection_changed.emit())
	right_disconnects = true
	connection_request.connect(_on_connection_request)
	disconnection_request.connect(_on_disconnection_request)
	delete_nodes_request.connect(func(_names: Array) -> void: remove_selected())
	duplicate_nodes_request.connect(duplicate_selected)
	# `ui_cut`, Ctrl+X: "Delete with Reconnect" of Blender.
	cut_nodes_request.connect(dissolve_selected)
	# Moving nodes and dropping them on a frame is one step.
	begin_node_move.connect(_on_move_started)
	end_node_move.connect(_on_move_ended)
	graph_elements_linked_to_frame_request.connect(_on_dropped_on_frame)
	popup_request.connect(func(at: Vector2) -> void: open_menu(at))
	menu.type_chosen.connect(func(type: String) -> void: add_node(type, _add_at))
	add_child(menu)
	_cut_line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cut_line.set_anchors_preset(Control.PRESET_FULL_RECT)
	_cut_line.z_index = 100  # above the nodes
	_cut_line.draw.connect(_draw_cut)
	add_child(_cut_line)
	connection_to_empty.connect(_on_dropped_link.bind(true))
	connection_from_empty.connect(_on_dropped_link.bind(false))
	_create_refusal()
	add_child(_constant_links)
	# Right above the layer with the links, so the nodes cover both.
	move_child(_constant_links, get_node("_connection_layer").get_index(true) + 1)


func edit(new_model: ProjectModel) -> void:
	model = new_model
	for view: NodeView in views.values():
		_free_view(view)
	views.clear()
	model.frames_changed.connect(_sync_frames)
	model.graph_changed.connect(_sync)
	model.params_changed.connect(_show_params)
	model.positions_changed.connect(_show_positions)
	model.changed.connect(_show_errors)
	model.scenes_changed.connect(_give_scenes)
	_sync()
	_show_errors()
	fit.call_deferred()  # the nodes get their sizes first


## Shows the whole graph.
func fit() -> void:
	if views.is_empty():
		return
	var area := Rect2(views.values()[0].position_offset, Vector2.ZERO)
	for view: NodeView in views.values():
		area = area.merge(Rect2(view.position_offset, view.size))
	for frame: FrameView in frames.values():
		area = area.merge(Rect2(frame.position_offset, frame.size))
	area = area.grow(FIT_MARGIN)
	var ratio := size / area.size
	zoom = clampf(minf(ratio.x, ratio.y), zoom_min, 1.0)
	scroll_offset = area.get_center() * zoom - size / 2.0


## Adds errors that only appear while the project runs, for example of a camera.
func set_runtime_error(id: String, text: String) -> void:
	if text == "":
		_runtime_errors.erase(id)
	else:
		_runtime_errors[id] = text
	_show_errors()


## Adds what went wrong with a button of a sound node.
func set_sound_error(id: String, text: String) -> void:
	if text == _sound_errors.get(id, ""):
		return
	if text == "":
		_sound_errors.erase(id)
	else:
		_sound_errors[id] = text
	_show_errors()


## Node id -> text, see `set_runtime_error`.
func runtime_errors() -> Dictionary:
	return _runtime_errors


## Gives the nodes with a picture the textures of the running graph: node id -> EffectNode.
func show_pictures(effects: Dictionary) -> void:
	for id: String in views:
		var view: NodeView = views[id]
		if view.picture != null:
			var effect: EffectNode = effects.get(id)
			view.show_picture(effect.view if effect != null else null, model.param(id, "mirror") == true)


## Node id -> peak of the sound in dB. A node that is not here is silent.
func show_levels(levels: Dictionary) -> void:
	for id: String in views:
		var meter: LevelMeter = views[id].meter
		if meter != null:
			meter.show_level(levels.get(id, -INF))


func set_cameras(cameras: Array) -> void:
	_cameras = cameras
	for view: NodeView in views.values():
		_give_cameras(view)


## The camera that the settings choose instead of the one of the Camera nodes; empty for none.
func set_camera_override(camera: String) -> void:
	_camera_override = camera
	for view: NodeView in views.values():
		_give_cameras(view)


## The microphone of the settings, as in `Microphone.choice`.
func set_microphone(choice: String) -> void:
	_microphone = choice
	for view: NodeView in views.values():
		_give_microphone(view)


func selected_ids() -> PackedStringArray:
	var result: PackedStringArray = []
	for id: String in views:
		if views[id].selected:
			result.append(id)
	return result


func selected_frames() -> PackedStringArray:
	var result: PackedStringArray = []
	for id: String in frames:
		if frames[id].selected:
			result.append(id)
	return result


func select_only(ids: PackedStringArray, frame_ids: PackedStringArray = []) -> void:
	for id: String in views:
		views[id].selected = id in ids
	for id: String in frames:
		frames[id].selected = id in frame_ids
	selection_changed.emit()


## Selects the node and moves it to the middle of the view.
func show_node(id: String) -> void:
	if not views.has(id):
		return
	select_only([id])
	var view: NodeView = views[id]
	scroll_offset = (view.position_offset + view.size / 2.0) * zoom - size / 2.0
	grab_focus()


## `at` is a point of this control.
func open_menu(at: Vector2) -> void:
	_add_at = to_graph(at)
	menu.open(Vector2i(get_screen_transform() * at), model.can_add)


func to_graph(at: Vector2) -> Vector2:
	return (at + scroll_offset) / zoom


func add_node(type: String, position_in_graph: Vector2) -> String:
	var id := model.add_node(type, position_in_graph)
	if id != "":
		select_only([id])
	grab_focus()
	return id


func remove_selected() -> void:
	model.remove_nodes(selected_ids(), selected_frames())


## Removes the selected nodes and links their neighbours with each other.
func dissolve_selected() -> void:
	model.dissolve_nodes(selected_ids(), selected_frames())


## Takes the selected nodes out of their links, links their neighbours and keeps the nodes.
func detach_selected() -> void:
	model.detach_nodes(selected_ids())


## Links of the model that the path crosses. `path` is in points of this control.
func links_crossing(path: PackedVector2Array) -> Array:
	var result: Array = []
	if path.size() < 2:
		return result
	for item: Dictionary in _link_lines():
		if _crosses(path, item["line"]):
			result.append(item["link"])
	return result


## The link that the one dragged node can go into, as "Insert into link" of Blender does: a link
## that crosses the node, the nearest to the mouse of those that fit, see `ProjectModel.insert_ports`.
## Empty when several nodes or a frame move.
func link_under_dragged() -> Dictionary:
	var ids := selected_ids()
	if model == null or ids.size() != 1 or not selected_frames().is_empty():
		return {}
	var view: NodeView = views[ids[0]]
	var rect := Rect2(view.position_offset * zoom - scroll_offset, view.size * zoom)
	var best := {}
	var best_distance := INF
	for item: Dictionary in _link_lines():
		var line: PackedVector2Array = item["line"]
		if not _touches(line, rect) or model.insert_ports(view.id, item["link"]).is_empty():
			continue
		var distance := _distance(line, _cursor)
		if distance < best_distance:
			best = item["link"]
			best_distance = distance
	return best


## The lines of the links into constant inputs, see `ConstantLinks`.
func constant_lines() -> Array:
	var result: Array = []
	if model == null:
		return result
	for id: String in views:
		var type := model.node_type(id)
		if NodeRegistry.TYPES.has(type) and NodeRegistry.TYPES[type]["inputs"].keys().any(
			func(input: String) -> bool: return NodeRegistry.is_constant_input(type, input)
		):
			for item: Dictionary in _link_lines():
				if item["link"]["to"][0] == id and NodeRegistry.is_constant_input(type, item["link"]["to"][1]):
					result.append(item["line"])
	return result


## Links of the canvas with their lines in points of this control: {"link", "line"}.
func _link_lines() -> Array:
	var result: Array = []
	for connection in get_connection_list():
		var source := get_node_or_null(NodePath(connection["from_node"])) as NodeView
		var target := get_node_or_null(NodePath(connection["to_node"])) as NodeView
		if source == null or target == null:
			continue
		var from_port: int = connection["from_port"]
		var to_port: int = connection["to_port"]
		# As `GraphEdit` draws it: in graph points times the zoom, then moved by the scroll.
		var line := get_connection_line(
			(source.get_output_port_position(from_port) + source.position_offset) * zoom,
			(target.get_input_port_position(to_port) + target.position_offset) * zoom
		)
		result.append({
			"link": {
				"from": [source.id, source.outputs[from_port]],
				"to": [target.id, target.inputs[to_port]],
			},
			"line": Transform2D(0.0, -scroll_offset) * line,
		})
	return result


func duplicate_selected() -> void:
	var copies := model.duplicate_nodes(_ids_with_framed(), DUPLICATE_OFFSET, selected_frames())
	if not copies.is_empty():
		select_only(copies)


## Puts a frame around the selected nodes.
func frame_selected() -> void:
	var id := model.frame_nodes(selected_ids())
	if id != "":
		select_only([], [id])


## Takes the selected nodes out of their frames.
func unframe_selected() -> void:
	model.remove_from_frames(selected_ids())


## Mutes the selected nodes, or turns them on when all of them are muted already.
func toggle_mute() -> void:
	var ids := mutable_selection()
	if not ids.is_empty():
		model.set_muted(ids, not is_selection_muted())


## Selected nodes that can be muted.
func mutable_selection() -> PackedStringArray:
	var ids: PackedStringArray = []
	for id in selected_ids():
		if NodeRegistry.can_mute(model.node_type(id)):
			ids.append(id)
	return ids


func is_selection_muted() -> bool:
	var ids := Array(mutable_selection())
	return not ids.is_empty() and ids.all(model.is_muted)


func _notification(what: int) -> void:
	# Godot drops a drag when the window loses focus, and the release never comes.
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT and _is_cutting:
		_stop_cut()
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT and _is_moving:
		_is_moving = false
		_update_insert()
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT and _is_pressed and model != null:
		_is_pressed = false
		_on_nodes_moved()
		model.end_gesture.call_deferred()


func _input(event: InputEvent) -> void:
	if event is InputEventMouse:
		_cursor = make_input_local(event).position
		_no_insert = (event as InputEventMouse).alt_pressed
		if _is_moving:
			_update_insert.call_deferred()  # after `GraphEdit` has moved the node
	if event is InputEventKey and (event as InputEventKey).keycode == KEY_ALT:
		_no_insert = event.pressed
		if _is_moving:
			_update_insert.call_deferred()
	if _handle_cut(event):
		get_viewport().set_input_as_handled()
		return
	if event is InputEventMouseButton and event.pressed:
		refusal.visible = false
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_is_pressed = event.pressed
		if not _is_pressed and model != null:
			# After the controls have handled the release: they may still change the model.
			model.end_gesture.call_deferred()


func _unhandled_key_input(event: InputEvent) -> void:
	if model == null or not event.is_pressed() or not is_visible_in_tree():
		return
	var key := event as InputEventKey
	var is_undo := key.is_command_or_control_pressed() and key.keycode == KEY_Z
	if not (_can_undo_here() if is_undo else _has_keyboard()):
		return
	var is_handled := true
	match key.get_keycode_with_modifiers():
		KEY_MASK_SHIFT | KEY_A:
			open_menu(_cursor if Rect2(Vector2.ZERO, size).has_point(_cursor) else size / 2.0)
		KEY_MASK_SHIFT | KEY_D:
			duplicate_selected()
		KEY_M:
			if not key.echo:
				toggle_mute()
		KEY_MASK_ALT | KEY_P:
			unframe_selected()
		KEY_MASK_ALT | KEY_D:
			detach_selected()
		KEY_F2:
			if selected_frames().size() == 1:
				frame_rename_requested.emit(selected_frames()[0])
		KEY_X, KEY_DELETE:
			remove_selected()
		_:
			is_handled = false
	if key.is_command_or_control_pressed() and key.keycode == KEY_J:
		if not key.echo:
			frame_selected()
		is_handled = true
	if is_undo:
		if key.shift_pressed:
			model.redo()
		else:
			model.undo()
		is_handled = true
	if is_handled:
		get_viewport().set_input_as_handled()


## Ctrl and the right button drawn across links cut them, like the knife of Blender.
## Returns whether the event was part of a cut.
func _handle_cut(event: InputEvent) -> bool:
	if model == null:
		return false
	if _is_cutting and event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		_stop_cut()
		return true
	var button := event as InputEventMouseButton
	if button != null and button.button_index == MOUSE_BUTTON_RIGHT:
		var is_knife := button.ctrl_pressed or button.is_command_or_control_pressed()
		if button.pressed and not _is_cutting and is_knife and _owns_point(_cursor):
			_is_cutting = true
			_cut = PackedVector2Array([_cursor])
			_cut_line.queue_redraw()
			return true
		if not button.pressed and _is_cutting:
			var removed := links_crossing(_cut)
			_stop_cut()
			if not removed.is_empty():
				model.remove_links(removed)
			return true
		return _is_cutting
	if event is InputEventMouseMotion and _is_cutting:
		if _cursor.distance_to(_cut[_cut.size() - 1]) >= CUT_STEP:
			_cut.append(_cursor)
			_cut_line.queue_redraw()
		return true
	return false


func _stop_cut() -> void:
	_is_cutting = false
	_cut = PackedVector2Array()
	_cut_line.queue_redraw()


## Whether a click there is meant for the canvas, not for a menu over it.
func _owns_point(at: Vector2) -> bool:
	return is_visible_in_tree() and not menu.visible and Rect2(Vector2.ZERO, size).has_point(at)


func _draw_cut() -> void:
	if _cut.size() >= 2:
		_cut_line.draw_polyline(_cut, AppTheme.ERROR_LINE, 2.0, true)


## Whether the line goes through the rectangle.
static func _touches(line: PackedVector2Array, rect: Rect2) -> bool:
	var corners := [rect.position, rect.position + Vector2(rect.size.x, 0), rect.end,
		rect.position + Vector2(0, rect.size.y)]
	var outline := PackedVector2Array(corners + [corners[0]])
	for point in line:
		if rect.has_point(point):
			return true
	return _crosses(outline, line)


## The distance from the point to the nearest point of the line.
static func _distance(line: PackedVector2Array, point: Vector2) -> float:
	var result := INF
	for i in range(1, line.size()):
		var nearest := Geometry2D.get_closest_point_to_segment(point, line[i - 1], line[i])
		result = minf(result, point.distance_to(nearest))
	return result


static func _crosses(path: PackedVector2Array, line: PackedVector2Array) -> bool:
	for i in range(1, path.size()):
		for j in range(1, line.size()):
			var point: Variant = Geometry2D.segment_intersects_segment(
				path[i - 1], path[i], line[j - 1], line[j]
			)
			if point != null:
				return true
	return false


## Keys belong to the graph unless the user types into a field or works elsewhere.
func _has_keyboard() -> bool:
	var focused := get_viewport().gui_get_focus_owner()
	if focused is LineEdit or focused is TextEdit:
		return false
	return focused == self or focused != null and is_ancestor_of(focused)


## There is one history for the graph and the panels, but a field undoes its own text.
func _can_undo_here() -> bool:
	var focused := get_viewport().gui_get_focus_owner()
	return not (focused is TextEdit or focused is LineEdit and (focused as LineEdit).is_editing())


## Changes while the mouse button is down are one drag and one step of the history.
func follow_drag() -> void:
	if _is_pressed and not model.is_gesture():
		model.begin_gesture()


func _on_connection_request(from: StringName, output: int, to: StringName, input: int) -> void:
	var source: NodeView = get_node(NodePath(from))
	var target: NodeView = get_node(NodePath(to))
	var text := _refusal(source.id, source.outputs[output], target.id, target.inputs[input])
	if text != "":
		_show_refusal(text, _cursor)
		return
	model.connect_ports(source.id, source.outputs[output], target.id, target.inputs[input])


## `GraphEdit` reports a link that was dropped on a port of another type as one dropped on nothing.
func _on_dropped_link(from: StringName, port: int, at: Vector2, is_output: bool) -> void:
	var view := get_node(NodePath(from)) as NodeView
	var target := _port_at(at, is_output)
	if view == null or target.is_empty():
		return
	var other: NodeView = target[0]
	var text := ""
	if is_output:
		text = _refusal(view.id, view.outputs[port], other.id, target[1])
	else:
		text = _refusal(other.id, target[1], view.id, view.inputs[port])
	if text != "":
		_show_refusal(text, at)


## The nearest input or output at the point of this control, [NodeView, port name], or nothing.
func _port_at(at: Vector2, is_input: bool) -> Array:
	var result := []
	var nearest := float(get_theme_constant("port_hotzone_outer_extent"))
	for view: NodeView in views.values():
		var ports := view.inputs if is_input else view.outputs
		for i in ports.size():
			var place := (
				view.get_input_port_position(i) if is_input else view.get_output_port_position(i)
			)
			var distance := (view.get_transform() * place).distance_to(at)
			if distance <= nearest:
				nearest = distance
				result = [view, ports[i]]
	return result


## Why the ports cannot be linked, for the user. Empty when their types fit.
func _refusal(from: String, output: String, to: String, input: String) -> String:
	var source := model.node_type(from)
	var target := model.node_type(to)
	if not NodeRegistry.TYPES.has(source) or not NodeRegistry.TYPES.has(target):
		return ""
	if NodeRegistry.check_link(source, output, target, input).is_empty():
		return ""
	var given: String = NodeRegistry.TYPES[source]["outputs"][output]
	var wanted: String = NodeRegistry.TYPES[target]["inputs"][input]["type"]
	if given == wanted:
		return NEEDS_FILE % input if NodeRegistry.is_constant_input(target, input) else ""
	return "%s cannot go into %s." % [PORT_WORDS[given][0], PORT_WORDS[wanted][1]]


func _create_refusal() -> void:
	var style := AppTheme.box(AppTheme.PANEL, 6, 12, 8)
	style.border_color = AppTheme.ERROR_LINE
	style.set_border_width_all(1)
	refusal.add_theme_stylebox_override("panel", style)
	refusal.mouse_filter = Control.MOUSE_FILTER_IGNORE
	refusal.z_index = 100  # above the nodes
	refusal.visible = false
	_refusal_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_refusal_text.custom_minimum_size.x = REFUSAL_WIDTH
	refusal.add_child(_refusal_text)
	add_child(refusal)
	_refusal_timer.one_shot = true
	_refusal_timer.wait_time = REFUSAL_S
	_refusal_timer.timeout.connect(func() -> void: refusal.visible = false)
	add_child(_refusal_timer)


func _show_refusal(text: String, at: Vector2) -> void:
	_refusal_text.text = text
	refusal.size = Vector2.ZERO  # shrink to the text
	refusal.visible = true
	var room := size - refusal.get_combined_minimum_size()
	refusal.position = (at + Vector2(16, 20)).clamp(Vector2.ZERO, room.max(Vector2.ZERO))
	_refusal_timer.start()


func _on_disconnection_request(_from: StringName, _output: int, to: StringName, input: int) -> void:
	follow_drag()
	var target: NodeView = get_node(NodePath(to))
	model.disconnect_input(target.id, target.inputs[input])


func _on_move_started() -> void:
	_is_moving = true
	follow_drag()


## A node dropped on a link goes into it. Alt keeps it out, as in Blender.
func _on_move_ended() -> void:
	var into := {} if _no_insert else link_under_dragged()
	var id := "" if into.is_empty() else selected_ids()[0]
	# A click without a move does not put a node that already lies on a link into it.
	var has_moved: bool = id != "" and not views[id].position_offset.is_equal_approx(model.node_position(id))
	_is_moving = false
	_update_insert()
	_on_nodes_moved()
	if has_moved:
		_make_room(id, into)
		model.insert_node(id, into)


## Highlights the link that the dragged node would go into.
func _update_insert() -> void:
	var found := link_under_dragged() if _is_moving and not _no_insert else {}
	if found == insert_link:
		return
	_highlight(insert_link, 0.0)
	insert_link = found
	_highlight(insert_link, 1.0)


func _highlight(link: Dictionary, amount: float) -> void:
	if link.is_empty():
		return
	var source: NodeView = views.get(link["from"][0])
	var target: NodeView = views.get(link["to"][0])
	if source == null or target == null:
		return
	var output := source.outputs.find(link["from"][1])
	var input := target.inputs.find(link["to"][1])
	if output >= 0 and input >= 0 and is_node_connected(source.name, output, target.name, input):
		set_connection_activity(source.name, output, target.name, input, amount)


## Moves the target of the link and the nodes after it to the right when the node put into the
## link would cover them, like the auto-offset of Blender.
func _make_room(id: String, link: Dictionary) -> void:
	var view: NodeView = views[id]
	var target: String = link["to"][0]
	var shift: float = view.position_offset.x + view.size.x + INSERT_MARGIN - model.node_position(target).x
	if shift <= 0.0:
		return
	var positions := {}
	for other in model.nodes_after(target):
		if other != id and model.node_position(other).x >= view.position_offset.x:
			positions[other] = model.node_position(other) + Vector2(shift, 0)
	model.move_nodes(positions)


func _on_nodes_moved() -> void:
	var positions := {}
	for id in _ids_with_framed():
		positions[id] = views[id].position_offset
	model.move_nodes(positions)


## Selected nodes and the nodes in selected frames.
func _ids_with_framed() -> PackedStringArray:
	var ids := selected_ids()
	for frame in selected_frames():
		for id: String in model.frame(frame)["nodes"]:
			if id not in ids:
				ids.append(id)
	return ids


func _on_dropped_on_frame(elements: Array, target: StringName) -> void:
	var ids: PackedStringArray = []
	for element: StringName in elements:
		var view := get_node(NodePath(element)) as NodeView
		# Nodes that move together with their own frame stay in it.
		if view != null and view.selected:
			ids.append(view.id)
	model.add_to_frame((get_node(NodePath(target)) as FrameView).id, ids)


func _on_param_edited(id: String, key: String, value: Variant) -> void:
	follow_drag()
	var type := model.node_type(id)
	var kind: String = NodeRegistry.TYPES[type]["params"][key]["kind"]
	if kind in Assets.FILE_KINDS:
		model.files.bring(
			value,
			"picture" if kind == "image" else kind,
			func(path: String) -> void:
				if model.node_type(id) == type:  # it may be deleted meanwhile
					_set_param(id, key, path)
		)
		return
	_set_param(id, key, value)


func _on_link_edited(id: String, key: String, link: Dictionary) -> void:
	follow_drag()
	model.set_param_link(id, key, link)
	views[id].show_params(model)  # also when it was refused


func _set_param(id: String, key: String, value: Variant) -> void:
	model.set_param(id, key, value)
	# Also when it was refused: the control must show what the project has.
	views[id].params[key].show_value(model.param(id, key))


## Brings the canvas in line with the model. Views that stay are kept with their selection.
func _sync() -> void:
	var ids := model.node_ids()
	for id: String in views.keys():
		if id not in ids or views[id].get_meta("type") != model.node_type(id):
			_free_view(views[id])
			views.erase(id)
	for id in ids:
		if not views.has(id):
			views[id] = _create_view(id)
		views[id].show_muted(model.is_muted(id))
	_show_params(ids)
	_give_scenes()
	_show_positions(ids)
	_sync_links()
	_sync_frames()
	selection_changed.emit()


func _sync_frames() -> void:
	var wanted := model.frames()
	var frame_of := {}  # node id -> frame id
	for data: Dictionary in wanted:
		for id: String in data["nodes"]:
			frame_of[id] = data["id"]
	for id: String in views:
		var current := get_element_frame(views[id].name) as FrameView
		if current != null and current.id != frame_of.get(id, ""):
			detach_graph_element_from_frame(views[id].name)
	var ids := wanted.map(func(data: Dictionary) -> String: return data["id"])
	var was_selected := not selected_frames().is_empty()
	for id: String in frames.keys():
		if id not in ids:
			# Stays a child until the end of the frame: `GraphEdit` may still have to reorder it.
			frames[id].hide()
			frames[id].queue_free()
			frames.erase(id)
	for data: Dictionary in wanted:
		if not frames.has(data["id"]):
			var view := FrameView.new()
			_names += 1
			view.name = "frame_%d" % _names
			view.setup(data["id"])
			view.rename_requested.connect(frame_rename_requested.emit)
			frames[data["id"]] = view
			add_child(view)
		var frame: FrameView = frames[data["id"]]
		frame.show_frame(data)
		for id: String in data["nodes"]:
			if get_element_frame(views[id].name) == null:
				attach_graph_element_to_frame(views[id].name, frame.name)
	if was_selected and selected_frames().is_empty():
		selection_changed.emit()


func _create_view(id: String) -> NodeView:
	var view := NodeView.new()
	# Ids may have characters that node names cannot have.
	_names += 1
	view.name = "node_%d" % _names
	view.set_meta("type", model.node_type(id))
	view.setup(model, id, tracking)
	view.param_edited.connect(_on_param_edited)
	view.link_edited.connect(_on_link_edited)
	view.pick_requested.connect(pick_requested.emit)
	view.sound_requested.connect(sound_requested.emit)
	view.microphone_chosen.connect(microphone_chosen.emit)
	view.scene_requested.connect(scene_requested.emit)
	add_child(view)
	_give_cameras(view)
	_give_microphone(view)
	return view


func _free_view(view: NodeView) -> void:
	for connection in get_connection_list():
		if view.name in [connection["from_node"], connection["to_node"]]:
			_disconnect(connection)
	if get_element_frame(view.name) != null:
		detach_graph_element_from_frame(view.name)
	remove_child(view)
	view.queue_free()


func _give_cameras(view: NodeView) -> void:
	for control: ParamControl in view.params.values():
		control.show_cameras(_cameras)
	if model.node_type(view.id) == "CameraSource":
		var note := "Settings use the camera '%s'." % _camera_override
		view.show_note(note if _camera_override != "" else "")


func _give_microphone(view: NodeView) -> void:
	if view.microphones != null:
		view.microphones.show_choice(_microphone)


func _give_scenes() -> void:
	var list := Array(model.scenes.ids()).map(
		func(id: String) -> Dictionary: return {"id": id, "title": model.scenes.title(id)}
	)
	for view: NodeView in views.values():
		for control: ParamControl in view.params.values():
			control.show_scenes(list)
		if view.params.has("camera"):
			var cameras := model.scenes.cameras(str(model.param(view.id, "scene")))
			view.params["camera"].show_scene_cameras(cameras)


func _sync_links() -> void:
	var wanted := {}
	for link: Dictionary in model.links():
		var source: NodeView = views.get(link["from"][0])
		var target: NodeView = views.get(link["to"][0])
		if source == null or target == null:
			continue
		var output := source.outputs.find(link["from"][1])
		var input := target.inputs.find(link["to"][1])
		if output >= 0 and input >= 0:
			wanted[[source.name, output, target.name, input]] = true
	for connection in get_connection_list():
		var key := [
			connection["from_node"],
			connection["from_port"],
			connection["to_node"],
			connection["to_port"],
		]
		if not wanted.erase(key):
			_disconnect(connection)
	for key: Array in wanted:
		connect_node(key[0], key[1], key[2], key[3])


func _disconnect(connection: Dictionary) -> void:
	disconnect_node(
		connection["from_node"],
		connection["from_port"],
		connection["to_node"],
		connection["to_port"]
	)


func _show_params(ids: PackedStringArray) -> void:
	for id in ids:
		views[id].show_params(model)


func _show_positions(ids: PackedStringArray) -> void:
	for id in ids:
		views[id].position_offset = model.node_position(id)


func _show_errors() -> void:
	for id: String in views:
		var lines: PackedStringArray = model.node_errors.get(id, PackedStringArray()).duplicate()
		if _runtime_errors.has(id):
			lines.append(_runtime_errors[id])
		if _sound_errors.has(id):
			lines.append(_sound_errors[id])
		views[id].show_error("\n".join(lines))
