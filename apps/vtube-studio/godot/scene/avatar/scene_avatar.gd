class_name SceneAvatar
extends Node3D
## The content of an "avatar" object: a character that follows the face and the hands. It loads its file by itself, the
## old character stays until the new one is ready.

## Another character is here, or it could not be loaded, see `error`.
signal model_changed

## Everything moves in steps of this length, so that nothing depends on the frame rate.
const STEP_S := 1 / 60.0
const MAX_STEPS := 6
## After a longer pause the hair does not swing from where it was.
const PAUSE_S := 0.5
## No fast turns for so long after the face is lost or found again.
const CALM_S := 0.7
const ALONE_S := 0.4
const BLINK_S := 0.2
const BLINK_EVERY := Vector2(2.5, 5.0)
## A head and a left hand without a character, so that a hat and a toy have some place.
const USUAL_HEAD := Vector3(0, 1.4, 0)
const USUAL_HAND := Vector3(0.25, 0.85, 0.1)

## Null: the character stands at rest.
var tracking: Tracking
var is_held := false
## Why the file cannot be shown, without its path. The old character is still here.
var error := ""
var path := ""  # the file that is wanted
var model: Node3D
var rig: AvatarRig
var face: AvatarFace
var springs: AvatarSprings
var poses := AvatarPoses.new()
## A pose that is being edited: the character stands in it and follows nobody. See `PoseEdit`.
var posing: AvatarMotion:
	set(value):
		posing = value
		_edited.keep(value)
		if rig != null:
			rig.poses = _edited if value != null else poses
			_left = STEP_S
var triangles := 0
var materials := 0

var _data: Dictionary = {}
var _pose := ""  # the file that is kept
var _edited := AvatarPoses.new()
var _job: AvatarLoader.Job
var _left := 0.0  # time that is less than a step
var _breath := 0.0
var _alone := 1.0  # 1: nobody moves the face
var _calm := 0.0
var _had_face := false
var _blink_in := BLINK_EVERY.x
var _random := RandomNumberGenerator.new()


func apply(data: Dictionary) -> void:
	_data = data
	if data["pose"] != _pose:
		_pose = data["pose"]
		poses.keep(AvatarMotion.open(_pose) if _pose != "" else null)
	_add_turns()
	if data["avatar"] == path:
		return
	path = data["avatar"]
	reload()


## Another content is in the file of the pose.
func reload_pose(file: String) -> void:
	if file == _pose:
		poses.keep(AvatarMotion.open(file))


## Plays the pose or the animation once, then the usual one goes on. An empty path ends what is played.
## Returns an error text, or an empty string.
func play_once(file: String) -> String:
	if file == "":
		poses.stop()
		return ""
	var motion := AvatarMotion.open(file)
	if motion == null:
		return "file '%s' %s" % [file, AvatarMotion.check(file)]
	poses.play(motion)
	return ""


## Reads the file again.
func reload() -> void:
	error = ""
	if _job != null:
		_job.is_cancelled = true
	_job = AvatarLoader.start(path)
	_job.finished.connect(_on_loaded)


func is_loading() -> bool:
	return _job != null


## Without `is_playing` nothing moves by itself, but the character still follows `tracking`.
func advance(delta: float, is_playing: bool) -> void:
	if model == null or is_held:
		return
	if delta > PAUSE_S:
		springs.rest()
	_left = minf(_left + delta, STEP_S * (MAX_STEPS + 0.5))
	var steps := floori(_left / STEP_S + 1e-4)
	if steps == 0:
		return  # the last pose is still on the screen
	_left = maxf(_left - steps * STEP_S, 0.0)
	_follow(steps * STEP_S, is_playing)
	springs.advance(steps, STEP_S, is_playing and _data["physics"])


## The place of the head of the character in this object, in metres.
func head_place() -> Transform3D:
	return rig.head_place() if rig != null else Transform3D(Basis.IDENTITY, USUAL_HEAD)


## The middle of the palm of the character in this object, in metres, see `AvatarRig.hand_place`. `side` is
## "left" or "right", as the arms follow the hands of the user.
func hand_place(side: String) -> Transform3D:
	if rig != null:
		return rig.hand_place(side)
	return Transform3D(Basis.IDENTITY, USUAL_HAND * Vector3(1.0 if side == "left" else -1.0, 1, 1))


