class_name Commands
extends RefCounted
## Temporary changes of the running project: events, scripts and other programs make them, and the
## file and the undo history never see them.
##
## Every value remembers its source. The last one that was set works; when its source is gone, the
## previous one does, and the saved value lies under all of them. Nothing shows before `flush`, so
## everything that one event does comes in one frame.

const NOT_HEARD := (
	"no sound is heard: link a Sounds node to Voice output, and turn on the virtual microphone or Monitor"
)

## Plays an `AudioStream` with a volume in dB. Returns false when nobody hears it.
var sound_out := Callable()
## Project that runs without the temporary values, or null.
var base: Project

var _stage: SceneStage
## Key -> [[source, value], ...]. Keys: ["object", scene, id, field], ["scene", scene, field],
## ["node", id, parameter], ["muted", id].
var _values: Dictionary = {}
var _driven: Dictionary = {}  # scene -> object -> field -> value, see `set_driven`
var _fresh := {}  # keys that changed after the last flush
var _dirty_scenes := {}
var _is_graph_dirty := false
var _effective: Project  # null: compute it again
var _plays: Array = []
var _sounds: Array = []  # [stream, volume in dB]
var _is_silence_told := false  # `NOT_HEARD`, until a sound is heard
var _signals: Array = []


func _init(stage: SceneStage) -> void:
	_stage = stage


## All of these return an error text, or an empty string.
func set_object(source: String, scene: String, object: String, values: Dictionary) -> String:
	var data := _find_object(scene, object)
	if data.is_empty():
		return "there is no object '%s' in scene '%s'" % [object, scene]
	var fields := SceneRegistry.fields(data["type"])
	var ready := {}
	for field: String in values:
		var is_bone := SceneRegistry.is_bone(data["type"], field)
		if not is_bone and not fields.has(field) or field in ["name", "parent", "script", "links"]:
			return "object '%s' has no field '%s' to change" % [object, field]
		var spec: Dictionary = SceneRegistry.BONE_TURN if is_bone else fields[field]
		var error := _prepare(spec, field, values[field], ready)
		if error != "":
			return "object '%s': %s" % [object, error]
	for field: String in ready:
		_put(["object", scene, object, field], source, ready[field])
	return ""


## What the links of the objects give: scene -> object -> field -> value. It lies over the saved values
## and under everything else, and replaces what was given before.
func set_driven(values: Dictionary) -> void:
	for scene: String in values.merged(_driven):
		if values.get(scene, {}) != _driven.get(scene, {}):
			_dirty_scenes[scene] = true
	_driven = values


func set_scene(source: String, scene: String, values: Dictionary) -> String:
	if base == null or not base.scenes.has(scene):
		return "there is no scene '%s'" % scene
	var ready := {}
	for field: String in values:
		if not SceneRegistry.SCENE_FIELDS.has(field) or field in ["name", "script"]:
			return "scene '%s' has no field '%s' to change" % [scene, field]
		var error := _prepare(SceneRegistry.SCENE_FIELDS[field], field, values[field], ready)
		if error == "" and field == "camera":
			if _find_object(scene, values[field]).get("type") != "camera":
				error = "there is no camera '%s'" % values[field]
		if error != "":
			return "scene '%s': %s" % [scene, error]
	for field: String in ready:
		_put(["scene", scene, field], source, ready[field])
	return ""


func show_camera(source: String, scene: String, camera: String) -> String:
	return set_scene(source, scene, {"camera": camera})


func set_node(source: String, id: String, values: Dictionary) -> String:
	if base == null or not base.nodes.has(id):
		return "there is no working node '%s'" % id
	var node: Project.GraphNodeData = base.nodes[id]
	var specs: Dictionary = NodeRegistry.TYPES[node.type]["params"]
	var ready := {}
	for key: String in values:
		if not specs.has(key):
			return "node '%s' has no parameter '%s'" % [id, key]
		var error := _prepare(specs[key], key, values[key], ready)
		if error == "" and specs[key]["kind"] == "scene":
			error = _check_shown(id, values[key])
		if error != "":
			return "node '%s': %s" % [id, error]
	# A scene without the camera of the node is no mistake: the node shows the active one there.
	if ready.has("camera"):
		var now: Dictionary = effective().nodes[id].params.merged(ready, true)
		if now.has("camera") and not Project.has_camera(base.scenes[now["scene"]], now["camera"]):
			return "node '%s': there is no camera '%s' in scene '%s'" % [id, now["camera"], now["scene"]]
	for key: String in ready:
		_put(["node", id, key], source, ready[key])
	return ""


