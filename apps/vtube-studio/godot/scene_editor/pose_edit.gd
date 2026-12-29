class_name PoseEdit
extends RefCounted
## A pose of an avatar that the user is making in the scene editor. It is not a part of the project until
## it is saved as a file. Angles are in degrees, counted from the T pose inside of the bone above.

## Another bone is chosen, something is turned, or the editing began or ended.
signal changed

const MAX_UNDO := 100
const MAX_ANGLE := 180.0
const HIPS := "Hips"
## The tracking moves them.
const LEFT_OUT: Array[String] = ["LeftEye", "RightEye", "Jaw"]
const FINGERS: Array[String] = ["Thumb", "Index", "Middle", "Ring", "Little"]

var is_open := false
## The chosen bone, or an empty text.
var bone := ""
## Whether there is something to save.
var is_changed := false

var _edit: SceneEdit
var _owner: Array = []  # scene, object, character and file that the pose is for
var _turns: Dictionary = {}  # name of a bone -> [x, y, z]
var _shift: Array = [0.0, 0.0, 0.0]  # of the hips, centimetres
var _hips_height := 1.0  # metres
var _past: Array = []  # [turns, shift, bone] before every change
var _future: Array = []
var _is_dragging := false
var _motion: AvatarMotion


func _init(edit: SceneEdit) -> void:
	_edit = edit


## Begins with the pose that the avatar keeps, or goes on with the one that was not saved.
func open(avatar: SceneAvatar) -> void:
	if avatar == null or avatar.rig == null:
		return
	var value := _file()
	var wanted := [_edit.scene, _edit.selected, avatar.path, value]
	if wanted != _owner or not is_changed:
		_owner = wanted
		var poses := AvatarPoses.new()
		poses.keep(AvatarMotion.open(_edit.model.files.resolve(value)) if value != "" else null)
		poses.advance(0.0, false)
		_hips_height = avatar.rig.hips_height()
		_turns = {}
		for name in avatar.rig.bones():
			if name not in LEFT_OUT:
				_turns[name] = _angles(avatar.rig.pose_of(name, poses))
		_shift = SceneMath.to_fields(Transform3D(Basis.IDENTITY, poses.hips() * _hips_height * 100.0), false)["position"]
		_past.clear()
		_future.clear()
		is_changed = false
		bone = ""
	is_open = true
	_tell()


## Hides the editor of the pose, and `open` goes on with it.
func leave() -> void:
	if is_open:
		is_open = false
		_is_dragging = false
		changed.emit()


## Forgets what was not saved.
func cancel() -> void:
	is_changed = false
	leave()


## Whether the pose still belongs to what is selected.
func fits() -> bool:
	return is_open and _owner.slice(0, 2) == [_edit.scene, _edit.selected] and _owner[3] == _file()


func bones() -> PackedStringArray:
	return PackedStringArray(_turns.keys())


func select(name: String) -> void:
	if name != bone:
		bone = name
		changed.emit()


## Fields for `Gizmo` and the panel.
func values() -> Dictionary:
	return {
		"position": _shift if bone == HIPS else [0.0, 0.0, 0.0], "scale": 1.0,
		"rotation": _turns.get(bone, [0.0, 0.0, 0.0]),
	}


## Takes "rotation" of the chosen bone, and "position" of the hips.
func set_values(fields: Dictionary) -> void:
	if not _turns.has(bone):
		return
	if not _is_dragging:
		_remember()
	if fields.has("rotation"):
		_turns[bone] = fields["rotation"].duplicate()
	if fields.has("position") and bone == HIPS:
		_shift = fields["position"].duplicate()
	_change()


## Everything until `end_drag` is one step for `undo`.
func begin_drag() -> void:
	_remember()
	_is_dragging = true


func end_drag() -> void:
	_is_dragging = false


## The chosen bone goes back to the T pose, and an arm hangs.
func reset_bone() -> void:
	if _turns.has(bone):
		set_values({"rotation": _usual(bone), "position": [0.0, 0.0, 0.0]})


func reset_all() -> void:
	_remember()
	for name: String in _turns:
		_turns[name] = _usual(name)
	_shift = [0.0, 0.0, 0.0]
	_change()


## The name of the same bone on the other side, or an empty text.
func other_side(name: String) -> String:
	for pair: Array in [["Left", "Right"], ["Right", "Left"]]:
		if name.begins_with(pair[0]) and _turns.has(pair[1] + name.trim_prefix(pair[0])):
			return pair[1] + name.trim_prefix(pair[0])
	return ""


