class_name SceneView3D
extends Control
## The copy of a scene from any side: select and change objects with the mouse. Everything that is
## not a part of the scene is drawn over the picture, only the grid is in the copy.

## Types that have no body to click on.
const MARKED: Array[String] = ["camera", "light", "head", "hand", "particles"]
const BACKDROP := Color("2d3036")
const GRID_FLOOR_CM := -80.0
const GRID_CELLS := 20  # to every side
const GRID_CELL_CM := 20.0
const FLY_M := 1.5  # per second
const MARKER := 13.0
const JOINT := 10.0  # pixels around it that select a bone
const EDGES: Array[Vector2i] = [
	Vector2i(0, 1), Vector2i(2, 3), Vector2i(4, 5), Vector2i(6, 7), Vector2i(0, 2), Vector2i(1, 3),
	Vector2i(4, 6), Vector2i(5, 7), Vector2i(0, 4), Vector2i(1, 5), Vector2i(2, 6), Vector2i(3, 7),
]
const FLY_KEYS: Dictionary = {
	KEY_W: Vector3.FORWARD, KEY_S: Vector3.BACK, KEY_A: Vector3.LEFT, KEY_D: Vector3.RIGHT,
	KEY_E: Vector3.UP, KEY_Q: Vector3.DOWN,
}

var gizmo := Gizmo.new()
var camera := Camera3D.new()

## Returns the SceneAvatar of the selected object, or null.
var get_avatar := func() -> SceneAvatar: return null

var _edit: SceneEdit
var _pose: PoseEdit
var _is_pose_dragged := false
var _tool := Gizmo.Tool.MOVE
var _still: StillFrame
var _runtime: SceneRuntime
var _picker := ObjectPicker.new()
var _viewport := SubViewport.new()
var _picture := TextureRect.new()
var _grid: MeshInstance3D
var _target := Vector3.ZERO  # what the camera turns around
var _distance := 2.0
var _yaw := deg_to_rad(28)
var _pitch := deg_to_rad(-14)
var _is_looking := false
var _is_orbiting := false
var _keys: Dictionary = {}  # pressed while looking


func _init(edit: SceneEdit, still: StillFrame, pose: PoseEdit) -> void:
	_edit = edit
	_pose = pose
	_still = still
	focus_mode = Control.FOCUS_ALL
	clip_contents = true
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_viewport.msaa_3d = Viewport.MSAA_4X
	camera.near = 0.02
	camera.far = 1000.0
	camera.fov = 50.0
	_viewport.add_child(camera)
	add_child(_viewport)
	_picture.texture = _viewport.get_texture()
	_picture.set_anchors_preset(Control.PRESET_FULL_RECT)
	_picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_picture.show_behind_parent = true
	add_child(_picture)
	resized.connect(func() -> void: _viewport.size = Vector2i(size).max(Vector2i(2, 2)))


## The grid belongs to the copy and goes away with it.
func open(runtime: SceneRuntime) -> void:
	_runtime = runtime
	_viewport.world_3d = runtime.world
	runtime.world.environment.background_color = BACKDROP
	_grid = _create_grid()
	runtime.add_helper(_grid)


func close() -> void:
	finish_drag()
	_stop_moving()
	_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_viewport.world_3d = null
	_runtime = null


func activate(is_active: bool) -> void:
	visible = is_active
	if _runtime != null:
		_grid.visible = is_active
	if not is_active:
		finish_drag()
		_stop_moving()


## Draw in the next frame.
func render() -> void:
	_place_camera()
	_place_gizmo()
	_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	queue_redraw()


## Shows the selected object, or the person when there is none.
func focus_selected() -> void:
	var object := _selected()
	var area := AABB(Vector3.ONE * -0.4, Vector3.ONE * 0.8)
	if object != null:
		area = _world_bounds(object)
	for name in _joints():
		area = area.expand(_joint(name).origin)
	_target = area.get_center()
	_distance = maxf(area.size.length(), 0.2) * 1.3
	_place_camera()


func set_tool(tool: Gizmo.Tool) -> void:
	finish_drag()
	_tool = tool
	gizmo.tool = tool
	gizmo.hovered = -1


func is_looking() -> bool:
	return _is_looking


func is_dragging() -> bool:
	return gizmo.dragged >= 0


func finish_drag() -> void:
	if is_dragging():
		gizmo.stop()
		if _is_pose_dragged:
			_is_pose_dragged = false
			_pose.end_drag()
		else:
			_edit.model.end_gesture()


func finish_drag_of_closed_pose() -> void:
	if _is_pose_dragged and not _pose.is_open:
		finish_drag()


