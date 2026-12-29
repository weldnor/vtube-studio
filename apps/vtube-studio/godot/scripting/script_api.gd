class_name ScriptApi
extends RefCounted
## What one script can see and change. `ScriptRunner` calls it from Lua. A function that fails returns
## null and leaves the reason in `why`: only Lua knows the line of the mistake.
##
## A target is "object", "scene", "node", "head" or "tracking", and the id of an object or a node.

const HEAD_FIELDS: Dictionary = {
	"visible": "bool", "position": "vector3", "rotation": "vector3",
}
const FROM_TRACKER := "'%s' of the head comes from the tracker and cannot be changed"
const CHANNEL_FROM_TRACKER := "'%s' comes from the tracker and cannot be changed"
const MAX_DATA_DEPTH := 8

## The scene of the script and its object, which is empty for a script of the scene.
var scene := ""
var object := ""
## Name of the script in `Commands`.
var source := ""
## How many events and scripts have started one another before this call, see `Commands.send`.
var depth := 0
## Gets (text, line) from `print`.
var on_print: Callable
## Gets (object, function, arguments) and returns [result], or an empty list when the script of the
## object has no such function.
var on_call: Callable
## Gets (object, function) and returns whether `on_call` would find it.
var on_find: Callable
## Gets (object, signal, arguments).
var on_emit: Callable
var sounds: SceneSounds

var _commands: Commands
var _stage: SceneStage
var _timers: SceneTimers
var _tracking: Tracking
var _why := ""
var _vector: Array = []  # of the last `read`


func _init(
	commands: Commands, stage: SceneStage, timers: SceneTimers, tracking: Tracking, scene_id: String,
	object_id: String
) -> void:
	_commands = commands
	_stage = stage
	_timers = timers
	_tracking = tracking
	scene = scene_id
	object = object_id
	source = "script:%s:%s" % [scene, object]


func why() -> String:
	return _why


## The kind of the field, see `ParamSpec`.
func kind(target: String, id: String, field: String) -> Variant:
	match target:
		"tracking":
			if field in Tracking.PLACES and field != "head":
				return _fail("tracking has only numbers, for example tracking.%s_x" % field)
			if field in Tracking.PLACES:
				return _fail("tracking has only numbers, use %s.position" % field)
			var why_not := Tracking.why_not(field)
			return "float" if why_not == "" else _fail(why_not)
		"head":
			if HEAD_FIELDS.has(field):
				return HEAD_FIELDS[field]
			return _fail("the head has no field '%s'" % field)
		"scene":
			if field == "id":
				return "text"
			if SceneRegistry.SCENE_FIELDS.has(field):
				return SceneRegistry.SCENE_FIELDS[field]["kind"]
			return _fail("the scene has no field '%s'" % field)
		"node":
			var node: Project.GraphNodeData = _commands.base.nodes.get(id)
			if node == null:
				return _fail("there is no working node '%s'" % id)
			if field == "enabled":
				return "bool"
			var specs: Dictionary = NodeRegistry.TYPES[node.type]["params"]
			if specs.has(field):
				return specs[field]["kind"]
			return _fail("node '%s' has no parameter '%s'" % [id, field])
	var type: Variant = _commands.object_type(scene, id)
	if type == "":
		return _fail("there is no object '%s' in scene '%s'" % [id, scene])
	if field in ["id", "type"]:
		return "text"
	if type == "head" and field in ["position", "rotation"]:
		return "vector3"
	if type == SceneTimers.TYPE and field == "time_left":
		return "float"
	if field.begins_with(SceneRegistry.BONE):
		if SceneRegistry.is_bone(type, field):
			return SceneRegistry.BONE_TURN["kind"]
		var name := field.trim_prefix(SceneRegistry.BONE)
		return _fail("there is no bone '%s', for example: Head, Spine, LeftUpperArm, RightHand" % name)
	var fields := SceneRegistry.fields(type)
	if fields.has(field) and field != "links":
		return fields[field]["kind"]
	return _fail("object '%s' has no field '%s'" % [id, field])


## The value that works now. Of a list it is the first number, `part` gives the others.
func read(target: String, id: String, field: String) -> Variant:
	var value: Variant = _read(target, id, field)
	if value is Array:
		_vector = value
		return value[0]
	if value == null:
		return _fail("there is no '%s' of '%s' any more" % [field, id])
	if value is float and is_equal_approx(value, roundf(value)) and kind(target, id, field) == "int":
		return int(value)
	return value


func part(index: int) -> Variant:
	return _vector[index - 1]


## Null takes the change of this script away.
func write(target: String, id: String, field: String, value: Variant) -> Variant:
	if target == "tracking":
		return _fail(CHANNEL_FROM_TRACKER % field)
	if target == "head" or target == "object" and field in ["position", "rotation"] and (
		_commands.object_type(scene, id) == "head"
	):
		return _fail(FROM_TRACKER % field)
	if value == null:
		_commands.clear_value(source, _key(target, id, field))
		return true
	if value is int:
		value = float(value)  # as in a project file
	var error := ""
	match target:
		"scene":
			error = _commands.set_scene(source, scene, {field: value})
		"node" when field == "enabled":
			if value is bool:
				error = _commands.set_muted(source, id, not value)
			else:
				error = "node '%s': 'enabled' must be true or false" % id
		"node":
			error = _commands.set_node(source, id, {field: value})
		_:
			error = _commands.set_object(source, scene, id, {field: value})
	return true if error == "" else _fail(error)


func write_vector(
	target: String, id: String, field: String, x: Variant, y: Variant, z: Variant
) -> Variant:
	var list: Array = [x, y]
	if kind(target, id, field) == "vector3":
		list.append(z)
	return write(target, id, field, ProjectModel.to_floats(list))