## The whole arm or leg of the other side does the same as the one with the chosen bone.
func copy_to_other_side() -> void:
	if other_side(bone) == "":
		return
	_remember()
	var is_leg := _is_of_leg(bone)
	var side := "Left" if bone.begins_with("Left") else "Right"
	for name: String in _turns.keys():
		if name.begins_with(side) and _is_of_leg(name) == is_leg and other_side(name) != "":
			var turn := SceneAvatar.to_turn(_turns[name])
			_turns[other_side(name)] = _angles(Quaternion(turn.x, -turn.y, -turn.z, turn.w))
	_change()


func can_undo() -> bool:
	return not _past.is_empty()


func undo() -> void:
	_go(_past, _future)


func redo() -> void:
	_go(_future, _past)


## The pose as it is now. The same object until something changes.
func motion() -> AvatarMotion:
	if _motion == null:
		var turns := {}
		for name: String in _turns:
			turns[name] = SceneAvatar.to_turn(_turns[name])
		_motion = AvatarMotion.from_pose(turns, _hips_shift())
	return _motion


## The name for the file: that of the kept pose if it can be written again.
func usual_name() -> String:
	return _file().get_file().get_basename() if _is_own_pose() else "pose"


## Saves the pose into "assets" and gives it to the avatar. Another file with this name stays. Returns an
## error text, or an empty string.
func save(name: String, avatar: SceneAvatar) -> String:
	name = name.strip_edges().trim_suffix(".vrma").validate_filename().trim_prefix(".")
	if name == "":
		return "Give the pose a name."
	if avatar == null or avatar.model == null:
		return "The character is not loaded."
	var files := _edit.model.files
	var path := ProjectFiles.ASSETS.path_join(name + ".vrma")
	if _is_own_pose() and name == usual_name():
		path = _file()
	else:
		var number := 2
		while FileAccess.file_exists(files.resolve(path)):
			path = ProjectFiles.ASSETS.path_join("%s_%d.vrma" % [name, number])
			number += 1
	var turns := {}
	for each: String in _turns:
		turns[each] = SceneAvatar.to_turn(_turns[each])
	var skeleton := avatar.model.get_node(AvatarLoader.SKELETON) as Skeleton3D
	var error := files.write_pose(
		path, AvatarMotion.write_pose(turns, _hips_shift(), skeleton, avatar.rig.place())
	)
	if error != "":
		return error.left(1).to_upper() + error.substr(1) + "."
	cancel()
	_edit.set_values({"pose": path})
	return ""


## Fingers are shown only when they are needed.
static func is_finger(name: String) -> bool:
	return FINGERS.any(func(finger: String) -> bool: return finger in name)


## The side of an arm from the hand on, or an empty text.
static func hand_side(name: String) -> String:
	if is_finger(name) or name.ends_with("Hand"):
		return "Left" if name.begins_with("Left") else "Right"
	return ""


static func _is_of_leg(name: String) -> bool:
	return name.ends_with("Leg") or name.ends_with("Foot") or name.ends_with("Toes")


func _file() -> String:
	return str(_edit.object().get("pose", ""))


func _is_own_pose() -> bool:
	var value := _file()
	if value == "" or value.begins_with(Assets.BUILTIN) or value.is_absolute_path():
		return false
	var kept := AvatarMotion.open(_edit.model.files.resolve(value))
	return kept != null and kept.length == 0.0


func _hips_shift() -> Vector3:
	return SceneMath.to_vector(_shift) / 100.0 / _hips_height


func _remember() -> void:
	_past.append(_now())
	if _past.size() > MAX_UNDO:
		_past.pop_front()
	_future.clear()


func _now() -> Array:
	return [_turns.duplicate(true), _shift.duplicate(), bone]


func _go(from: Array, to: Array) -> void:
	if from.is_empty() or _is_dragging:
		return
	to.append(_now())
	var state: Array = from.pop_back()
	_turns = state[0]
	_shift = state[1]
	bone = state[2]
	_change()


func _change() -> void:
	is_changed = true
	_tell()


func _tell() -> void:
	_motion = null
	changed.emit()


static func _usual(name: String) -> Array:
	return [0.0, 0.0, float(AvatarPoses.HANGING.get(name, 0.0))]


static func _angles(turn: Quaternion) -> Array:
	return SceneMath.to_fields(Transform3D(Basis(turn), Vector3.ZERO), false)["rotation"].map(
		func(angle: float) -> float: return snappedf(angle, 0.01) + 0.0
	)
