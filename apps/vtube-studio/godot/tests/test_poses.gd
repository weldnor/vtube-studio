extends "res://tests/test_avatars.gd"
## Poses and animations of characters: files, the ways between them, and what the tracking and scripts add.

const WAVE := "res://assets/poses/wave.vrma"
const SIT := "res://assets/poses/sit.vrma"
const DANCE := "res://assets/poses/dance.vrma"
const HIPS := "res://assets/poses/hands_on_hips.vrma"

var file := OS.get_cache_dir().path_join("vtube-poses-%d.vrma" % OS.get_process_id())


## Time without a face.
func wait(seconds: float) -> void:
	await go([], {}, seconds)


## A file with the hips and a head, whose turns in the T pose are `hips_rest` and `head_rest`. `output` are the
## values of the head as the file has them, of the type `component`.
func write_file(
	output: PackedByteArray, component := 5126, interpolation := "LINEAR", count := 2,
	hips_rest := Quaternion.IDENTITY, head_rest := Quaternion.IDENTITY, change := Callable()
) -> void:
	var times := PackedFloat32Array([0.0, 1.0]).to_byte_array()
	var list := func(turn: Quaternion) -> Array: return [turn.x, turn.y, turn.z, turn.w]
	var json := {
		"asset": {"version": "2.0"},
		"extensions": {"VRMC_vrm_animation": {"specVersion": "1.0", "humanoid": {"humanBones": {
			"hips": {"node": 0}, "head": {"node": 1},
		}}}},
		"nodes": [
			{"translation": [0, 1, 0], "rotation": list.call(hips_rest), "children": [1]},
			{"translation": [0, 0.5, 0], "rotation": list.call(head_rest)},
		],
		"animations": [{
			"channels": [{"sampler": 0, "target": {"node": 1, "path": "rotation"}}],
			"samplers": [{"input": 0, "output": 1, "interpolation": interpolation}],
		}],
		"accessors": [
			{"bufferView": 0, "componentType": 5126, "count": 2, "type": "SCALAR"},
			{"bufferView": 1, "componentType": component, "count": count, "type": "VEC4", "normalized": true},
		],
		"bufferViews": [
			{"buffer": 0, "byteOffset": 0, "byteLength": times.size()},
			{"buffer": 0, "byteOffset": times.size(), "byteLength": output.size()},
		],
		"buffers": [{"byteLength": times.size() + output.size()}],
	}
	if change.is_valid():
		change.call(json)
	var text := JSON.stringify(json).to_utf8_buffer()
	while text.size() % 4 != 0:
		text.append(0x20)
	var target := FileAccess.open(file, FileAccess.WRITE)
	target.store_buffer("glTF".to_ascii_buffer())
	for number: int in [2, 28 + text.size() + times.size() + output.size(), text.size(), 0x4E4F534A]:
		target.store_32(number)
	target.store_buffer(text)
	target.store_32(times.size() + output.size())
	target.store_32(0x004E4942)
	target.store_buffer(times + output)
	target.close()
	AvatarMotion.forget(file)


func numbers(turns: Array) -> PackedFloat32Array:
	var result: PackedFloat32Array = []
	for turn: Quaternion in turns:
		result.append_array([turn.x, turn.y, turn.z, turn.w])
	return result


func test_files_of_all_kinds() -> void:
	var quarter := Quaternion(Vector3.UP, PI / 2)
	var middle := func() -> float:
		var motion := AvatarMotion.open(file)
		check(motion != null, "opens: %s" % AvatarMotion.check(file))
		return rad_to_deg((motion.turns["Head"].at(0.5) as Quaternion).get_euler().y) if motion != null else 0.0
	write_file(numbers([Quaternion.IDENTITY, quarter]).to_byte_array())
	near(middle.call(), 45, 0.1, "straight")
	check_eq(AvatarMotion.open(file).length, 1.0, "length")
	write_file(numbers([Quaternion.IDENTITY, quarter]).to_byte_array(), 5126, "STEP")
	near(middle.call(), 0, 0.1, "in steps")
	var none := Quaternion(0, 0, 0, 0)
	write_file(
		numbers([none, Quaternion.IDENTITY, none, none, quarter, none]).to_byte_array(),
		5126, "CUBICSPLINE", 6
	)
	near(middle.call(), 45, 0.5, "a curve")
	var small: PackedByteArray = []
	small.resize(16)
	for i in 8:
		small.encode_s16(i * 2, roundi(numbers([Quaternion.IDENTITY, quarter])[i] * 32767))
	write_file(small, 5122)
	near(middle.call(), 45, 0.1, "whole numbers")

	# The T pose of the file may have its own axes: the turn must be the same in those of the character.
	var hips := Quaternion.from_euler(Vector3(0.3, 1.2, -0.4))
	var head := Quaternion.from_euler(Vector3(-1.0, 0.2, 0.7))
	var world := hips * head
	var own := func(turn: Quaternion) -> Quaternion: return hips.inverse() * turn * world
	write_file(
		numbers([own.call(Quaternion.IDENTITY), own.call(quarter)]).to_byte_array(), 5126, "LINEAR", 2, hips, head
	)
	near(middle.call(), 45, 0.1, "other axes")
	DirAccess.remove_absolute(file)


