class_name SceneMath
extends RefCounted
## Places of objects as transforms, in the units of the file: centimetres in 3D, percent of the
## frame height over the frame. Both spaces have +Y up.

const STEP := 0.0001


## The place inside of the parent.
static func local(object: Dictionary) -> Transform3D:
	var position: Array = object.get("position", [0.0, 0.0, 0.0])
	var rotation: Variant = object.get("rotation", [0.0, 0.0, 0.0])
	var angles := Vector3(0, 0, rotation) if not rotation is Array else to_vector(rotation)
	var basis := Basis.from_euler(angles * (PI / 180.0))
	return Transform3D(basis.scaled(Vector3.ONE * float(object.get("scale", 1.0))), to_vector(position))


## The place in the scene. `objects` are complete objects by id; `tracked` has the places of the
## heads and hands inside of their webcams, which only the tracker knows: id -> Transform3D.
static func global(objects: Dictionary, id: String, tracked: Dictionary = {}) -> Transform3D:
	var result := Transform3D.IDENTITY
	while objects.has(id):
		var object: Dictionary = objects[id]
		var is_tracked := SceneRegistry.is_tracked(object["type"])
		result = (tracked.get(id, Transform3D.IDENTITY) if is_tracked else local(object)) * result
		id = object["parent"]
	return result


## Values of "position", "rotation" and "scale" for a transform without skew.
static func to_fields(transform: Transform3D, is_flat: bool) -> Dictionary:
	var angles := transform.basis.orthonormalized().get_euler() * (180.0 / PI)
	var position := transform.origin
	return {
		"position": _round([position.x, position.y] if is_flat else [position.x, position.y, position.z]),
		"rotation": snappedf(angles.z, STEP) if is_flat else _round([angles.x, angles.y, angles.z]),
		"scale": snappedf(transform.basis.get_scale().x, STEP),
	}


static func to_vector(list: Array) -> Vector3:
	return Vector3(list[0], list[1], list[2] if list.size() > 2 else 0.0)


static func _round(list: Array) -> Array:
	return list.map(func(value: float) -> float: return snappedf(value, STEP) + 0.0)
