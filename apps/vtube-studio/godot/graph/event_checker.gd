class_name EventChecker
extends RefCounted
## Checks the events of a project file and fills in the defaults. Finds every mistake at once.


class Problem:
	## Empty when the item has no id.
	var event := ""
	## Number of the action, or -1.
	var action := -1
	var text := ""

	func _to_string() -> String:
		var place := "event '%s': " % event if event != "" else ""
		return place + ("action %d: " % (action + 1) if action >= 0 else "") + text


static var _clips := {}  # path -> [time of the file, names]

var problems: Array[Problem] = []

var _scenes: Dictionary
var _node_types: Dictionary
var _base_dir: String
var _event := ""
var _action := -1


## `scenes` are complete ones by id, `node_types` has the types of nodes by id.
func _init(scenes: Dictionary, node_types: Dictionary, base_dir: String) -> void:
	_scenes = scenes
	_node_types = node_types
	_base_dir = base_dir


## Returns the complete events that have no mistakes.
func check(list: Array) -> Array:
	var events: Array = []
	var ids := {}
	for i in list.size():
		var item: Variant = list[i]
		_event = ""
		if not item is Dictionary or not item.get("id") is String or item["id"] == "":
			_add("event number %d has no text 'id'" % (i + 1))
			continue
		_event = item["id"]
		if ids.has(_event):
			_add("the id is used more than once")
			continue
		ids[_event] = true
		events.append(_check_event(item))
	_check_keys(events)
	var broken := {}
	for problem in problems:
		broken[problem.event] = true
	return events.filter(func(event: Dictionary) -> bool: return not broken.has(event["id"]))


## Names of the clips of a model file. It is read again only after it changed.
static func clips_of(path: String) -> PackedStringArray:
	var time := FileAccess.get_modified_time(path) if FileAccess.file_exists(path) else 0
	if not _clips.has(path) or _clips[path][0] != time:
		_clips[path] = [time, Assets.clips(path) if Assets.exists(path) else PackedStringArray()]
	return _clips[path][1]


## The file was replaced: its time has whole seconds, so the new one may look like the old one.
static func forget(path: String) -> void:
	_clips.erase(path)


func _add(text: String) -> void:
	var problem := Problem.new()
	problem.event = _event
	problem.action = _action
	problem.text = text
	problems.append(problem)


func _check_event(item: Dictionary) -> Dictionary:
	var result := {"id": item["id"], "trigger": {"type": ""}, "actions": []}
	for key: Variant in item:
		if key not in ["id", "trigger", "actions"] and not EventRegistry.FIELDS.has(key):
			_add("unknown field '%s'" % key)
	_read_fields(item, EventRegistry.FIELDS, result)
	if result["scene"] != "" and not _scenes.has(result["scene"]):
		_add("there is no scene '%s'" % result["scene"])

	var trigger: Variant = item.get("trigger")
	if not trigger is Dictionary or not EventRegistry.TRIGGERS.has(trigger.get("type")):
		var type: Variant = trigger.get("type") if trigger is Dictionary else trigger
		_add("unknown cause '%s', only: %s" % [type, ", ".join(EventRegistry.TRIGGERS.keys())])
	else:
		result["trigger"] = _read_typed(trigger, EventRegistry.TRIGGERS)
		if result["mode"] == "hold" and not EventRegistry.can_hold(trigger["type"]):
			_add("mode 'hold' does not fit the cause '%s', which has no end" % trigger["type"])

	var actions: Variant = item.get("actions", [])
	if not actions is Array:
		_add("'actions' must be a list")
		return result
	for i: int in actions.size():
		_action = i
		var action: Variant = actions[i]
		if not action is Dictionary or not EventRegistry.ACTIONS.has(action.get("type")):
			var type: Variant = action.get("type") if action is Dictionary else action
			_add("unknown action '%s', only: %s" % [type, ", ".join(EventRegistry.ACTIONS.keys())])
		else:
			result["actions"].append(_read_typed(action, EventRegistry.ACTIONS))
	_action = -1
	return result


func _read_typed(item: Dictionary, types: Dictionary) -> Dictionary:
	var type: String = item["type"]
	var fields: Dictionary = types[type]["fields"]
	for key: Variant in item:
		if key != "type" and not fields.has(key):
			_add("unknown field '%s' of '%s'" % [key, type])
	var result := {"type": type}
	_read_fields(item, fields, result)
	return result


