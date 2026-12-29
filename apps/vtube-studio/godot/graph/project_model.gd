class_name ProjectModel
extends Node
## The project being edited: the only source of truth for the editor, the renderer and the file.
##
## The state is the content of the file itself, so everything the application does not know is
## kept. A state is never changed in place: every command makes a new one, and the undo history
## holds both. Listeners learn what differs from the signals.

## Nodes, links or muting changed.
signal graph_changed
## Only parameters of these nodes changed, or the channels that they follow.
signal params_changed(ids: PackedStringArray)
## Only positions of these nodes changed.
signal positions_changed(ids: PackedStringArray)
## Only frames around nodes changed.
signal frames_changed
## Scenes were added, removed or changed. May come together with `graph_changed`.
signal scenes_changed
## Events were added, removed or changed.
signal events_changed
## After any of the above.
signal changed
## Another project is open. Comes before the other signals.
signal opened
## Something was deleted, and these parts of events went with it: see `EventModel.clean`.
signal events_cleaned(text: String)

var path: String
## The result of the last check, null when the graph has errors.
var project: Project
## What can be shown: `project`, or its part without the errors that do not touch `Output`.
## Null when they do.
var working: Project
var errors: PackedStringArray = []
## Node id -> PackedStringArray.
var node_errors: Dictionary = {}
var scene_problems: Array[SceneChecker.Problem] = []
## Complete scenes by id, also when the graph has errors.
var checked_scenes: Dictionary = {}
var scenes := SceneModel.new(self)
var event_problems: Array[EventChecker.Problem] = []
var events := EventModel.new(self)
var files := ProjectFiles.new(self)

var _state := {"format_version": ProjectLoader.FORMAT_VERSION, "nodes": [], "links": [], "scenes": []}
var _saved := _state
var _undo := UndoRedo.new()
var _is_gesture := false
var _gesture_start: Dictionary = {}


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		files.shut_down()
		_undo.free()


## Returns errors that make the file impossible to edit. Mistakes in the graph are not among
## them: they are in `errors` and `node_errors`.
func load_file(file: String) -> PackedStringArray:
	var text := FileAccess.get_file_as_string(file)
	if text == "" and FileAccess.get_open_error() != OK:
		return ["cannot read '%s': %s" % [file, error_string(FileAccess.get_open_error())]]
	return load_text(text, file)


func load_text(text: String, file: String) -> PackedStringArray:
	var loader := ProjectLoader.new()
	var data := loader.parse(text)
	if not loader.errors.is_empty():
		return loader.errors
	files.close()  # before the check: it may read files of the new project
	path = file
	for key: String in ["links", "scenes"]:
		if not data.has(key):
			data[key] = []
	_undo.clear_history()
	_is_gesture = false
	_state = data
	_saved = data
	_check()
	opened.emit()
	graph_changed.emit()
	scenes_changed.emit()
	events_changed.emit()
	changed.emit()
	return []


## Continue from a state that is newer than the file, see `ProjectStore.load_recovery`.
func restore(state: Dictionary) -> void:
	_undo.clear_history()
	_is_gesture = false
	_apply(state)


## Do not change the result.
func state() -> Dictionary:
	return _state


func to_text() -> String:
	return ProjectStore.to_text(_state)


func is_modified() -> bool:
	return not is_same(_state, _saved)


## Returns an error text, or an empty string.
func save() -> String:
	end_gesture()
	var error := ProjectStore.write(path, to_text())
	if error == "":
		_saved = _state
	return error


func undo() -> void:
	end_gesture()
	_undo.undo()


func redo() -> void:
	end_gesture()
	_undo.redo()


## Another number means that the project was changed, undone or redone.
func history_version() -> int:
	return _undo.get_version()


func can_undo() -> bool:
	return _undo.has_undo()


func can_redo() -> bool:
	return _undo.has_redo()


## Everything until `end_gesture` is one step of the history: a slider or nodes being dragged.
func begin_gesture() -> void:
	end_gesture()
	_is_gesture = true
	_gesture_start = _state


func is_gesture() -> bool:
	return _is_gesture


func end_gesture() -> void:
	if not _is_gesture:
		return
	_is_gesture = false
	if is_same(_state, _gesture_start):
		return
	if _state == _gesture_start:
		_state = _gesture_start  # dragged back, nothing to undo
		return
	_add_to_history(_gesture_start, _state)


func node_ids() -> PackedStringArray:
	var ids: PackedStringArray = []
	for node: Variant in _state["nodes"]:
		if has_id(node) and node["id"] not in ids:
			ids.append(node["id"])
	return ids


