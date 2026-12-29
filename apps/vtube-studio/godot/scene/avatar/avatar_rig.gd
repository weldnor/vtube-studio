class_name AvatarRig
extends RefCounted
## Bones of a character. From the first to the last: the pose or the animation, see `AvatarPoses`, on top of
## it the head, the neck and the body follow the user, then the arms, see `AvatarArm`, and then come the
## turns that scripts add. All turns are counted
## from the rest pose in the axes of the character, who looks along +Z, so the axes of single bones do
## not matter.

## Parts of the turn of the head. The head itself makes the rest of it.
const BODY_PART := 0.15
const NECK_PART := 0.4  # together with the body
## Degrees to the sides, up and down, to the shoulder.
const MAX_TURN := 70.0
const MAX_NOD := 45.0
const MAX_TILT := 40.0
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
var poses := AvatarPoses.new()
## Name of a bone -> Quaternion inside of the bone above, over everything else.
var added: Dictionary = {}

var _skeleton: Skeleton3D
var _place := Transform3D.IDENTITY
var _bones: Dictionary = {}  # name -> index, parents first
var _above: Dictionary = {}  # name -> the nearest bone of `_bones` above it, or an empty string
var _absent: Dictionary = {}  # name -> bones between it and `_above` that a pose may have, and the file not
var _of_arm: Dictionary = {}  # "left" and "right" -> names of the bones from the upper arm on
var _hips_rest := Vector3.ZERO  # in the character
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
	for side in Protocol.HAND_SIDES:
		arms[side] = AvatarArm.new(skeleton, place, side)
		_of_arm[side] = PackedStringArray()
	_find_bones()
	_hips_rest = (place * skeleton.get_bone_global_rest(skeleton.find_bone("Hips"))).origin
	_apply(0.0)


func _find_bones() -> void:
	var profile := SkeletonProfileHumanoid.new()
	var depths := {}
	for i in profile.bone_size:
		var name := String(profile.get_bone_name(i))
		var bone := _skeleton.find_bone(name)
		if name == "Root" or bone < 0:
			continue
		depths[name] = 0
		while _skeleton.get_bone_parent(bone) >= 0:
			bone = _skeleton.get_bone_parent(bone)
			depths[name] += 1
	var names := depths.keys()
	names.sort_custom(func(a: String, b: String) -> bool: return depths[a] < depths[b])
	for name: String in names:
		_bones[name] = _skeleton.find_bone(name)
		var above := ""
		var bone := _skeleton.get_bone_parent(_bones[name])
		while bone >= 0 and above == "":
			above = _skeleton.get_bone_name(bone) if _bones.has(_skeleton.get_bone_name(bone)) else ""
			bone = _skeleton.get_bone_parent(bone)
		_above[name] = above
		var absent: PackedStringArray = []
		var usual := String(profile.get_bone_parent(profile.find_bone(name)))
		while usual not in ["", "Root"] and not depths.has(usual):
			absent.insert(0, usual)
			usual = String(profile.get_bone_parent(profile.find_bone(usual)))
		if not absent.is_empty():
			_absent[name] = absent
		for side: String in _of_arm:
			if name == side.capitalize() + "UpperArm" or above != "" and above in _of_arm[side]:
				_of_arm[side].append(name)


## Names of the bones that can be turned, parents first.
func bones() -> PackedStringArray:
	return PackedStringArray(_bones.keys())


## The nearest bone above that can be turned, or an empty string.
func above(name: String) -> String:
	return _above[name]


## Where the skeleton is in the character.
func place() -> Transform3D:
	return _place


## Over the floor, without a pose, in metres.
func hips_height() -> float:
	return _hips_rest.y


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


## Only the pose, without the user.
func stand() -> void:
	_head = Quaternion.IDENTITY
	_lean = Vector2.ZERO
	_eyes = Vector2.ZERO
	_apply(0.0, false)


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


## Where the bone is in the character, with the axes in which its own turn is counted: those of the bone
## above it.
func bone_place(name: String) -> Transform3D:
	return Transform3D(Basis(_above_turn(name)), _point(name))


## Where the head is in the character. Its turn is counted from the rest pose.
func head_place() -> Transform3D:
	return Transform3D(
		Basis(_turns["Head"]), _point("Head")
	)


