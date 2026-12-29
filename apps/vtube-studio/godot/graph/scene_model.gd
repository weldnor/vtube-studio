class_name SceneModel
extends RefCounted
## The scenes of a `ProjectModel`: every change is a command with a step in the common history.

const LAST_CAMERA := "A scene needs at least one camera. Add another one first."

var _model: ProjectModel


func _init(model: ProjectModel) -> void:
	_model = model


## Well-formed scenes as they are in the file. Do not change them.
func list() -> Array:
	return scenes_in(_model.state())


func ids() -> PackedStringArray:
	return PackedStringArray(list().map(func(item: Dictionary) -> String: return item["id"]))


## The scene in the file, or an empty dictionary. Do not change it.
func scene(id: String) -> Dictionary:
	return ProjectModel.find_in(list(), id)


func title(id: String) -> String:
	var name := str(value(id, "name")).strip_edges()
	return name if name != "" else id


## The value from the file, or the default one.
func value(id: String, field: String) -> Variant:
	return scene(id).get(field, SceneRegistry.SCENE_FIELDS[field]["default"])


## Cameras of the scene, for a list: {"id", "title"}.
func cameras(id: String) -> Array:
	return objects(id).filter(
		func(data: Dictionary) -> bool: return data.get("type") == "camera"
	).map(
		func(data: Dictionary) -> Dictionary:
			return {"id": data["id"], "title": object_title(id, data["id"])}
	)


## Nodes that show the scene.
func shown_by(id: String) -> PackedStringArray:
	var result: PackedStringArray = []
	for node in _model.node_ids():
		if _model.node_type(node) == "SceneRender" and is_same(_model.param(node, "scene"), id):
			result.append(node)
	return result


## Well-formed objects as they are in the file. Do not change them.
func objects(id: String) -> Array:
	return objects_in(scene(id))


## The object in the file, or an empty dictionary. Do not change it.
func object(id: String, object_id: String) -> Dictionary:
	return ProjectModel.find_in(objects(id), object_id)


func object_title(id: String, object_id: String) -> String:
	var name := str(object_value(id, object_id, "name")).strip_edges()
	return name if name != "" else object_id


## The value from the file, or the default one.
func object_value(id: String, object_id: String, field: String) -> Variant:
	var data := object(id, object_id)
	var fields := SceneRegistry.fields(str(data.get("type", "")))
	return data.get(field, fields[field]["default"] if fields.has(field) else null)


## The object and everything inside of it.
func branch(id: String, object_id: String) -> PackedStringArray:
	var result: PackedStringArray = [object_id]
	var is_growing := true
	while is_growing:
		is_growing = false
		for data: Dictionary in objects(id):
			if data.get("parent", "") in result and data["id"] not in result:
				result.append(data["id"])
				is_growing = true
	return result


## Returns the id of the new scene.
func add_scene() -> String:
	var next := _model.copy_state()
	var id := insert_new(next)
	_model.commit(next)
	return id


func duplicate_scene(id: String) -> String:
	if scene(id).is_empty():
		return ""
	var next := _model.copy_state()
	var original := ProjectModel.find_in(next["scenes"], id)
	var copy := original.duplicate(true)
	copy["id"] = ProjectModel.free_id_in(next["scenes"], id)
	copy["name"] = title(id) + " copy"
	next["scenes"].insert(next["scenes"].find(original) + 1, copy)
	_model.commit(next)
	return copy["id"]


## A scene on the air stays: without it the picture would stop.
## Returns an error text and changes nothing then.
func remove_scene(id: String) -> String:
	if not shown_by(id).is_empty():
		return "The pipeline shows this scene. Choose another scene in the Scene node first."
	var next := _model.copy_state()
	next["scenes"].erase(ProjectModel.find_in(next["scenes"], id))
	_model.commit(next)
	return ""


