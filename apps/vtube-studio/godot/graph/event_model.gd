class_name EventModel
extends RefCounted
## The events of a `ProjectModel`: every change is a command with a step in the common history.

var _model: ProjectModel


func _init(model: ProjectModel) -> void:
	_model = model


## Well-formed events as they are in the file. Do not change them.
func list() -> Array:
	return events_in(_model.state())


func ids() -> PackedStringArray:
	return PackedStringArray(list().map(func(item: Dictionary) -> String: return item["id"]))


## The event in the file, or an empty dictionary. Do not change it.
func event(id: String) -> Dictionary:
	return ProjectModel.find_in(list(), id)


func title(id: String) -> String:
	return EventRegistry.title(event(id))


## The value from the file, or the default one.
func value(id: String, field: String) -> Variant:
	return event(id).get(field, EventRegistry.FIELDS[field]["default"])


func trigger(id: String) -> Dictionary:
	var data: Variant = event(id).get("trigger")
	return data if data is Dictionary else {}


## Actions as they are in the file, also with mistakes.
func actions(id: String) -> Array:
	var data: Variant = event(id).get("actions")
	return data if data is Array else []


## Returns the id of the new event.
func add_event(trigger_type: String = "key") -> String:
	var next := _model.copy_state()
	if not next.get("events") is Array:
		next["events"] = []
	var id := ProjectModel.free_id_in(next["events"], "event")
	var number := id.trim_prefix("event").trim_prefix("_")
	next["events"].append(
		{
			"id": id,
			"name": "Event" if number == "" else "Event " + number,
			"trigger": new_item(EventRegistry.TRIGGERS, trigger_type),
			"actions": [],
		}
	)
	_model.commit(next)
	return id


func duplicate_event(id: String) -> String:
	if event(id).is_empty():
		return ""
	var next := _model.copy_state()
	var original := ProjectModel.find_in(next["events"], id)
	var copy := original.duplicate(true)
	copy["id"] = ProjectModel.free_id_in(next["events"], id)
	copy["name"] = title(id) + " copy"
	if copy.get("trigger") is Dictionary and copy["trigger"].get("type") == "key":
		copy["trigger"]["key"] = ""  # two events cannot have one key
	next["events"].insert(next["events"].find(original) + 1, copy)
	_model.commit(next)
	return copy["id"]


func remove_event(id: String) -> void:
	var next := _model.copy_state()
	if next.get("events") is Array:
		next["events"].erase(ProjectModel.find_in(next["events"], id))
	_model.commit(next)


## All of these return an error text and change nothing when the value does not fit.
func set_value(id: String, field: String, new_value: Variant) -> String:
	if event(id).is_empty() or not EventRegistry.FIELDS.has(field):
		return "there is no field '%s' of event '%s'" % [field, id]
	var error := ParamSpec.check(EventRegistry.FIELDS[field], new_value)
	if error != "":
		return error
	if field == "mode" and new_value == "hold":
		if not EventRegistry.can_hold(str(trigger(id).get("type"))):
			return "The cause has no end, so the event cannot last as long as it does."
	if field == "scene":
		error = _key_clash(id, str(trigger(id).get("key", "")), new_value)
		if error != "":
			return error
	return _change(id, func(data: Dictionary) -> void: data[field] = ProjectModel.to_floats(new_value))


func set_trigger_type(id: String, type: String) -> String:
	if not EventRegistry.TRIGGERS.has(type):
		return "unknown cause '%s'" % type
	return _change(
		id,
		func(data: Dictionary) -> void:
			var item := new_item(EventRegistry.TRIGGERS, type)
			if type == "scene_shown":
				item["scene"] = _some_scene()
			data["trigger"] = item
			if data.get("mode") == "hold" and not EventRegistry.can_hold(type):
				data["mode"] = "once"
	)


func set_trigger_value(id: String, field: String, new_value: Variant) -> String:
	var type := str(trigger(id).get("type"))
	if not EventRegistry.TRIGGERS.has(type) or not EventRegistry.TRIGGERS[type]["fields"].has(field):
		return "the cause has no field '%s'" % field
	var spec: Dictionary = EventRegistry.TRIGGERS[type]["fields"][field]
	var error := ""
	if field == "key":
		error = check_key(id, new_value, is_same(trigger(id).get("global"), true))
	elif field == "global":
		if new_value and str(trigger(id).get("key", "")) != "":
			error = KeyNames.check(trigger(id)["key"], true)
			error = "The event " + error + "." if error != "" else ""
	elif spec["kind"] != "scene":
		error = ParamSpec.check(spec, new_value)
	if error != "":
		return error
	return _change(
		id, func(data: Dictionary) -> void: data["trigger"][field] = ProjectModel.to_floats(new_value)
	)