## The data of the node in the file, or an empty dictionary. Do not change it.
func node(id: String) -> Dictionary:
	return _find(_state, id)


func node_type(id: String) -> String:
	return str(node(id).get("type", ""))


func node_position(id: String) -> Vector2:
	var value: Variant = node(id).get("position")
	if value is Array and value.size() == 2 and value.all(ParamSpec.is_number):
		return Vector2(value[0], value[1])
	return Vector2.ZERO


func is_muted(id: String) -> bool:
	return is_same(node(id).get("muted"), true)


## Files inside the project folder are stored relative to it, so that the folder can be moved.
func to_project_path(file: String) -> String:
	var base := path.get_base_dir().simplify_path() + "/"
	var full := file.simplify_path()
	return full.trim_prefix(base) if not file.begins_with(Assets.BUILTIN) else file


## The value from the file, or the default one.
func param(id: String, key: String) -> Variant:
	var params: Variant = node(id).get("params", {})
	if params is Dictionary and params.has(key):
		return params[key]
	return NodeRegistry.TYPES[node_type(id)]["params"][key]["default"]


## The channels that the parameters of the node follow, see `NodeLinks`. Do not change them.
func param_links(id: String) -> Array:
	var value: Variant = node(id).get("links")
	return value if value is Array else []


## Well-formed links: {"from": [node id, port], "to": [node id, port]}.
func links() -> Array:
	return _state["links"].filter(ProjectLoader.is_link)


## Frames around nodes, which only help to read the graph: {"id", "title", "color", "nodes"}.
## Frames without nodes are left out, and a node belongs to the first frame that names it.
func frames() -> Array:
	var result: Array = []
	var free := {}
	for id in node_ids():
		free[id] = true
	for item: Dictionary in _frames_in(_state):
		var nodes: Array = []
		for id: Variant in item["nodes"]:
			if free.erase(id):
				nodes.append(id)
		if nodes.is_empty() or result.any(func(it: Dictionary) -> bool: return it["id"] == item["id"]):
			continue
		var color: Variant = item.get("color")
		result.append(
			{
				"id": item["id"],
				"title": item["title"] if item.get("title") is String else "",
				"color": color if AppTheme.FRAME_COLORS.has(color) else AppTheme.FRAME_COLORS.keys()[0],
				"nodes": nodes,
			}
		)
	return result


## An item of `frames`, or an empty dictionary.
func frame(id: String) -> Dictionary:
	return find_in(frames(), id)


## Puts a new frame around the nodes and takes them out of their old frames.
## Returns its id, or an empty string without nodes.
func frame_nodes(ids: PackedStringArray) -> String:
	if ids.is_empty():
		return ""
	var next := copy_state()
	_take_out(next, ids)
	if not next.get("frames") is Array:
		next["frames"] = []
	var id := free_id_in(next["frames"], "frame")
	next["frames"].append(
		{"id": id, "title": "Frame", "color": AppTheme.FRAME_COLORS.keys()[0], "nodes": Array(ids)}
	)
	commit(next)
	return id


func add_to_frame(id: String, ids: PackedStringArray) -> void:
	var wanted := Array(ids).filter(
		func(node_id: String) -> bool: return node_id not in frame(id).get("nodes", [])
	)
	if frame(id).is_empty() or wanted.is_empty():
		return
	var next := copy_state()
	_take_out(next, wanted)
	find_in(next["frames"], id)["nodes"].append_array(wanted)
	commit(next)


func remove_from_frames(ids: PackedStringArray) -> void:
	var next := copy_state()
	_take_out(next, ids)
	commit(next)


## `key` is "title" or "color".
func set_frame_value(id: String, key: String, value: String) -> void:
	var next := copy_state()
	var target := find_in(_frames_in(next), id)
	if not target.is_empty():
		target[key] = value
		commit(next)


## Whether the project may have one more node of the type.
func can_add(type: String) -> bool:
	return NodeRegistry.TYPES.has(type) and _has_room(_state, type)


## Returns the id of the new node, or an empty string when the project has too many of them.
## A node "Scene" gets a scene that no other node shows, a new one if there is none.
func add_node(type: String, position: Vector2) -> String:
	if not can_add(type):
		return ""
	var id := _free_id(_state, type.to_snake_case())
	var next := copy_state()
	var data := {"id": id, "type": type, "position": _to_json(position)}
	if type == "SceneRender":
		data["params"] = {"scene": _free_scene(next)}
	next["nodes"].append(data)
	commit(next)
	return id