func _apply(breath: float, has_hands := true) -> void:
	var lean := Quaternion.from_euler(Vector3(deg_to_rad(_lean.x), 0, deg_to_rad(-_lean.y)))
	var body := (
		lean * Quaternion.IDENTITY.slerp(_head, BODY_PART)
		* Quaternion(Vector3.RIGHT, deg_to_rad(-breath))
	)
	var look := Quaternion.from_euler(
		Vector3(deg_to_rad(-_eyes.y * EYE_NOD), deg_to_rad(_eyes.x * EYE_TURN), 0)
	)
	var followed := {
		"Spine": lean if _body != "Spine" else body,
		_body: body,
		"Neck": body.slerp(_head, (NECK_PART - BODY_PART) / (1.0 - BODY_PART)),
		"Head": _head,
		"LeftEye": _head * look,
		"RightEye": _head * look,
	}
	_turns = {}
	_move_hips()
	for name: String in _bones:
		if name in _of_arm["left"] or name in _of_arm["right"]:
			continue
		var turn := pose_of(name)
		if followed.has(name):
			turn *= _followed_above(name, followed).inverse() * followed[name]
		_turn_bone(name, _above_turn(name) * turn)
	# The arms begin where the body has brought the shoulders.
	for side: String in arms:
		_turn_arm(side, 1.0 - poses.arm(side) if has_hands else 0.0)


## What the nearest bone above has got from the user.
func _followed_above(name: String, followed: Dictionary) -> Quaternion:
	var above: String = _above[name]
	while above != "" and not followed.has(above):
		above = _above[above]
	return followed.get(above, Quaternion.IDENTITY)


## `strength` is how much the arm follows the hand of the user.
func _turn_arm(side: String, strength: float) -> void:
	var arm: AvatarArm = arms[side]
	var names: PackedStringArray = _of_arm[side]
	if names.is_empty():
		return
	var turns := {}
	for name in names:
		turns[name] = turns.get(_above[name], _above_turn(name)) * pose_of(name)
	# The user is in front of a character that has turned away too, but not under one that bends.
	var facing: Vector3 = (_turns["Hips"] as Quaternion) * Vector3.BACK
	var yaw := Quaternion(Vector3.UP, atan2(facing.x, facing.z))
	turns.merge(
		arm.turns(turns, _point(arm.bones[0]), _point("Head"), yaw, strength), true
	)
	for name in names:
		var above: Variant = turns.get(_above[name])
		var own: Quaternion = turns[name]
		if above != null:
			own = _turns[_above[name]] * above.inverse() * own
		_turn_bone(name, own)


## From the pose. A bone that the character does not have gives its turn to the next one.
func pose_of(name: String, shown := poses) -> Quaternion:
	var result := Quaternion.IDENTITY
	for absent: String in _absent.get(name, []):
		result *= shown.turn(absent)
	return result * shown.turn(name)


func _above_turn(name: String) -> Quaternion:
	return _turns.get(_above[name], Quaternion.IDENTITY)


func _move_hips() -> void:
	var bone: int = _bones["Hips"]
	var parent := _skeleton.get_bone_parent(bone)
	var above := _place * (_skeleton.get_bone_global_rest(parent) if parent >= 0 else Transform3D.IDENTITY)
	var at := _hips_rest + poses.hips() * _hips_rest.y
	_skeleton.set_bone_pose_position(bone, above.affine_inverse() * at)


## Where the bone is in the character now.
func _point(name: String) -> Vector3:
	return (_place * _skeleton.get_bone_global_pose(_bones[name])).origin


## `turn` is from the rest pose, without what scripts add.
func _turn_bone(name: String, turn: Quaternion) -> void:
	if added.has(name):
		turn *= added[name]
	_turns[name] = turn.normalized()
	var bone: int = _bones[name]
	var parent_now := _above_turn(name) * _rest_of(_skeleton.get_bone_parent(bone))
	var now: Quaternion = _turns[name] * _rest_of(bone)
	_skeleton.set_bone_pose_rotation(bone, (parent_now.inverse() * now).normalized())


## The turn of a bone in the rest pose, in the axes of the character.
func _rest_of(bone: int) -> Quaternion:
	var turn := _place.basis.get_rotation_quaternion()
	return turn * _skeleton.get_bone_global_rest(bone).basis.get_rotation_quaternion() if bone >= 0 else turn
