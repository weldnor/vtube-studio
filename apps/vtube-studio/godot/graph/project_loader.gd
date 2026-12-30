class_name ProjectLoader
extends RefCounted
## Reads a `.vtube` file and reports every problem at once. Nothing in the file is
## executed, but it may name scripts that run while their scene is shown, see `ScriptHost`.

const FORMAT_VERSION := 7

## Empty when the project was loaded.
var errors: PackedStringArray = []
## The errors that belong to a node: id -> PackedStringArray.
var node_errors: Dictionary = {}
## The errors of scenes, they are among `errors` too.
var scene_problems: Array[SceneChecker.Problem] = []
## Complete scenes by id, also when there are errors.
var scenes: Dictionary = {}
## The errors of events, they are among `errors` too. Other events go on working in spite of them.
var event_problems: Array[EventChecker.Problem] = []
## Complete events without mistakes, also when the graph has errors.
var events: Array = []

var _nodes: Dictionary = {}  # id -> Project.GraphNodeData, in file order
var _broken: Dictionary = {}  # ids that exist but cannot be checked further
var _from_broken: Array = []  # inputs linked to such nodes, [node id, port name]


func load_file(path: String) -> Project:
	var text := FileAccess.get_file_as_string(path)
	if text == "" and FileAccess.get_open_error() != OK:
		errors.append(
			"cannot read '%s': %s" % [path, error_string(FileAccess.get_open_error())]
		)
		return null
	return load_text(text, path)


## `path` is where the text comes from: asset paths are relative to it.
func load_text(text: String, path: String) -> Project:
	var data := parse(text)
	return check(data, path) if errors.is_empty() else null


## Reads the text without checking the graph, so that a project with mistakes can be edited.
## Data of an older version comes in the current format.
## Returns an empty dictionary when even that is impossible.
func parse(text: String) -> Dictionary:
	var json := JSON.new()
	if json.parse(text) != OK:
		errors.append("line %d: %s" % [json.get_error_line() + 1, json.get_error_message()])
		return {}
	if not json.data is Dictionary:
		errors.append("the project must be a JSON object")
		return {}
	var data: Dictionary = json.data
	var version: Variant = data.get("format_version")
	if not ParamSpec.is_integer(version) or version < 1:
		errors.append("'format_version' must be a positive integer")
		return {}
	if version > FORMAT_VERSION:
		errors.append(
			(
				(
					"the project has format version %d, but this vtube-studio supports up to %d."
					+ " Please update the application"
				)
				% [version, FORMAT_VERSION]
			)
		)
		return {}
	if version < ProjectUpgrade.OLDEST_VERSION:
		errors.append(
			(
				"the project has format version %d, which is not supported any more."
				+ " Create a new project from a template"
			)
			% version
		)
		return {}

	for key: String in ["nodes", "links", "scenes", "events"]:
		if not data.get(key, []) is Array:
			errors.append("'%s' must be a list" % key)
	if not data.has("nodes"):
		errors.append("'nodes' must be a list")
	if not errors.is_empty():
		return {}
	ProjectUpgrade.run(data)
	return data


## Checks the data that `parse` returned. Returns null when there are errors, unless they are only
## in events: then the project does not have those.
func check(data: Dictionary, path: String) -> Project:
	var project := Project.new()
	project.path = path
	_read_header(data, project)
	_read_scenes(data.get("scenes", []), project)
	_read_nodes(data["nodes"], path.get_base_dir())
	_read_links(data.get("links", []))
	_check_inputs()
	_check_shown_scenes()
	project.nodes = _sort()
	var is_good := errors.is_empty()
	_read_events(data.get("events", []), project)
	return project if is_good else null


