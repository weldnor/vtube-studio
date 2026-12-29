class_name ScriptHost
extends RefCounted
## Runs the scripts of the scenes that are on the air. A script belongs to a scene or to one of its
## objects, and changes the project only through `Commands`. Everything happens in `tick`, once before
## a frame. Times are in seconds.

## Something appeared in `entries`, or was taken out.
signal log_changed
signal entry_added(entry: Entry)
## A script stopped or works again, or the mistake of a file is another one.
signal state_changed

const MAX_ENTRIES := 200
## After a longer pause scripts go on as if it was this long.
const MAX_STEP_S := 1.0
## Scripts that call one another in a circle are stopped here.
const MAX_CALLS := 16


class Entry:
	var time := ""
	var path := ""
	## 0 when it is not known.
	var line := 0
	var text := ""
	var is_error := false
	## The owner of the script, `object` is empty for the scene itself. Both are empty when the text
	## of the file is wrong.
	var scene := ""
	var object := ""

	func place() -> String:
		return path.get_file() + (":%d" % line if line > 0 else "")


var files := ScriptFiles.new()
## What scripts printed and their mistakes, the oldest first.
var entries: Array[Entry] = []

## The "sound" objects, the same for all who use them.
var sounds: SceneSounds

var _commands: Commands
var _stage: SceneStage
var _tracking: Tracking
## Scene id -> [[object id, path], ...] in the order of `update`. The scene has an empty object id.
var _scripts: Dictionary = {}
var _start_order: Dictionary = {}  # the same items: children before their parents
var _runners: Dictionary = {}  # [scene, object] -> ScriptRunner, only on the air
var _checked: Dictionary = {}  # path -> {"text", "is_good"}, the last text that was looked at
var _good: Dictionary = {}  # path -> the last text without mistakes of syntax
var _errors: Dictionary = {}  # path -> Entry, what the editor marks
var _keys: PackedStringArray = []
var _timers: SceneTimers
var _calls := 0  # of scripts by scripts, that go on now
var _ticked_at := -1.0
var _is_missing_told := false


## Without the arguments only the files and the log work.
func _init(
	commands: Commands = null, stage: SceneStage = null, tracking: Tracking = null
) -> void:
	_commands = commands
	_stage = stage
	_tracking = tracking
	_timers = SceneTimers.new(commands)
	sounds = SceneSounds.new(commands)
	files.changed.connect(_on_file_changed)


## Scripts that did not change go on.
func set_project(project: Project) -> void:
	_scripts.clear()
	_start_order.clear()
	for scene: String in project.scenes:
		var data: Dictionary = project.scenes[scene]
		var update: Array = []
		var start: Array = []
		if data["script"] != "":
			update.append(["", data["script"]])
		_collect("", data["objects"], update, start)
		if data["script"] != "":
			start.append(["", data["script"]])
		if not update.is_empty():
			_scripts[scene] = update
			_start_order[scene] = start
	_timers.set_project(project)
	for key: Array in _runners.keys():
		if [key[1], _runners[key].path] not in _scripts.get(key[0], []):
			_drop(key)


## Another project is open, or none.
func clear() -> void:
	_scripts.clear()
	_start_order.clear()
	_timers.clear()
	_runners.clear()
	_checked.clear()
	_good.clear()
	_errors.clear()
	_keys.clear()
	files.clear()
	_ticked_at = -1.0
	_is_missing_told = false
	clear_log()
	state_changed.emit()


## All scripts and timers begin again, also those that were stopped.
func reset() -> void:
	_timers.stop_all()
	for key: Array in _runners.keys():
		_drop(key)
	for path: String in _errors.keys():
		if _errors[path].scene != "":  # a wrong text stays wrong
			_errors.erase(path)
	state_changed.emit()


func clear_log() -> void:
	entries.clear()
	log_changed.emit()


## A key of the window, see `KeyNames`.
func press_key(key: String) -> void:
	if not _runners.is_empty():
		_keys.append(key)


## Whether the script of the object, or of the scene itself, does not work because of a mistake.
func is_stopped(scene: String, object: String) -> bool:
	var runner: ScriptRunner = _runners.get([scene, object])
	return runner != null and runner.is_stopped


## The mistake in the file that is not corrected yet, or null.
func error_of(path: String) -> Entry:
	return _errors.get(path)


## Whether a script on the air may ask for channels. Their names are known only when it works.
func reads_tracking() -> bool:
	return _has_words(["tracking"])


