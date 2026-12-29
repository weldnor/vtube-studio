class_name TrackedPlace
extends RefCounted
## Follows the head or a hand of the tracker and decides whether objects on it are visible.

const FADE_S := 0.2

## Seconds without a face or a hand before the objects disappear.
var hide_after := 0.5
## 0 is hidden, 1 is fully visible.
var opacity := 0.0
## The head or the palm in front of the webcam, in metres. MediaPipe and Godot share the axes: Y is up, the
## camera looks along -Z.
var transform := Transform3D.IDENTITY

var _lost_for := INF


static func matrix_to_transform(matrix: PackedFloat32Array) -> Transform3D:
	var basis := Basis(
		Vector3(matrix[0], matrix[1], matrix[2]),
		Vector3(matrix[4], matrix[5], matrix[6]),
		Vector3(matrix[8], matrix[9], matrix[10])
	)
	return Transform3D(basis, Vector3(matrix[12], matrix[13], matrix[14]) / 100.0)


func set_pose(matrix: PackedFloat32Array, found: bool) -> void:
	if found:
		transform = matrix_to_transform(matrix)
		_lost_for = 0.0
	elif _lost_for == 0.0:
		_lost_for = 1e-6  # lost since now, `advance` counts from here


## Hide at once and wait for a new pose.
func forget() -> void:
	_lost_for = INF
	opacity = 0.0


## Whether it is seen, or was a moment ago.
func is_here() -> bool:
	return _lost_for <= hide_after


func advance(delta: float) -> void:
	if _lost_for > 0.0:
		_lost_for += delta
	var target := 0.0 if _lost_for > hide_after else 1.0
	opacity = move_toward(opacity, target, delta / FADE_S)


## The place on a plane of this height that shows the picture of the webcam, which has the
## vertical field of view `fov` in degrees. The plane goes through the middle of the head or the palm.
func on_plane(height: float, fov: float) -> Transform3D:
	var distance := maxf(-transform.origin.z, 0.01)
	var size := height / (2.0 * distance * tan(deg_to_rad(fov) / 2.0))
	return Transform3D(
		transform.basis * size, Vector3(transform.origin.x, transform.origin.y, 0.0) * size
	)