## Why the event cannot have the key, or an empty string.
func check_key(id: String, key: String, is_global: bool) -> String:
	var error := KeyNames.check(key, is_global)
	if error != "":
		return "The event " + error + "."
	return _key_clash(id, key, str(value(id, "scene")))


## The first object, node or other target that fits is chosen, it stays empty when there is none.
func add_action(id: String, type: String) -> String:
	if not EventRegistry.ACTIONS.has(type):
		return "unknown action '%s'" % type
	var item := new_item(EventRegistry.ACTIONS, type)
	var fields: Dictionary = EventRegistry.ACTIONS[type]["fields"]
	if fields.has("scene"):
		item["scene"] = _some_scene()
	for field: String in fields:
		if fields[field]["kind"] in ["object", "camera", "clip", "node"]:
			_choose_first(item, field)
	return _change(id, func(data: Dictionary) -> void: _actions_in(data).append(item))


func remove_action(id: String, index: int) -> void:
	_change(id, func(data: Dictionary) -> void: _actions_in(data).remove_at(index))


## Moves the action to another place in the list.
func move_action(id: String, index: int, to: int) -> void:
	if to < 0 or to >= actions(id).size():
		return
	_change(
		id,
		func(data: Dictionary) -> void:
			var item: Variant = data["actions"].pop_at(index)
			data["actions"].insert(to, item)
	)


## What depends on the field (objects of another scene, clips of another model) is chosen anew.
func set_action_value(id: String, index: int, field: String, new_value: Variant) -> String:
	var item: Dictionary = actions(id)[index].duplicate(true)
	var fields: Dictionary = EventRegistry.ACTIONS[item["type"]]["fields"]
	var spec: Dictionary = fields[field]
	if spec["kind"] in ["bool", "text", "float"] or spec["kind"] in Assets.FILE_KINDS:
		var error := ParamSpec.check(spec, new_value)
		if error != "":
			return error
	item[field] = ProjectModel.to_floats(new_value)
	if field == "node" and fields.has("values"):
		item["values"] = {}
	if field == "scene":
		for other: String in ["object", "camera"]:
			if fields.has(other) and not choices_of(item, other).has(item.get(other)):
				_choose_first(item, other)
	if field in ["scene", "object"] and fields.has("clip"):
		if not choices_of(item, "clip").has(item.get("clip")):
			_choose_first(item, "clip")
	return _change(id, func(data: Dictionary) -> void: data["actions"][index] = item)


## Changes one parameter of a node, or forgets it when the value is null.
func set_action_param(id: String, index: int, param: String, new_value: Variant) -> String:
	var item: Dictionary = actions(id)[index].duplicate(true)
	if not item.get("values") is Dictionary:
		item["values"] = {}
	if new_value == null:
		item["values"].erase(param)
	else:
		var type := _model.node_type(str(item.get("node")))
		if not NodeRegistry.TYPES.has(type) or not NodeRegistry.TYPES[type]["params"].has(param):
			return "there is no parameter '%s'" % param
		var error := ParamSpec.check(NodeRegistry.TYPES[type]["params"][param], new_value)
		if error != "":
			return error
		item["values"][param] = ProjectModel.to_floats(new_value)
		if type == "SceneRender" and param == "scene" and item["values"].has("camera"):
			if _model.scenes.object(new_value, str(item["values"]["camera"])).get("type") != "camera":
				item["values"]["camera"] = ""
	return _change(id, func(data: Dictionary) -> void: data["actions"][index] = item)


## What fits a field of an action, id -> title.
func choices_of(action: Dictionary, field: String) -> Dictionary:
	var scenes := _model.scenes
	var result := {}
	var scene := str(action.get("scene", ""))
	match field:
		"scene":
			for id in scenes.ids():
				result[id] = scenes.title(id)
		"object", "camera":
			for data: Dictionary in scenes.objects(scene):
				var is_fit := true
				if field == "camera":
					is_fit = data.get("type") == "camera"
				elif action.get("type") == "animation":
					is_fit = data.get("type") == "model"
				elif action.get("type") == "scene_sound":
					is_fit = data.get("type") == SceneSounds.TYPE
				elif action.get("type") == "pose":
					is_fit = data.get("type") == "avatar"
				else:
					is_fit = not SceneRegistry.is_logic(str(data.get("type")))
				if is_fit:
					result[data["id"]] = scenes.object_title(scene, data["id"])
		"clip":
			var model: Variant = scenes.object_value(scene, str(action.get("object", "")), "model")
			if model is String and model != "":
				var path := Assets.resolve(model, _model.path.get_base_dir())
				for clip in EventChecker.clips_of(path):
					result[clip] = clip
		"node":
			for id in _model.node_ids():
				var type := _model.node_type(id)
				if not NodeRegistry.TYPES.has(type):
					continue
				if action.get("type") == "mute" and not NodeRegistry.can_mute(type):
					continue
				if action.get("type") == "node" and NodeRegistry.TYPES[type]["params"].is_empty():
					continue
				result[id] = "%s (%s)" % [NodeRegistry.title(type), id]
	return result