## Changes one number of a list. The others stay as they are now.
func write_part(target: String, id: String, field: String, index: int, value: Variant) -> Variant:
	var current: Variant = _read(target, id, field)
	if not current is Array:
		return _fail("there is no '%s' of '%s' any more" % [field, id])
	var list: Array = current.duplicate()
	list[index - 1] = float(value) if value is int else value
	return write(target, id, field, list)


func has_object(id: String) -> Variant:
	if _commands.object_type(scene, id) == "":
		return _fail("there is no object '%s' in scene '%s'" % [id, scene])
	return true


func has_node(id: String) -> Variant:
	if not _commands.base.nodes.has(id):
		return _fail("there is no working node '%s'" % id)
	return true


func is_timer(id: String) -> bool:
	return _commands.object_type(scene, id) == SceneTimers.TYPE


func is_avatar(id: String) -> bool:
	return _commands.object_type(scene, id) == "avatar"


## Plays a pose or an animation of the project, or a built-in one, once.
func play_pose(id: String, path: String) -> Variant:
	if not path.begins_with(Assets.BUILTIN) and not _is_below(path, _commands.base.path.get_base_dir()):
		return _fail("cannot play '%s': the file must be in the folder of the project" % path)
	var error := _commands.play_pose(scene, id, path)
	return true if error == "" else _fail(error)


func stop_pose(id: String) -> void:
	_commands.stop_pose(scene, id)


## `seconds` becomes the wait time of the timer, null leaves it as it is.
func start_timer(id: String, seconds: Variant) -> Variant:
	if seconds != null and write("object", id, "wait_time", seconds) == null:
		return null
	_timers.start(scene, id)
	return true


func stop_timer(id: String) -> void:
	_timers.stop(scene, id)


func is_timer_stopped(id: String) -> bool:
	return _timers.is_stopped(scene, id)


func is_sound(id: String) -> bool:
	return _commands.object_type(scene, id) == SceneSounds.TYPE


func play_object(id: String) -> Variant:
	var error := sounds.play(scene, id)
	return true if error == "" else _fail(error)


func stop_object(id: String) -> void:
	sounds.stop(scene, id)


func is_object_playing(id: String) -> bool:
	return sounds.is_playing(scene, id)


func has_function(id: String, function: String) -> bool:
	return on_find.call(id, function)


func show_scene(id: String) -> Variant:
	var error := _commands.show_scene(source, id)
	return true if error == "" else _fail(error)


func show_camera(id: String) -> Variant:
	var error := _commands.show_camera(source, scene, id)
	return true if error == "" else _fail(error)


## Scripts have no access to files, so they can only name those of the project.
func play_sound(path: String, volume: float) -> Variant:
	var folder := _commands.base.path.get_base_dir()
	if path.begins_with(Assets.BUILTIN) or not _is_below(path, folder):
		return _fail("cannot play '%s': the file must be in the folder of the project" % path)
	var error := _commands.play_sound(path, volume)
	return true if error == "" else _fail(error)


func send(name: String, data: Variant) -> Variant:
	var plain: Variant = to_plain(data)
	if _why != "":
		return null
	_commands.send(name, depth + 1, plain)
	return true


func write_log(text: String, line: int) -> void:
	on_print.call(text, line)


func _read(target: String, id: String, field: String) -> Variant:
	match target:
		"tracking":
			return _tracking.number(field)
		"head":
			return _read_head("", field)
		"scene":
			return scene if field == "id" else _commands.value(["scene", scene, field])
		"node":
			if field == "enabled":
				var is_muted: Variant = _commands.value(["muted", id])
				return not is_muted if is_muted != null else null
			return _commands.value(["node", id, field])
	if field == "id":
		return id
	var type := _commands.object_type(scene, id)
	if type == "head" and field in ["position", "rotation"]:
		return _read_head(id, field)
	if type == SceneTimers.TYPE and field == "time_left":
		return _timers.time_left(scene, id)
	return type if field == "type" else _commands.value(["object", scene, id, field])


func _read_head(id: String, field: String) -> Variant:
	var runtime: SceneRuntime = _stage.runtimes.get(scene)
	if runtime == null:  # the scene is just coming
		return false if field == "visible" else [0.0, 0.0, 0.0]
	if field == "visible":
		return runtime.is_head_seen()
	return SceneMath.to_fields(runtime.head_place(id), false)[field]


func _key(target: String, id: String, field: String) -> Array:
	match target:
		"scene":
			return ["scene", scene, field]
		"node":
			return ["muted", id] if field == "enabled" else ["node", id, field]
	return ["object", scene, id, field]


## A copy for another script. `why` is not empty when it cannot be made.
func to_plain(value: Variant) -> Variant:
	_why = ""
	return _to_plain(value, 0)


## The reason of a failure that happened outside, for `why`.
func fail(text: String) -> void:
	_why = text


## Every script has a Lua of its own, so tables go to others as lists and dictionaries.
func _to_plain(value: Variant, level: int) -> Variant:
	if value == null or value is bool or value is int or value is float or value is String:
		return value
	if not value is Object or not value.is_class("LuaTable"):
		_why = "only numbers, texts, true, false and tables of them can be sent"
		return null
	if level >= MAX_DATA_DEPTH:
		_why = "the table is too deep to be sent"
		return null
	var result := {}
	var items: Dictionary = value.to_dictionary()
	for key: Variant in items:
		result[_to_plain(key, level + 1)] = _to_plain(items[key], level + 1)
	return result


static func _is_below(path: String, folder: String) -> bool:
	return Assets.resolve(path, folder).simplify_path().begins_with(folder.simplify_path() + "/")


func _fail(text: String) -> Variant:
	_why = text
	return null
