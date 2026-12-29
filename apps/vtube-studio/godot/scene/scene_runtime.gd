class_name SceneRuntime
extends Node
## A running scene. It has a world of its own, which any viewport can show, and goes on living
## when the graph around it changes.

## The backdrop is alone on this layer, so that a view can leave it out.
const BACKDROP_LAYER := 1 << 19

var world := World3D.new()
## Images and texts over the frame.
var canvas := World2D.new()
## Object id -> SceneObject, in the order of the file.
var objects: Dictionary = {}
## The complete scene that is shown, see `SceneChecker`, with the temporary values.
var data: Dictionary = {}
## Off: everything stands still at its place, as the editor needs it.
var is_playing := true:
	set(value):
		if value != is_playing:
			is_playing = value
			for object: SceneObject in objects.values():
				object.restart(value)

## What the characters follow, or null.
var tracking: Tracking
## The characters stay as they are, while the mouse moves something on them.
var holds_avatars := false

var _saved: Dictionary = {}  # the scene without the temporary values
var _temporary: Dictionary = {}
var _holder := SubViewport.new()  # keeps the nodes in the worlds, is never drawn
var _space := Node3D.new()
var _flat := Node2D.new()
var _backdrop := MeshInstance3D.new()
var _is_backdrop_shown := true
var _backdrop_material := ShaderMaterial.new()
var _video: Texture2D
var _mask: Texture2D
var _size := Vector2i(1280, 720)
var _crop := Vector2.ONE
var _webcam_fov := 63.0
var _is_flat_dirty := true
var _head := TrackedPlace.new()  # for scripts, also in a scene without a head
var _drawn_at := 0
# The way of the picture from one camera to another, see `_move_view`.
var _viewed := ""  # the camera of the last frame
var _view := Transform3D.IDENTITY
var _view_fov := 0.0
var _start_view := Transform3D.IDENTITY
var _start_fov := 0.0
var _move_time := 0.0
var _moved := 0.0


func _init() -> void:
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color.BLACK
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color.WHITE
	world.environment = environment
	_holder.size = Vector2i(2, 2)
	_holder.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_holder.world_3d = world
	_holder.world_2d = canvas
	add_child(_holder)
	_holder.add_child(_space)
	_holder.add_child(_flat)
	_backdrop_material.shader = preload("res://shaders/backdrop.gdshader")
	var quad := QuadMesh.new()
	quad.material = _backdrop_material
	_backdrop.mesh = quad
	_backdrop.custom_aabb = AABB(Vector3.ONE * -1e4, Vector3.ONE * 2e4)
	_backdrop.layers = BACKDROP_LAYER
	_space.add_child(_backdrop)


## Shows this scene; objects that stay are changed in place.
## Returns an error text and changes nothing when a file cannot be loaded.
func apply(scene: Dictionary) -> String:
	scene = _without_logic(scene)
	var error := _show(_with(scene, _temporary))
	if error == "":
		_saved = scene
	return error


## The file has other content now. The objects that show it stay as they are, only their content is
## new. With a broken file they keep the old one.
func reload(path: String) -> void:
	for object: SceneObject in objects.values():
		if object.content is SceneAvatar:
			if (object.content as SceneAvatar).path == path:
				(object.content as SceneAvatar).reload()
			(object.content as SceneAvatar).reload_pose(path)
			continue
		var field := SceneObject.file_field(object.type)
		if field == "" or object.data[field] != path:
			continue
		var node := SceneObject.load_content(object.data)
		if node != null:
			object.apply(object.data, node)
			_is_flat_dirty = _is_flat_dirty or SceneRegistry.is_flat(object.type)


## Values that lie over the scene and are never saved: object id -> field -> value, an empty id is the
## scene itself. Returns an error text and changes nothing when a file cannot be loaded.
func set_temporary(values: Dictionary) -> String:
	var error := _show(_with(_saved, values)) if not _saved.is_empty() else ""
	if error == "":
		_temporary = values
	return error


