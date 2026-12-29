class_name AvatarArm
extends RefCounted
## One arm of a character: brings its palm to where the user holds theirs. The camera sees only the hand
## and the head, so the shoulder of the user is guessed from the head, and the elbow hangs down and to
## the side. Everything is in the axes of the character, who looks along +Z with the left hand at +X. The
## tracker has the same axes: +X is to the right of the picture, +Z is to the viewer.

const FINGERS: Dictionary = {
	"thumb": ["ThumbMetacarpal", "ThumbProximal", "ThumbDistal"],
	"index": ["IndexProximal", "IndexIntermediate", "IndexDistal"],
	"middle": ["MiddleProximal", "MiddleIntermediate", "MiddleDistal"],
	"ring": ["RingProximal", "RingIntermediate", "RingDistal"],
	"pinky": ["LittleProximal", "LittleIntermediate", "LittleDistal"],
}
## Degrees of a bent finger from the palm to each of its bones.
const FINGER_BEND: Array[float] = [75.0, 165.0, 225.0]
const THUMB_BEND: Array[float] = [15.0, 50.0, 95.0]

## The user in metres: from the middle of the head to the left shoulder, from a shoulder to the wrist.
const SHOULDER := Vector3(0.17, -0.27, -0.03)
const REACH := 0.55
## From the wrist to the middle of the palm, for a character without fingers.
const PALM := 0.08
## The palm stays so far in front of the shoulder, and outside of a ball around the head: the camera does
## not know the depth well enough. These are sizes of the user too.
const IN_FRONT := 0.1
const HEAD_CENTRE := Vector3(0, 0.08, 0.02)
const HEAD_RADIUS := 0.15
const MAX_WRIST_BEND := 75.0
const MAX_WRIST_TWIST := 110.0
## The part of the twist of the hand that the forearm makes.
const FOREARM_PART := 0.5

## The way from the hanging arm to the hand of the user, and back when it is lost.
const RAISE_S := 0.4
## The time in which most of the way to a new place is done, and the same soon after the hand is found.
const FOLLOW_S := 0.05
const CALM_FOLLOW_S := 0.15
const CALM_S := 0.5

## Names of the bones that `turns` gives, parents first.
var bones: PackedStringArray = []

var _side := 1.0  # +1 for the left arm
var _upper := ""
var _lower := ""
var _hand := ""
var _fingers: Dictionary = {}  # name -> [finger, number of the bone in it]
var _directions: Dictionary = {}  # name -> where the bone points in the rest pose
var _lengths := Vector2.ZERO  # of the upper arm and the forearm
var _palm := 0.0
var _scale := 1.0  # the character to the user
var _hinge := Vector3.ZERO  # of the elbow in the rest pose
var _rest_hand := Basis.IDENTITY  # Y to the fingers, Z out of the palm, as the tracker has it

var _raised := 0.0
var _calm := 0.0
var _is_seen := false
var _at := Vector3.ZERO  # the palm from the shoulder of the user, in metres
var _turn := Quaternion.IDENTITY
var _bends: Dictionary = {}  # finger -> from 0 to 1


## `side` is "left" or "right", `place` is where the skeleton is in the character.
func _init(skeleton: Skeleton3D, place: Transform3D, side: String) -> void:
	_side = 1.0 if side == "left" else -1.0
	var title := side.capitalize()
	_upper = title + "UpperArm"
	_lower = title + "LowerArm"
	_hand = title + "Hand"
	if skeleton.find_bone(_upper) < 0:
		return
	bones = [_upper]
	if skeleton.find_bone(_lower) < 0 or skeleton.find_bone(_hand) < 0:
		return
	var points := {}
	for name: String in [_upper, _lower, _hand]:
		points[name] = _rest_point(skeleton, place, name)
	var upper: Vector3 = points[_lower] - points[_upper]
	var lower: Vector3 = points[_hand] - points[_lower]
	if minf(upper.length(), lower.length()) < 0.001:
		return
	bones.append_array([_lower, _hand])
	_lengths = Vector2(upper.length(), lower.length())
	_scale = (_lengths.x + _lengths.y) / REACH
	_directions[_upper] = upper.normalized()
	_directions[_lower] = lower.normalized()
	# In the T pose the palms look down and the elbows bend forward.
	_hinge = _directions[_upper].cross(Vector3.BACK).normalized()
	var to_fingers := lower.normalized()
	_palm = PALM * _scale
	var middle := title + "MiddleProximal"
	if skeleton.find_bone(middle) >= 0:
		var way: Vector3 = _rest_point(skeleton, place, middle) - points[_hand]
		if way.length() > 0.001:
			to_fingers = way.normalized()
			_palm = way.length() * 0.6
	_rest_hand = _frame_of_hand(to_fingers, Vector3.DOWN)
	for finger: String in FINGERS:
		var before := to_fingers
		for i in FINGERS[finger].size():
			var name: String = title + FINGERS[finger][i]
			if skeleton.find_bone(name) < 0:
				continue
			bones.append(name)
			_fingers[name] = [finger, i]
			if i + 1 < FINGERS[finger].size() and skeleton.find_bone(title + FINGERS[finger][i + 1]) >= 0:
				var way := (
					_rest_point(skeleton, place, title + FINGERS[finger][i + 1])
					- _rest_point(skeleton, place, name)
				)
				before = way.normalized() if way.length() > 0.0001 else before
			_directions[name] = before  # the last bone has nothing after it


