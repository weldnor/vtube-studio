class_name SceneView2D
extends Control
## The copy of the scene through its own camera, as on the air, to place images and texts.

const HANDLE := 9.0
const ROTATE_ARM := 28.0  # pixels above the frame of the object
const CORNERS: Array[Vector2] = [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]
const STEP_PERCENT := 5.0
const HINT := (
	"Text and pictures stay on top of the 3D scene. Position and size are in percent of the frame height."
)

enum Drag { NONE, MOVE, SCALE, ROTATE }

var _edit: SceneEdit
var _runtime: SceneRuntime
var _viewport := SubViewport.new()
var _camera := Camera3D.new()
var _picture := TextureRect.new()
var _drag := Drag.NONE
var _start_at := Vector2.ZERO
var _start: Dictionary = {}
var _start_center := Vector2.ZERO
var _start_parent := Transform3D.IDENTITY


func _init(edit: SceneEdit) -> void:
	_edit = edit
	focus_mode = Control.FOCUS_ALL
	clip_contents = true
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_viewport.msaa_3d = Viewport.MSAA_4X
	_camera.near = 0.05
	_camera.far = 1000.0
	_viewport.add_child(_camera)
	add_child(_viewport)
	_picture.texture = _viewport.get_texture()
	_picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_picture.show_behind_parent = true
	add_child(_picture)


func open(runtime: SceneRuntime) -> void:
	_runtime = runtime
	runtime.show_in(_viewport)


func close() -> void:
	finish_drag()
	_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_viewport.world_3d = null
	_viewport.world_2d = World2D.new()
	_runtime = null


func activate(is_active: bool) -> void:
	visible = is_active
	if not is_active:
		finish_drag()


func render() -> void:
	if _viewport.size != _runtime.frame_size():
		_viewport.size = _runtime.frame_size()
	_runtime.place_camera(_camera)
	var area := frame_rect()
	_picture.position = area.position
	_picture.size = area.size
	_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	queue_redraw()


## Where the frame is in this control.
func frame_rect() -> Rect2:
	var frame := Vector2(_runtime.frame_size())
	var room := (size - Vector2(32, 32)).max(Vector2.ONE)
	var fitted := frame * minf(room.x / frame.x, room.y / frame.y)
	return Rect2((size - fitted) / 2.0, fitted)


func is_dragging() -> bool:
	return _drag != Drag.NONE


func finish_drag() -> void:
	if is_dragging():
		_drag = Drag.NONE
		_edit.model.end_gesture()


## Corners of an object on the screen: top left, top right, bottom right, bottom left.
func corners(id: String) -> PackedVector2Array:
	var object: SceneObject = _runtime.objects[id]
	var half := object.flat_size() / _runtime.frame_size().y * 50.0
	var place := SceneMath.global(_all_data(), id)
	var result: PackedVector2Array = []
	for corner in CORNERS:
		result.append(_to_screen(place * Vector3(corner.x * half.x, -corner.y * half.y, 0)))
	return result


## The handle that rotates the object.
func rotate_handle(id: String) -> Vector2:
	var points := corners(id)
	var top := (points[0] + points[1]) / 2.0
	var up := (points[0] - points[3]).normalized()
	return top + (up if up != Vector2.ZERO else Vector2.UP) * ROTATE_ARM


## The topmost image or text at the point, or an empty string.
func object_at(at: Vector2) -> String:
	var found := ""
	for id in _drawing_order(""):
		if _runtime.objects[id].drawn_opacity > 0.0:
			if Geometry2D.is_point_in_polygon(at, corners(id)):
				found = id
	return found


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		finish_drag()


func _gui_input(event: InputEvent) -> void:
	if _runtime == null:
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			grab_focus()
			_press(event.position)
		else:
			finish_drag()
		accept_event()
	elif event is InputEventMouseMotion and is_dragging():
		_move_to(event.position, event.is_command_or_control_pressed())
	elif event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE and is_dragging():
		_edit.set_values(_start)
		finish_drag()
		accept_event()


## A file from the panel "Assets".
func _can_drop_data(_at: Vector2, data: Variant) -> bool:
	return (
		_runtime != null and data is Dictionary and data.has("asset")
		and Assets.kind_of(data["asset"]) != "script" and _edit.can_take("", data["asset"])
	)


