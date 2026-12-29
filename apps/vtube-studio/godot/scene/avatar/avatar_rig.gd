class_name AvatarRig
extends RefCounted
## Bones of a character: turns the head, the neck and the body after the user, the arms are in
## `AvatarArm`. All turns are counted
## from the rest pose in the axes of the character, who looks along +Z, so the axes of single bones do
## not matter.

## Parts of the turn of the head. The head itself makes the rest of it.
const BODY_PART := 0.15
const NECK_PART := 0.4  # together with the body
## Degrees to the sides, up and down, to the shoulder.
const MAX_TURN := 70.0
const MAX_NOD := 45.0
const MAX_TILT := 40.0
## The T pose of the file becomes hanging arms, in degrees.
const ARMS_DOWN := 70.0
## Degrees of the body for a percent of the frame height, and for a head that is twice as near.
const LEAN_SIDE := 0.4
const LEAN_DOWN := 0.3
const LEAN_NEAR := 12.0
const MAX_LEAN := 15.0
const EYE_TURN := 14.0
const EYE_NOD := 10.0
const BREATH_S := 4.0
const BREATH := 0.8  # degrees
## The time in which most of the way to a new pose is done: the tracker is slower than the picture.
const FOLLOW_S := 0.04
## Degrees in a second while the user goes away or comes back.
const CALM_SPEED := 140.0
## Where a character without hands holds things, from its hips, for the left side, in metres.
const HIPS_SIDE := Vector3(0.25, 0.0, 0.1)

var arms: Dictionary = {}  # "left" and "right" -> AvatarArm

var _skeleton: Skeleton3D
var _place := Transform3D.IDENTITY
var _bones: Dictionary = {}  # name -> index, parents first
var _above: Dictionary = {}  # name -> the nearest moved bone above it, or an empty string
var _turns: Dictionary = {}  # name -> Quaternion from the rest, in the axes of the character
var _body := ""  # the bone of the upper body
var _head := Quaternion.IDENTITY
var _lean := Vector2.ZERO  # forward and to the side, degrees
var _eyes := Vector2.ZERO


## `place` is where the skeleton is in the character.
func _init(skeleton: Skeleton3D, place: Transform3D) -> void:
	_skeleton = skeleton
	_place = place
	skeleton.reset_bone_poses()
	for name: String in ["UpperChest", "Chest", "Spine"]:
		if _body == "" and skeleton.find_bone(name) >= 0:
			_body = name
	var names := PackedStringArray(["Spine", _body, "Neck", "Head", "LeftEye", "RightEye"])
	for side in Protocol.HAND_SIDES:
		arms[side] = AvatarArm.new(skeleton, place, side)
		names.append_array((arms[side] as AvatarArm).bones)
	for name in names:
		if skeleton.find_bone(name) >= 0:
			_bones[name] = skeleton.find_bone(name)
	for name: String in _bones:
		var above := ""
		var bone := skeleton.get_bone_parent(_bones[name])
		while bone >= 0 and above == "":
			above = skeleton.get_bone_name(bone) if _bones.has(skeleton.get_bone_name(bone)) else ""
			bone = skeleton.get_bone_parent(bone)
		_above[name] = above
	_apply(0.0)


func has_eyes() -> bool:
	return _bones.has("LeftEye") and _bones.has("RightEye")


## Parts of the body that the character does not have, for the user.
func missing() -> PackedStringArray:
	var all: Array = arms.values()
	if not all.all(func(arm: AvatarArm) -> bool: return arm.can_follow()):
		return ["arms"]
	return [] if all.all(func(arm: AvatarArm) -> bool: return arm.has_fingers()) else ["fingers"]