## The same for the channels of the hands.
func reads_hands() -> bool:
	return _has_words(["tracking", "hand_"])


## The same for the microphone. Only the whole name counts: it must not open by chance.
func reads_voice() -> bool:
	return _has_words(["tracking.voice"]) or _has_words(["tracking.talk"])


## Whether one script on the air has all these words.
func _has_words(words: Array[String]) -> bool:
	for scene in _commands.shown_scenes():
		for item: Array in _scripts.get(scene, []):
			var text: Variant = files.read(item[1])
			if text is String and words.all(func(word: String) -> bool: return word in text):
				return true
	return false


## `signals` come from `Commands.take_signals`.
func tick(now: float, signals: Array) -> void:
	var step := clampf(now - _ticked_at, 0.0, MAX_STEP_S) if _ticked_at >= 0.0 else 0.0
	_ticked_at = now
	var keys := _keys
	_keys = []
	if _scripts.is_empty() and _runners.is_empty():
		_timers.stop_all()  # nobody would hear them
		return
	_timers.advance(step)  # first: a timer that starts in this frame has all its time
	_follow_scenes()
	var running := _running()
	for key in keys:
		_call_all(running, "on_key", [key])
	for item: Array in signals:
		_call_all(running, "on_event", [item[0], item[2]], item[1])
	for timer: Array in _timers.due():
		if _timers.take_due(timer):
			_emit(timer[0], timer[1], SceneTimers.SIGNAL, [], 0)
	for key: Array in sounds.finished:
		_emit(key[0], key[1], SceneSounds.SIGNAL, [], 0)
	_call_all(running, "update", [step])
	_follow_scenes()  # a scene that has just been shown starts before its first frame


## Adds the scripts of the objects inside of `parent`.
static func _collect(parent: String, objects: Array, update: Array, start: Array) -> void:
	for object: Dictionary in objects:
		if object["parent"] != parent:
			continue
		var item := [object["id"], object["script"]]
		if item[1] != "":
			update.append(item)
		_collect(object["id"], objects, update, start)
		if item[1] != "":
			start.append(item)


## Starts and drops scripts, so that they work only while their scenes are on the air.
func _follow_scenes() -> void:
	var shown := _commands.shown_scenes()
	for key: Array in _runners.keys():
		if key[0] not in shown:
			_drop(key, false)
	_timers.follow(shown)
	sounds.follow()  # first, so that `start` can stop them
	for scene in shown:
		# All of them are loaded first, so that `start` can call the functions of the others.
		var fresh: Array[ScriptRunner] = []
		for item: Array in _start_order.get(scene, []):
			if not _runners.has([scene, item[0]]):
				fresh.append(_load(scene, item[0], item[1]))
		_call_all(fresh, "start", [])


func _running() -> Array[ScriptRunner]:
	var result: Array[ScriptRunner] = []
	for scene in _commands.shown_scenes():
		for item: Array in _scripts.get(scene, []):
			if _runners.has([scene, item[0]]):
				result.append(_runners[[scene, item[0]]])
	return result


func _call_all(
	runners: Array[ScriptRunner], function: String, arguments: Array, depth := 0
) -> void:
	for runner in runners:
		_call(runner, function, arguments, depth)


func _call(runner: ScriptRunner, function: String, arguments: Array, depth := 0) -> void:
	runner.api.depth = depth
	_report(runner, runner.call_function(function, arguments))


## Tells the scripts that are connected to the signal. Returns `excused_us` of all of them.
func _emit(scene: String, object: String, name: String, arguments: Array, depth: int) -> int:
	var excused_us := 0
	for key: Array in _runners.keys():
		var runner: ScriptRunner = _runners[key]
		if key[0] != scene or not runner.hears(object, name):
			continue
		runner.api.depth = depth
		var problem := runner.hear(object, name, arguments)
		excused_us += runner.excused_us
		_report(runner, problem)
	return excused_us


## A script emits a signal of any object in its scene. For the answer see `ScriptRunner._reach_out`.
func _on_emit(arguments: Array, object: String, name: String, scene: String, caller: String) -> Array:
	if _calls >= MAX_CALLS:
		return ["the scripts call one another in a circle, stopped at '%s'" % name, 0, null]
	_calls += 1
	var excused_us := _emit(scene, object, name, arguments, _depth_of(scene, caller))
	_calls -= 1
	return ["", excused_us, null]


