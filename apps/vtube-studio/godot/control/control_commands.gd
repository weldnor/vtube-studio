class_name ControlCommands
extends RefCounted
## What other programs can do with the open project. Every command is one step of the history, as if
## the user had made it in the editor. Wrong arguments change nothing.

## Method -> argument -> type. A type with "?" may be left out.
const METHODS: Dictionary = {
	"get_project": {},
	"list_types": {},
	"add_node": {"type": "text", "params": "object?", "links": "list?", "position": "position?"},
	"set_node": {"node": "text", "params": "object?", "links": "list?", "muted": "bool?"},
	"remove_nodes": {"nodes": "texts", "reconnect": "bool?"},
	"connect": {"from_node": "text", "output": "text", "to_node": "text", "input": "text"},
	"disconnect": {"node": "text", "input": "text"},
	"add_scene": {"values": "object?"},
	"set_scene": {"scene": "text", "values": "object"},
	"remove_scene": {"scene": "text"},
	"add_object": {"scene": "text", "type": "text", "values": "object?"},
	"set_object": {"scene": "text", "object": "text", "values": "object"},
	"remove_object": {"scene": "text", "object": "text"},
	"undo": {},
	"redo": {},
	"save": {},
}
## Between a new node and the node on its left.
const NODE_STEP := 320.0

## Whether a project is open in the editor.
var is_open := func() -> bool: return true
## Errors that only appear while the project runs: node id -> text.
var runtime_errors := func() -> Dictionary: return {}
## Returns an error text, or an empty string.
var save: Callable

var _model: ProjectModel


func _init(model: ProjectModel) -> void:
	_model = model
	save = model.save


## Returns {"result": ...} or {"error": text}.
func run(method: String, params: Dictionary) -> Dictionary:
	if not METHODS.has(method):
		return _error("unknown method '%s'" % method)
	var error := _check_arguments(METHODS[method], params)
	if error != "":
		return _error(error)
	if method == "list_types":
		return {"result": _types()}
	if not is_open.call():
		return _error("no project is open in vtube-studio, open or create one first")
	if method == "get_project":
		return {"result": _project()}
	if _model.is_gesture():
		return _error("the user is dragging something in the editor, try again")
	var result := {}
	match method:
		"add_node":
			error = _add_node(params, result)
		"set_node":
			error = _set_node(params)
		"remove_nodes":
			error = _remove_nodes(params["nodes"], params.get("reconnect", false))
		"connect":
			error = _model.connect_ports(
				params["from_node"], params["output"], params["to_node"], params["input"]
			)
		"disconnect":
			error = _disconnect(params["node"], params["input"])
		"add_scene":
			error = _add_scene(params.get("values", {}), result)
		"set_scene":
			error = _set_scene(params["scene"], params["values"])
		"remove_scene":
			error = _check_scene(params["scene"])
			if error == "":
				error = _model.scenes.remove_scene(params["scene"])
		"add_object":
			error = _add_object(params["scene"], params["type"], params.get("values", {}), result)
		"set_object":
			error = _set_object(params["scene"], params["object"], params["values"])
		"remove_object":
			error = _check_object(params["scene"], params["object"])
			if error == "":
				error = _model.scenes.remove_object(params["scene"], params["object"])
		"undo":
			error = "" if _model.can_undo() else "there is nothing to undo"
			_model.undo()
		"redo":
			error = "" if _model.can_redo() else "there is nothing to redo"
			_model.redo()
		"save":
			error = save.call()
	if error != "":
		return _error(error)
	result["errors"] = _errors()
	result["warnings"] = _warnings()
	return {"result": result}


static func _error(text: String) -> Dictionary:
	return {"error": text}


static func _check_arguments(wanted: Dictionary, params: Dictionary) -> String:
	for name: Variant in params:
		if not wanted.has(name):
			return "unknown argument '%s'" % name
	for name: String in wanted:
		var type: String = wanted[name]
		if not params.has(name):
			if type.ends_with("?"):
				continue
			return "argument '%s' is missing" % name
		if not _fits(type.trim_suffix("?"), params[name]):
			return "argument '%s' has a wrong type" % name
	return ""


static func _fits(type: String, value: Variant) -> bool:
	match type:
		"text":
			return value is String
		"bool":
			return value is bool
		"object":
			return value is Dictionary
		"list":
			return value is Array
		"texts":
			return value is Array and value.all(func(item: Variant) -> bool: return item is String)
		"position":
			return value is Array and value.size() == 2 and value.all(ParamSpec.is_number)
	return false