## Timers have nothing to show.
static func _without_logic(scene: Dictionary) -> Dictionary:
	var is_logic := func(item: Dictionary) -> bool: return SceneRegistry.is_logic(item["type"])
	if not scene["objects"].any(is_logic):
		return scene
	var result := scene.duplicate()
	result["objects"] = scene["objects"].filter(
		func(item: Dictionary) -> bool: return not is_logic.call(item)
	)
	return result


## The scene with other values. What does not change stays the same dictionary.
static func _with(scene: Dictionary, values: Dictionary) -> Dictionary:
	if values.is_empty():
		return scene
	var result := scene.merged(values.get("", {}), true)
	result["objects"] = scene["objects"].map(
		func(item: Dictionary) -> Dictionary:
			return item.merged(values[item["id"]], true) if values.has(item["id"]) else item
	)
	return result


## Whether only values differ: the objects, their order, parents and files are the same.
func _has_same_objects(scene: Dictionary) -> bool:
	if data.is_empty() or scene["objects"].size() != data["objects"].size():
		return false
	for i: int in scene["objects"].size():
		var item: Dictionary = scene["objects"][i]
		var old: Dictionary = data["objects"][i]
		if is_same(item, old):
			continue
		if item["id"] != old["id"] or item["type"] != old["type"] or item["parent"] != old["parent"]:
			return false
		if objects[item["id"]].needs_loading(item):
			return false
	return true


## The quick way for values that change every frame.
func _update(scene: Dictionary) -> void:
	for item: Dictionary in scene["objects"]:
		var object: SceneObject = objects[item["id"]]
		if not is_same(object.data, item) and object.data != item:
			object.apply(item, null)
			_is_flat_dirty = _is_flat_dirty or SceneRegistry.is_flat(object.type)
	data = scene
	_apply_fields()


func _show(scene: Dictionary) -> String:
	if scene == data:
		return ""
	if _has_same_objects(scene):
		_update(scene)
		return ""
	var loaded := {}
	for item: Dictionary in scene["objects"]:
		var current: SceneObject = objects.get(item["id"])
		var field := SceneObject.file_field(item["type"])
		if field == "" or _is_kept(current, item) and not current.needs_loading(item):
			continue
		var node := SceneObject.load_content(item)
		if node == null:
			for other: Node in loaded.values():
				other.free()
			return "scene '%s': object '%s': cannot load '%s'" % [scene["id"], item["id"], item[field]]
		loaded[item["id"]] = node

	data = scene
	_is_flat_dirty = true
	var next := {}
	for item: Dictionary in scene["objects"]:
		var current: SceneObject = objects.get(item["id"])
		next[item["id"]] = current if _is_kept(current, item) else SceneObject.create(item)
	# Take out everything that moves first: a parent and a child may change places.
	for item: Dictionary in scene["objects"]:
		var pivot: Node = next[item["id"]].pivot
		if pivot.get_parent() != null and pivot.get_parent() != _parent_of(item, next):
			pivot.get_parent().remove_child(pivot)
	for item: Dictionary in scene["objects"]:
		var object: SceneObject = next[item["id"]]
		var parent := _parent_of(item, next)
		if object.pivot.get_parent() == null:
			parent.add_child(object.pivot)
		parent.move_child(object.pivot, -1)  # images and texts are drawn in this order
	for id: String in objects:
		if next.get(id) != objects[id]:
			objects[id].free_nodes()
	objects = next
	for item: Dictionary in scene["objects"]:
		objects[item["id"]].apply(item, loaded.get(item["id"]))

	_apply_fields()
	return ""


func _apply_fields() -> void:
	world.environment.ambient_light_energy = data["ambient"]
	_backdrop_material.set_shader_parameter("has_video", data["background"] == "video")
	if ParamSpec.is_color(data["background"]):
		_backdrop_material.set_shader_parameter("color", Color(data["background"]))
	show_backdrop(_is_backdrop_shown)


## There is nothing behind the objects.
func is_transparent() -> bool:
	return data.get("background") == "transparent"


## The picture that comes to the scene and the mask of the person, which may be null.
func set_input(video: Texture2D, mask: Texture2D) -> void:
	_video = video
	_mask = mask