func set_muted(source: String, id: String, muted: bool) -> String:
	if base == null or not base.nodes.has(id):
		return "there is no working node '%s'" % id
	var node: Project.GraphNodeData = base.nodes[id]
	if not NodeRegistry.can_mute(node.type):
		return "node '%s' cannot be muted" % id
	if not muted:
		# The file may have a muted node with loose ends.
		var ports: Dictionary = NodeRegistry.TYPES[node.type]["inputs"]
		for port: String in ports:
			if ports[port].get("optional", false):
				continue
			if not node.inputs.has(port) or not base.nodes.has(node.inputs[port][0]):
				return "node '%s' cannot work: input '%s' is not connected" % [id, port]
	_put(["muted", id], source, muted)
	return ""


## Shows the scene in the first Scene node on the way to the output.
func show_scene(source: String, scene: String) -> String:
	var id := scene_node()
	return set_node(source, id, {"scene": scene}) if id != "" else "no Scene node is shown"


## Plays the clip once after the next flush.
func play(scene: String, object: String, clip: String) -> String:
	if _find_object(scene, object).get("type") != "model":
		return "there is no model '%s' in scene '%s'" % [object, scene]
	_plays.append([scene, object, clip])
	return ""


## The same with a pose or an animation of an avatar, `path` is as in the project.
func play_pose(scene: String, object: String, path: String) -> String:
	if _find_object(scene, object).get("type") != "avatar":
		return "there is no avatar '%s' in scene '%s'" % [object, scene]
	var ready := {}
	var error := _prepare(EventRegistry.ACTIONS["pose"]["fields"]["pose"], "pose", path, ready)
	if error == "":
		_plays.append([scene, object, ready["pose"]])
	return error


## Ends what `play_pose` has started.
func stop_pose(scene: String, object: String) -> void:
	_plays.append([scene, object, ""])


## Plays the sound file once after the next flush, `path` is as in the project.
func play_sound(path: String, volume: float) -> String:
	if base == null:
		return "no project is open"
	var ready := {}
	var fields: Dictionary = EventRegistry.ACTIONS["sound"]["fields"]
	for field: String in fields:
		var error := _prepare(fields[field], field, path if field == "file" else volume, ready)
		if error != "":
			return error
	var stream := SoundFiles.stream(ready["file"])
	if stream == null:
		return "file '%s' %s" % [path, SoundFiles.NOT_READABLE]
	_sounds.append([stream, ready["volume"]])
	return ""


## Everybody hears the signal in the next frame. `depth` counts events that started one another.
## `data` is for scripts: null, a number, a text, a bool, or lists and dictionaries of them.
func send(name: String, depth := 0, data: Variant = null) -> void:
	_signals.append([name, depth, data])


## [[name, depth, data], ...]
func take_signals() -> Array:
	var result := _signals
	_signals = []
	return result


## The type of an object that scripts and events can use, or an empty text.
func object_type(scene: String, id: String) -> String:
	return _find_object(scene, id).get("type", "")


## The value that works now, `key` is like in `_values`; null when there is no such thing.
func value(key: Array) -> Variant:
	if _values.has(key):
		return _values[key][-1][1]
	if key[0] == "object":
		var values: Dictionary = _driven.get(key[1], {}).get(key[2], {})
		if values.has(key[3]):
			return values[key[3]]
	return _saved_value(base, key)


func has_values() -> bool:
	return not _values.is_empty()


## Takes away one value of the source, `key` is like in `_values`.
func clear_value(source: String, key: Array) -> void:
	var stack: Array = _values.get(key, [])
	var left := stack.filter(func(item: Array) -> bool: return item[0] != source)
	if left.size() < stack.size():
		_replace(key, left)


