class_name Tracking
extends RefCounted
## What is known about the person in front of the camera, as named channels: places in space and
## numbers. Links, events, scripts and panels read the same values and do not know their source.
## Everything changes in `advance`, once before a frame. Times are in seconds.

## The calibration was changed here, see `set_neutral` and `reset_neutral`.
signal neutral_changed

## Channels that are a place, see `place`.
const PLACES: Array[String] = ["head", "hand_left", "hand_right"]
## Channels that are a number. `span` is the usual movement, new links begin with it. `hysteresis` is
## the width of the band around a threshold where nothing switches.
const NUMBERS: Dictionary = {
	# Degrees and percent of the frame height, as the camera sees it without a mirror.
	"head_turn": {
		"title": "Head turn", "group": "Head", "analysis": "pose", "min": -90.0, "max": 90.0,
		"span": [-30.0, 30.0], "hysteresis": 2.0, "about": "degrees, plus is to the right of the picture",
	},
	"head_nod": {
		"title": "Head nod", "group": "Head", "analysis": "pose", "min": -90.0, "max": 90.0,
		"span": [-20.0, 20.0], "hysteresis": 2.0, "about": "degrees, plus is up",
	},
	"head_tilt": {
		"title": "Head tilt", "group": "Head", "analysis": "pose", "min": -90.0, "max": 90.0,
		"span": [-30.0, 30.0], "hysteresis": 2.0, "about": "degrees, plus is clockwise in the picture",
	},
	"head_x": {
		"title": "Head left and right", "group": "Head", "analysis": "pose", "min": -100.0,
		"max": 100.0, "span": [-20.0, 20.0], "hysteresis": 2.0,
		"about": "percent of the frame height, plus is to the right of the picture",
	},
	"head_y": {
		"title": "Head up and down", "group": "Head", "analysis": "pose", "min": -100.0,
		"max": 100.0, "span": [-20.0, 20.0], "hysteresis": 2.0,
		"about": "percent of the frame height, plus is up",
	},
	"head_near": {
		"title": "Head near", "group": "Head", "analysis": "pose", "min": -1.0, "max": 3.0,
		"span": [0.0, 1.0], "hysteresis": 0.05, "about": "0 is the neutral distance, 1 is twice as near",
	},
	"face": {
		"title": "Face is visible", "group": "Head", "analysis": "pose", "min": 0.0, "max": 1.0,
		"span": [0.0, 1.0], "hysteresis": 0.05, "about": "1 while the face is visible, otherwise 0",
	},
	"mouth_open": {
		"title": "Mouth open", "group": "Face", "analysis": "expression", "min": 0.0, "max": 1.0,
		"span": [0.0, 1.0], "hysteresis": 0.05,
	},
	"smile": {
		"title": "Smile", "group": "Face", "analysis": "expression", "min": 0.0, "max": 1.0,
		"span": [0.0, 1.0], "hysteresis": 0.05,
	},
	"brows": {
		"title": "Raised eyebrows", "group": "Face", "analysis": "expression", "min": 0.0, "max": 1.0,
		"span": [0.0, 1.0], "hysteresis": 0.05,
	},
	"blink": {
		"title": "Blink", "group": "Face", "analysis": "expression", "min": 0.0, "max": 1.0,
		"span": [0.0, 1.0], "hysteresis": 0.05, "about": "1 when both eyes are closed",
	},
	"blink_left": {
		"title": "Left eye closed", "group": "Face", "analysis": "expression", "min": 0.0, "max": 1.0,
		"span": [0.0, 1.0], "hysteresis": 0.05, "about": "the left eye of the user",
	},
	"blink_right": {
		"title": "Right eye closed", "group": "Face", "analysis": "expression", "min": 0.0, "max": 1.0,
		"span": [0.0, 1.0], "hysteresis": 0.05, "about": "the right eye of the user",
	},
	"look_x": {
		"title": "Look left and right", "group": "Face", "analysis": "expression", "min": -1.0,
		"max": 1.0, "span": [-1.0, 1.0], "hysteresis": 0.05, "about": "plus is to the right of the picture",
	},
	"look_y": {
		"title": "Look up and down", "group": "Face", "analysis": "expression", "min": -1.0,
		"max": 1.0, "span": [-1.0, 1.0], "hysteresis": 0.05, "about": "plus is up",
	},
	# These need the microphone, see `Microphone`.
	"talk": {
		"title": "Mouth by camera or voice", "group": "Voice", "analysis": "talk", "min": 0.0,
		"max": 1.0, "span": [0.0, 1.0], "hysteresis": 0.05,
		"about": "the bigger of “Mouth open” and “Loudness of the voice”",
	},
	"voice": {
		"title": "Loudness of the voice", "group": "Voice", "analysis": "voice", "min": 0.0,
		"max": 1.0, "span": [0.0, 1.0], "hysteresis": 0.05,
		"about": "0 is silence, 1 is your usual loud speech",
	},
	"voice_aa": {
		"title": "Voice says A", "group": "Voice", "analysis": "voice", "min": 0.0, "max": 1.0,
		"span": [0.0, 1.0], "hysteresis": 0.05, "about": "how loud this vowel is",
	},
	"voice_ih": {
		"title": "Voice says I", "group": "Voice", "analysis": "voice", "min": 0.0, "max": 1.0,
		"span": [0.0, 1.0], "hysteresis": 0.05, "about": "how loud this vowel is",
	},
	"voice_ou": {
		"title": "Voice says U", "group": "Voice", "analysis": "voice", "min": 0.0, "max": 1.0,
		"span": [0.0, 1.0], "hysteresis": 0.05, "about": "how loud this vowel is",
	},
	"voice_ee": {
		"title": "Voice says E", "group": "Voice", "analysis": "voice", "min": 0.0, "max": 1.0,
		"span": [0.0, 1.0], "hysteresis": 0.05, "about": "how loud this vowel is",
	},
	"voice_oh": {
		"title": "Voice says O", "group": "Voice", "analysis": "voice", "min": 0.0, "max": 1.0,
		"span": [0.0, 1.0], "hysteresis": 0.05, "about": "how loud this vowel is",
	},
}
## All single movements of the face, `Protocol.FACE_MOVEMENTS`, are channels too.
const DETAILED: Dictionary = {
	"group": "Detailed", "analysis": "expression", "min": 0.0, "max": 1.0, "span": [0.0, 1.0],
	"hysteresis": 0.05,
}
## The channels of one hand without the beginning "hand_left_" or "hand_right_". The title comes after
## "Left hand" or "Right hand". What is not here is the same for all of them, see `_describe_hands`.
const HAND: Dictionary = {
	"seen": {"title": "is visible", "about": "1 while the hand is visible, otherwise 0"},
	"x": {
		"title": "left and right", "min": -100.0, "max": 100.0, "span": [-50.0, 50.0],
		"hysteresis": 2.0, "about": "percent of the frame height, plus is to the right of the picture",
	},
	"y": {
		"title": "up and down", "min": -100.0, "max": 100.0, "span": [-50.0, 50.0],
		"hysteresis": 2.0, "about": "percent of the frame height, plus is up",
	},
	"tilt": {
		"title": "tilt", "min": -180.0, "max": 180.0, "span": [-45.0, 45.0], "hysteresis": 2.0,
		"about": "degrees, 0 is fingers up, plus is clockwise in the picture",
	},
	"near": {
		"title": "near", "min": -1.0, "max": 3.0,
		"about": "0 is 60 cm from the camera, 1 is twice as near",
	},
	"fist": {"title": "fist", "about": "0 is an open hand, 1 is a fist"},
	"pinch": {"title": "pinch", "about": "1 when the thumb touches the index finger"},
	"thumb": {"title": "thumb", "about": "0 is straight, 1 is bent"},
	"index": {"title": "index finger", "about": "0 is straight, 1 is bent"},
	"middle": {"title": "middle finger", "about": "0 is straight, 1 is bent"},
	"ring": {"title": "ring finger", "about": "0 is straight, 1 is bent"},
	"pinky": {"title": "pinky", "about": "0 is straight, 1 is bent"},
	"palm": {"title": "open palm", "about": "how sure the gesture is"},
	"point": {"title": "pointing up", "about": "how sure the gesture is"},
	"victory": {"title": "victory", "about": "how sure the gesture is"},
	"thumb_up": {"title": "thumb up", "about": "how sure the gesture is"},
	"thumb_down": {"title": "thumb down", "about": "how sure the gesture is"},
}
const GROUPS: Array[String] = ["Head", "Face", "Voice", "Hands", "Detailed"]