## Gives what the mouse has changed to the object, or to the bone.
func _set_values(values: Dictionary) -> void:
	if _is_pose_dragged:
		_pose.set_values(values)
	else:
		_edit.set_values(values)


func _notification(what: int) -> void:
	# The release never comes then.
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		finish_drag()
		_stop_moving()


func _process(delta: float) -> void:
	if not _is_looking or _keys.is_empty():
		return
	var way := Vector3.ZERO
	for key: Key in _keys:
		way += FLY_KEYS[key]
	var speed := FLY_M * (3.0 if Input.is_key_pressed(KEY_SHIFT) else 1.0)
	_target += camera.basis * way.normalized() * speed * delta


func _gui_input(event: InputEvent) -> void:
	if _runtime == null:
		return
	if event is InputEventMouseButton:
		_on_button(event as InputEventMouseButton)
		accept_event()
	elif event is InputEventMouseMotion:
		_on_motion(event as InputEventMouseMotion)
	elif event is InputEventKey:
		var key := event as InputEventKey
		if key.keycode == KEY_ESCAPE and key.pressed and is_dragging():
			var fields := gizmo._start_fields
			_set_values(fields)
			finish_drag()
			accept_event()
		elif FLY_KEYS.has(key.keycode) and (_is_looking or not key.pressed):
			if key.pressed:
				_keys[key.keycode] = true
			else:
				_keys.erase(key.keycode)
			if _is_looking:
				accept_event()


## A file from the panel "Assets".
func _can_drop_data(_at: Vector2, data: Variant) -> bool:
	return (
		_runtime != null and data is Dictionary and data.has("asset")
		and Assets.kind_of(data["asset"]) != "script" and _edit.can_take("", data["asset"])
	)


## A picture has no place among the models, it is put in the middle of the frame.
func _drop_data(at: Vector2, data: Variant) -> void:
	var file: String = data["asset"]
	_edit.add_file(file, {} if Assets.kind_of(file) == "image" else {"position": place_at(at, file)})


## Under the mouse and as far as the object from the menu would be, in centimetres.
func place_at(at: Vector2, file: String) -> Array:
	_place_camera()
	var forward := -camera.global_basis.z
	var usual := _edit.usual_position(file) / 100.0
	var depth := (usual - camera.global_position).dot(forward)
	if depth < 0.1:  # it would be behind the camera
		depth = _distance
	var place := camera.project_position(at, depth) * 100.0
	return [place.x, place.y, place.z].map(
		func(value: float) -> float: return clampf(snappedf(value, 0.1), -1000.0, 1000.0) + 0.0
	)


func _on_button(event: InputEventMouseButton) -> void:
	if event.pressed:
		grab_focus()
	match event.button_index:
		MOUSE_BUTTON_LEFT:
			if event.pressed:
				_press(event.position)
			else:
				finish_drag()
		MOUSE_BUTTON_RIGHT:
			_is_looking = event.pressed
			_keys.clear()
		MOUSE_BUTTON_MIDDLE:
			_is_orbiting = event.pressed
		MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN:
			if event.pressed:
				var is_closer := event.button_index == MOUSE_BUTTON_WHEEL_UP
				_distance = clampf(_distance * (0.88 if is_closer else 1.0 / 0.88), 0.05, 200.0)


func _on_motion(event: InputEventMouseMotion) -> void:
	if is_dragging():
		_set_values(gizmo.drag(event.position, event.is_command_or_control_pressed()))
	elif _is_looking:
		# The eye stays, the target moves around it.
		var eye := _eye()
		_turn(event.relative * -0.004)
		_target = eye - _facing() * Vector3(0, 0, _distance)
	elif _is_orbiting and event.shift_pressed:
		var pixel := 2.0 * _distance * tan(deg_to_rad(camera.fov) / 2.0) / size.y
		_target += _facing() * Vector3(-event.relative.x, event.relative.y, 0) * pixel
	elif _is_orbiting:
		_turn(event.relative * -0.008)
	else:
		_place_gizmo()
		gizmo.hovered = gizmo.handle_at(event.position) if _has_gizmo() else -1


func _press(at: Vector2) -> void:
	_place_camera()
	_place_gizmo()
	var handle := gizmo.handle_at(at) if _has_gizmo() else -1
	if _pose.is_open:
		if handle >= 0:
			_is_pose_dragged = true
			_pose.begin_drag()
			gizmo.start(handle, at, _pose.values())
		else:
			_pose.select(bone_at(at))
		return
	if handle >= 0:
		_edit.model.begin_gesture()
		gizmo.start(handle, at, _edit.place_values())
		return
	_edit.select(object_at(at))


