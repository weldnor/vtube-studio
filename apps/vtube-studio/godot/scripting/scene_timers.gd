class_name SceneTimers
extends RefCounted
## Clocks of the "timer" objects. They go only while their scenes are on the air and are kept apart
## from the project: `ScriptHost` sends their signals. Times are in seconds.

const TYPE := "timer"
const SIGNAL := "timeout"


class Clock:
	var left := 0.0
	var is_running := false
	## The time is over, and nobody was told yet.
	var is_due := false
	var has_autostart := false


var _commands: Commands
var _timers: Dictionary = {}  # scene id -> [[object id, autostart], ...]
var _clocks: Dictionary = {}  # [scene, object] -> Clock, only on the air


func _init(commands: Commands) -> void:
	_commands = commands


## Clocks that stay in the project go on.
func set_project(project: Project) -> void:
	_timers.clear()
	var known := {}
	for scene: String in project.scenes:
		for object: Dictionary in project.scenes[scene]["objects"]:
			if object["type"] != TYPE:
				continue
			_timers.get_or_add(scene, []).append([object["id"], object["autostart"]])
			var key := [scene, object["id"]]
			known[key] = true
			var clock: Clock = _clocks.get(key)
			if clock == null:
				continue
			if object["autostart"] and not clock.has_autostart:
				start(scene, object["id"])  # the user has just switched it on
			clock.has_autostart = object["autostart"]
	for key: Array in _clocks.keys():
		if not known.has(key):
			_clocks.erase(key)


func clear() -> void:
	_timers.clear()
	stop_all()


## All of them begin again with the next `follow`.
func stop_all() -> void:
	_clocks.clear()


## Gives clocks to the timers of these scenes and takes them from all others.
func follow(shown: PackedStringArray) -> void:
	for key: Array in _clocks.keys():
		if key[0] not in shown:
			_clocks.erase(key)
	for scene in shown:
		for item: Array in _timers.get(scene, []):
			if _clocks.has([scene, item[0]]):
				continue
			var clock := Clock.new()
			clock.has_autostart = item[1]
			_clocks[[scene, item[0]]] = clock
			if item[1]:
				start(scene, item[0])


## At most one timeout in a frame: a period shorter than a frame does not pile up.
func advance(step: float) -> void:
	for key: Array in _clocks:
		var clock: Clock = _clocks[key]
		if not clock.is_running:
			continue
		clock.left -= step
		if clock.left > 0.0:
			continue
		clock.is_due = true
		if _value(key, "one_shot"):
			clock.is_running = false
			clock.left = 0.0
		else:
			clock.left = maxf(clock.left + _value(key, "wait_time"), 0.0)


## [[scene, object], ...] whose time is over.
func due() -> Array:
	return _clocks.keys().filter(func(key: Array) -> bool: return _clocks[key].is_due)


## Whether the timer still has to tell about its timeout: another one could stop it before.
func take_due(key: Array) -> bool:
	var clock: Clock = _clocks.get(key)
	if clock == null or not clock.is_due:
		return false
	clock.is_due = false
	return true


## Also from the beginning when it goes already.
func start(scene: String, object: String) -> void:
	var clock: Clock = _clocks.get([scene, object])
	if clock == null:
		return
	clock.left = _value([scene, object], "wait_time")
	clock.is_running = true
	clock.is_due = false


func stop(scene: String, object: String) -> void:
	var clock: Clock = _clocks.get([scene, object])
	if clock != null:
		clock.left = 0.0
		clock.is_running = false
		clock.is_due = false


func is_stopped(scene: String, object: String) -> bool:
	var clock: Clock = _clocks.get([scene, object])
	return clock == null or not clock.is_running


func time_left(scene: String, object: String) -> float:
	var clock: Clock = _clocks.get([scene, object])
	return clock.left if clock != null else 0.0


## With the changes of scripts and events.
func _value(key: Array, field: String) -> Variant:
	return _commands.value(["object", key[0], key[1], field])