## The part of a project with errors that can be shown in spite of them. Returns null when an error
## is on the way to `Output`, or when there is no such node. It has all scenes without mistakes and
## these events: they may use what is not shown now.
static func load_working(data: Dictionary, path: String, all_events: Array) -> Project:
	var wanted: PackedStringArray = []
	# The camera has settings that matter without links, the views only show pictures on the nodes, and
	# the sound works or not on its own.
	var extra: PackedStringArray = []
	for item: Variant in data["nodes"]:
		if not item is Dictionary or not item.get("id") is String or not item.get("type") is String:
			continue
		var type: String = item["type"]
		if type == "Output":
			wanted.append(item["id"])
		elif type in ["CameraSource", "AudioOutput"] or NodeRegistry.has_view(type):
			extra.append(item["id"])
	if wanted.is_empty():
		return null
	var project := ProjectLoader.new().check(_part_for(data, wanted), path)
	if project == null:
		return null
	for id in extra:
		var more := wanted.duplicate()
		more.append(id)
		var bigger := ProjectLoader.new().check(_part_for(data, more), path)
		if bigger != null:
			project = bigger
			wanted = more
	var checker := SceneChecker.new()
	var all := checker.check(data.get("scenes", []), path.get_base_dir())
	for problem in checker.problems:
		all.erase(problem.scene)
	project.scenes = all.merged(project.scenes, true)
	project.events = all_events
	return project


## The nodes with these ids and all that they depend on. Nothing is checked here: mistakes in this
## part stay in it.
static func _part_for(data: Dictionary, ids: PackedStringArray) -> Dictionary:
	var muted_types := {}
	for item: Variant in data["nodes"]:
		if item is Dictionary and _is_muted(item) and item.get("type") is String:
			muted_types[item.get("id")] = item["type"]
	var links: Array = []
	var seen := {}
	var queue := Array(ids)
	while not queue.is_empty():
		var id: String = queue.pop_back()
		if seen.has(id):
			continue
		seen[id] = true
		for link: Variant in data.get("links", []):
			if not is_link(link) or link["to"][0] != id:
				continue
			# A muted node only lets one input through.
			if muted_types.has(id) and link["to"][1] != NodeRegistry.pass_port(muted_types[id]):
				continue
			links.append(link)
			queue.append(link["from"][0])
	for link: Variant in data.get("links", []):
		if not is_link(link):
			links.append(link)  # nobody knows which node it was for
	var nodes: Array = data["nodes"].filter(
		func(item: Variant) -> bool: return item is Dictionary and seen.has(item.get("id"))
	)
	var shown := {}
	for node: Dictionary in nodes:
		if node.get("params") is Dictionary:
			shown[node["params"].get("scene")] = true
	var result := data.duplicate()
	result.erase("events")
	result["nodes"] = nodes
	result["links"] = links
	result["scenes"] = data.get("scenes", []).filter(
		func(item: Variant) -> bool: return item is Dictionary and shown.has(item.get("id"))
	)
	return result


static func _is_muted(item: Dictionary) -> bool:
	return item.get("muted") is bool and item["muted"]


## Only the name, the size and the FPS, also when the graph has errors.
func read_output(data: Dictionary, path: String) -> Project:
	var project := Project.new()
	project.path = path
	_read_header(data, project)
	return project


func _node_error(id: String, text: String) -> void:
	errors.append("node '%s': %s" % [id, text])
	_mark(id, text)


func _mark(id: String, text: String) -> void:
	var list: PackedStringArray = node_errors.get(id, PackedStringArray())
	list.append(text)
	node_errors[id] = list


func _read_header(data: Dictionary, project: Project) -> void:
	var name: Variant = data.get("name", project.path.get_file().get_basename())
	if name is String:
		project.name = name
	else:
		errors.append("'name' must be a text")
	var output: Variant = data.get("output", {})
	if not output is Dictionary:
		errors.append("'output' must be an object with width, height and fps")
		return
	for key: String in output:
		if key not in ["width", "height", "fps"]:
			errors.append("output: unknown setting '%s'" % key)
	var width := _output_number(output, "width", project.size.x, 16, 7680)
	var height := _output_number(output, "height", project.size.y, 16, 4320)
	project.size = Vector2i(width, height)
	project.fps = _output_number(output, "fps", int(project.fps), 1, 240)