## Removes the nodes together with their links. Nodes of the removed frames stay.
func remove_nodes(ids: PackedStringArray, frame_ids: PackedStringArray = []) -> void:
	var next := copy_state()
	_remove(next, ids, frame_ids)
	commit(next)


## Removes the nodes like `remove_nodes`, but first links what came into them with what went
## out of them, as "Delete with Reconnect" of Blender does.
func dissolve_nodes(ids: PackedStringArray, frame_ids: PackedStringArray = []) -> void:
	var next := copy_state()
	next["links"] = _bypassed(next["links"], ids)
	_remove(next, ids, frame_ids)
	commit(next)


## Takes the nodes out of the chain and keeps them where they are: what came into them is linked
## with what went out of them, and their other links are removed, as "Detach" of Blender does.
func detach_nodes(ids: PackedStringArray) -> void:
	var next := copy_state()
	next["links"] = _bypassed(next["links"], ids)
	commit(next)


## The ports through which the node can go into the link, as "Insert into link" of Blender does:
## {"input": ..., "output": ...}, or an empty dictionary. Only a node without links goes in, and
## both new links must fit. The port that goes through a muted node is tried first, then the
## others in their order.
func insert_ports(id: String, link: Dictionary) -> Dictionary:
	var type := node_type(id)
	if not NodeRegistry.TYPES.has(type) or link not in links():
		return {}
	var source: Array = link["from"]
	var target: Array = link["to"]
	for item: Dictionary in links():
		if id in [item["from"][0], item["to"][0]]:
			return {}
	var input := ""
	for port: String in _ports_in_order(type, NodeRegistry.TYPES[type]["inputs"].keys()):
		if check_connection(source[0], source[1], id, port) == "":
			input = port
			break
	var output := ""
	for port: String in _ports_in_order(type, NodeRegistry.TYPES[type]["outputs"].keys()):
		if check_connection(id, port, target[0], target[1]) == "":
			output = port
			break
	if input == "" or output == "":
		return {}
	return {"input": input, "output": output}


## Puts the node into the link: the source of the link goes into the node, the node goes into
## the target. One step of the history. Returns an error text, or an empty string.
func insert_node(id: String, link: Dictionary) -> String:
	var ports := insert_ports(id, link)
	if ports.is_empty():
		return "node '%s' does not fit into the link" % id
	var next := copy_state()
	next["links"] = next["links"].filter(
		func(item: Variant) -> bool: return not (ProjectLoader.is_link(item) and item == link)
	)
	next["links"].append({"from": link["from"].duplicate(), "to": [id, ports["input"]]})
	next["links"].append({"from": [id, ports["output"]], "to": link["to"].duplicate()})
	commit(next)
	return ""


## The node and all nodes that get data from it, directly or not.
func nodes_after(id: String) -> PackedStringArray:
	var result: PackedStringArray = []
	for other in node_ids():
		if _depends_on(other, id):
			result.append(other)
	return result


## Removes the links, all in one step. They are items of `links`.
func remove_links(removed: Array) -> void:
	var next := copy_state()
	next["links"] = next["links"].filter(func(link: Variant) -> bool: return link not in removed)
	commit(next)


## `positions` maps node ids to Vector2.
func move_nodes(positions: Dictionary) -> void:
	var next := copy_state()
	for id: String in positions:
		if not positions[id].is_equal_approx(node_position(id)):
			_find(next, id)["position"] = _to_json(positions[id])
	commit(next)


## Copies the nodes with their parameters and the links between them. Returns the new ids.
## A copy stays in the frame of its original, unless the frame is copied too.
func duplicate_nodes(
	ids: PackedStringArray, offset: Vector2, frame_ids: PackedStringArray = []
) -> PackedStringArray:
	var next := copy_state()
	var copies := {}  # old id -> new id
	for id in ids:
		var type := node_type(id)
		if type == "" or NodeRegistry.TYPES.has(type) and not _has_room(next, type):
			continue
		var copy: Dictionary = node(id).duplicate(true)
		copy["id"] = _free_id(next, id)
		copy["position"] = _to_json(node_position(id) + offset)
		next["nodes"].append(copy)
		copies[id] = copy["id"]
	for link: Dictionary in links():
		if copies.has(link["from"][0]) and copies.has(link["to"][0]):
			var copy: Dictionary = link.duplicate(true)
			copy["from"][0] = copies[link["from"][0]]
			copy["to"][0] = copies[link["to"][0]]
			next["links"].append(copy)
	for item: Dictionary in _frames_in(next):
		var added: Array = []
		for id: Variant in item["nodes"]:
			if copies.has(id):
				added.append(copies[id])
		if added.is_empty():
			continue
		if item["id"] in frame_ids:
			var copy := item.duplicate(true)
			copy["id"] = free_id_in(next["frames"], item["id"])
			copy["nodes"] = added
			next["frames"].append(copy)
		else:
			item["nodes"].append_array(added)
	commit(next)
	return PackedStringArray(copies.values())