## As in Godot, a mistake inside of the function stops its own script, and the caller gets nothing.
func _on_call(
	arguments: Array, object: String, function: String, scene: String, caller: String
) -> Array:
	if _calls >= MAX_CALLS:
		return ["the scripts call one another in a circle, stopped at %s()" % function, 0, null]
	var runner: ScriptRunner = _runners.get([scene, object])
	if runner == null or runner.is_stopped:
		return ["", 0, null]
	_calls += 1
	runner.api.depth = _depth_of(scene, caller)
	var problem := runner.call_own_function(function, arguments)
	var answer := ["", runner.excused_us, runner.result]
	_calls -= 1
	_report(runner, problem)
	return answer


## Nobody knows the functions of a stopped script, so its callers go on.
func _on_find(object: String, function: String, scene: String) -> bool:
	var runner: ScriptRunner = _runners.get([scene, object])
	return runner != null and (runner.is_stopped or runner.has_own_function(function))


func _depth_of(scene: String, object: String) -> int:
	return _runners[[scene, object]].api.depth


func _load(scene: String, object: String, path: String) -> ScriptRunner:
	var api := ScriptApi.new(_commands, _stage, _timers, _tracking, scene, object)
	api.sounds = sounds
	var runner := ScriptRunner.new(api, path)
	_runners[[scene, object]] = runner
	var old: Entry = _errors.get(path)
	if old != null and old.scene == scene and old.object == object:
		_errors.erase(path)
		state_changed.emit()
	api.on_print = _on_print.bind(scene, object, path)
	api.on_call = _on_call.bind(scene, object)
	api.on_find = _on_find.bind(scene)
	api.on_emit = _on_emit.bind(scene, object)
	if not ScriptRunner.is_available():
		runner.is_stopped = true
		if not _is_missing_told:
			_is_missing_told = true
			_fail(path, 0, "scripts do not work on this computer: the Lua extension is not loaded")
		return runner
	if not _look_at(path) and not _good.has(path):
		runner.is_stopped = true
		state_changed.emit()
		return runner
	_report(runner, runner.run(_good[path]))
	return runner


## Takes back what the script changed. Nodes keep it when only the scene is hidden.
func _drop(key: Array, with_nodes := true) -> void:
	_commands.clear_source(_runners[key].api.source, with_nodes)
	_runners.erase(key)


## Checks the file if it is new, and tells about a mistake once. Returns whether the text is good.
func _look_at(path: String) -> bool:
	var text: Variant = files.read(path)
	var known: Dictionary = _checked.get(path, {})
	if not known.is_empty() and is_same(typeof(known["text"]), typeof(text)) and known["text"] == text:
		return known["is_good"]
	var problem: ScriptRunner.Problem = null
	if text == null:
		problem = ScriptRunner.Problem.new()
		problem.text = "the file was not found"
	elif ScriptRunner.is_available():
		problem = ScriptRunner.check(text)
	_checked[path] = {"text": text, "is_good": problem == null}
	_errors.erase(path)
	if problem == null:
		_good[path] = text
	else:
		_fail(path, problem.line, problem.text)
	state_changed.emit()
	return problem == null


## With a mistake in the new text the old one goes on.
func _on_file_changed(path: String) -> void:
	if not _look_at(path):
		return
	for key: Array in _runners.keys():
		if _runners[key].path == path:
			_drop(key)


func _report(runner: ScriptRunner, problem: ScriptRunner.Problem) -> void:
	if problem == null:
		return
	_fail(runner.path, problem.line, problem.text, runner.api.scene, runner.api.object)
	state_changed.emit()


func _fail(path: String, line: int, text: String, scene := "", object := "") -> void:
	var entry := _add(path, line, text, scene, object, true)
	_errors[path] = entry
	printerr("scripts: %s: %s" % [entry.place(), text])


func _on_print(text: String, line: int, scene: String, object: String, path: String) -> void:
	_add(path, line, text, scene, object)


func _add(
	path: String, line: int, text: String, scene: String, object: String, is_error := false
) -> Entry:
	var entry := Entry.new()
	entry.time = Time.get_time_string_from_system()
	entry.path = path
	entry.line = line
	entry.text = text
	entry.scene = scene
	entry.object = object
	entry.is_error = is_error
	entries.append(entry)
	if entries.size() > MAX_ENTRIES:
		entries.pop_front()
	log_changed.emit()
	entry_added.emit(entry)
	return entry