static var _hand_channels: Dictionary = _describe_hands()

static var _movement_names: Dictionary = _index_movements()

## A face is lost for real only after this time.
const LOST_S := 0.5
## The way to the rest without a face, and back to a face that was found again.
const BLEND_S := 0.4
## After a shorter gap the values just go on.
const GAP_S := 0.15
## Nothing is known about the face when the tracker says nothing for so long.
const SILENCE_S := 0.7
## The distance without a calibration, in metres.
const USUAL_DISTANCE := 0.6
## A movement that is this strong at rest is not a rest.
const MAX_NEUTRAL := 0.5
const NO_FACE := "No face is visible. Sit in front of the camera and try again."


## The channels of one analysis: they get lost and come back together.
class Source:
	var known: Dictionary = {}  # name -> the last value of the tracker, empty until the first one
	var _shown: Dictionary = {}
	var _from: Dictionary = {}
	var _blend := 1.0
	var _seen_at := -INF
	var _is_new := false
	var is_here := false

	func receive(values: Dictionary) -> void:
		known = values
		_is_new = true

	func number(name: String) -> float:
		return _shown.get(name, 0.0)

	func advance(now: float, delta: float) -> void:
		if _is_new:
			_is_new = false
			if now - _seen_at > GAP_S:
				_start_blend()
			_seen_at = now
			is_here = true
		elif is_here and now - _seen_at >= LOST_S:
			is_here = false
			_start_blend()
		if known.is_empty():
			return
		_blend = minf(_blend + delta / BLEND_S, 1.0)
		if _blend >= 1.0:
			_shown = known if is_here else {}
			return
		var way := 1.0 - (1.0 - _blend) * (1.0 - _blend)  # slower at the end
		var next := {}
		for name: String in known:
			next[name] = lerpf(_from.get(name, 0.0), known[name] if is_here else 0.0, way)
		_shown = next

	func _start_blend() -> void:
		_from = _shown
		_blend = 0.0


