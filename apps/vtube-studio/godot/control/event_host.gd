class_name EventHost
extends RefCounted
## Runs the events of a project: hears their causes and does their actions through `Commands`.
## Everything happens in `tick`, once before a frame. Times are in seconds.

## An event appeared in `recent`, or was taken out.
signal recent_changed
## The same as in `recent`. `event` is empty for what is not an event.
signal noted(event: String, title: String, text: String, is_error: bool)

## An expression must last this long above the level, and fall this much below it to end. A gesture
## has its own time in `hold`.
const EXPRESSION_S := 0.15
const HYSTERESIS := 0.1
const MAX_FIRES_PER_S := 20
const MAX_DEPTH := 20
const MAX_RECENT := 20
## "Test" of an event that lasts as long as its cause.
const TEST_HOLD_S := 2.0


class State:
	var event: Dictionary
	var source: String
	var is_active := false
	var ends_at := INF
	var next_at := INF  # of a timer
	var fires: Array[float] = []
	## Text why the event was turned off, see `MAX_FIRES_PER_S`.
	var stopped := ""
	# The cause goes on now, for expressions, gestures and the face.
	var is_on := false
	var above_since := INF
	var sounds: Array = []  # [scene, object] of the sounds that end with the event


## The last events that worked, the newest first: {"time", "event", "title", "text"}.
var recent: Array[Dictionary] = []

## The "sound" objects, the same for all who use them.
var sounds: SceneSounds

var _commands: Commands
var _tracking: Tracking
var _states: Dictionary = {}  # event id -> State, in the order of the project
var _now := 0.0
var _queue: Array[Callable] = []  # causes that came between the frames
var _keys := {}  # the combinations that are held
var _shown: PackedStringArray = []
var _scene_depths := {}  # scenes that events have just shown -> depth
var _face_seen_at := -INF
var _was_face_seen := false


func _init(commands: Commands, tracking: Tracking) -> void:
	_commands = commands
	_tracking = tracking
	sounds = SceneSounds.new(commands)


## Events that did not change go on.
func set_events(events: Array) -> void:
	var next := {}
	for event: Dictionary in events:
		var state: State = _states.get(event["id"])
		if state == null or state.event != event:
			if state != null:
				_end(state)
			state = State.new()
			state.event = event
			state.source = "event:" + event["id"]
		next[event["id"]] = state
	for id: String in _states:
		if not next.has(id):
			_end(_states[id])
	_states = next


func clear() -> void:
	set_events([])
	recent.clear()
	_queue.clear()
	_keys.clear()
	_shown = []
	_scene_depths.clear()
	_was_face_seen = false
	_face_seen_at = -INF
	recent_changed.emit()


## Combinations of the events that listen to the whole system.
func global_keys() -> PackedStringArray:
	var result: PackedStringArray = []
	for state: State in _states.values():
		var trigger: Dictionary = state.event["trigger"]
		if state.event["enabled"] and trigger["type"] == "key" and trigger["global"]:
			if trigger["key"] not in result and trigger["key"] != "":
				result.append(trigger["key"])
	return result


## Whether the combination starts something.
func uses_key(key: String) -> bool:
	return _states.values().any(func(state: State) -> bool: return _is_for_key(state, key))


func press_key(key: String) -> void:
	if _keys.has(key):
		return
	_keys[key] = true
	_queue.append(
		func() -> void:
			for state: State in _states.values():
				if _is_for_key(state, key):
					start(state)
	)


func release_key(key: String) -> void:
	if not _keys.erase(key):
		return
	_queue.append(
		func() -> void:
			for state: State in _states.values():
				if _is_for_key(state, key):
					_stop(state)
	)


func held_keys() -> Array:
	return _keys.keys()


## Nobody will tell about their end: the window is not active any more, or the process is gone.
func release_all_keys() -> void:
	for key: String in _keys.keys():
		release_key(key)