## The nearest joint of the avatar whose pose is being made, or an empty string.
func bone_at(at: Vector2) -> String:
	var result := ""
	var nearest := JOINT
	for name in _joints():
		var place := _joint(name).origin
		if camera.is_position_behind(place):
			continue
		var distance := camera.unproject_position(place).distance_to(at)
		if distance < nearest:
			nearest = distance
			result = name
	return result


## Where a click selects the bone, for tests.
func joint_point(name: String) -> Vector2:
	return camera.unproject_position(_joint(name).origin)


## The bones that are drawn: fingers only of the hand that is chosen.
func _joints() -> PackedStringArray:
	var avatar: SceneAvatar = get_avatar.call() if _pose.is_open else null
	if avatar == null or avatar.rig == null:
		return []
	var side := PoseEdit.hand_side(_pose.bone)
	return PackedStringArray(Array(avatar.rig.bones()).filter(
		func(name: String) -> bool:
			return name not in PoseEdit.LEFT_OUT and (
				not PoseEdit.is_finger(name) or side != "" and name.begins_with(side)
			)
	))


## In the scene, with the axes in which the bone turns.
func _joint(name: String) -> Transform3D:
	var avatar: SceneAvatar = get_avatar.call()
	return avatar.global_transform * avatar.rig.bone_place(name)


## The object that a click selects, or an empty string.
func object_at(at: Vector2) -> String:
	for id: String in _runtime.objects:
		var object: SceneObject = _runtime.objects[id]
		if object.type in MARKED:
			var place := (object.pivot as Node3D).global_position
			if not camera.is_position_behind(place):
				if camera.unproject_position(place).distance_to(at) <= MARKER:
					return id
	return _picker.pick(_runtime, _still, camera.project_ray_origin(at), camera.project_ray_normal(at))


func _turn(by: Vector2) -> void:
	_yaw = wrapf(_yaw + by.x, -PI, PI)
	_pitch = clampf(_pitch + by.y, -PI / 2.0 + 0.01, PI / 2.0 - 0.01)


func _facing() -> Basis:
	return Basis.from_euler(Vector3(_pitch, _yaw, 0))


func _eye() -> Vector3:
	return _target + _facing() * Vector3(0, 0, _distance)


func _place_camera() -> void:
	camera.transform = Transform3D(_facing(), _eye())


func _stop_moving() -> void:
	_is_looking = false
	_is_orbiting = false
	_keys.clear()


## Null also for an object over the frame, which this view does not show.
func _selected() -> SceneObject:
	var object: SceneObject = _runtime.objects.get(_edit.selected) if _runtime != null else null
	return object if object != null and object.pivot is Node3D else null


## Tracking places the heads and hands.
func _has_gizmo() -> bool:
	if _pose.is_open:
		return _pose.bone in _joints()
	return _selected() != null and not SceneRegistry.is_tracked(_selected().type)


func _place_gizmo() -> void:
	gizmo.tool = _tool
	if _pose.is_open:
		if not _has_gizmo():
			return
		# Only the hips have a place of their own.
		var can_move := _pose.bone == PoseEdit.HIPS and _tool == Gizmo.Tool.MOVE
		gizmo.tool = Gizmo.Tool.MOVE if can_move else Gizmo.Tool.ROTATE
		var joint := _joint(_pose.bone)
		gizmo.place(camera, joint, joint.origin)
	elif _has_gizmo():
		var pivot := _selected().pivot as Node3D
		gizmo.place(camera, (pivot.get_parent() as Node3D).global_transform, _selected().rest_position())


static func _world_bounds(object: SceneObject) -> AABB:
	var pivot := object.pivot as Node3D
	var box := object.bounds()
	if not box.has_surface():
		return AABB(pivot.global_position - Vector3.ONE * 0.15, Vector3.ONE * 0.3)
	return pivot.global_transform * box


func _draw() -> void:
	if _runtime == null:
		return
	if _pose.is_open:
		_draw_joints()
		if _has_gizmo():
			gizmo.draw(self)
		return
	for id: String in _runtime.objects:
		var object: SceneObject = _runtime.objects[id]
		if object.type in MARKED:
			_draw_marker(object, id == _edit.selected)
	var selected := _selected()
	if selected != null:
		if selected.bounds().size.length() > 0.0:
			_draw_box((selected.pivot as Node3D).global_transform, selected.bounds())
		if _has_gizmo():
			gizmo.draw(self)