## `crop` is the visible part of the webcam frame, `webcam_fov` belongs to the whole frame.
func set_frame(size: Vector2i, crop: Vector2, webcam_fov: float) -> void:
	_is_flat_dirty = _is_flat_dirty or size != _size
	_size = size
	_crop = crop
	_webcam_fov = webcam_fov


func frame_size() -> Vector2i:
	return _size


func set_pose(matrix: PackedFloat32Array, found: bool) -> void:
	_head.set_pose(matrix, found)
	for object: SceneObject in objects.values():
		if object.type == "head":
			object.tracked.set_pose(matrix, found)


## No poses come any more, the last one gets old.
func forget_pose() -> void:
	_head.forget()
	for object: SceneObject in objects.values():
		if object.type == "head":
			object.tracked.forget()


## `side` is "left" or "right" for the user.
func set_hand(side: String, matrix: PackedFloat32Array, found: bool) -> void:
	for object: SceneObject in objects.values():
		if object.type == "hand" and object.data["side"] == side:
			object.tracked.set_pose(matrix, found)


func forget_hands() -> void:
	for object: SceneObject in objects.values():
		if object.type == "hand":
			object.tracked.forget()


## The viewport will show this scene over the whole frame.
func show_in(viewport: SubViewport) -> void:
	viewport.world_3d = world
	viewport.world_2d = canvas


## Brings everything up to now. Call it before every frame.
func prepare() -> void:
	var now := Time.get_ticks_usec()
	advance((now - _drawn_at) / 1e6 if _drawn_at > 0 else 0.0)
	_drawn_at = now


func advance(delta: float) -> void:
	_backdrop_material.set_shader_parameter("video", _video)
	_head.advance(delta)
	var opacities := {}
	for id: String in objects:
		var object: SceneObject = objects[id]
		if object.content is SceneAvatar:
			(object.content as SceneAvatar).tracking = tracking
			(object.content as SceneAvatar).is_held = holds_avatars
		object.advance(delta, is_playing)
		if object.type == "webcam":
			_update_plane(object)
	for id: String in objects:
		objects[id].draw(_opacity(id, opacities))
		if objects[id].tracked != null:
			_update_tracked(objects[id])
	if _is_flat_dirty:
		_layout()
	_move_view(delta)


## Places the camera of the pass where a camera of the scene is, by default the active one. On the way
## from one active camera to another it is between them.
func place_camera(camera: Camera3D, id := "") -> void:
	var object: SceneObject = objects.get(id)
	var is_moving: bool = object == null and _viewed == data["camera"] and _moved < _move_time
	if object == null:
		object = objects[data["camera"]]
	camera.global_transform = _view if is_moving else object.pivot.global_transform.orthonormalized()
	camera.fov = _view_fov if is_moving else object.data["fov"]


## The way starts from what the last frame has shown, so another change on the way makes no jump. It ends
## at the camera of now, which may move too. The editor shows the chosen camera at once.
func _move_view(delta: float) -> void:
	if data.is_empty():
		return  # the editor has no scene yet
	var active: SceneObject = objects[data["camera"]]
	if data["camera"] != _viewed:
		_move_time = data["camera_time"] if _viewed != "" and is_playing else 0.0
		_moved = 0.0
		_start_view = _view
		_start_fov = _view_fov
		_viewed = data["camera"]
	_moved = minf(_moved + delta, _move_time)
	_view = active.pivot.global_transform.orthonormalized()
	_view_fov = active.data["fov"]
	if _moved < _move_time:
		var part := smoothstep(0.0, 1.0, _moved / _move_time)
		_view = _start_view.interpolate_with(_view, part)
		_view_fov = lerpf(_start_fov, _view_fov, part)


## The video or the color behind the scene.
func show_backdrop(is_shown: bool) -> void:
	_is_backdrop_shown = is_shown
	_backdrop.visible = is_shown and not is_transparent()


## Characters whose file turned out to be broken after the scene was shown: they load in the background.
func load_errors() -> PackedStringArray:
	var result: PackedStringArray = []
	for object: SceneObject in objects.values():
		var avatar := object.content as SceneAvatar
		if avatar != null and avatar.error != "":
			result.append(
				"scene '%s': object '%s': file '%s' %s"
				% [data["id"], object.id, avatar.path, avatar.error]
			)
	return result