## How strong the expression or the gesture of the cause is now, 0..1. `trigger` has all its fields.
func strength(trigger: Dictionary) -> float:
	match trigger["type"]:
		"wink_left":  # an ordinary blink closes both eyes
			return maxf(_tracking.number("blink_left") - _tracking.number("blink_right"), 0.0)
		"wink_right":
			return maxf(_tracking.number("blink_right") - _tracking.number("blink_left"), 0.0)
		"mouth":
			return _tracking.number("mouth_open")
		"gesture":
			var left := _tracking.number("hand_left_%s" % trigger["gesture"])
			var right := _tracking.number("hand_right_%s" % trigger["gesture"])
			match trigger["hand"]:
				"left":
					return left
				"right":
					return right
				"both":
					return minf(left, right)
			return maxf(left, right)
	return _tracking.number(trigger["type"])


## Starts the event without its cause, also a disabled one or one of another scene.
func test(id: String) -> void:
	if not _states.has(id):
		return
	_queue.append(
		func() -> void:
			if not _states.has(id):
				return
			var state: State = _states[id]
			start(state, 0, true)
			if state.event["mode"] == "hold":
				state.ends_at = _now + TEST_HOLD_S
	)


## Everything as it is saved. Events that were turned off work again.
func reset() -> void:
	for state: State in _states.values():
		state.is_active = false
		state.ends_at = INF
		state.stopped = ""
		state.fires.clear()
		state.sounds.clear()
	_commands.reset()


## Why the event does not work any more, or an empty text.
func stopped_text(id: String) -> String:
	return _states[id].stopped if _states.has(id) else ""


func tick(now: float, signals: Array) -> void:
	_now = now
	if _tracking.is_face_found:
		_was_face_seen = true
		_face_seen_at = now
	for state: State in _states.values():
		if state.ends_at <= now:
			_end(state)
	var queue := _queue
	_queue = []
	for cause in queue:
		cause.call()
	_check_scenes()
	for item: Array in signals:
		for state: State in _states.values():
			var trigger: Dictionary = state.event["trigger"]
			if trigger["type"] == "signal" and trigger["name"] == item[0]:
				start(state, item[1])
	for state: State in _states.values():
		_check_state(state)


func start(state: State, depth := 0, is_test := false) -> void:
	var event := state.event
	if not is_test:
		if not event["enabled"] or state.stopped != "":
			return
		if event["scene"] != "" and event["scene"] not in _commands.shown_scenes():
			return
		if _is_too_often(state, depth):
			return
	if event["mode"] == "toggle" and state.is_active:
		_end(state)
		_remember(event, "Turned off")
		return
	state.is_active = true
	state.sounds.clear()
	state.ends_at = _now + event["time"] if event["mode"] == "timed" else INF
	var errors: PackedStringArray = []
	for action: Dictionary in event["actions"]:
		var error := _act(state, action, depth)
		if error != "":
			errors.append(error)
	_remember(event, "Started" if errors.is_empty() else "\n".join(errors), not errors.is_empty())


## Adds a line about a mistake of something that is not an event.
func note(title: String, text: String) -> void:
	_remember({"id": "", "name": title}, text, true)


func _act(state: State, action: Dictionary, depth: int) -> String:
	var source := state.source
	match action["type"]:
		"object":
			var values := {"visible": action["visible"]}
			return _commands.set_object(source, action["scene"], action["object"], values)
		"animation":
			return _commands.play(action["scene"], action["object"], action["clip"])
		"pose" when action["play"] == "once":
			return _commands.play_pose(action["scene"], action["object"], action["pose"])
		"pose":
			var values := {"pose": action["pose"]}
			return _commands.set_object(source, action["scene"], action["object"], values)
		"camera":
			return _commands.show_camera(source, action["scene"], action["camera"])
		"scene":
			_scene_depths[action["scene"]] = depth + 1
			return _commands.show_scene(source, action["scene"])
		"node":
			return _commands.set_node(source, action["node"], action["values"])
		"mute":
			return _commands.set_muted(source, action["node"], action["muted"])
		"sound":
			return _commands.play_sound(action["file"], action["volume"])
		"scene_sound":
			if action["do"] == "stop":
				sounds.stop(action["scene"], action["object"])
				return ""
			if state.event["mode"] != "once":
				state.sounds.append([action["scene"], action["object"]])
			return sounds.play(action["scene"], action["object"])
		"signal":
			_commands.send(action["name"], depth + 1)
	return ""