## Checks all values before the first of them is changed, and makes paths relative to the project.
## Returns an error text, or an empty string.
func _check_values(specs: Dictionary, values: Dictionary) -> String:
	for key: Variant in values:
		if not specs.has(key):
			return "there is no '%s', only: %s" % [key, ", ".join(specs.keys())]
		var error := ParamSpec.check(specs[key], values[key])
		if error != "":
			return "'%s' %s" % [key, error]
		var kind: String = specs[key]["kind"]
		if kind == "scene":
			error = _check_scene(values[key])
			if error != "":
				return error
		if kind in Assets.FILE_KINDS:
			var file: String = values[key]
			if file == "":
				continue  # only a script may be empty
			if not Assets.exists(Assets.resolve(file, _model.path.get_base_dir())):
				return "'%s': file '%s' was not found" % [key, file]
	return ""


func _to_project_paths(specs: Dictionary, values: Dictionary) -> Dictionary:
	var result := values.duplicate(true)
	for key: String in result:
		if specs[key]["kind"] in Assets.FILE_KINDS:
			result[key] = _model.to_project_path(result[key])
	return result


func _check_node(id: String) -> String:
	return "there is no node '%s'" % id if _model.node(id).is_empty() else ""


func _check_scene(id: String) -> String:
	return "there is no scene '%s'" % id if _model.scenes.scene(id).is_empty() else ""


## `values` are parameters of a node "Scene". An empty camera is the active one.
func _check_scene_camera(values: Dictionary) -> String:
	var camera := str(values.get("camera", ""))
	var scene := str(values.get("scene", ""))
	if camera == "" or _model.scenes.object(scene, camera).get("type") == "camera":
		return ""
	return "there is no camera '%s' in scene '%s'" % [camera, scene]


func _check_object(scene: String, id: String) -> String:
	var error := _check_scene(scene)
	if error == "" and _model.scenes.object(scene, id).is_empty():
		error = "there is no object '%s' in scene '%s'" % [id, scene]
	return error


func _add_node(params: Dictionary, result: Dictionary) -> String:
	var type: String = params["type"]
	if not NodeRegistry.TYPES.has(type):
		return "unknown type '%s', only: %s" % [type, ", ".join(NodeRegistry.TYPES.keys())]
	if not _model.can_add(type):
		return "the project cannot have more nodes of type %s" % type
	var specs: Dictionary = NodeRegistry.TYPES[type]["params"]
	var values: Dictionary = params.get("params", {})
	var error := _check_values(specs, values)
	if error == "" and values.get("camera", "") != "" and not values.has("scene"):
		error = "'camera' needs 'scene', the scene that has it"
	if error == "":
		error = _check_scene_camera(values)
	if error == "":
		error = _check_links(type, params)
	if error != "":
		return error
	var position := _free_position()
	if params.has("position"):
		position = Vector2(params["position"][0], params["position"][1])
	_model.begin_gesture()
	result["node"] = _model.add_node(type, position)
	_set_params(result["node"], _to_project_paths(specs, values))
	if params.has("links"):
		_model.set_param_links(result["node"], params["links"])
	_model.end_gesture()
	return ""


func _free_position() -> Vector2:
	var ids := _model.node_ids()
	if ids.is_empty():
		return Vector2.ZERO
	var last := _model.node_position(ids[0])
	for id in ids:
		if _model.node_position(id).x > last.x:
			last = _model.node_position(id)
	return last + Vector2(NODE_STEP, 0)


func _set_node(params: Dictionary) -> String:
	var id: String = params["node"]
	var type := _model.node_type(id)
	var error := _check_node(id)
	if error == "" and not NodeRegistry.TYPES.has(type):
		error = "node '%s' has an unknown type" % id
	if error != "":
		return error
	var specs: Dictionary = NodeRegistry.TYPES[type]["params"]
	var values: Dictionary = params.get("params", {})
	error = _check_values(specs, values)
	if error == "" and type == "SceneRender" and values.has("scene") and not values.has("camera"):
		# The other scene may not have the camera of this node.
		if _check_scene_camera({"scene": values["scene"], "camera": _model.param(id, "camera")}) != "":
			values = values.merged({"camera": ""})
	elif error == "" and type == "SceneRender" and values.has("camera"):
		error = _check_scene_camera({"scene": _model.param(id, "scene")}.merged(values, true))
	if error == "":
		error = _check_links(type, params)
	if error != "":
		return error
	if params.has("muted") and not NodeRegistry.can_mute(type):
		return "%s cannot be muted" % type
	_model.begin_gesture()
	_set_params(id, _to_project_paths(specs, values))
	if params.has("links"):
		_model.set_param_links(id, params["links"])
	if params.has("muted"):
		_model.set_muted([id], params["muted"])
	_model.end_gesture()
	return ""