## Follows this pose, call `follow` of `arms` before it. The angles are in degrees with the signs of `Tracking`, `shift` is the place of
## the head in percent of the frame, `near` is its channel. `eyes` go from -1 to 1. `is_calm` limits the
## speed, `breath` is the phase from 0 to 1.
func follow(
	delta: float, angles: Vector3, shift: Vector2, near: float, eyes: Vector2, is_calm: bool,
	breath: float
) -> void:
	var target := Basis.from_euler(Vector3(
		deg_to_rad(-clampf(angles.y, -MAX_NOD, MAX_NOD)),
		deg_to_rad(clampf(angles.x, -MAX_TURN, MAX_TURN)),
		deg_to_rad(-clampf(angles.z, -MAX_TILT, MAX_TILT))
	)).get_rotation_quaternion()
	var way := 1.0 - exp(-delta / FOLLOW_S)
	var angle := rad_to_deg(_head.angle_to(target))
	if is_calm and angle * way > CALM_SPEED * delta:
		way = CALM_SPEED * delta / angle
	_head = _head.slerp(target, way).normalized()
	var lean := Vector2(
		clampf(near * LEAN_NEAR - shift.y * LEAN_DOWN, -MAX_LEAN, MAX_LEAN),
		clampf(shift.x * LEAN_SIDE, -MAX_LEAN, MAX_LEAN)
	)
	_lean = _lean.lerp(lean, minf(way, 1.0))
	_eyes = _eyes.lerp(eyes, 1.0 - exp(-delta / FOLLOW_S))
	_apply(sin(TAU * breath) * BREATH)


## Where the middle of the palm is in the character, with the axes of `Tracking.place`: a hanging arm holds
## things too. A character without that hand holds them at the side of its hips.
func hand_place(side: String) -> Transform3D:
	var arm: AvatarArm = arms[side]
	if not arm.can_follow():
		var hips := _place * _skeleton.get_bone_global_pose(_skeleton.find_bone("Hips"))
		var aside := HIPS_SIDE * Vector3(1.0 if side == "left" else -1.0, 1, 1)
		return Transform3D(Basis.IDENTITY, hips.origin + aside)
	var hand := arm.bones[2]
	return arm.palm(_turns.get(hand, Quaternion.IDENTITY), _point(hand))


## Where the head is in the character. Its turn is counted from the rest pose.
func head_place() -> Transform3D:
	return Transform3D(
		Basis(_turns["Head"]), _point("Head")
	)


func _apply(breath: float) -> void:
	var lean := Quaternion.from_euler(Vector3(deg_to_rad(_lean.x), 0, deg_to_rad(-_lean.y)))
	var body := (
		lean * Quaternion.IDENTITY.slerp(_head, BODY_PART)
		* Quaternion(Vector3.RIGHT, deg_to_rad(-breath))
	)
	var look := Quaternion.from_euler(
		Vector3(deg_to_rad(-_eyes.y * EYE_NOD), deg_to_rad(_eyes.x * EYE_TURN), 0)
	)
	_turns = {
		"Spine": lean if _body != "Spine" else body,
		_body: body,
		"Neck": body.slerp(_head, (NECK_PART - BODY_PART) / (1.0 - BODY_PART)),
		"Head": _head,
		"LeftEye": _head * look,
		"RightEye": _head * look,
	}
	for name: String in _bones:
		if _turns.has(name):
			_turn_bone(name)
	# The arms begin where the body has brought the shoulders.
	for side: String in arms:
		var arm: AvatarArm = arms[side]
		if arm.bones.is_empty():
			continue
		var down := deg_to_rad(-ARMS_DOWN if side == "left" else ARMS_DOWN)
		_turns.merge(arm.turns(
			body * Quaternion(Vector3.BACK, down), _point(arm.bones[0]), _point("Head")
		))
		for name in arm.bones:
			_turn_bone(name)


## Where the bone is in the character now.
func _point(name: String) -> Vector3:
	return (_place * _skeleton.get_bone_global_pose(_bones[name])).origin


func _turn_bone(name: String) -> void:
	var bone: int = _bones[name]
	var parent := _skeleton.get_bone_parent(bone)
	var above: Quaternion = _turns[_above[name]] if _above[name] != "" else Quaternion.IDENTITY
	var parent_now := above * _rest_of(parent)
	var now: Quaternion = _turns[name] * _rest_of(bone)
	_skeleton.set_bone_pose_rotation(bone, (parent_now.inverse() * now).normalized())


## The turn of a bone in the rest pose, in the axes of the character.
func _rest_of(bone: int) -> Quaternion:
	var turn := _place.basis.get_rotation_quaternion()
	return turn * _skeleton.get_bone_global_rest(bone).basis.get_rotation_quaternion() if bone >= 0 else turn