func _read_fields(source: Dictionary, fields: Dictionary, target: Dictionary) -> void:
	for key: String in fields:
		var spec: Dictionary = fields[key]
		var value: Variant = source.get(key, spec["default"])
		target[key] = value
		var error := ""
		match spec["kind"]:
			"key":
				if not is_same(value, ""):
					error = KeyNames.check(value, is_same(source.get("global"), true))
			"scene":
				if not _is_known_scene(value):
					error = "there is no scene '%s'" % value
			"object", "camera":
				error = _check_object(source.get("scene"), value, spec["kind"] == "camera")
				if error == "" and is_same(source.get("type"), "scene_sound"):
					error = _check_sound(source.get("scene"), value)
				if error == "" and source.get("type") == "pose":
					error = _check_avatar(source["scene"], value)
			"clip":
				error = _check_clip(source, value)
			"node":
				if not _node_types.has(value):
					error = "there is no node '%s'" % value
				elif source.has("muted") and not NodeRegistry.can_mute(_node_types[value]):
					error = "node '%s' cannot be muted" % value
			"values":
				_read_values(source.get("node"), value, target)
			_:
				error = ParamSpec.check(spec, value)
				if is_same(value, "") and spec["kind"] == "sound":
					_add("choose a sound file")
					continue
				if error == "" and key == "name" and source.has("type") and value.strip_edges() == "":
					error = "must not be empty"  # a signal
				if error != "":
					error = "'%s' %s" % [key, error]
				elif spec["kind"] in Assets.FILE_KINDS:
					if not Assets.exists(Assets.resolve(value, _base_dir)):
						error = "file '%s' was not found" % value
					elif spec["kind"] == "pose":
						error = AvatarMotion.check(Assets.resolve(value, _base_dir))
						error = "file '%s' %s" % [value, error] if error != "" else ""
		if error != "":
			_add(error)
			if spec["kind"] not in ["key", "scene", "object", "camera", "clip", "node"]:
				target[key] = spec["default"]


func _is_known_scene(id: Variant) -> bool:
	return id is String and _scenes.has(id)


func _find_object(scene: Variant, id: Variant) -> Dictionary:
	if _is_known_scene(scene):
		for object: Dictionary in _scenes[scene]["objects"]:
			if is_same(object["id"], id) or object["id"] == str(id):
				return object
	return {}


func _check_object(scene: Variant, id: Variant, is_camera: bool) -> String:
	if not _is_known_scene(scene):
		return ""  # said about the scene already
	var object := _find_object(scene, id)
	if object.is_empty():
		return "there is no object '%s' in scene '%s'" % [id, scene]
	if is_camera and object["type"] != "camera":
		return "object '%s' in scene '%s' is not a camera" % [id, scene]
	return ""


func _check_sound(scene: Variant, id: Variant) -> String:
	if _find_object(scene, id).get("type", SceneSounds.TYPE) != SceneSounds.TYPE:
		return "object '%s' in scene '%s' is not a sound" % [id, scene]
	return ""


func _check_avatar(scene: Variant, id: Variant) -> String:
	var object := _find_object(scene, id)
	if object.is_empty() or object["type"] == "avatar":
		return ""
	return "object '%s' in scene '%s' is not an avatar" % [id, scene]


func _check_clip(source: Dictionary, clip: Variant) -> String:
	var object := _find_object(source.get("scene"), source.get("object"))
	if object.is_empty():
		return ""
	if object["type"] != "model":
		return "object '%s' is not a model, it has no clips" % object["id"]
	if not Assets.exists(object["model"]):
		return ""  # said about the object already
	if not clip is String or clip not in clips_of(object["model"]):
		return "object '%s' in scene '%s' has no clip '%s'" % [object["id"], source["scene"], clip]
	return ""


func _read_values(node: Variant, values: Variant, target: Dictionary) -> void:
	target["values"] = {}
	if not values is Dictionary:
		_add("'values' must be an object")
		return
	if not _node_types.has(node):
		return
	var specs: Dictionary = NodeRegistry.TYPES[_node_types[node]]["params"]
	for key: Variant in values:
		if not specs.has(key):
			_add("node '%s' has no parameter '%s'" % [node, key])
			continue
		var value: Variant = values[key]
		var error := ParamSpec.check(specs[key], value)
		if error == "" and specs[key]["kind"] in Assets.FILE_KINDS:
			if not Assets.exists(Assets.resolve(value, _base_dir)):
				error = "file '%s' was not found" % value
		if error == "" and specs[key]["kind"] == "scene" and not _scenes.has(value):
			error = "there is no scene '%s'" % value
		if error != "":
			_add("parameter '%s' of node '%s': %s" % [key, node, error])
		else:
			target["values"][key] = value


## One key may start several events only when they can never work together.
func _check_keys(events: Array) -> void:
	for i in events.size():
		for j in i:
			if keys_clash(events[i], events[j]):
				_event = events[i]["id"]
				var other: Dictionary = events[j]
				_add("%s already starts event '%s'" % [events[i]["trigger"]["key"], other["id"]])


## Both are complete events.
static func keys_clash(a: Dictionary, b: Dictionary) -> bool:
	if a["trigger"]["type"] != "key" or b["trigger"]["type"] != "key":
		return false
	if str(a["trigger"]["key"]) == "" or a["trigger"]["key"] != b["trigger"]["key"]:
		return false
	return a["scene"] == "" or b["scene"] == "" or a["scene"] == b["scene"]
