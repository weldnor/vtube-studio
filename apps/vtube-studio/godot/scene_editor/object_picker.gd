class_name ObjectPicker
extends RefCounted
## Finds the object under the cursor in a running scene: first by its box, then by its triangles.

const HIDDEN := 0.05

var _triangles: Dictionary = {}  # Mesh -> TriangleMesh, slow to create


## The nearest model or person on the ray, or an empty string. In metres.
func pick(runtime: SceneRuntime, still: StillFrame, from: Vector3, direction: Vector3) -> String:
	var found := ""
	var nearest := INF
	for id: String in runtime.objects:
		var object: SceneObject = runtime.objects[id]
		if object.drawn_opacity < HIDDEN:
			continue
		for part: Node in object.meshes():
			var hit: Variant = null
			if object.type == "webcam":
				hit = _hit_person(object, still, from, direction)
			elif part is MeshInstance3D:
				hit = _hit_mesh(part as MeshInstance3D, from, direction)
			if hit != null and from.distance_to(hit) < nearest:
				nearest = from.distance_to(hit)
				found = id
	return found


## Both the ray and the result are in the world.
func _hit_mesh(part: MeshInstance3D, from: Vector3, direction: Vector3) -> Variant:
	if part.mesh == null or not part.is_visible_in_tree():
		return null
	var back := part.global_transform.affine_inverse()
	var local_from := back * from
	var local_direction := (back.basis * direction).normalized()
	if not part.get_aabb().has_point(local_from):
		if part.get_aabb().intersects_ray(local_from, local_direction) == null:
			return null
	if not _triangles.has(part.mesh):
		_triangles[part.mesh] = part.mesh.generate_triangle_mesh()
	var triangles: TriangleMesh = _triangles[part.mesh]
	if triangles == null:
		return null
	var hit := triangles.intersect_ray(local_from, local_direction)
	return null if hit.is_empty() else part.global_transform * (hit["position"] as Vector3)


static func _hit_person(
	object: SceneObject, still: StillFrame, from: Vector3, direction: Vector3
) -> Variant:
	var plane := object.content as MeshInstance3D
	var back := plane.global_transform.affine_inverse()
	var local_from := back * from
	var local_direction := back.basis * direction
	if is_zero_approx(local_direction.z) or local_from.z / local_direction.z > 0.0:
		return null
	var at := local_from - local_direction * (local_from.z / local_direction.z)
	var size := (plane.mesh as QuadMesh).size
	var uv := Vector2(at.x / size.x + 0.5, 0.5 - at.y / size.y)
	return plane.global_transform * at if still.has_person(uv) else null