func _output_number(output: Dictionary, key: String, default: int, low: int, high: int) -> int:
	var value: Variant = output.get(key, default)
	if ParamSpec.is_integer(value) and value >= low and value <= high:
		return int(value)
	errors.append("output: '%s' must be an integer between %d and %d" % [key, low, high])
	return default


func _read_scenes(list: Array, project: Project) -> void:
	var checker := SceneChecker.new()
	project.scenes = checker.check(list, project.path.get_base_dir())
	scenes = project.scenes
	scene_problems = checker.problems
	for problem in scene_problems:
		errors.append(str(problem))


func _read_events(list: Array, project: Project) -> void:
	var types := {}
	for id: String in _nodes:
		types[id] = _nodes[id].type
	var checker := EventChecker.new(scenes, types, project.path.get_base_dir())
	events = checker.check(list)
	project.events = events
	event_problems = checker.problems
	for problem in event_problems:
		errors.append(str(problem))


func _read_nodes(list: Array, base_dir: String) -> void:
	var counts := {}
	for i in list.size():
		var item: Variant = list[i]
		if not item is Dictionary or not item.get("id") is String or item["id"] == "":
			errors.append("node number %d has no text 'id'" % (i + 1))
			continue
		var id: String = item["id"]
		if _nodes.has(id) or _broken.has(id):
			_node_error(id, "the id is used more than once")
			continue
		var type: Variant = item.get("type")
		if not type is String or not NodeRegistry.TYPES.has(type):
			_node_error(id, "unknown type '%s'" % type)
			_broken[id] = true
			continue
		var node := Project.GraphNodeData.new()
		node.id = id
		node.type = type
		_nodes[id] = node
		counts[type] = counts.get(type, 0) + 1
		var limit: int = NodeRegistry.TYPES[type].get("max_count", 0)
		if limit > 0 and counts[type] == limit + 1:
			_node_error(id, "a project can have only %d %s" % [limit, type])
		_read_params(node, item.get("params", {}), base_dir)
		_read_muted(node, item.get("muted", false))
		_read_param_links(node, item.get("links", []))


func _read_param_links(node: Project.GraphNodeData, links: Variant) -> void:
	var problems := NodeLinks.check(node.type, links)
	for problem in problems:
		_node_error(node.id, problem)
	if problems.is_empty():
		node.links = links


func _read_muted(node: Project.GraphNodeData, value: Variant) -> void:
	if not value is bool:
		_node_error(node.id, "'muted' must be true or false")
	elif value and not NodeRegistry.can_mute(node.type):
		_node_error(node.id, "%s cannot be muted" % node.type)
	else:
		node.muted = value


func _read_params(node: Project.GraphNodeData, params: Variant, base_dir: String) -> void:
	var specs: Dictionary = NodeRegistry.TYPES[node.type]["params"]
	if not params is Dictionary:
		_node_error(node.id, "'params' must be an object")
		return
	for key: String in params:
		if not specs.has(key):
			_node_error(node.id, "unknown parameter '%s'" % key)
	for key: String in specs:
		var value: Variant = params.get(key, specs[key]["default"])
		if specs[key].get("may_be_empty", false) and value is String and value == "":
			node.params[key] = value
			continue
		var error := ParamSpec.check(specs[key], value)
		if error != "":
			_node_error(node.id, "parameter '%s' %s" % [key, error])
			continue
		if specs[key]["kind"] in Assets.FILE_KINDS:
			value = Assets.resolve(value, base_dir)
			if not Assets.exists(value):
				_node_error(node.id, "file '%s' was not found" % value)
		if specs[key]["kind"] == "scene" and not scenes.has(value):
			_node_error(node.id, "there is no scene '%s'" % value)
			continue
		node.params[key] = value


func _read_links(list: Array) -> void:
	for i in list.size():
		var item: Variant = list[i]
		if not is_link(item):
			errors.append(
				'link number %d must look like {"from": [node, port], "to": [node, port]}' % (i + 1)
			)
			continue
		_read_link(item["from"], item["to"])


static func is_link(value: Variant) -> bool:
	return value is Dictionary and _is_port(value.get("from")) and _is_port(value.get("to"))