## The part of the vertical field of view of the camera that is seen, in degrees.
var fov := 63.0
## Whether the last pose of the tracker had a face.
var is_face_found := false
## Why there is no voice, for the user, see `Microphone`.
var voice_error := ""
## What the user has set as the rest, or empty: {"rotation": [x, y, z, w], "position": [x, y, z] in
## metres, "movements": [51 numbers]}.
var neutral: Dictionary = {}:
	set(value):
		neutral = value if check_neutral(value) else {}
		_read_neutral()

var _pose := Source.new()
var _expression := Source.new()
var _voice := Source.new()
var _hands: Dictionary = {"left": Source.new(), "right": Source.new()}  # side -> Source
var _hand_places: Dictionary = {}  # side -> the last Transform3D that was seen
var _head := Transform3D.IDENTITY  # the last one that was seen
var _movements := PackedFloat32Array()  # the same, without the calibration
var _posed_at := -INF
var _is_pose_new := false
var _now := -1.0
var _neutral_back := Basis.IDENTITY
var _neutral_position := Vector3(0, 0, -USUAL_DISTANCE)
var _neutral_movements := PackedFloat32Array()


## Links ask for channels many times in a frame, a search in the list would be slow.
static func _index_movements() -> Dictionary:
	var result := {}
	for name in Protocol.FACE_MOVEMENTS:
		result[name] = true
	return result


static func _describe_hands() -> Dictionary:
	var result := {}
	for side in Protocol.HAND_SIDES:
		for name: String in HAND:
			var about := {
				"group": "Hands", "analysis": "hands", "side": side, "is_seen": name == "seen", "min": 0.0, "max": 1.0,
				"span": [0.0, 1.0], "hysteresis": 0.05,
			}
			about.merge(HAND[name], true)
			about["title"] = "%s hand: %s" % [side.capitalize(), HAND[name]["title"]]
			result["hand_%s_%s" % [side, name]] = about
	return result


## The description of a channel with a number, or an empty dictionary.
static func describe(name: String) -> Dictionary:
	if NUMBERS.has(name):
		return NUMBERS[name]
	if _hand_channels.has(name):
		return _hand_channels[name]
	return DETAILED if _movement_names.has(name) else {}


static func title(name: String) -> String:
	return describe(name).get("title", name)


## Names of all numbers, in the order for the user.
static func names() -> PackedStringArray:
	var result := PackedStringArray(NUMBERS.keys())
	result.append_array(PackedStringArray(_hand_channels.keys()))
	result.append_array(PackedStringArray(Protocol.FACE_MOVEMENTS))
	return result


## Why there is no such number, or an empty string.
static func why_not(name: String) -> String:
	if name in PLACES:
		return "the channel '%s' is a place, not a number" % name
	return "unknown channel '%s'" % name if describe(name).is_empty() else ""


## What has to go on for one analysis. Everything about the face comes from the pose, hands and the
## voice do not.
static func with_needed(analysis: String) -> PackedStringArray:
	match analysis:
		"hands", "voice":
			return [analysis]
		"talk":
			return ["pose", "expression", "voice"]
	return ["pose", analysis]