## Takes away everything that the source has set, or only what belongs to scenes.
func clear_source(source: String, with_nodes := true) -> void:
	for key: Array in _values.keys():
		if not with_nodes and _is_of_node(key):
			continue
		var stack: Array = _values[key]
		var left := stack.filter(func(item: Array) -> bool: return item[0] != source)
		if left.size() < stack.size():
			_replace(key, left)


## Back to the saved project.
func reset() -> void:
	for key: Array in _values.keys():
		_replace(key, [])
	_plays.clear()
	_sounds.clear()


## Another project is open, or none.
func clear() -> void:
	reset()
	set_driven({})
	for scene: String in _dirty_scenes:
		_stage.set_temporary(scene, {})
	_dirty_scenes.clear()
	_driven = {}
	_is_graph_dirty = false
	_fresh.clear()
	_signals.clear()
	_is_silence_told = false
	base = null
	_effective = null


## The project was edited. What the user has changed is not temporary any more.
func rebase(project: Project) -> void:
	for key: Array in _values.keys():
		var after: Variant = _saved_value(project, key)
		var before: Variant = _saved_value(base, key)
		if after == null or typeof(before) != typeof(after) or before != after:
			_replace(key, [])
	base = project
	_effective = null


## The project with the temporary values of nodes. Those of scenes are in `SceneStage`.
func effective() -> Project:
	if _effective != null:
		return _effective
	_effective = base
	if base == null or not _values.keys().any(_is_of_node):
		return base
	var changes := {}
	for key: Array in _values:
		if _is_of_node(key):
			changes.get_or_add(key[1], {})[key[2] if key[0] == "node" else ""] = _values[key][-1][1]
	_effective = base.changed(changes)
	return _effective


## Ids of the scenes in the picture, each one once.
func shown_scenes() -> PackedStringArray:
	var project := effective()
	var result: PackedStringArray = []
	if project == null:
		return result
	var used := project.used_nodes()
	for node: Project.GraphNodeData in project.nodes.values():
		if node.type == "SceneRender" and not node.muted and used.has(node.id):
			if node.params["scene"] not in result:
				result.append(node.params["scene"])
	return result


## The node that `show_scene` changes, or an empty text. Nodes that keep to one camera are views of a
## certain scene, for example in a corner, so the others go first.
func scene_node() -> String:
	var project := effective()
	if project == null:
		return ""
	for with_views: bool in [false, true]:
		var used := project.used_nodes(with_views)
		var with_camera := ""
		for node: Project.GraphNodeData in project.nodes.values():
			if node.type == "SceneRender" and not node.muted and used.has(node.id):
				if node.params["camera"] == "":
					return node.id
				if with_camera == "":
					with_camera = node.id
		if with_camera != "":
			return with_camera
	return ""


## Shows everything that changed. `show` gives a project to the picture and returns an error text.
## Returns the errors; what caused them is taken back.
func flush(show: Callable) -> PackedStringArray:
	var errors: PackedStringArray = []
	for scene: String in _dirty_scenes.keys():
		var error := _stage.set_temporary(scene, _values_of(scene))
		if error != "":
			errors.append(error)
			_forget_fresh(func(key: Array) -> bool: return not _is_of_node(key) and key[1] == scene)
			_stage.set_temporary(scene, _values_of(scene))
	_dirty_scenes.clear()
	if _is_graph_dirty and base != null:
		var error: String = show.call(effective())
		if error != "":
			errors.append(error)
			_forget_fresh(_is_of_node)
			error = show.call(effective())
			if error != "":
				for key: Array in _values.keys().filter(_is_of_node):
					_replace(key, [])
				show.call(effective())
		_is_graph_dirty = false
	_fresh.clear()
	var plays := _plays
	_plays = []
	for item: Array in plays:
		var error := _stage.play_once(item[0], item[1], item[2])
		if error != "":
			errors.append(error)
	var sounds := _sounds
	_sounds = []
	for item: Array in sounds:
		var error := note_sound(sound_out.is_valid() and sound_out.call(item[0], item[1]))
		if error != "":
			errors.append(error)
	return errors