## Returns an error text and changes nothing when the value does not fit.
func set_value(id: String, field: String, new_value: Variant) -> String:
	if scene(id).is_empty() or not SceneRegistry.SCENE_FIELDS.has(field):
		return "there is no field '%s' of scene '%s'" % [field, id]
	var error := ParamSpec.check(SceneRegistry.SCENE_FIELDS[field], new_value)
	if error != "":
		return error
	if field == "camera" and object(id, new_value).get("type") != "camera":
		return "must be the id of a camera"
	var next := _model.copy_state()
	ProjectModel.find_in(next["scenes"], id)[field] = ProjectModel.to_floats(new_value)
	_model.commit(next)
	return ""


## `values` are the fields that differ from the defaults. `wanted_id` is a hint.
## Returns the id of the new object, or an empty string when it cannot be there.
func add_object(
	id: String, type: String, values: Dictionary = {}, wanted_id: String = ""
) -> String:
	if scene(id).is_empty() or not SceneRegistry.TYPES.has(type):
		return ""
	var parent := str(values.get("parent", ""))
	if SceneRegistry.check_parent(type, str(object(id, parent).get("type", ""))) != "":
		return ""
	var next := _model.copy_state()
	var target := ProjectModel.find_in(next["scenes"], id)
	if not target.get("objects") is Array:
		target["objects"] = []
	var new_id := ProjectModel.free_id_in(target["objects"], wanted_id if wanted_id != "" else type)
	var data := {"id": new_id, "type": type, "name": SceneRegistry.title(type)}
	target["objects"].append(data.merged(ProjectModel.to_floats(values), true))
	_model.commit(next)
	return new_id


## Removes the object with everything inside of it.
## Nodes that show a camera which is gone show the active one.
## Returns an error text and changes nothing when no camera would be left.
func remove_object(id: String, object_id: String) -> String:
	if object(id, object_id).is_empty():
		return ""
	var gone := branch(id, object_id)
	var cameras := objects(id).filter(
		func(data: Dictionary) -> bool: return data.get("type") == "camera"
	)
	var left := cameras.filter(func(data: Dictionary) -> bool: return data["id"] not in gone)
	if left.is_empty() and not cameras.is_empty():
		return LAST_CAMERA
	var next := _model.copy_state()
	var target := ProjectModel.find_in(next["scenes"], id)
	target["objects"] = target["objects"].filter(
		func(data: Variant) -> bool: return not (ProjectModel.has_id(data) and data["id"] in gone)
	)
	if target.get("camera") in gone:
		target["camera"] = left[0]["id"]
	for node: Variant in next["nodes"]:
		if not node is Dictionary or not node.get("params") is Dictionary:
			continue
		if node.get("type") == "SceneRender" and is_same(node["params"].get("scene"), id):
			if str(node["params"].get("camera", "")) in gone:
				node["params"].erase("camera")  # the active one
	_model.commit(next)
	return ""


## Copies the object with everything inside of it. Returns the id of the copy, or an empty string.
func duplicate_object(id: String, object_id: String) -> String:
	if object(id, object_id).is_empty():
		return ""
	var next := _model.copy_state()
	var target: Array = ProjectModel.find_in(next["scenes"], id)["objects"]
	var copies := {}  # old id -> copy
	var last := 0
	var wanted := branch(id, object_id)
	for data: Dictionary in objects(id):
		if data["id"] not in wanted or copies.has(data["id"]):
			continue
		var copy := data.duplicate(true)
		copy["id"] = ProjectModel.free_id_in(target + copies.values(), data["id"])
		copies[data["id"]] = copy
		last = target.find(ProjectModel.find_in(target, data["id"]))
	for copy: Dictionary in copies.values():
		if copies.has(copy.get("parent", "")) and copy != copies[object_id]:
			copy["parent"] = copies[copy["parent"]]["id"]
		last += 1
		target.insert(last, copy)
	_model.commit(next)
	return copies[object_id]["id"]


## Only this value is checked, so that mistakes of a file can be repaired one by one.
## Returns an error text and changes nothing when the value does not fit.
func set_object_value(id: String, object_id: String, field: String, new_value: Variant) -> String:
	return set_object_values(id, object_id, {field: new_value})