## What has to be computed for these channels: "voice" by `Microphone`, the rest by the tracker.
static func analyses(channels: Array) -> PackedStringArray:
	var result: PackedStringArray = []
	for name: String in channels:
		for analysis in with_needed(describe(name).get("analysis", "pose")):
			if analysis not in result:
				result.append(analysis)
	return result


static func check_neutral(value: Variant) -> bool:
	if not value is Dictionary or value.is_empty():
		return false
	var sizes := {"rotation": 4, "position": 3, "movements": Protocol.FACE_MOVEMENTS.size()}
	for key: String in sizes:
		var list: Variant = value.get(key)
		if not list is Array or list.size() != sizes[key] or not list.all(ParamSpec.is_number):
			return false
	var q: Array = value["rotation"]
	return absf(Quaternion(q[0], q[1], q[2], q[3]).length() - 1.0) < 0.01 and value["position"][2] < 0.0


func receive_pose(matrix: PackedFloat32Array, found: bool) -> void:
	_is_pose_new = true
	is_face_found = found
	if found:
		_head = TrackedPlace.matrix_to_transform(matrix)
		_pose.receive(_read_head())


## `values` are in the order of `Protocol.FACE_MOVEMENTS`.
func receive_expression(values: PackedFloat32Array, found: bool) -> void:
	if found:
		_movements = values
		_expression.receive(_read_face())


## `hands` come from `Protocol.unpack_hands`.
func receive_hands(hands: Dictionary) -> void:
	for side: String in hands:
		var hand: Protocol.Hand = hands[side]
		if hand.is_found:
			_hand_places[side] = TrackedPlace.matrix_to_transform(hand.matrix)
			(_hands[side] as Source).receive(_read_hand(side, hand.numbers))


## `values` come from `VoiceAnalyzer.values`.
func receive_voice(values: Dictionary) -> void:
	_voice.receive(values)


## The last known place of `PLACES` in front of the camera, in metres. It has no calibration: a hat
## must sit on the real head.
func place(name: String) -> Transform3D:
	return _hand_places.get(name.trim_prefix("hand_"), Transform3D.IDENTITY) if name != "head" else _head


## The middle of the head in front of the camera, in metres. The last known one, for example when a hand
## covers the face, or the usual one when no face was seen.
func head_position() -> Vector3:
	return _head.origin if _head.origin.z < 0.0 else Vector3(0, 0, -USUAL_DISTANCE)


## The value of a channel, 0 for an unknown one.
func number(name: String) -> float:
	if name == "face":
		return 1.0 if _pose.is_here else 0.0
	var about := describe(name)
	match about.get("analysis"):
		"pose":
			return _pose.number(name)
		"expression":
			return _expression.number(name)
		"voice":
			return _voice.number(name)
		"talk":
			return maxf(_expression.number("mouth_open"), _voice.number("voice"))
		"hands":
			var hand: Source = _hands[about["side"]]
			if about["is_seen"]:
				return 1.0 if hand.is_here else 0.0
			return hand.number(name)
	return 0.0


func advance(now: float) -> void:
	var delta := maxf(now - _now, 0.0) if _now >= 0.0 else 0.0
	_now = now
	if _is_pose_new:
		_is_pose_new = false
		_posed_at = now
	elif now - _posed_at > SILENCE_S:
		is_face_found = false
	_pose.advance(now, delta)
	_expression.advance(now, delta)
	_voice.advance(now, delta)
	for hand: Source in _hands.values():
		hand.advance(now, delta)


## Another project is open, or none. The calibration stays.
func clear() -> void:
	_pose = Source.new()
	_expression = Source.new()
	_voice = Source.new()
	for side: String in _hands:
		_hands[side] = Source.new()
	_hand_places.clear()
	_movements = PackedFloat32Array()
	is_face_found = false
	_posed_at = -INF
	_is_pose_new = false


## What the camera sees now becomes the rest of all numbers. Returns an error text, or an empty string.
func set_neutral() -> String:
	if not is_face_found or not _pose.is_here or not _expression.is_here:
		return NO_FACE
	var turn := _seen_rotation().get_rotation_quaternion()
	neutral = {
		"rotation": [turn.x, turn.y, turn.z, turn.w],
		"position": [_head.origin.x, _head.origin.y, _head.origin.z],
		"movements": Array(_movements).map(
			func(value: float) -> float: return clampf(value, 0.0, MAX_NEUTRAL)
		),
	}
	neutral_changed.emit()
	return ""


func reset_neutral() -> void:
	neutral = {}
	neutral_changed.emit()