func _check_links(type: String, params: Dictionary) -> String:
	return "; ".join(NodeLinks.check(type, params.get("links", [])))


## All at once, so that the picture never shows a half of them.
func _set_params(id: String, values: Dictionary) -> void:
	if values.is_empty():
		return
	var next := _model.copy_state()
	var target := ProjectModel.find_in(next["nodes"], id)
	if not target.get("params") is Dictionary:
		target["params"] = {}
	target["params"].merge(ProjectModel.to_floats(values), true)
	_model.commit(next)


func _remove_nodes(ids: Array, reconnect: bool) -> String:
	for id: String in ids:
		var error := _check_node(id)
		if error != "":
			return error
	if reconnect:
		_model.dissolve_nodes(PackedStringArray(ids))
	else:
		_model.remove_nodes(PackedStringArray(ids))
	return ""


func _disconnect(id: String, input: String) -> String:
	for link: Dictionary in _model.links():
		if link["to"] == [id, input]:
			_model.disconnect_input(id, input)
			return ""
	return "nothing is connected to input '%s' of node '%s'" % [input, id]


func _add_scene(values: Dictionary, result: Dictionary) -> String:
	if values.has("camera"):
		return "a new scene has its own camera, 'camera' can be changed later"
	var error := _check_values(SceneRegistry.SCENE_FIELDS, values)
	if error != "":
		return error
	_model.begin_gesture()
	result["scene"] = _model.scenes.add_scene()
	for key: String in values:
		_model.scenes.set_value(result["scene"], key, values[key])
	_model.end_gesture()
	return ""


func _set_scene(id: String, values: Dictionary) -> String:
	var error := _check_scene(id)
	if error == "":
		error = _check_values(SceneRegistry.SCENE_FIELDS, values)
	if error == "" and values.has("camera"):
		if _model.scenes.object(id, values["camera"]).get("type") != "camera":
			error = "'camera' must be the id of a camera in the scene"
	if error != "":
		return error
	_model.begin_gesture()
	for key: String in values:
		_model.scenes.set_value(id, key, values[key])
	_model.end_gesture()
	return ""


func _add_object(scene: String, type: String, values: Dictionary, result: Dictionary) -> String:
	var error := _check_scene(scene)
	if error == "" and not SceneRegistry.TYPES.has(type):
		error = "unknown type '%s', only: %s" % [type, ", ".join(SceneRegistry.TYPES.keys())]
	if error == "":
		error = _check_values(SceneRegistry.fields(type), values)
	if error == "":
		error = _check_parent(scene, type, values.get("parent", ""))
	if error != "":
		return error
	var ready := _to_project_paths(SceneRegistry.fields(type), values)
	result["object"] = _model.scenes.add_object(scene, type, ready)
	return ""


func _check_parent(scene: String, type: String, parent: String) -> String:
	if parent != "":
		var error := _check_object(scene, parent)
		if error != "":
			return error
	return SceneRegistry.check_parent(type, str(_model.scenes.object(scene, parent).get("type", "")))


func _set_object(scene: String, id: String, values: Dictionary) -> String:
	var error := _check_object(scene, id)
	if error != "":
		return error
	var type := str(_model.scenes.object(scene, id).get("type"))
	var specs := SceneRegistry.fields(type)
	error = _check_values(specs, values)
	if error != "":
		return error
	var ready := _to_project_paths(specs, values)
	var parent: Variant = ready.get("parent")
	ready.erase("parent")
	var is_moved: bool = parent is String and parent != _model.scenes.object_value(scene, id, "parent")
	if is_moved:
		error = _check_parent(scene, type, parent)
		if error != "":
			return error
	_model.begin_gesture()
	if is_moved:
		error = _model.scenes.move_object(scene, id, parent)
	if error == "":
		error = _model.scenes.set_object_values(scene, id, ready)
	_model.end_gesture()
	return error