func test_wrong_files_are_refused() -> void:
	var good := numbers([Quaternion.IDENTITY, Quaternion.IDENTITY]).to_byte_array()
	for change: Callable in [
		func(json: Dictionary) -> void: json["accessors"][1]["count"] = 200,
		func(json: Dictionary) -> void: json["accessors"][1]["bufferView"] = 9,
		func(json: Dictionary) -> void: json["bufferViews"][1]["byteOffset"] = 1000000,
		func(json: Dictionary) -> void: json["accessors"][1]["type"] = "VEC3",
		func(json: Dictionary) -> void: json["animations"][0]["samplers"] = 5,
	]:
		write_file(good, 5126, "LINEAR", 2, Quaternion.IDENTITY, Quaternion.IDENTITY, change)
		check_eq(AvatarMotion.check(file), AvatarMotion.DAMAGED, "damaged")
	for change: Callable in [
		func(json: Dictionary) -> void: json["extensions"] = {},
		func(json: Dictionary) -> void: json["extensions"]["VRMC_vrm_animation"]["humanoid"] = [],
		func(json: Dictionary) -> void: json.erase("animations"),
		func(json: Dictionary) -> void: json["nodes"] = {},
		func(json: Dictionary) -> void: json["animations"][0]["channels"] = [3, {"target": 1}],
	]:
		write_file(good, 5126, "LINEAR", 2, Quaternion.IDENTITY, Quaternion.IDENTITY, change)
		check_eq(AvatarMotion.check(file), AvatarMotion.NOT_VRMA, "something else")
	write_file(
		good, 5126, "LINEAR", 2, Quaternion.IDENTITY, Quaternion.IDENTITY,
		func(json: Dictionary) -> void: json["nodes"][1]["children"] = [0]
	)
	AvatarMotion.check(file)  # a circle must end
	check_eq(AvatarMotion.check("res://tests/not_a_character.bin"), AvatarMotion.NOT_VRMA, "without a character")
	check_eq(AvatarMotion.check(GODETTE), AvatarMotion.NOT_VRMA, "a character")
	check_eq(AvatarMotion.check("res://no.vrma"), AvatarMotion.DAMAGED, "no file")
	DirAccess.remove_absolute(file)


func test_built_in_poses() -> void:
	var files := ModelLibrary.built_in_poses()
	check(files.size() >= 8, "there are some: %s" % files)
	for path in files:
		check_eq(AvatarMotion.check(Assets.resolve(path, "")), "", path)
	await open(SIMPLE)
	for path in files:
		runtime.apply(scene_of(SIMPLE, {"pose": Assets.resolve(path, "")}))
		await wait(1.0)
		for side: String in ["Left", "Right"]:
			var bend := (
				turn_of(side + "Hand") * turn_of(side + "LowerArm").inverse()
			).get_rotation_quaternion()
			var angle := rad_to_deg(bend.angle_to(Quaternion.IDENTITY))
			check(angle < 95.0, "%s: the wrist is bent by %s" % [path, angle])
	close()


func test_a_kept_pose_and_the_face() -> void:
	for avatar_file: String in [GODETTE, SIMPLE]:
		tracking = Tracking.new()
		await open(avatar_file)
		await wait(1.0)
		var standing := point_of("Hips").y
		var hat: Vector3 = runtime.objects["hat"].pivot.global_position
		runtime.apply(scene_of(avatar_file, {"pose": SIT}))
		await wait(1.0)
		check(point_of("Hips").y < standing * 0.7, avatar_file + " sits")
		var thigh := turn_of("LeftUpperLeg") * Vector3.DOWN
		check(thigh.z > 0.95, "the legs are in front: %s" % thigh)
		var moved: Vector3 = runtime.objects["hat"].pivot.global_position
		check(moved.y < hat.y - standing * 0.3, "the hat goes with the head")
		await go(Faces.matrix(30))
		near(angles_of("Head").y, 30, 3, "the head follows the user")
		runtime.apply(scene_of(avatar_file))
		await go(Faces.matrix())
		near(point_of("Hips").y, standing, 0.001, "stands again")
		close()


func test_hands_of_the_user_are_over_a_kept_pose_but_under_a_played_one() -> void:
	await open(GODETTE, {"pose": HIPS})
	await hold({})
	var kept := point_of("LeftHand")
	var one := {"left": palm(Vector3(28, -8, -45), Vector3.UP, Vector3.BACK)}
	await hold(one)
	var followed := point_of("LeftHand")
	check(followed.distance_to(kept) > 0.2, "the arm follows the hand")
	check_eq(avatar().play_once("res://assets/poses/clap.vrma"), "", "play")
	await hold(one, {}, 1.0)
	check(point_of("LeftHand").distance_to(followed) > 0.1, "claps")
	await hold(one, {}, 2.5)
	check(point_of("LeftHand").distance_to(followed) < 0.02, "and follows again")
	await hold({})
	check(point_of("LeftHand").distance_to(kept) < 0.01, "the hand is on the hip")
	close()