## The middle of the palm when the bone of the hand has this turn from the rest pose and the wrist is at
## `wrist`, with the axes of `Tracking.place`: +Y to the fingers, +Z out of the palm.
func palm(turn: Quaternion, wrist: Vector3) -> Transform3D:
	var hand := Basis(turn) * _rest_hand
	return Transform3D(hand, wrist + hand.y * _palm)


## Whether the arm can follow a hand and not only hang.
func can_follow() -> bool:
	return _lengths != Vector2.ZERO


func has_fingers() -> bool:
	return not _fingers.is_empty()


## `palm` and `head` are places in front of the camera, see `Tracking.place`. Without `is_seen` they are
## not used, and the arm goes down. `bends` is finger -> from 0 to 1.
func follow(
	delta: float, is_seen: bool, palm: Transform3D, head: Vector3, bends: Dictionary
) -> void:
	is_seen = is_seen and can_follow()
	if is_seen:
		var at := palm.origin - head - SHOULDER * Vector3(_side, 1, 1)
		var turn := palm.basis.get_rotation_quaternion()
		if _raised == 0.0:
			_at = at
			_turn = turn
		elif not _is_seen:
			_calm = CALM_S
		var way := 1.0 - exp(-delta / (CALM_FOLLOW_S if _calm > 0.0 else FOLLOW_S))
		_at = _at.lerp(at, way)
		_turn = _turn.slerp(turn, way).normalized()
		for finger: String in FINGERS:
			_bends[finger] = lerpf(_bends.get(finger, 0.0), bends.get(finger, 0.0), way)
	_calm = maxf(_calm - delta, 0.0)
	_is_seen = is_seen
	_raised = move_toward(_raised, 1.0 if is_seen else 0.0, delta / RAISE_S)


## The turns of the bones that follow the hand, from the rest pose, or nothing when they do not. `pose` has
## the turns of an arm that follows nobody, `shoulder` and `head` are where these bones are now. The
## character is turned by `yaw`. `strength` is how much the arm may leave the pose, from 0 to 1.
func turns(
	pose: Dictionary, shoulder: Vector3, head: Vector3, yaw: Quaternion, strength: float
) -> Dictionary:
	var part := smoothstep(0.0, 1.0, _raised) * strength
	if part == 0.0:
		return {}
	var result := {}
	var raised := _raised_turns(yaw.inverse() * shoulder, yaw.inverse() * head)
	for name: String in raised:
		result[name] = (pose[name] as Quaternion).slerp(yaw * raised[name], part).normalized()
	for name: String in _fingers:
		var bent: Quaternion = (pose[_hand] as Quaternion).inverse() * pose[name]
		result[name] = (
			result[_hand] * bent.slerp(Quaternion.IDENTITY, part) * _finger_turn(name, part)
		)
	return result