## Why the ports cannot be connected, or an empty string.
func check_connection(from_id: String, output: String, to_id: String, input: String) -> String:
	for id: String in [from_id, to_id]:
		if not NodeRegistry.TYPES.has(node_type(id)):
			return "node '%s' has an unknown type" % id
	var problems := NodeRegistry.check_link(node_type(from_id), output, node_type(to_id), input)
	if not problems.is_empty():
		return problems[0]
	if _depends_on(from_id, to_id):
		return "the link would make a cycle"
	return ""


## Replaces the link of a busy input. Returns an error text, or an empty string.
func connect_ports(from_id: String, output: String, to_id: String, input: String) -> String:
	var error := check_connection(from_id, output, to_id, input)
	if error != "":
		return error
	var link := {"from": [from_id, output], "to": [to_id, input]}
	if link in _state["links"]:
		return ""
	var next := copy_state()
	next["links"] = _without_input(next["links"], to_id, input)
	next["links"].append(link)
	commit(next)
	return ""


func disconnect_input(to_id: String, input: String) -> void:
	var next := copy_state()
	next["links"] = _without_input(next["links"], to_id, input)
	commit(next)


## Returns an error text and changes nothing when the value does not fit.
func set_param(id: String, key: String, value: Variant) -> String:
	var type := node_type(id)
	if not NodeRegistry.TYPES.has(type) or not NodeRegistry.TYPES[type]["params"].has(key):
		return "node '%s' has no parameter '%s'" % [id, key]
	var error := ParamSpec.check(NodeRegistry.TYPES[type]["params"][key], value)
	if error != "":
		return error
	var next := copy_state()
	var target := _find(next, id)
	if not target.get("params") is Dictionary:
		target["params"] = {}
	target["params"][key] = to_floats(value)
	if type == "SceneRender" and key == "scene":
		var camera: Variant = target["params"].get("camera", "")
		if scenes.object(value, str(camera)).get("type") != "camera":
			target["params"].erase("camera")  # the other scene does not have it
	commit(next)
	return ""


## Makes the parameter follow a channel, an empty link only takes the old one away.
## Returns an error text and changes nothing when the link does not fit.
func set_param_link(id: String, key: String, link: Dictionary) -> String:
	if not link.is_empty():
		var problems := NodeLinks.check(node_type(id), [link])
		if not problems.is_empty():
			return problems[0]
	_store_param_links(id, ObjectLinks.with(param_links(id), key, "", link))
	return ""


## The same with the whole list of the node.
func set_param_links(id: String, list: Array) -> String:
	var type := node_type(id)
	if not NodeRegistry.TYPES.has(type):
		return "node '%s' has an unknown type" % id
	var problems := NodeLinks.check(type, list)
	if not problems.is_empty():
		return problems[0]
	_store_param_links(id, list)
	return ""


func _store_param_links(id: String, list: Array) -> void:
	var next := copy_state()
	if list.is_empty():
		_find(next, id).erase("links")
	else:
		_find(next, id)["links"] = to_floats(list)
	commit(next)


## The size and the FPS of the picture. Mistakes in the file count as the defaults.
func output_format() -> Project:
	return ProjectLoader.new().read_output(_state, path)


## Returns an error text and changes nothing when the format does not fit.
func set_output_format(size: Vector2i, fps: int) -> String:
	var next := copy_state()
	if not next.get("output") is Dictionary:
		next["output"] = {}
	next["output"].merge(
		{"width": float(size.x), "height": float(size.y), "fps": float(fps)}, true
	)
	var loader := ProjectLoader.new()
	loader.read_output(next, path)
	if not loader.errors.is_empty():
		return loader.errors[0]
	commit(next)
	return ""


## Nodes that cannot be muted are left as they are.
func set_muted(ids: PackedStringArray, muted: bool) -> void:
	var next := copy_state()
	for id in ids:
		if not NodeRegistry.can_mute(node_type(id)):
			continue
		if muted:
			_find(next, id)["muted"] = true
		else:
			_find(next, id).erase("muted")
	commit(next)


