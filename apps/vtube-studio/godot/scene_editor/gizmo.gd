class_name Gizmo
extends RefCounted
## Handles that move, rotate and scale an object with the mouse. Drawn over the 3D view, so it
## adds nothing to the scene. The axes are those of the parent, because the fields of an object
## are relative to it: an arrow changes exactly one number.

enum Tool { MOVE, ROTATE, SCALE }

## Handles 0..2 are the axes, this one is the middle.
const CENTER := 3
const LENGTH := 90.0  # pixels
const GRAB := 9.0
const MIDDLE := 11.0
const CIRCLE_POINTS := 48
const AXES: Array[Vector3] = [Vector3.RIGHT, Vector3.UP, Vector3.BACK]
const STEP_CM := 5.0
const STEP_DEGREES := 15.0
const STEP_SCALE := 0.1

var tool := Tool.MOVE
var hovered := -1
var dragged := -1

var _camera: Camera3D
var _origin := Vector3.ZERO  # in the world, metres
var _parent := Transform3D.IDENTITY
var _start_at := Vector2.ZERO
var _start_fields: Dictionary = {}
var _start_origin := Vector3.ZERO
var _start_parent := Transform3D.IDENTITY
var _start_hit := Vector3.ZERO
var _start_offset := 0.0
var _last_angle := 0.0
var _angle := 0.0


## `parent` and `origin` are places in the world of the scene, in metres.
func place(camera: Camera3D, parent: Transform3D, origin: Vector3) -> void:
	_camera = camera
	_parent = parent
	_origin = origin


## The handle under the cursor, or -1.
func handle_at(at: Vector2) -> int:
	if _camera == null or _camera.is_position_behind(_origin):
		return -1
	var center := _camera.unproject_position(_origin)
	if tool != Tool.ROTATE and at.distance_to(center) <= MIDDLE:
		return CENTER
	var best := -1
	var nearest := GRAB
	for axis in 3:
		var points := _points(axis)
		for i in points.size() - 1:
			var distance := at.distance_to(
				Geometry2D.get_closest_point_to_segment(at, points[i], points[i + 1])
			)
			if distance < nearest:
				nearest = distance
				best = axis
	return best


## `fields` are the "position", "rotation" and "scale" of the object.
func start(handle: int, at: Vector2, fields: Dictionary) -> void:
	dragged = handle
	_start_at = at
	_start_fields = fields.duplicate(true)
	_start_origin = _origin
	_start_parent = _parent
	_angle = 0.0
	match tool:
		Tool.MOVE:
			if handle == CENTER:
				_start_hit = _on_screen_plane(at)
			else:
				_start_offset = _along_axis(handle, at, 0.0)
		Tool.ROTATE:
			_last_angle = _angle_at(handle, at)


func stop() -> void:
	dragged = -1


## New values for the fields. `is_stepped` moves in round steps.
func drag(at: Vector2, is_stepped: bool) -> Dictionary:
	match tool:
		Tool.MOVE:
			return _move(at, is_stepped)
		Tool.ROTATE:
			return _rotate(at, is_stepped)
	return _scale(at, is_stepped)


func draw(canvas: CanvasItem) -> void:
	if _camera == null or _camera.is_position_behind(_origin):
		return
	var center := _camera.unproject_position(_origin)
	for axis in 3:
		var is_active := axis == (dragged if dragged >= 0 else hovered)
		var color := AppTheme.AXIS_COLORS[axis]
		color = Color.WHITE if is_active else color
		var points := _points(axis)
		if points.size() < 2:
			continue
		canvas.draw_polyline(points, color, 3.0 if is_active else 2.0, true)
		var end := points[-1]
		if tool == Tool.MOVE and end.distance_to(center) > 12.0:
			var forward := (end - center).normalized() * 14.0
			var aside := forward.orthogonal() * 0.4
			canvas.draw_colored_polygon([end + forward, end + aside, end - aside], color)
		elif tool == Tool.SCALE:
			canvas.draw_rect(Rect2(end - Vector2.ONE * 5.0, Vector2.ONE * 10.0), color)
	if tool != Tool.ROTATE:
		var is_active := CENTER == (dragged if dragged >= 0 else hovered)
		canvas.draw_circle(center, 7.0, Color.WHITE if is_active else Color("ececec90"))
		canvas.draw_arc(center, 7.0, 0, TAU, 24, Color("00000080"), 1.0, true)


## Where a handle can be grabbed, for tests.
func grab_point(handle: int) -> Vector2:
	if handle == CENTER:
		return _camera.unproject_position(_origin)
	var points := _points(handle)
	return points[-1] if tool != Tool.ROTATE else points[CIRCLE_POINTS / 8]


func _move(at: Vector2, is_stepped: bool) -> Dictionary:
	var position: Array = (_start_fields["position"] as Array).duplicate()
	var cm := 100.0 / _start_parent.basis.get_scale().x
	var step := STEP_CM if is_stepped else 0.1
	if dragged == CENTER:
		var moved := _start_parent.basis.orthonormalized().inverse() * (_on_screen_plane(at) - _start_hit)
		for i in 3:
			position[i] = _limit(snappedf(position[i] + moved[i] * cm, step))
	else:
		var moved := _along_axis(dragged, at, _start_offset) - _start_offset
		position[dragged] = _limit(snappedf(position[dragged] + moved * cm, step))
	return {"position": position}