## The turns of the arm and the hand that bring the palm to its place.
func _raised_turns(shoulder: Vector3, head: Vector3) -> Dictionary:
	var hand := Basis(_turn)
	var at := _at * _scale
	at.z = maxf(at.z, IN_FRONT * _scale)
	at = _before_head(shoulder + at, head + HEAD_CENTRE * _scale, HEAD_RADIUS * _scale) - shoulder
	var way := at - hand.y * _palm  # to the wrist
	var direction := way.normalized() if way.length() > 0.001 else Vector3.BACK
	var length := clampf(
		way.length(), absf(_lengths.x - _lengths.y) + 0.05 * _scale, (_lengths.x + _lengths.y) * 0.999
	)

	# A raised hand takes the elbow to the side.
	var up := clampf(direction.y, 0.0, 1.0)
	var elbow := Vector3(_side * lerpf(0.5, 1.2, up), lerpf(-1.0, -0.3, up), -0.35)
	elbow = (elbow - elbow.dot(direction) * direction).normalized()
	var angle := acos(clampf(
		(_lengths.x ** 2 + length ** 2 - _lengths.y ** 2) / (2.0 * _lengths.x * length), -1.0, 1.0
	))
	var upper := direction * cos(angle) + elbow * sin(angle)
	var lower := (direction * length - upper * _lengths.x).normalized()
	var hinge := elbow.cross(direction).normalized()

	var forearm := _turn_between(_directions[_lower], lower, hinge)
	var wanted := (hand * _rest_hand.transposed()).get_rotation_quaternion()
	var bend := wanted * forearm.inverse()
	# The part of the turn around the forearm, the rest of it bends the wrist.
	var along := Vector3(bend.x, bend.y, bend.z).dot(lower)
	var twist := wrapf(2.0 * atan2(along, bend.w), -PI, PI)
	var swing := bend * Quaternion(lower, twist).inverse()
	var max_twist := deg_to_rad(MAX_WRIST_TWIST)
	twist = clampf(twist, -max_twist, max_twist)
	var swing_angle := swing.angle_to(Quaternion.IDENTITY)
	if swing_angle > deg_to_rad(MAX_WRIST_BEND):
		swing = Quaternion.IDENTITY.slerp(swing, deg_to_rad(MAX_WRIST_BEND) / swing_angle)
	var palm := (swing * Quaternion(lower, twist) * forearm).normalized()

	return {
		_upper: _turn_between(_directions[_upper], upper, hinge),
		_lower: (Quaternion(lower, twist * FOREARM_PART) * forearm).normalized(),
		_hand: palm,
	}


## The turn of a bone of a finger from the straight one, in the rest pose of the hand. `part` is how much
## of it is shown.
func _finger_turn(name: String, part: float) -> Quaternion:
	var finger: String = _fingers[name][0]
	var is_thumb := finger == "thumb"
	# Fingers bend to the palm, the thumb across it. In the T pose the little finger is at the back.
	var to := (_rest_hand.z + Vector3.FORWARD).normalized() if is_thumb else _rest_hand.z
	var axis: Vector3 = _directions[name].cross(to)
	if axis.length() < 0.01:
		return Quaternion.IDENTITY
	var degrees: float = (THUMB_BEND if is_thumb else FINGER_BEND)[_fingers[name][1]]
	return Quaternion(axis.normalized(), deg_to_rad(degrees) * float(_bends.get(finger, 0.0)) * part)


## Takes a bone that points along `from` to `to`, so that its elbow bends around `hinge`.
func _turn_between(from: Vector3, to: Vector3, hinge: Vector3) -> Quaternion:
	var before := _frame(from, _hinge)
	return (_frame(to, hinge) * before.transposed()).get_rotation_quaternion()


static func _frame(along: Vector3, hinge: Vector3) -> Basis:
	var side := (hinge - hinge.dot(along) * along).normalized()
	return Basis(along, side, along.cross(side))


static func _frame_of_hand(to_fingers: Vector3, out: Vector3) -> Basis:
	out = (out - out.dot(to_fingers) * to_fingers).normalized()
	return Basis(to_fingers.cross(out), to_fingers, out)


## The point, or the nearest one to the viewer that is not inside of the ball.
static func _before_head(point: Vector3, centre: Vector3, radius: float) -> Vector3:
	var aside := Vector2(point.x - centre.x, point.y - centre.y).length()
	if aside < radius:
		point.z = maxf(point.z, centre.z + sqrt(radius * radius - aside * aside))
	return point


static func _rest_point(skeleton: Skeleton3D, place: Transform3D, name: String) -> Vector3:
	return (place * skeleton.get_bone_global_rest(skeleton.find_bone(name))).origin