## Models have no place over the frame, they go where the menu puts them.
func _drop_data(at: Vector2, data: Variant) -> void:
	var file: String = data["asset"]
	_edit.add_file(file, {"position": place_at(at)} if Assets.kind_of(file) == "image" else {})


## In percent of the frame height from its centre, +Y up.
func place_at(at: Vector2) -> Array:
	var area := frame_rect()
	var place := (at - area.get_center()) / area.size.y * 100.0
	return [place.x, -place.y].map(
		func(value: float) -> float: return clampf(snappedf(value, 0.1), -1000.0, 1000.0) + 0.0
	)


func _press(at: Vector2) -> void:
	var drag := Drag.NONE
	if _is_flat(_edit.selected):
		if at.distance_to(rotate_handle(_edit.selected)) <= HANDLE:
			drag = Drag.ROTATE
		for corner in corners(_edit.selected):
			if at.distance_to(corner) <= HANDLE:
				drag = Drag.SCALE
	if drag == Drag.NONE:
		_edit.select(object_at(at))
		if _edit.selected == "":
			return
		drag = Drag.MOVE
	var data: Dictionary = _runtime.objects[_edit.selected].data
	_start = _edit.place_values()
	_start_at = at
	_start_parent = SceneMath.global(_all_data(), data["parent"])
	_start_center = _to_screen(SceneMath.global(_all_data(), _edit.selected).origin)
	_drag = drag
	_edit.model.begin_gesture()


func _move_to(at: Vector2, is_stepped: bool) -> void:
	match _drag:
		Drag.MOVE:
			var percent := (at - _start_at) / frame_rect().size.y * 100.0
			var moved := _start_parent.basis.inverse() * Vector3(percent.x, -percent.y, 0)
			var step := STEP_PERCENT if is_stepped else 0.1
			var position: Array = []
			for i in 2:
				position.append(clampf(snappedf(_start["position"][i] + moved[i], step), -1000, 1000) + 0.0)
			_edit.set_values({"position": position})
		Drag.SCALE:
			var ratio := at.distance_to(_start_center) / maxf(_start_at.distance_to(_start_center), 1.0)
			var step := Gizmo.STEP_SCALE if is_stepped else 0.001
			_edit.set_values({"scale": clampf(snappedf(_start["scale"] * ratio, step), 0.01, 1000.0)})
		Drag.ROTATE:
			# The screen has +Y down, so the sign is the other one.
			var angle := -rad_to_deg((_start_at - _start_center).angle_to(at - _start_center))
			var step := Gizmo.STEP_DEGREES if is_stepped else 0.1
			var rotation := wrapf(snappedf(_start["rotation"] + angle, step), -180.0, 180.0)
			_edit.set_values({"rotation": snappedf(rotation, 0.1) + 0.0})


func _is_flat(id: String) -> bool:
	return _runtime.objects.has(id) and SceneRegistry.is_flat(_runtime.objects[id].type)


func _all_data() -> Dictionary:
	var result := {}
	for id: String in _runtime.objects:
		result[id] = _runtime.objects[id].data
	return result


## Percent of the frame height from its centre, +Y up.
func _to_screen(at: Vector3) -> Vector2:
	var area := frame_rect()
	return area.get_center() + Vector2(at.x, -at.y) * area.size.y / 100.0


func _drawing_order(parent: String) -> PackedStringArray:
	var result: PackedStringArray = []
	for id: String in _runtime.objects:
		if _is_flat(id) and _runtime.objects[id].data["parent"] == parent:
			result.append(id)
			result.append_array(_drawing_order(id))
	return result


func _draw() -> void:
	if _runtime == null:
		return
	draw_rect(frame_rect().grow(1.0), AppTheme.LINE, false, 1.0)
	if not _is_flat(_edit.selected):
		return
	var points := corners(_edit.selected)
	var handle := rotate_handle(_edit.selected)
	draw_line((points[0] + points[1]) / 2.0, handle, Color.WHITE, 1.0, true)
	draw_polyline(points + PackedVector2Array([points[0]]), Color.WHITE, 1.5, true)
	for corner in points:
		draw_rect(Rect2(corner - Vector2.ONE * 4.0, Vector2.ONE * 8.0), Color.WHITE)
	draw_circle(handle, 5.0, Color.WHITE)