## The same for several values at once. The parent is changed by `move_object`.
func set_object_values(id: String, object_id: String, values: Dictionary) -> String:
	var data := object(id, object_id)
	var fields := SceneRegistry.fields(str(data.get("type", "")))
	for field: String in values:
		if not fields.has(field) or field == "parent":
			return "object '%s' has no field '%s' to change" % [object_id, field]
		var error := ParamSpec.check(fields[field], values[field])
		if error != "":
			return error
	var changed := {}
	for field: String in values:
		var new_value: Variant = ProjectModel.to_floats(values[field])
		var current: Variant = object_value(id, object_id, field)
		if typeof(current) != typeof(new_value) or current != new_value:
			changed[field] = new_value
	if changed.is_empty():
		return ""
	if changed.has("model") and not values.has("animation") and data.has("animation"):
		changed["animation"] = ""  # another model has other clips
	var next := _model.copy_state()
	_object_in(next, id, object_id).merge(changed, true)
	_model.commit(next)
	return ""


## Puts the object into another parent (an empty id is the scene) and before another object, or at
## the end. It stays where it is on the screen; `tracked` are places of heads and hands that the tracker
## gave, see `SceneMath.global`. Returns an error text and changes nothing when it cannot be there.
func move_object(
	id: String, object_id: String, parent: String, before: String = "", tracked: Dictionary = {}
) -> String:
	var data := object(id, object_id)
	if data.is_empty() or parent != "" and object(id, parent).is_empty():
		return "there is no such object"
	if parent in branch(id, object_id):
		return "An object cannot be inside of itself."
	var type := str(data.get("type"))
	var error := SceneRegistry.check_parent(type, str(object(id, parent).get("type", "")))
	if error != "":
		return error.left(1).to_upper() + error.substr(1) + "."
	var next := _model.copy_state()
	var moved := _object_in(next, id, object_id)
	if parent != str(data.get("parent", "")):
		if parent == "":
			moved.erase("parent")
		else:
			moved["parent"] = parent
		if SceneRegistry.fields(type).has("position"):
			var complete := {}
			for item: Dictionary in _model.checked_scenes[id]["objects"]:
				complete[item["id"]] = item
			var place := SceneMath.global(complete, parent, tracked).affine_inverse()
			place *= SceneMath.global(complete, object_id, tracked)
			var values := SceneMath.to_fields(place, SceneRegistry.is_flat(type))
			for field: String in values:
				error = ParamSpec.check(SceneRegistry.fields(type)[field], values[field])
				if error != "":
					return "The %s %s." % [field, error]
			moved.merge(ProjectModel.to_floats(values), true)
	var target: Array = ProjectModel.find_in(next["scenes"], id)["objects"]
	if before != object_id:
		target.erase(moved)
		var follower := ProjectModel.find_in(target, before)
		target.insert(target.size() if follower.is_empty() else target.find(follower), moved)
	_model.commit(next)
	return ""


## Adds a new scene to a state that is not committed yet. Returns its id.
static func insert_new(next: Dictionary) -> String:
	var list: Array = next["scenes"]
	var id := ProjectModel.free_id_in(list, "scene")
	var number := id.trim_prefix("scene").trim_prefix("_")
	list.append(SceneRegistry.new_scene(id, "Scene" if number == "" else "Scene " + number))
	return id


static func scenes_in(state: Dictionary) -> Array:
	var list: Variant = state.get("scenes")
	return list.filter(ProjectModel.has_id) if list is Array else []


static func objects_in(data: Dictionary) -> Array:
	var list: Variant = data.get("objects")
	return list.filter(ProjectModel.has_id) if list is Array else []


static func _object_in(next: Dictionary, id: String, object_id: String) -> Dictionary:
	return ProjectModel.find_in(ProjectModel.find_in(next["scenes"], id)["objects"], object_id)
