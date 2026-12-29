class_name AvatarPoses
extends RefCounted
## What a character does besides following the user: the pose or the animation that it keeps, and one that
## is played once over it. Every change is smooth. `AvatarRig` puts the tracking on top of it.

## The way from one pose to another.
const BLEND_S := 0.4
## A pose has no length: played once, it stays so long.
const POSE_S := 2.0
## The T pose of the file becomes hanging arms, in degrees.
const ARMS_DOWN := 70.0
const HANGING: Dictionary = {"LeftUpperArm": -ARMS_DOWN, "RightUpperArm": ARMS_DOWN}


## The turns of the bones at one moment, those that are not here are as without a pose.
class Shape:
	var turns: Dictionary = {}  # name -> Quaternion
	var hips := Vector3.ZERO  # see `AvatarMotion.hips`
	## How much each arm belongs to the pose and does not follow the hand of the user.
	var arms: Dictionary = {"left": 0.0, "right": 0.0}


var _base: AvatarMotion
var _base_time := 0.0
var _shot: AvatarMotion
var _shot_time := 0.0
var _shown := Shape.new()
var _start: Shape  # where the way to another pose has begun
var _way := 1.0  # the part of it that is done


## Keeps this pose, or repeats this animation. Null: the character only follows the user.
func keep(motion: AvatarMotion) -> void:
	if motion == _base:
		return
	_base = motion
	_base_time = 0.0
	if _shot == null:
		_begin_way()


## Plays it once, bones that it does not move go on as they are.
func play(motion: AvatarMotion) -> void:
	_shot = motion
	_shot_time = 0.0
	_begin_way()


## Ends what is played once.
func stop() -> void:
	if _shot != null:
		_shot = null
		_begin_way()


## Back to the beginning, at once.
func restart() -> void:
	_shot = null
	_base_time = 0.0
	_way = 1.0


func is_playing_once() -> bool:
	return _shot != null


## Without `is_playing` the first moment of the kept pose is shown.
func advance(delta: float, is_playing: bool) -> void:
	if not is_playing:
		restart()
	else:
		_base_time += delta
		_shot_time += delta
		_way = minf(_way + delta / BLEND_S, 1.0)
		if _shot != null and _shot_time >= (_shot.length if _shot.length > 0.0 else POSE_S):
			stop()
	var target := _target()
	_shown = target if _way >= 1.0 else _between(_start, target, smoothstep(0.0, 1.0, _way))


## The turn of the bone inside of the one above it, from the T pose.
func turn(name: String) -> Quaternion:
	return _turn_in(_shown, name)


func hips() -> Vector3:
	return _shown.hips


## From 0 to 1, see `Shape.arms`.
func arm(side: String) -> float:
	return _shown.arms[side]


func _begin_way() -> void:
	_start = _shown
	_way = 0.0


func _target() -> Shape:
	var result := Shape.new()
	if _base != null:
		var time := fposmod(_base_time, _base.length) if _base.length > 0.0 else 0.0
		_put(_base, time, result)
	if _shot != null:
		_put(_shot, _shot_time, result)
		for side: String in result.arms:
			result.arms[side] = 1.0 if _shot.has_arm(side) else 0.0
	return result


static func _put(motion: AvatarMotion, time: float, shape: Shape) -> void:
	for name: String in motion.turns:
		shape.turns[name] = (motion.turns[name] as AvatarMotion.Track).at(time)
	if motion.hips != null:
		shape.hips = motion.hips.at(time)


static func _between(from: Shape, to: Shape, part: float) -> Shape:
	var result := Shape.new()
	for name: String in from.turns.merged(to.turns):
		result.turns[name] = _turn_in(from, name).slerp(_turn_in(to, name), part)
	result.hips = from.hips.lerp(to.hips, part)
	for side: String in result.arms:
		result.arms[side] = lerpf(from.arms[side], to.arms[side], part)
	return result


static func _turn_in(shape: Shape, name: String) -> Quaternion:
	if shape.turns.has(name):
		return shape.turns[name]
	if HANGING.has(name):
		return Quaternion(Vector3.BACK, deg_to_rad(HANGING[name]))
	return Quaternion.IDENTITY
