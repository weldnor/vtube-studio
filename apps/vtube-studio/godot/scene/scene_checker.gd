class_name SceneChecker
extends RefCounted
## Checks the scenes of a project file and fills in the defaults. Finds every mistake at once.


class Problem:
	## Empty when the item has no id.
	var scene := ""
	var object := ""
	var text := ""

	func _to_string() -> String:
		var place := "scene '%s': " % scene if scene != "" else ""
		return place + ("object '%s': " % object if object != "" else "") + text


var problems: Array[Problem] = []

var _base_dir := ""


## Returns scene id -> scene with all fields, where objects are complete too and paths can be
## opened. The result may be used only without `problems`.
func check(list: Array, base_dir: String) -> Dictionary:
	_base_dir = base_dir
	var result := {}
	for i in list.size():
		var item: Variant = list[i]
		if not _has_id(item):
			_add("", "", "scene number %d has no text 'id'" % (i + 1))
			continue
		var id: String = item["id"]
		if result.has(id):
			_add(id, "", "the id is used more than once")
			continue
		result[id] = _check_scene(item)
	return result


## The part of a checked scene that can be shown in spite of these problems: without wrong objects
## and everything inside of them, and always with a camera.
static func usable(scene: Dictionary, list: Array[Problem]) -> Dictionary:
	var broken := {}
	for problem in list:
		if problem.scene == scene["id"] and problem.object != "":
			broken[problem.object] = true
	var parents := {}
	for object: Dictionary in scene["objects"]:
		parents[object["id"]] = object["parent"]
	var is_good := func(object: Dictionary) -> bool:
		var id: String = object["id"]
		for i in parents.size() + 1:
			if broken.has(id) or not parents.has(id):
				return false
			id = parents[id]
			if id == "":
				return true
		return false
	var result := scene.duplicate()
	result["objects"] = scene["objects"].filter(is_good)
	var cameras: Array = result["objects"].filter(
		func(object: Dictionary) -> bool: return object["type"] == "camera"
	)
	if cameras.is_empty():
		var checker := SceneChecker.new()
		var fresh := SceneRegistry.new_scene(scene["id"], "")
		cameras = [checker.check([fresh], "")[scene["id"]]["objects"][0]]
		result["objects"].append(cameras[0])
	if not cameras.any(func(item: Dictionary) -> bool: return item["id"] == scene["camera"]):
		result["camera"] = cameras[0]["id"]
	return result


func _add(scene: String, object: String, text: String) -> void:
	var problem := Problem.new()
	problem.scene = scene
	problem.object = object
	problem.text = text
	problems.append(problem)


func _check_scene(item: Dictionary) -> Dictionary:
	var id: String = item["id"]
	var result := {"id": id, "objects": []}
	for key: Variant in item:
		if key not in ["id", "objects"] and not SceneRegistry.SCENE_FIELDS.has(key):
			_add(id, "", "unknown field '%s'" % key)
	_read_fields(item, SceneRegistry.SCENE_FIELDS, result, id, "")
	var list: Variant = item.get("objects", [])
	if not list is Array:
		_add(id, "", "'objects' must be a list")
		return result

	var objects := {}
	var broken := {}  # ids that exist but cannot be checked further
	for i in list.size():
		var data: Variant = list[i]
		if not _has_id(data):
			_add(id, "", "object number %d has no text 'id'" % (i + 1))
			continue
		var object_id: String = data["id"]
		if objects.has(object_id) or broken.has(object_id):
			_add(id, object_id, "the id is used more than once")
			continue
		var type: Variant = data.get("type")
		if not type is String or not SceneRegistry.TYPES.has(type):
			_add(id, object_id, "unknown type '%s'" % type)
			broken[object_id] = true
			continue
		objects[object_id] = _check_object(id, data)
	_check_tree(id, objects, broken)
	result["objects"] = objects.values()
	if result["camera"] not in broken:
		if not objects.has(result["camera"]) or objects[result["camera"]]["type"] != "camera":
			_add(id, "", "'camera' must be the id of a camera object, but is '%s'" % result["camera"])
	return result


func _check_object(scene: String, data: Dictionary) -> Dictionary:
	var fields := SceneRegistry.fields(data["type"])
	var result := {"id": data["id"], "type": data["type"]}
	for key: Variant in data:
		if key not in ["id", "type"] and not fields.has(key):
			_add(scene, data["id"], "unknown field '%s'" % key)
	_read_fields(data, fields, result, scene, data["id"])
	return result


func _read_fields(
	source: Dictionary, fields: Dictionary, target: Dictionary, scene: String, object: String
) -> void:
	for key: String in fields:
		var spec: Dictionary = fields[key]
		var value: Variant = source.get(key, spec["default"])
		if spec["kind"] == "links":
			var mistakes := ObjectLinks.check(spec["type"], value)
			for mistake in mistakes:
				_add(scene, object, mistake)
			target[key] = value if mistakes.is_empty() else []
			continue
		if spec["kind"] == "sound" and is_same(value, ""):
			target[key] = value  # not chosen yet
			continue
		var error := ParamSpec.check(spec, value)
		if error != "":
			_add(scene, object, "'%s' %s" % [key, error])
			value = spec["default"]
		elif spec["kind"] == "pose" and value != "":
			value = Assets.resolve(value, _base_dir)
			if not Assets.exists(value):
				_add(scene, object, "file '%s' was not found" % value)
				value = ""
			elif AvatarMotion.check(value) != "":
				_add(scene, object, "file '%s' %s" % [value, AvatarMotion.check(value)])
		elif spec["kind"] in ["model", "avatar", "image", "sound"]:
			value = Assets.resolve(value, _base_dir)
			if not Assets.exists(value):
				_add(scene, object, "file '%s' was not found" % value)
			elif spec["kind"] == "avatar" and AvatarLoader.check(value) != "":
				_add(scene, object, "file '%s' %s" % [value, AvatarLoader.check(value)])
		elif spec["kind"] == "script" and value != "":
			# A missing script stops only itself, `ScriptHost` tells about it.
			value = Assets.resolve(value, _base_dir)
		target[key] = value


func _check_tree(scene: String, objects: Dictionary, broken: Dictionary) -> void:
	for object: Dictionary in objects.values():
		var parent: String = object["parent"]
		if broken.has(parent):
			continue
		if parent != "" and not objects.has(parent):
			_add(scene, object["id"], "there is no parent '%s'" % parent)
			continue
		var type: String = objects[parent]["type"] if parent != "" else ""
		var error := SceneRegistry.check_parent(object["type"], type)
		if error != "":
			_add(scene, object["id"], error)
	for id: String in objects:
		var seen := {}
		var current := id
		while objects.has(current) and not seen.has(current):
			seen[current] = true
			current = objects[current]["parent"]
		if current == id:
			_add(scene, id, "the object is inside of itself")


static func _has_id(item: Variant) -> bool:
	return item is Dictionary and item.get("id") is String and item["id"] != ""