## Something was played. Returns `NOT_HEARD` for the first sound that nobody hears, or an empty string.
func note_sound(is_heard: bool) -> String:
	var is_news := not is_heard and not _is_silence_told
	_is_silence_told = not is_heard
	return NOT_HEARD if is_news else ""


static func _is_of_node(key: Array) -> bool:
	return key[0] in ["node", "muted"]


func _put(key: Array, source: String, new_value: Variant) -> void:
	var stack: Array = _values.get(key, [])
	if not stack.is_empty() and stack[-1][0] == source:
		if typeof(stack[-1][1]) == typeof(new_value) and stack[-1][1] == new_value:
			return
	var next := stack.filter(func(item: Array) -> bool: return item[0] != source)
	next.append([source, new_value])
	_replace(key, next)


func _replace(key: Array, stack: Array) -> void:
	if stack.is_empty():
		_values.erase(key)
	else:
		_values[key] = stack
	_fresh[key] = true
	if _is_of_node(key):
		_is_graph_dirty = true
		_effective = null
	else:
		_dirty_scenes[key[1]] = true


func _forget_fresh(is_wanted: Callable) -> void:
	for key: Array in _fresh.keys():
		if is_wanted.call(key):
			_values.erase(key)
	_effective = null


func _values_of(scene: String) -> Dictionary:
	var result := {}
	for id: String in _driven.get(scene, {}):
		result[id] = _driven[scene][id].duplicate()
	for key: Array in _values:
		if key[0] == "object" and key[1] == scene:
			result.get_or_add(key[2], {})[key[3]] = _values[key][-1][1]
		elif key[0] == "scene" and key[1] == scene:
			result.get_or_add("", {})[key[2]] = _values[key][-1][1]
	return result


## Checks a value and puts it into `target`, with a path that can be opened.
func _prepare(spec: Dictionary, field: String, new_value: Variant, target: Dictionary) -> String:
	var error := ParamSpec.check(spec, new_value)
	if error != "":
		return "'%s' %s" % [field, error]
	if spec["kind"] in Assets.FILE_KINDS and new_value != "":
		new_value = Assets.resolve(new_value, base.path.get_base_dir())
		if not Assets.exists(new_value):
			return "file '%s' was not found" % new_value
		if spec["kind"] == "avatar" and AvatarLoader.check(new_value) != "":
			return "file '%s' %s" % [new_value, AvatarLoader.check(new_value)]
		if spec["kind"] == "pose" and AvatarMotion.check(new_value) != "":
			return "file '%s' %s" % [new_value, AvatarMotion.check(new_value)]
	target[field] = new_value
	return ""


## Whether the node can show the scene together with the other nodes.
func _check_shown(id: String, scene: String) -> String:
	if not base.scenes.has(scene):
		return "there is no working scene '%s'" % scene
	var project := effective().changed({id: {"scene": scene}})
	if Project.scene_conflicts(project.nodes, project.scenes).has(scene):
		return Project.CONFLICT % scene
	for node: Project.GraphNodeData in project.nodes.values():
		if node.type != "SceneRender" or node.muted:
			continue
		if node.id == id and not node.inputs.has("mask"):
			for object: Dictionary in base.scenes[scene]["objects"]:
				if object["type"] == "webcam":
					return "scene '%s' shows the person, connect a Person mask first" % scene
	return ""


func _find_object(scene: String, id: String) -> Dictionary:
	if base != null and base.scenes.has(scene):
		for object: Dictionary in base.scenes[scene]["objects"]:
			if object["id"] == id:
				return object
	return {}


static func _saved_value(project: Project, key: Array) -> Variant:
	if project == null:
		return null
	if _is_of_node(key):
		var node: Project.GraphNodeData = project.nodes.get(key[1])
		if node == null:
			return null
		return node.muted if key[0] == "muted" else node.params.get(key[2])
	var scene: Dictionary = project.scenes.get(key[1], {})
	if key[0] == "scene":
		return scene.get(key[2])
	for object: Dictionary in scene.get("objects", []):
		if object["id"] == key[2]:
			if SceneRegistry.is_bone(object["type"], key[3]):
				return SceneRegistry.BONE_TURN["default"]
			return object.get(key[3])
	return null