## The own expressions of the file, see `AvatarFace.own`, or null while there is no character.
func expressions() -> Variant:
	return face.own() if face != null else null


## Parts of the face and the body that the character cannot show, for the user.
func missing() -> PackedStringArray:
	return face.missing(rig.has_eyes()) + rig.missing() if face != null else PackedStringArray()


func _follow(delta: float, is_playing: bool) -> void:
	var has_face := tracking != null and tracking.number("face") > 0.0
	if has_face != _had_face:
		_had_face = has_face
		_calm = CALM_S
	_calm = maxf(_calm - delta, 0.0)
	_alone = move_toward(_alone, 0.0 if has_face else 1.0, delta / ALONE_S)
	_breath = fposmod(_breath + delta / AvatarRig.BREATH_S, 1.0) if is_playing else 0.0
	if posing != null:
		_edited.advance(0.0, false)
		rig.stand()
		return
	poses.advance(delta, is_playing)
	var strength: float = _data["strength"]
	for side: String in rig.arms:
		_follow_hand(delta, side)
	rig.follow(
		delta,
		Vector3(_number("head_turn"), _number("head_nod"), _number("head_tilt")) * strength,
		Vector2(_number("head_x"), _number("head_y")) * strength,
		_number("head_near") * strength,
		Vector2(_number("look_x"), _number("look_y")) if not face.looks() else Vector2.ZERO,
		_calm > 0.0, _breath
	)
	var blink := _own_blink(delta) * _alone if is_playing else 0.0
	face.follow(delta, _number, strength, blink, _data["expression"], _data["mouth"])


## What scripts add to the bones, see `SceneRegistry.BONE`.
func _add_turns() -> void:
	if rig == null:
		return
	rig.added = {}
	for field: String in _data:
		if field.begins_with(SceneRegistry.BONE):
			rig.added[field.trim_prefix(SceneRegistry.BONE)] = to_turn(_data[field])


## The angles are in degrees, as everywhere in a project.
static func to_turn(angles: Array) -> Quaternion:
	return Quaternion.from_euler(SceneMath.to_vector(angles) * (PI / 180.0))


func _follow_hand(delta: float, side: String) -> void:
	var name := "hand_" + side
	var is_seen: bool = _data["hands"] and _number(name + "_seen") > 0.0
	var bends := {}
	if is_seen:
		for finger: String in AvatarArm.FINGERS:
			bends[finger] = _number("%s_%s" % [name, finger])
	(rig.arms[side] as AvatarArm).follow(
		delta, is_seen, tracking.place(name) if is_seen else Transform3D.IDENTITY,
		tracking.head_position() if is_seen else Vector3.ZERO, bends
	)


func _number(channel: String) -> float:
	return tracking.number(channel) if tracking != null else 0.0


## The eyelids of a character that nobody moves, from 0 to 1.
func _own_blink(delta: float) -> float:
	_blink_in -= delta
	if _blink_in <= -BLINK_S:
		_blink_in = _random.randf_range(BLINK_EVERY.x, BLINK_EVERY.y)
	return minf(sin(PI * -_blink_in / BLINK_S) * 1.5, 1.0) if _blink_in < 0.0 else 0.0


func _on_loaded(loaded: Node3D) -> void:
	_job = null
	if loaded == null:
		error = AvatarLoader.DAMAGED
		model_changed.emit()
		return
	if model != null:
		model.free()
	model = loaded
	add_child(model)
	var skeleton := model.get_node(AvatarLoader.SKELETON) as Skeleton3D
	var place := global_transform.affine_inverse() * skeleton.global_transform
	rig = AvatarRig.new(skeleton, place)
	rig.poses = _edited if posing != null else poses
	_add_turns()
	face = AvatarFace.new(model)
	springs = AvatarSprings.new(model, skeleton)
	_calm = 0.0
	_left = STEP_S  # it must not be seen in the pose of the file
	_count()
	model_changed.emit()


func _count() -> void:
	triangles = 0
	var seen := {}
	for part: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		if part.mesh == null:
			continue
		for i in part.mesh.get_surface_count():
			var mesh := part.mesh as ArrayMesh
			var corners := mesh.surface_get_array_index_len(i) if mesh != null else 0
			if mesh != null and corners == 0:
				corners = mesh.surface_get_array_len(i)
			triangles += corners / 3
			seen[part.get_active_material(i)] = true
	materials = seen.size()


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and _job != null:
		_job.is_cancelled = true