func test_a_played_animation_ends_and_nothing_jumps() -> void:
	await open(GODETTE, {"pose": SIT})
	await wait(1.0)
	var rest := point_of("RightHand")
	var last := rest
	var fastest := 0.0
	var highest := rest.y
	var length := AvatarMotion.open(WAVE).length
	for i in roundi((length + 1.0) * 30):
		if i == 5:
			avatar().play_once(WAVE)
		if i == 20:
			avatar().play_once(WAVE)  # again, in the middle
		step([], {})
		fastest = maxf(fastest, point_of("RightHand").distance_to(last))
		last = point_of("RightHand")
		highest = maxf(highest, last.y)
		check(point_of("Hips").y < 0.4, "sits all the time")
		await tree.process_frame
	check(highest > point_of("Neck").y, "the hand was up")
	check(fastest < 0.09, "no jumps: %s m in a frame" % fastest)
	await wait(1.0)
	check(point_of("RightHand").distance_to(rest) < 0.02, "back on the knee")
	check(not avatar().poses.is_playing_once(), "it is over")
	avatar().play_once(HIPS)
	await wait(1.0)
	check(point_of("RightHand").distance_to(rest) > 0.05, "a pose stays for a while")
	await wait(AvatarPoses.POSE_S)
	check(point_of("RightHand").distance_to(rest) < 0.02, "and ends")
	close()


func test_an_animation_goes_round() -> void:
	await open(SIMPLE, {"pose": DANCE})
	var length := AvatarMotion.open(DANCE).length
	await wait(0.6)
	var first := turn_of("LeftUpperArm")
	await wait(length / 4.0)
	check(not turn_of("LeftUpperArm").is_equal_approx(first), "it moves")
	await wait(length * 0.75)
	var angle := first.get_rotation_quaternion().angle_to(turn_of("LeftUpperArm").get_rotation_quaternion())
	check(rad_to_deg(angle) < 12.0, "the same after its length: %s" % rad_to_deg(angle))
	# The editor shows the first moment.
	runtime.is_playing = false
	await wait(0.3)
	first = turn_of("LeftUpperArm")
	await wait(0.3)
	check(turn_of("LeftUpperArm").is_equal_approx(first), "stands still")
	close()


func test_scripts_add_to_everything() -> void:
	await open(GODETTE)
	await go(Faces.matrix(20))
	runtime.set_temporary({"me": {"bone:Head": [0.0, 25.0, 0.0], "bone:LeftUpperArm": [0.0, 0.0, 70.0]}})
	await go(Faces.matrix(20))
	near(angles_of("Head").y, 45, 3, "over the tracking")
	var arm := turn_of("LeftUpperArm") * Vector3.RIGHT
	check(arm.y > -0.2, "the arm is raised: %s" % arm)
	check((turn_of("LeftLowerArm") * Vector3.RIGHT).y > -0.2, "together with the forearm")
	var hat: Node3D = runtime.objects["head"].pivot
	near(rad_to_deg(hat.global_basis.get_euler().y), 45, 3, "and the hat")
	runtime.set_temporary({})
	await go(Faces.matrix(20))
	near(angles_of("Head").y, 20, 3, "taken back")
	close()


func test_a_bone_that_the_character_does_not_have() -> void:
	# `simple` has no upper chest: the neck and the arms must still get its turn.
	await open(SIMPLE)
	var turn := Quaternion(Vector3.UP, deg_to_rad(30))
	avatar().poses.keep(AvatarMotion.from_pose({"UpperChest": turn}))
	await wait(1.0)
	near(angles_of("Head").y, 30, 0.5, "the head")
	near(angles_of("Chest").y, 0, 0.5, "not the chest")
	close()


func test_a_written_pose_is_the_same() -> void:
	await open(GODETTE)
	var rig := avatar().rig
	var pose := {
		"Head": Quaternion.from_euler(Vector3(0.3, -0.4, 0.2)),
		"LeftUpperArm": Quaternion.from_euler(Vector3(0.5, 0.1, -1.0)),
	}
	var skeleton := avatar().model.get_node(AvatarLoader.SKELETON) as Skeleton3D
	var target := FileAccess.open(file, FileAccess.WRITE)
	target.store_buffer(AvatarMotion.write_pose(pose, Vector3(0.1, -0.3, 0.0), skeleton, rig.place()))
	target.close()
	AvatarMotion.forget(file)
	check_eq(AvatarMotion.check(file), "", "it can be read")
	var motion := AvatarMotion.open(file)
	check_eq(motion.length, 0.0, "a pose")
	for name: String in pose:
		var angle: float = (motion.turns[name].at(0.0) as Quaternion).angle_to(pose[name])
		check(angle < 0.002, "%s: %s" % [name, angle])
	check((motion.hips.at(0.0) as Vector3).distance_to(Vector3(0.1, -0.3, 0.0)) < 0.001, "the hips")
	# Other programs read it as an ordinary glTF file.
	check_eq(GLTFDocument.new().append_from_file(file, GLTFState.new()), OK, "a glTF file")
	DirAccess.remove_absolute(file)
	close()