func _rotate(at: Vector2, is_stepped: bool) -> Dictionary:
	var now := _angle_at(dragged, at)
	_angle += wrapf(now - _last_angle, -PI, PI)
	_last_angle = now
	var degrees := snappedf(rad_to_deg(_angle), STEP_DEGREES if is_stepped else 0.1)
	var rotation: Array = (_start_fields["rotation"] as Array).duplicate()
	# Y is the outermost angle, and any angle is when the others are zero.
	var is_alone := true
	for i in 3:
		is_alone = is_alone and (i == dragged or is_zero_approx(rotation[i]))
	if dragged == 1 or is_alone:
		var angle: float = rotation[dragged] + degrees
		if is_stepped:
			angle = snappedf(angle, STEP_DEGREES)
		rotation[dragged] = snappedf(wrapf(angle, -180.0, 180.0), 0.1) + 0.0
		return {"rotation": rotation}
	var basis := SceneMath.local({"rotation": rotation}).basis
	basis = Basis(AXES[dragged], deg_to_rad(degrees)) * basis
	return {"rotation": SceneMath.to_fields(Transform3D(basis, Vector3.ZERO), false)["rotation"]}


func _scale(at: Vector2, is_stepped: bool) -> Dictionary:
	var ratio := 1.0
	if dragged == CENTER:
		var moved := at - _start_at
		ratio = exp((moved.x - moved.y) / 150.0)
	else:
		var center := _camera.unproject_position(_start_origin)
		var arm := _start_at - center
		ratio = maxf((at - center).dot(arm) / maxf(arm.length_squared(), 1.0), 0.0)
	var scale: float = _start_fields["scale"] * ratio
	return {"scale": clampf(snappedf(scale, STEP_SCALE if is_stepped else 0.001), 0.01, 1000.0)}


static func _limit(value: float) -> float:
	return clampf(value, -SceneRegistry.RANGE_CM, SceneRegistry.RANGE_CM) + 0.0


func _axis(index: int) -> Vector3:
	return (_parent.basis * AXES[index]).normalized()


## Metres in the scene that look as long as LENGTH on the screen.
func _reach() -> float:
	var depth := -(_camera.global_transform.affine_inverse() * _origin).z
	var height := _camera.get_viewport().get_visible_rect().size.y
	return LENGTH / height * 2.0 * depth * tan(deg_to_rad(_camera.fov) / 2.0)


## The line of an axis or its circle on the screen.
func _points(axis: int) -> PackedVector2Array:
	var result: PackedVector2Array = []
	var reach := _reach()
	if tool != Tool.ROTATE:
		return [
			_camera.unproject_position(_origin),
			_camera.unproject_position(_origin + _axis(axis) * reach),
		]
	var side := _axis((axis + 1) % 3) * reach
	var up := _axis((axis + 2) % 3) * reach
	for i in CIRCLE_POINTS + 1:
		var angle := TAU * i / CIRCLE_POINTS
		result.append(_camera.unproject_position(_origin + side * cos(angle) + up * sin(angle)))
	return result


## Metres along the axis from the start to the point nearest to the cursor. `fallback` is used when
## the axis points at the camera.
func _along_axis(axis: int, at: Vector2, fallback: float) -> float:
	var line := (_start_parent.basis * AXES[axis]).normalized()
	var from := _camera.project_ray_origin(at)
	var ray := _camera.project_ray_normal(at)
	var dot := line.dot(ray)
	if absf(dot) > 0.999:
		return fallback
	var between := _start_origin - from
	return (dot * ray.dot(between) - line.dot(between)) / (1.0 - dot * dot)


func _on_screen_plane(at: Vector2) -> Vector3:
	var plane := Plane(_camera.global_basis.z, _start_origin)
	var hit: Variant = plane.intersects_ray(
		_camera.project_ray_origin(at), _camera.project_ray_normal(at)
	)
	return hit if hit != null else _start_origin


func _angle_at(axis: int, at: Vector2) -> float:
	var normal := (_start_parent.basis * AXES[axis]).normalized()
	var center := _camera.unproject_position(_start_origin)
	var facing := normal.dot((_camera.global_position - _start_origin).normalized())
	if absf(facing) > 0.25:
		var hit: Variant = Plane(normal, _start_origin).intersects_ray(
			_camera.project_ray_origin(at), _camera.project_ray_normal(at)
		)
		if hit != null:
			var side := (_start_parent.basis * AXES[(axis + 1) % 3]).normalized()
			var up := (_start_parent.basis * AXES[(axis + 2) % 3]).normalized()
			var arm: Vector3 = hit - _start_origin
			return atan2(arm.dot(up), arm.dot(side))
	# The circle looks like a line: moving across the axis turns.
	var direction := (
		_camera.unproject_position(_start_origin + normal * _reach()) - center
	).normalized()
	return -(at - _start_at).dot(direction.orthogonal()) / LENGTH