static func events_in(state: Dictionary) -> Array:
	var items: Variant = state.get("events")
	return items.filter(ProjectModel.has_id) if items is Array else []


static func new_item(types: Dictionary, type: String) -> Dictionary:
	var result := {"type": type}
	var fields: Dictionary = types[type]["fields"]
	for field: String in fields:
		var default: Variant = fields[field]["default"]
		result[field] = default.duplicate() if default is Dictionary else default
	return result


## Takes out of `next` what refers to things that `before` still had: actions, and whole events that
## belong to a deleted scene. Mistakes that were in the file stay. Returns a text for the user.
static func clean(before: Dictionary, next: Dictionary) -> String:
	if events_in(next).is_empty() or before.get("events") != next.get("events"):
		return ""
	var gone := _names(before)
	for name: Array in _names(next):
		gone.erase(name)
	if gone.is_empty():
		return ""
	var removed: PackedStringArray = []
	for data: Dictionary in events_in(next):
		var trigger: Variant = data.get("trigger")
		var scenes := [data.get("scene")]
		if trigger is Dictionary and trigger.get("type") == "scene_shown":
			scenes.append(trigger.get("scene"))
		if scenes.any(func(id: Variant) -> bool: return gone.has(["scene", id])):
			next["events"].erase(data)
			removed.append("event '%s'" % EventRegistry.title(data))
			continue
		if not data.get("actions") is Array:
			continue
		var left: Array = data["actions"].filter(
			func(action: Variant) -> bool: return not (action is Dictionary and _uses(action, gone))
		)
		var lost: int = data["actions"].size() - left.size()
		if lost > 0:
			data["actions"] = left
			removed.append(
				"%d %s of event '%s'"
				% [lost, "action" if lost == 1 else "actions", EventRegistry.title(data)]
			)
	return "Also removed: %s." % ", ".join(removed) if not removed.is_empty() else ""


## What events can refer to: ["node", id], ["scene", id], ["object", scene, id].
static func _names(state: Dictionary) -> Dictionary:
	var result := {}
	for node: Variant in state["nodes"]:
		if ProjectModel.has_id(node):
			result[["node", node["id"]]] = true
	for scene: Dictionary in SceneModel.scenes_in(state):
		result[["scene", scene["id"]]] = true
		for object: Dictionary in SceneModel.objects_in(scene):
			result[["object", scene["id"], object["id"]]] = true
	return result


static func _uses(action: Dictionary, gone: Dictionary) -> bool:
	if gone.has(["node", action.get("node")]) or gone.has(["scene", action.get("scene")]):
		return true
	if action.get("values") is Dictionary and gone.has(["scene", action["values"].get("scene")]):
		return true
	for field: String in ["object", "camera"]:
		if gone.has(["object", action.get("scene"), action.get(field)]):
			return true
	return false


func _change(id: String, change: Callable) -> String:
	if event(id).is_empty():
		return "there is no event '%s'" % id
	var next := _model.copy_state()
	change.call(ProjectModel.find_in(next["events"], id))
	_model.commit(next)
	return ""


static func _actions_in(data: Dictionary) -> Array:
	if not data.get("actions") is Array:
		data["actions"] = []
	return data["actions"]


func _choose_first(item: Dictionary, field: String) -> void:
	var choices := choices_of(item, field)
	item[field] = choices.keys()[0] if not choices.is_empty() else ""


## The scene on the air, or the first one.
func _some_scene() -> String:
	var ids := _model.scenes.ids()
	for id in ids:
		if not _model.scenes.shown_by(id).is_empty():
			return id
	return ids[0] if not ids.is_empty() else ""


func _key_clash(id: String, key: String, scene: String) -> String:
	if key == "":
		return ""
	var mine := {"trigger": {"type": "key", "key": key}, "scene": scene}
	for other in ids():
		if other == id or trigger(other).get("type") != "key":
			continue
		var its := {
			"trigger": {"type": "key", "key": trigger(other).get("key", "")},
			"scene": value(other, "scene"),
		}
		if EventChecker.keys_clash(mine, its):
			return "%s already starts the event “%s”." % [key, title(other)]
	return ""
