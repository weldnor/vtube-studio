class_name SceneStage
extends Node
## The running scenes of a project. They stay while the passes that show them are replaced.

## Scene id -> SceneRuntime, only scenes that have been shown.
var runtimes: Dictionary = {}
## What the characters follow, or null.
var tracking: Tracking

var _prepared: Dictionary = {}  # scene id -> true, see `prepare`
var _temporary: Dictionary = {}  # scene id -> values, see `SceneRuntime.set_temporary`


## Returns an error text, or an empty string when `runtimes` has the scene in this state.
func open(scene: Dictionary) -> String:
	var runtime: SceneRuntime = runtimes.get(scene["id"])
	if runtime != null:
		return runtime.apply(scene)
	runtime = SceneRuntime.new()
	runtime.tracking = tracking
	add_child(runtime)
	runtime.set_temporary(_temporary.get(scene["id"], {}))
	var error := runtime.apply(scene)
	if error != "":
		runtime.free()
		return error
	runtimes[scene["id"]] = runtime
	return ""


## A new frame begins.
func start_frame() -> void:
	_prepared.clear()


## Brings the scene up to now, once in a frame: several nodes may show it.
func prepare(scene: String) -> void:
	if not _prepared.has(scene):
		_prepared[scene] = true
		runtimes[scene].prepare()


## Frees the scenes that the project does not have any more.
func keep(ids: Array) -> void:
	for id: String in runtimes.keys():
		if id not in ids:
			runtimes[id].queue_free()
			runtimes.erase(id)


## See `SceneRuntime.reload`.
func reload(path: String) -> void:
	for runtime: SceneRuntime in runtimes.values():
		runtime.reload(path)


## See `SceneRuntime.load_errors`.
func load_errors() -> PackedStringArray:
	var result: PackedStringArray = []
	for runtime: SceneRuntime in runtimes.values():
		result.append_array(runtime.load_errors())
	return result


## Values over the scene, also for one that is shown later. Returns an error text and changes nothing
## when a file cannot be loaded.
func set_temporary(scene: String, values: Dictionary) -> String:
	if runtimes.has(scene):
		var error: String = runtimes[scene].set_temporary(values)
		if error != "":
			return error
	if values.is_empty():
		_temporary.erase(scene)
	else:
		_temporary[scene] = values
	return ""


## Plays a clip of a model once. Returns an error text, or an empty string.
func play_once(scene: String, object: String, clip: String) -> String:
	if not runtimes.has(scene) or not runtimes[scene].objects.has(object):
		return "scene '%s' has not been shown yet" % scene
	return runtimes[scene].objects[object].play_once(clip)


func set_pose(matrix: PackedFloat32Array, found: bool) -> void:
	for runtime: SceneRuntime in runtimes.values():
		runtime.set_pose(matrix, found)


func forget_pose() -> void:
	for runtime: SceneRuntime in runtimes.values():
		runtime.forget_pose()


func set_hand(side: String, matrix: PackedFloat32Array, found: bool) -> void:
	for runtime: SceneRuntime in runtimes.values():
		runtime.set_hand(side, matrix, found)


func forget_hands() -> void:
	for runtime: SceneRuntime in runtimes.values():
		runtime.forget_hands()