## For a new state: change it and give it to `commit`.
func copy_state() -> Dictionary:
	return _state.duplicate(true)


## Makes the state current and adds a step to the history.
func commit(next: Dictionary) -> void:
	if next == _state:
		return
	var cleaned := EventModel.clean(_state, next)
	var previous := _state
	_apply(next)
	if not _is_gesture:
		_add_to_history(previous, next)
	if cleaned != "":
		events_cleaned.emit(cleaned)


func _add_to_history(before: Dictionary, after: Dictionary) -> void:
	_undo.create_action("Edit")
	_undo.add_do_method(_apply.bind(after))
	_undo.add_undo_method(_apply.bind(before))
	_undo.commit_action(false)


func _apply(next: Dictionary) -> void:
	var previous := _state
	_state = next
	_check()
	var before := _split(previous)
	var after := _split(next)
	if before["graph"] != after["graph"]:
		graph_changed.emit()
	else:
		var moved := _changed_keys(before["positions"], after["positions"])
		var edited := _changed_keys(before["params"], after["params"])
		if not moved.is_empty():
			positions_changed.emit(moved)
		if not edited.is_empty():
			params_changed.emit(edited)
		if before["frames"] != after["frames"]:
			frames_changed.emit()
	if before["scenes"] != after["scenes"]:
		scenes_changed.emit()
	if before["events"] != after["events"]:
		events_changed.emit()
	changed.emit()


## Another content is in some of the files, so other things may be wrong now.
func check_files() -> void:
	var before := str(event_problems)
	_check()
	if str(event_problems) != before:
		events_changed.emit()
	params_changed.emit(PackedStringArray())
	changed.emit()


func _check() -> void:
	var loader := ProjectLoader.new()
	project = loader.check(_state, path)
	working = project if project != null else ProjectLoader.load_working(_state, path, loader.events)
	errors = loader.errors
	node_errors = loader.node_errors
	scene_problems = loader.scene_problems
	checked_scenes = loader.scenes
	event_problems = loader.event_problems


## Separates what listeners handle differently.
static func _split(source: Dictionary) -> Dictionary:
	var graph := source.duplicate()
	var result := {
		"graph": graph, "positions": {}, "params": {},
		"frames": [source.get("frames")], "scenes": [source.get("scenes")],
		"events": [source.get("events")],
	}
	graph.erase("frames")
	graph.erase("scenes")
	graph.erase("events")
	graph["nodes"] = []
	for item: Variant in source.get("nodes", []):
		if has_id(item):
			result["positions"][item["id"]] = item.get("position")
			result["params"][item["id"]] = [item.get("params"), item.get("links")]
			item = item.duplicate()
			item.erase("position")
			item.erase("params")
			item.erase("links")
		graph["nodes"].append(item)
	return result


static func _changed_keys(before: Dictionary, after: Dictionary) -> PackedStringArray:
	var result: PackedStringArray = []
	for key: String in after:
		if before[key] != after[key]:
			result.append(key)
	return result


static func has_id(item: Variant) -> bool:
	return item is Dictionary and item.get("id") is String


static func _find(source: Dictionary, id: String) -> Dictionary:
	return find_in(source["nodes"], id)


## Well-formed frames, the items themselves.
static func _frames_in(source: Dictionary) -> Array:
	var list: Variant = source.get("frames")
	if not list is Array:
		return []
	return list.filter(
		func(item: Variant) -> bool: return has_id(item) and item.get("nodes") is Array
	)


## Takes the nodes out of all frames. Frames that become empty disappear.
static func _take_out(next: Dictionary, ids: Array) -> void:
	for item: Dictionary in _frames_in(next):
		var left: Array = item["nodes"].filter(func(id: Variant) -> bool: return id not in ids)
		if left.size() < item["nodes"].size() and left.is_empty():
			next["frames"].erase(item)
		item["nodes"] = left


static func find_in(list: Array, id: String) -> Dictionary:
	for item: Variant in list:
		if has_id(item) and item["id"] == id:
			return item
	return {}


static func _has_room(source: Dictionary, type: String) -> bool:
	var limit: int = NodeRegistry.TYPES[type].get("max_count", 0)
	var same := func(item: Variant) -> bool: return item is Dictionary and item.get("type") == type
	return limit == 0 or source["nodes"].filter(same).size() < limit


static func _free_id(source: Dictionary, wanted: String) -> String:
	return free_id_in(source["nodes"], wanted)