## Errors of the project and of its running graph. Empty when everything works.
func _errors() -> Array:
	var result := Array(_model.errors)
	var running: Dictionary = runtime_errors.call()
	for id: String in running:
		result.append("node '%s': %s" % [id, running[id]])
	return result


## What works here and now, but not everywhere. Files are never copied for another program: the user
## does it in the editor.
func _warnings() -> Array:
	var result: Array = []
	for usage in AssetUsage.of(_model.state()):
		if _model.files.is_outside(usage.path):
			result.append(
				"%s: file '%s' is outside of the project folder, on another computer the project will not find it"
				% [usage.place, usage.path]
			)
	return result


## Everything with the defaults filled in.
func _project() -> Dictionary:
	var nodes: Array = []
	for id in _model.node_ids():
		var type := _model.node_type(id)
		var position := _model.node_position(id)
		var params := {}
		if NodeRegistry.TYPES.has(type):
			for key: String in NodeRegistry.TYPES[type]["params"]:
				params[key] = _model.param(id, key)
		nodes.append({
			"id": id, "type": type, "params": params, "muted": _model.is_muted(id),
			"position": [position.x, position.y],
		})
		if NodeRegistry.is_audio(type):
			nodes[-1]["links"] = _model.param_links(id)
	var scenes: Array = []
	for id in _model.scenes.ids():
		var scene := {"id": id, "shown_by_nodes": Array(_model.scenes.shown_by(id))}
		for key: String in SceneRegistry.SCENE_FIELDS:
			scene[key] = _model.scenes.value(id, key)
		scene["objects"] = _model.scenes.objects(id).map(
			func(data: Dictionary) -> Dictionary:
				var object := {"id": data["id"], "type": data.get("type")}
				for key: String in SceneRegistry.fields(str(data.get("type", ""))):
					object[key] = _model.scenes.object_value(id, data["id"], key)
				return object
		)
		scenes.append(scene)
	return {
		"path": _model.path,
		"has_unsaved_changes": _model.is_modified(),
		"nodes": nodes,
		"links": _model.links(),
		"scenes": scenes,
		"project_files": Array(_model.files.list()),
		"errors": _errors(),
		"warnings": _warnings(),
	}


## Numbers about the face and the hands, for links and scripts.
static func _channels() -> Dictionary:
	var result := {}
	for name in Tracking.names():
		var about := Tracking.describe(name)
		result[name] = {"group": about["group"], "min": about["min"], "max": about["max"]}
		if about.has("about"):
			result[name]["about"] = about["about"]
	return result


static func _types() -> Dictionary:
	var nodes := {}
	for type: String in NodeRegistry.TYPES:
		var data: Dictionary = NodeRegistry.TYPES[type]
		nodes[type] = {"title": data["title"], "can_mute": NodeRegistry.can_mute(type)}
		for key: String in ["inputs", "outputs", "constants", "params", "max_count"]:
			if data.has(key):
				nodes[type][key] = data[key]
	var objects := {}
	for type: String in SceneRegistry.TYPES:
		objects[type] = SceneRegistry.fields(type)
	return {
		"nodes": nodes,
		"objects": objects,
		"fields_of_every_object": SceneRegistry.COMMON,
		"scene_fields": SceneRegistry.SCENE_FIELDS,
		"built_in_models": Array(ModelLibrary.built_in()),
		"built_in_avatars": Array(ModelLibrary.built_in_avatars()),
		"built_in_images": Array(ModelLibrary.built_in_images()),
		"channels": _channels(),
		"event_causes": EventRegistry.TRIGGERS,
		"links": (
			"The field 'links' of an object makes its fields follow the face or a hand. A number gets"
			+ " {'field', 'channel', 'from': [low, high], 'to': [a, b]}: the channel in 'from' adds a"
			+ " number in 'to' to the saved value; a position and other lists also need 'axis': 'x',"
			+ " 'y' or 'z'. A switch gets {'field', 'channel', 'above': number} or 'below'."
			+ " 'links' is always the whole list. Sound nodes have 'links' of their float parameters, too,"
			+ " only with 'from' and 'to'; other nodes have none."
		),
		"placement": (
			"3D objects: centimetres and degrees, +X right in the image, +Y up, +Z to the viewer."
			+ " Images and texts lie over the frame: percent of its height from the centre."
			+ " Everything is relative to the parent."
		),
	}