## Places of the heads and hands inside of their parents in the units of the file, for `SceneMath.global`.
func tracked_places() -> Dictionary:
	var result := {}
	for id: String in objects:
		if objects[id].tracked != null:
			var place: Transform3D = objects[id].pivot.transform
			place.origin *= 100.0
			result[id] = place
	return result


func is_head_seen() -> bool:
	return _head.is_here()


## The last place of the head in the scene, in the units of the file. Without `id` it is the head of the
## user: the first one in a webcam, or where it would be in front of the first webcam.
func head_place(id := "") -> Transform3D:
	var webcam: SceneObject = null
	for object: SceneObject in objects.values():
		if object.type == "head" and id in ["", object.id]:
			var parent: SceneObject = objects[object.data["parent"]]
			if parent.type == "avatar":
				if id == "":
					continue
				var here := (object.pivot as Node3D).global_transform
				here.origin *= 100.0
				return here
			webcam = parent
			break
	if webcam == null:
		for object: SceneObject in objects.values():
			if object.type == "webcam":
				webcam = object
				break
	var height: float = SceneRegistry.TYPES["webcam"]["fields"]["height"]["default"]
	var plane := Transform3D.IDENTITY
	if webcam != null:
		height = webcam.data["height"]
		plane = (webcam.pivot as Node3D).global_transform
	var place := plane * _head.on_plane(height / 100.0, _head_fov())
	place.origin *= 100.0
	return place


## Adds something that belongs only to this view of the scene, for example a grid.
func add_helper(node: Node3D) -> void:
	_space.add_child(node)


static func _is_kept(object: SceneObject, item: Dictionary) -> bool:
	return object != null and object.type == item["type"]


func _parent_of(item: Dictionary, list: Dictionary) -> Node:
	if item["parent"] != "":
		return list[item["parent"]].pivot
	return _flat if SceneRegistry.is_flat(item["type"]) else _space


func _opacity(id: String, known: Dictionary) -> float:
	if not known.has(id):
		var object: SceneObject = objects[id]
		var parent: String = object.data["parent"]
		known[id] = (
			object.opacity
			* (object.tracked.opacity if object.tracked != null and not _is_on_avatar(object) else 1.0)
			* (_opacity(parent, known) if parent != "" else 1.0)
		)
	return known[id]


func _update_plane(object: SceneObject) -> void:
	var height: float = object.data["height"] / 100.0
	var mesh := (object.content as MeshInstance3D).mesh as QuadMesh
	var size := Vector2(height * _size.x / _size.y, height)
	if mesh.size != size:
		mesh.size = size
	var material := object.plane_material()
	material.set_shader_parameter("video", _video)
	material.set_shader_parameter("mask", _mask)
	material.set_shader_parameter("crop", _crop)


## The head and the hands of a character are always there.
func _is_on_avatar(object: SceneObject) -> bool:
	return objects[object.data["parent"]].type == "avatar"


func _update_tracked(object: SceneObject) -> void:
	if _is_on_avatar(object):
		var avatar := objects[object.data["parent"]].content as SceneAvatar
		(object.pivot as Node3D).transform = (
			avatar.hand_place(object.data["side"]) if object.type == "hand" else avatar.head_place()
		)
		return
	var height: float = objects[object.data["parent"]].data["height"] / 100.0
	(object.pivot as Node3D).transform = object.tracked.on_plane(height, _head_fov())


## The part of the view of the webcam that is seen, in degrees.
func _head_fov() -> float:
	return rad_to_deg(2.0 * atan(tan(deg_to_rad(_webcam_fov) / 2.0) * _crop.y))


func _layout() -> void:
	_is_flat_dirty = false
	_flat.position = Vector2(_size) / 2.0
	var scales := {}
	for id: String in objects:
		if SceneRegistry.is_flat(objects[id].type):
			objects[id].layout(_size.y, _scale(id, scales))


func _scale(id: String, known: Dictionary) -> float:
	if not known.has(id):
		var item: Dictionary = objects[id].data
		known[id] = item["scale"] * (_scale(item["parent"], known) if item["parent"] != "" else 1.0)
	return known[id]