## "hat" -> "hat", "hat_2", "hat_3"...
static func free_id_in(list: Array, wanted: String) -> String:
	var parts := wanted.rsplit("_", true, 1)
	var base := parts[0] if parts.size() == 2 and parts[1].is_valid_int() else wanted
	var id := base
	var number := 2
	while not find_in(list, id).is_empty():
		id = "%s_%d" % [base, number]
		number += 1
	return id


## Numbers in a state are floats, as JSON gives them, otherwise equal states would differ.
static func to_floats(value: Variant) -> Variant:
	if value is Array:
		return value.map(to_floats)
	if value is Dictionary:
		var result := {}
		for key: Variant in value:
			result[key] = to_floats(value[key])
		return result
	return float(value) if value is int else value


static func _to_json(position: Vector2) -> Array:
	return [roundf(position.x), roundf(position.y)]


## A scene that no node shows yet.
static func _free_scene(next: Dictionary) -> String:
	var shown: Array = next["nodes"].map(
		func(item: Variant) -> Variant:
			var params: Variant = item.get("params") if item is Dictionary else null
			return params.get("scene") if params is Dictionary else null
	)
	for scene: Dictionary in SceneModel.scenes_in(next):
		if scene["id"] not in shown:
			return scene["id"]
	return SceneModel.insert_new(next)


static func _remove(
	next: Dictionary, ids: PackedStringArray, frame_ids: PackedStringArray
) -> void:
	_take_out(next, ids)
	for item: Dictionary in _frames_in(next):
		if item["id"] in frame_ids:
			next["frames"].erase(item)
	next["nodes"] = next["nodes"].filter(
		func(item: Variant) -> bool: return not (has_id(item) and item["id"] in ids)
	)
	next["links"] = _without_nodes(next["links"], ids)


static func _without_nodes(list: Array, ids: PackedStringArray) -> Array:
	return list.filter(
		func(link: Variant) -> bool:
			return not (
				ProjectLoader.is_link(link) and (link["from"][0] in ids or link["to"][0] in ids)
			)
	)


## `list` without the links of the nodes, and with links around them instead. Only the port
## that goes through a muted node goes around it, also through several nodes in a row; a link
## that does not fit is left out.
func _bypassed(list: Array, ids: PackedStringArray) -> Array:
	var result := _without_nodes(list, ids)
	for link: Dictionary in links():
		if link["from"][0] not in ids or link["to"][0] in ids:
			continue
		var source := _source_around(link["from"], ids)
		if source.is_empty():
			continue
		var target: Array = link["to"]
		var around := {"from": source, "to": target.duplicate()}
		var types := [node_type(source[0]), node_type(target[0])]
		if not (NodeRegistry.TYPES.has(types[0]) and NodeRegistry.TYPES.has(types[1])):
			continue
		if NodeRegistry.check_link(types[0], source[1], types[1], target[1]).is_empty():
			if around not in result:
				result.append(around)
	return result


## Where `port`, an output of a removed node, gets its data from outside the removed nodes.
## Empty when it does not pass data on or nothing comes into it.
func _source_around(port: Array, ids: PackedStringArray) -> Array:
	var current := port
	var seen := {}
	while current[0] in ids:
		if seen.has(current[0]) or NodeRegistry.pass_port(node_type(current[0])) != current[1]:
			return []
		seen[current[0]] = true
		var found: Array = []
		for link: Dictionary in links():
			if link["to"] == [current[0], current[1]]:
				found = link["from"].duplicate()
		if found.is_empty():
			return []
		current = found
	return current


## The ports with `NodeRegistry.pass_port` first.
static func _ports_in_order(type: String, ports: Array) -> Array:
	var result := ports.duplicate()
	var first := NodeRegistry.pass_port(type)
	if first in result:
		result.erase(first)
		result.push_front(first)
	return result


static func _without_input(list: Array, id: String, input: String) -> Array:
	return list.filter(
		func(link: Variant) -> bool:
			return not (ProjectLoader.is_link(link) and link["to"] == [id, input])
	)


## Whether the node gets data from `source`, directly or not. A node depends on itself.
func _depends_on(id: String, source: String) -> bool:
	var seen := {}
	var queue := [id]
	while not queue.is_empty():
		var current: String = queue.pop_back()
		if current == source:
			return true
		if seen.has(current):
			continue
		seen[current] = true
		for link: Dictionary in links():
			if link["to"][0] == current:
				queue.append(link["from"][0])
	return false