func _draw_joints() -> void:
	var avatar: SceneAvatar = get_avatar.call()
	var names := _joints()
	for name in names:
		if avatar.rig.above(name) in names:
			_draw_segment(_joint(avatar.rig.above(name)).origin, _joint(name).origin, Color("ffffff90"))
	for name in names:
		var place := _joint(name).origin
		if camera.is_position_behind(place):
			continue
		var is_selected := name == _pose.bone
		var radius := 3.0 if PoseEdit.is_finger(name) else 5.0
		var color := Color.WHITE if is_selected else AppTheme.OBJECT_COLORS["avatar"]
		draw_circle(camera.unproject_position(place), radius + 1.5, Color("000000a0"))
		draw_circle(camera.unproject_position(place), radius, color)


func _draw_box(place: Transform3D, box: AABB) -> void:
	for edge in EDGES:
		_draw_segment(place * box.get_endpoint(edge.x), place * box.get_endpoint(edge.y), Color("ffffffb0"))


func _draw_segment(from: Vector3, to: Vector3, color: Color) -> void:
	# Cut what is behind the camera.
	var view := camera.global_transform.affine_inverse()
	var near := -camera.near * 1.01
	var a := view * from
	var b := view * to
	if a.z > near and b.z > near:
		return
	if a.z > near:
		a = b.lerp(a, (near - b.z) / (a.z - b.z))
	elif b.z > near:
		b = a.lerp(b, (near - a.z) / (b.z - a.z))
	draw_line(
		camera.unproject_position(camera.global_transform * a),
		camera.unproject_position(camera.global_transform * b),
		color, 1.0, true
	)


func _draw_marker(object: SceneObject, is_selected: bool) -> void:
	var place := (object.pivot as Node3D).global_transform.orthonormalized()
	var color: Color = AppTheme.OBJECT_COLORS[object.type]
	if is_selected:
		color = Color.WHITE
	if object.opacity <= 0.0:
		color.a = 0.4
	if object.type == "camera":
		_draw_frustum(place, object.data["fov"], color)
	elif object.type == "light" and object.data["kind"] != "point":
		_draw_segment(place.origin, place * Vector3(0, 0, -0.35), color)
	if camera.is_position_behind(place.origin):
		return
	var at := camera.unproject_position(place.origin)
	match object.type:
		"light":
			draw_circle(at, 5.0, color)
			for i in 8:
				var ray := Vector2.from_angle(TAU * i / 8.0)
				draw_line(at + ray * 8.0, at + ray * 12.0, color, 2.0, true)
		"camera":
			draw_rect(Rect2(at - Vector2(9, 6), Vector2(12, 12)), color)
			draw_colored_polygon([at + Vector2(3, 0), at + Vector2(10, -5), at + Vector2(10, 5)], color)
		"head":
			draw_arc(at, 9.0, 0, TAU, 32, color, 2.0, true)
			draw_circle(at, 2.5, color)
		"hand":
			draw_arc(at, 6.0, 0, TAU, 32, color, 2.0, true)
			for i in 4:
				var finger := Vector2.from_angle(-PI / 2.0 + (i - 1.5) * 0.35)
				draw_line(at + finger * 7.0, at + finger * 13.0, color, 2.0, true)
		"particles":
			for i in 3:
				var arm := Vector2.from_angle(PI * i / 3.0 + PI / 2.0) * 9.0
				draw_line(at - arm, at + arm, color, 2.0, true)


func _draw_frustum(place: Transform3D, fov: float, color: Color) -> void:
	const DEPTH := 0.25
	var half := DEPTH * tan(deg_to_rad(fov) / 2.0)
	var aspect := float(_runtime.frame_size().x) / _runtime.frame_size().y
	var corners: Array[Vector3] = []
	for corner: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
		corners.append(place * Vector3(corner.x * half * aspect, corner.y * half, -DEPTH))
	for i in 4:
		_draw_segment(place.origin, corners[i], color)
		_draw_segment(corners[i], corners[(i + 1) % 4], color)


static func _create_grid() -> MeshInstance3D:
	var mesh := ImmediateMesh.new()
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.vertex_color_use_as_albedo = true
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mesh.surface_begin(Mesh.PRIMITIVE_LINES, material)
	var reach := GRID_CELLS * GRID_CELL_CM / 100.0
	var floor_y := GRID_FLOOR_CM / 100.0
	for i in range(-GRID_CELLS, GRID_CELLS + 1):
		var at := i * GRID_CELL_CM / 100.0
		mesh.surface_set_color(Color(1, 1, 1, 0.28 if i % 5 == 0 else 0.1))
		for point: Vector3 in [
			Vector3(at, floor_y, -reach), Vector3(at, floor_y, reach),
			Vector3(-reach, floor_y, at), Vector3(reach, floor_y, at),
		]:
			mesh.surface_add_vertex(point)
	mesh.surface_end()
	var grid := MeshInstance3D.new()
	grid.mesh = mesh
	return grid