## The cause is over.
func _stop(state: State) -> void:
	if state.event["mode"] == "hold":
		_end(state)


func _end(state: State) -> void:
	state.is_active = false
	state.ends_at = INF
	for item: Array in state.sounds:
		sounds.stop(item[0], item[1])
	state.sounds.clear()
	_commands.clear_source(state.source)


## Events that start one another in a circle would never let go of the picture.
func _is_too_often(state: State, depth: int) -> bool:
	while not state.fires.is_empty() and state.fires[0] <= _now - 1.0:
		state.fires.pop_front()
	state.fires.append(_now)
	if depth <= MAX_DEPTH and state.fires.size() <= MAX_FIRES_PER_S:
		return false
	state.stopped = (
		"Turned off: events start one another in a circle" if depth > MAX_DEPTH
		else "Turned off: it started more than %d times in a second" % MAX_FIRES_PER_S
	)
	_end(state)
	_remember(state.event, state.stopped, true)
	return true


func _check_scenes() -> void:
	var shown := _commands.shown_scenes()
	var depths := _scene_depths
	_scene_depths = {}
	if shown == _shown:
		return
	var before := _shown
	_shown = shown
	for scene in shown:
		if scene in before:
			continue
		for state: State in _states.values():
			var trigger: Dictionary = state.event["trigger"]
			if trigger["type"] == "scene_shown" and trigger["scene"] == scene:
				start(state, depths.get(scene, 0))


func _check_state(state: State) -> void:
	var trigger: Dictionary = state.event["trigger"]
	match trigger["type"]:
		"timer":
			if state.next_at == INF:
				state.next_at = _now + trigger["period"]
			elif _now >= state.next_at:
				state.next_at += trigger["period"]
				if state.next_at <= _now:
					state.next_at = _now + trigger["period"]  # the computer was asleep
				start(state)
		"face_found":
			_set_on(state, _tracking.is_face_found)
		"face_lost":
			_set_on(state, _was_face_seen and _now - _face_seen_at >= Tracking.LOST_S)
		"smile", "mouth", "wink_left", "wink_right", "brows", "voice", "gesture":
			var level: float = trigger["level"]
			var current := strength(trigger)
			if state.is_on:
				_set_on(state, current >= level - HYSTERESIS)
			elif current < level:
				state.above_since = INF
			else:
				state.above_since = minf(state.above_since, _now)
				_set_on(state, _now - state.above_since >= trigger.get("hold", EXPRESSION_S))


func _set_on(state: State, is_on: bool) -> void:
	if state.is_on == is_on:
		return
	state.is_on = is_on
	state.above_since = INF
	if is_on:
		start(state)
	else:
		_stop(state)


func _is_for_key(state: State, key: String) -> bool:
	var trigger: Dictionary = state.event["trigger"]
	return state.event["enabled"] and trigger["type"] == "key" and trigger["key"] == key


func _remember(event: Dictionary, text: String, is_error := false) -> void:
	recent.push_front(
		{
			"time": Time.get_time_string_from_system(),
			"event": event["id"],
			"title": EventRegistry.title(event),
			"text": text,
		}
	)
	if recent.size() > MAX_RECENT:
		recent.pop_back()
	recent_changed.emit()
	noted.emit(event["id"], EventRegistry.title(event), text, is_error)
