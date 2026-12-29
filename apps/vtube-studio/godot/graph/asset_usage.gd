class_name AssetUsage
extends RefCounted
## A place in a project that refers to a file. Everything that looks for the files of a project uses
## this list, so that a new kind of place is added only here.

## As it is written in the project.
var path := ""
## One of `Assets.FILE_KINDS`.
var kind := ""
## The node, also for a value that an event gives to it. Then `param` is its parameter, and `field` is
## empty; a file of the action itself has only `field`.
var node := ""
var param := ""
var scene := ""
## Empty for the scene itself.
var object := ""
var field := ""
var event := ""
## The number of the action of the event, or -1.
var action := -1
## Whether it is not the file itself but something that the .gltf file in this place consists of.
var is_part := false
## The same for people.
var place := ""


## All files in the state of a project, with the defaults. Whatever is malformed is left out.
static func of(state: Dictionary) -> Array[AssetUsage]:
	var result: Array[AssetUsage] = []
	var types := {}  # node id -> type
	var nodes: Variant = state.get("nodes")
	for item: Variant in nodes if nodes is Array else []:
		if not ProjectModel.has_id(item):
			continue
		var type := str(item.get("type", ""))
		if not NodeRegistry.TYPES.has(type):
			continue
		var id: String = item["id"]
		types[id] = type
		for usage in _in_fields(NodeRegistry.TYPES[type]["params"], item.get("params", {})):
			usage.node = id
			usage.param = usage.field
			usage.field = ""
			usage.place = "node '%s': parameter '%s'" % [id, usage.param]
			result.append(usage)
	for data: Dictionary in SceneModel.scenes_in(state):
		for usage in _in_fields(SceneRegistry.SCENE_FIELDS, data):
			usage.scene = data["id"]
			usage.place = "scene '%s': '%s'" % [usage.scene, usage.field]
			result.append(usage)
		for item: Dictionary in SceneModel.objects_in(data):
			var type := str(item.get("type", ""))
			if not SceneRegistry.TYPES.has(type):
				continue
			for usage in _in_fields(SceneRegistry.fields(type), item):
				usage.scene = data["id"]
				usage.object = item["id"]
				usage.place = "scene '%s': object '%s': '%s'" % [usage.scene, usage.object, usage.field]
				result.append(usage)
	for data: Dictionary in EventModel.events_in(state):
		_add_actions(data, types, result)
	return result


## The same list with the files that the models in it consist of. Reads the .gltf files.
static func with_parts(usages: Array[AssetUsage], base_dir: String) -> Array[AssetUsage]:
	var result: Array[AssetUsage] = []
	var known := {}  # path -> parts
	for usage in usages:
		result.append(usage)
		if usage.path.get_extension().to_lower() != "gltf" or usage.path.begins_with(Assets.BUILTIN):
			continue
		if not known.has(usage.path):
			var file := Assets.resolve(usage.path, base_dir)
			var found: PackedStringArray = []
			if FileAccess.file_exists(file):
				found = ProjectFiles.parts_of(file)["parts"]
			known[usage.path] = found
		for part: String in known[usage.path]:
			var copy := usage._copy()
			copy.path = usage.path.get_base_dir().path_join(part).simplify_path()
			copy.is_part = true
			result.append(copy)
	return result


## The files that scripts name: path -> paths of the scripts. A script can make a path itself, so only the
## name of the file is looked for. `names` has all names of every file, `texts` the code of every script.
static func in_scripts(names: Dictionary, texts: Dictionary) -> Dictionary:
	var result := {}
	var small := {}
	for script: String in texts:
		small[script] = (texts[script] as String).to_lower()
	for path: String in names:
		for script: String in small:
			if script != path and Array(names[path]).any(
				func(name: String) -> bool: return name.to_lower() in small[script]
			):
				if not result.has(path):
					result[path] = PackedStringArray()
				result[path].append(script)
	return result


## Who uses the file, in the words of the window: "Gift", "LUT node" or "Cheer".
func owner_title(model: ProjectModel) -> String:
	if event != "":
		return model.events.title(event)
	if scene == "":
		return "%s node" % NodeRegistry.title(model.node_type(node))
	return model.scenes.title(scene) if object == "" else model.scenes.object_title(scene, object)


## The same with the place where to look for it.
func full_title(model: ProjectModel) -> String:
	var title := owner_title(model)
	if event != "":
		return "Event “%s”" % title
	return "%s in %s" % [title, model.scenes.title(scene)] if object != "" else title


## Puts another path into a copy of the state that this list was made from.
func set_in(state: Dictionary, value: String) -> void:
	if event != "":
		var item: Dictionary = ProjectModel.find_in(state["events"], event)["actions"][action]
		if field != "":
			item[field] = value
		else:
			item["values"][param] = value
	elif scene == "":
		ProjectModel.find_in(state["nodes"], node)["params"][param] = value
	elif object == "":
		ProjectModel.find_in(state["scenes"], scene)[field] = value
	else:
		ProjectModel.find_in(ProjectModel.find_in(state["scenes"], scene)["objects"], object)[field] = value


static func _add_actions(data: Dictionary, types: Dictionary, result: Array[AssetUsage]) -> void:
	var actions: Variant = data.get("actions")
	if not actions is Array:
		return
	for i: int in actions.size():
		var item: Variant = actions[i]
		if not item is Dictionary or not EventRegistry.ACTIONS.has(item.get("type")):
			continue
		for usage in _in_fields(EventRegistry.ACTIONS[item["type"]]["fields"], item, false):
			usage.event = data["id"]
			usage.action = i
			usage.place = "event '%s': action %d: '%s'" % [usage.event, i + 1, usage.field]
			result.append(usage)
		if item["type"] != "node":
			continue
		var target: Variant = item.get("node")
		var values: Variant = item.get("values")
		if not types.has(target) or not values is Dictionary:
			continue
		var specs: Dictionary = NodeRegistry.TYPES[types[target]]["params"]
		for usage in _in_fields(specs, values, false):
			usage.event = data["id"]
			usage.action = i
			usage.node = target
			usage.param = usage.field
			usage.field = ""
			usage.place = (
				"event '%s': action %d: parameter '%s' of node '%s'"
				% [usage.event, i + 1, usage.param, target]
			)
			result.append(usage)


static func _in_fields(
	specs: Dictionary, values: Variant, has_defaults := true
) -> Array[AssetUsage]:
	var result: Array[AssetUsage] = []
	var given: Dictionary = values if values is Dictionary else {}
	for key: String in specs:
		var kind_of: String = specs[key]["kind"]
		if kind_of not in Assets.FILE_KINDS:
			continue
		var value: Variant = given.get(key, specs[key]["default"] if has_defaults else "")
		if not value is String or value == "":
			continue
		var usage := AssetUsage.new()
		usage.path = value
		usage.kind = kind_of
		usage.field = key
		result.append(usage)
	return result


func _copy() -> AssetUsage:
	var result := AssetUsage.new()
	for key: String in ["path", "kind", "node", "param", "scene", "object", "field", "event", "action", "place"]:
		result.set(key, get(key))
	return result