static func _is_port(value: Variant) -> bool:
	return value is Array and value.size() == 2 and value[0] is String and value[1] is String


func _read_link(from: Array, to: Array) -> void:
	var link := "link %s.%s -> %s.%s" % [from[0], from[1], to[0], to[1]]
	var known := true
	for id: String in [from[0], to[0]]:
		if not _nodes.has(id):
			known = false
			if not _broken.has(id):
				errors.append("%s: there is no node '%s'" % [link, id])
	if not known:
		if _broken.has(from[0]):
			_from_broken.append(to)
		return
	var source: Project.GraphNodeData = _nodes[from[0]]
	var target: Project.GraphNodeData = _nodes[to[0]]
	for problem in NodeRegistry.check_link(source.type, from[1], target.type, to[1]):
		errors.append("%s: node '%s': %s" % [link, target.id, problem])
		_mark(target.id, problem)
	if not NodeRegistry.TYPES[target.type]["inputs"].has(to[1]):
		return
	if target.inputs.has(to[1]):
		errors.append("%s: input '%s' of node '%s' is already used" % [link, to[1], target.id])
		_mark(target.id, "input '%s' has more than one link" % to[1])
		return
	target.inputs[to[1]] = from


func _check_inputs() -> void:
	for node: Project.GraphNodeData in _nodes.values():
		var ports: Dictionary = NodeRegistry.TYPES[node.type]["inputs"]
		for port: String in ports:
			# A muted node only lets one image through.
			if node.muted and port != NodeRegistry.pass_port(node.type):
				continue
			if node.inputs.has(port) or [node.id, port] in _from_broken:
				continue
			if not ports[port].get("optional", false):
				_node_error(node.id, "input '%s' is not connected" % port)
			elif port == "mask":
				_check_missing_mask(node)


## Without a mask nobody knows where the person is.
func _check_missing_mask(node: Project.GraphNodeData) -> void:
	var scene: Dictionary = scenes.get(node.params.get("scene", ""), {})
	for object: Dictionary in scene.get("objects", []):
		if object["type"] == "webcam":
			_node_error(
				node.id,
				(
					"scene '%s' shows the person in object '%s', connect a Person mask to input 'mask'"
					% [scene["id"], object["id"]]
				)
			)


func _check_shown_scenes() -> void:
	var conflicts := Project.scene_conflicts(_nodes, scenes)
	for scene: String in conflicts:
		var text := Project.CONFLICT % scene
		errors.append("nodes %s: %s" % [", ".join(conflicts[scene]), text])
		for id: String in conflicts[scene]:
			_mark(id, "%s: %s" % [text, ", ".join(conflicts[scene])])
	for node: Project.GraphNodeData in _nodes.values():
		if node.type == "SceneRender" and node.params.has("scene") and node.params.has("camera"):
			if not Project.has_camera(scenes[node.params["scene"]], node.params["camera"]):
				_node_error(
					node.id,
					"there is no camera '%s' in scene '%s'" % [node.params["camera"], node.params["scene"]]
				)


## Sources before consumers. Reports the nodes that form cycles.
func _sort() -> Dictionary:
	var sorted := {}
	var left := _nodes.duplicate()
	var progress := true
	while progress:
		progress = false
		for id: String in left.keys():
			var node: Project.GraphNodeData = left[id]
			if node.inputs.values().all(func(from: Array) -> bool: return not left.has(from[0])):
				sorted[id] = node
				left.erase(id)
				progress = true
	# Nodes that only follow a cycle are not part of it.
	progress = true
	while progress:
		progress = false
		for id: String in left.keys():
			var is_source := func(node: Project.GraphNodeData) -> bool:
				return node.inputs.values().any(func(from: Array) -> bool: return from[0] == id)
			if not left.values().any(is_source):
				left.erase(id)
				progress = true
	if not left.is_empty():
		errors.append("the graph has a cycle through nodes: %s" % ", ".join(left.keys()))
		for id: String in left:
			_mark(id, "the node is part of a cycle")
	return sorted