func _read_neutral() -> void:
	_neutral_back = Basis.IDENTITY
	_neutral_position = Vector3(0, 0, -USUAL_DISTANCE)
	_neutral_movements = PackedFloat32Array()
	if not neutral.is_empty():
		var q: Array = neutral["rotation"]
		_neutral_back = Basis(Quaternion(q[0], q[1], q[2], q[3]).normalized()).inverse()
		_neutral_position = SceneMath.to_vector(neutral["position"])
		_neutral_movements = PackedFloat32Array(neutral["movements"])
	# Without waiting for the next packets.
	if not _pose.known.is_empty():
		_pose.known = _read_head()
	if not _expression.known.is_empty():
		_expression.known = _read_face()


## How the head is turned away from the camera. Somebody who moves to the side and goes on looking into
## the camera turns in space, but not for the viewer.
func _seen_rotation() -> Basis:
	var to_camera := -_head.origin
	var side := atan2(to_camera.x, to_camera.z)
	var up := atan2(to_camera.y, Vector2(to_camera.x, to_camera.z).length())
	return Basis.from_euler(Vector3(-up, side, 0)).inverse() * _head.basis.orthonormalized()


func _read_head() -> Dictionary:
	# In the axes of the neutral head: from the side of a monitor a nod is still only a nod.
	var angles := (_neutral_back * _seen_rotation()).orthonormalized().get_euler() * (180.0 / PI)
	var shift := _on_screen(_head.origin) - (
		_on_screen(_neutral_position) if not neutral.is_empty() else Vector2.ZERO
	)
	var values := {
		"head_turn": angles.y, "head_nod": -angles.x, "head_tilt": -angles.z,
		"head_x": shift.x, "head_y": shift.y,
		"head_near": _neutral_position.z / minf(_head.origin.z, -0.01) - 1.0,
	}
	for name: String in values:
		values[name] = clampf(values[name], NUMBERS[name]["min"], NUMBERS[name]["max"])
	return values


## The calibration does not concern the hands.
func _read_hand(side: String, numbers: PackedFloat32Array) -> Dictionary:
	var at: Transform3D = _hand_places[side]
	var middle := _on_screen(at.origin)
	# A short way to the fingers, as the camera sees it.
	var up := _on_screen(at.origin + at.basis.y.normalized() * 0.03) - middle
	var values := {
		"x": middle.x, "y": middle.y, "tilt": rad_to_deg(atan2(up.x, up.y)),
		"near": USUAL_DISTANCE / maxf(-at.origin.z, 0.01) - 1.0,
	}
	for i in Protocol.HAND_NUMBERS.size():
		values[Protocol.HAND_NUMBERS[i]] = numbers[i]
	values["fist"] = (values["index"] + values["middle"] + values["ring"] + values["pinky"]) / 4.0
	var result := {}
	for name: String in values:
		var channel := "hand_%s_%s" % [side, name]
		var about: Dictionary = _hand_channels[channel]
		result[channel] = clampf(values[name], about["min"], about["max"])
	return result


## Percent of the frame height from its centre, +Y up.
func _on_screen(at: Vector3) -> Vector2:
	return Vector2(at.x, at.y) * 50.0 / (maxf(-at.z, 0.01) * tan(deg_to_rad(fov) / 2.0))


func _read_face() -> Dictionary:
	var values := {}
	for i in Protocol.FACE_MOVEMENTS.size():
		var rest := minf(_neutral_movements[i], MAX_NEUTRAL) if not _neutral_movements.is_empty() else 0.0
		values[Protocol.FACE_MOVEMENTS[i]] = clampf((_movements[i] - rest) / (1.0 - rest), 0.0, 1.0)
	# The model rarely gives the full strength, so less of it counts as all.
	values["mouth_open"] = minf(values["jawOpen"] / 0.7, 1.0)
	values["smile"] = minf((values["mouthSmileLeft"] + values["mouthSmileRight"]) / 2.0 / 0.8, 1.0)
	values["brows"] = minf(values["browInnerUp"] / 0.9, 1.0)
	values["blink_left"] = minf(values["eyeBlinkLeft"] / 0.7, 1.0)
	values["blink_right"] = minf(values["eyeBlinkRight"] / 0.7, 1.0)
	values["blink"] = (values["blink_left"] + values["blink_right"]) / 2.0
	# The left side of the user is on the right of the picture.
	values["look_x"] = (
		values["eyeLookOutLeft"] + values["eyeLookInRight"]
		- values["eyeLookInLeft"] - values["eyeLookOutRight"]
	) / 2.0
	values["look_y"] = (
		values["eyeLookUpLeft"] + values["eyeLookUpRight"]
		- values["eyeLookDownLeft"] - values["eyeLookDownRight"]
	) / 2.0
	return values
