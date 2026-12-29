extends TestCase
## Characters: loading, bones, faces, hair and things on the head. Time is given by the tests.

const Faces := preload("res://tests/test_tracking.gd")
const GODETTE := "res://assets/avatars/godette.vrm"  # VRM 0.x, has hair
const PERFECT := "res://tests/avatars/perfect.vrm"  # VRM 1.0 with all expressions of ARKit
const SIMPLE := "res://tests/avatars/simple.vrm"  # VRM 1.0, "aa", "blink", "Glasses" and "Blush"

var tracking := Tracking.new()
var runtime: SceneRuntime
var now := 10.0


## The character is `me` with a hat; `more` are other fields of it, `others` are more objects.
func scene_of(file: String, more: Dictionary = {}, others: Array = []) -> Dictionary:
	var objects := [
		{"id": "camera", "type": "camera", "position": [0, 0, 80]},
		{"id": "me", "type": "avatar", "avatar": "builtin:avatars/godette.vrm", "appear": "none"},
		{"id": "head", "type": "head", "parent": "me"},
		{
			"id": "hat", "type": "model", "model": "builtin:hats/santa_hat.glb", "parent": "head",
			"appear": "none",
		},
	]
	objects[1].merge(more, true)
	objects.append_array(others)
	var checker := SceneChecker.new()
	var data := {"id": "main", "camera": "camera", "background": "#203040", "objects": objects}
	var scene: Dictionary = checker.check([data], "")["main"]
	check(checker.problems.is_empty(), "problems: %s" % str(checker.problems))
	scene["objects"][1]["avatar"] = file
	return scene


func avatar() -> SceneAvatar:
	return runtime.objects["me"].content


func open(file: String, more: Dictionary = {}, others: Array = []) -> void:
	runtime = SceneRuntime.new()
	runtime.tracking = tracking
	tree.root.add_child(runtime)
	check_eq(runtime.apply(scene_of(file, more, others)), "", "apply")
	check(await until(func() -> bool: return not avatar().is_loading(), 20000), "loaded " + file)
	check_eq(avatar().error, "", "error")


func close() -> void:
	runtime.free()


## The same face for some time. Without a face when `pose` is empty.
func go(pose: PackedFloat32Array, face: Dictionary = {}, seconds := 1.5, fps := 30) -> void:
	for i in roundi(seconds * fps):
		step(pose, face, fps)
		await tree.process_frame


func step(pose: PackedFloat32Array, face: Dictionary = {}, fps := 30) -> void:
	now += 1.0 / fps
	if not pose.is_empty():
		tracking.receive_pose(pose, true)
		tracking.receive_expression(Faces.movements(face), true)
	tracking.advance(now)
	runtime.advance(1.0 / fps)


## How the bone is turned from the rest pose in the axes of the scene.
func turn_of(bone: String) -> Basis:
	var skeleton := avatar().model.get_node(AvatarLoader.SKELETON) as Skeleton3D
	var index := skeleton.find_bone(bone)
	var place := skeleton.global_transform.basis.orthonormalized()
	var rest := place * skeleton.get_bone_global_rest(index).basis.orthonormalized()
	return place * skeleton.get_bone_global_pose(index).basis.orthonormalized() * rest.inverse()


func angles_of(bone: String) -> Vector3:
	return turn_of(bone).get_euler() * (180.0 / PI)


func near(value: float, expected: float, error: float, message: String) -> void:
	check(absf(value - expected) <= error, "%s: %.2f, expected %.2f" % [message, value, expected])


func shape(name: String) -> float:
	var mesh := avatar().model.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	return mesh.get_blend_shape_value(mesh.find_blend_shape_by_name("shape_" + name))


func test_both_versions_follow_the_head() -> void:
	for file: String in [GODETTE, SIMPLE]:
		tracking = Tracking.new()
		await open(file)
		near(avatar().head_place().origin.x, 0.0, 0.01, "stands straight")
		await go(Faces.matrix(30))
		near(angles_of("Head").y, 30, 3, file + " to the right of the picture")
		var neck := angles_of("Neck").y
		check(neck > 5.0 and neck < 20.0, "the neck helps: %s" % neck)
		await go(Faces.matrix(0, 20))
		near(angles_of("Head").x, -20, 3, file + " up")
		await go(Faces.matrix(0, 0, 20))
		near(angles_of("Head").z, -20, 3, file + " clockwise")
		await go(Faces.matrix(85))
		near(angles_of("Head").y, AvatarRig.MAX_TURN, 1, file + " has a limit")
		# The arms hang, and the character looks at the viewer.
		var left := turn_of("LeftUpperArm") * Vector3.RIGHT
		check(left.y < -0.85, "the left arm hangs: %s" % left)
		check(turn_of("RightUpperArm") * Vector3.LEFT * Vector3.UP < Vector3.ZERO, "the right arm hangs")
		await go(Faces.matrix())
		check((turn_of("Head") * Vector3.BACK).z > 0.99, "looks at the viewer")
		close()


func test_wrong_pose_and_strength() -> void:
	await open(SIMPLE)
	await go(Faces.matrix())
	step(Faces.matrix(150))
	for i in 5:
		step(Faces.matrix())
		check(absf(angles_of("Head").y) <= AvatarRig.MAX_TURN + 0.1, "one wrong frame")
	runtime.apply(scene_of(SIMPLE, {"strength": 0.5}))
	await go(Faces.matrix(30))
	near(angles_of("Head").y, 15, 2, "half of the strength")
	runtime.apply(scene_of(SIMPLE, {"strength": 2.0}))
	await go(Faces.matrix(30))
	near(angles_of("Head").y, 60, 3, "twice as strong")
	# Moving in the frame leans the body, the head stays as it is.
	runtime.apply(scene_of(SIMPLE))
	await go(Faces.matrix(0, 0, 0, Vector3(12, 0, -60)))
	check(angles_of("Spine").z < -3.0, "leans to the right: %s" % angles_of("Spine"))
	close()


func test_calibration_moves_the_rest() -> void:
	await open(SIMPLE)
	await go(Faces.matrix(25))
	check_eq(tracking.set_neutral(), "", "calibrated")
	await go(Faces.matrix(25))
	near(angles_of("Head").y, 0, 1, "looks at the monitor")
	close()


func test_common_expressions() -> void:
	await open(GODETTE)
	var face := avatar().face
	check(not face.is_perfect, "a common character")
	await go(Faces.matrix())
	check(AvatarFace.VISEMES.all(func(name: String) -> bool: return face.weight(name) < 0.02), "silent")
	await go(Faces.matrix(), {"eyeBlinkLeft": 0.9})
	check(face.weight("blinkleft") > 0.95 and face.weight("blinkright") < 0.05, "a wink")
	await go(Faces.matrix(), {"jawOpen": 0.6})
	check(face.weight("aa") > 0.7, "A: %s" % face.weight("aa"))
	await go(Faces.matrix(), {"jawOpen": 0.4, "mouthFunnel": 0.7})
	check(face.weight("oh") > 0.4 and face.weight("aa") < 0.1, "O")
	await go(Faces.matrix(), {"mouthPucker": 0.8})
	check(face.weight("ou") < 0.02, "closed lips say nothing")
	await go(Faces.matrix(), {"mouthSmileLeft": 0.8, "mouthSmileRight": 0.8})
	near(face.weight("happy"), AvatarFace.SMILE, 0.02, "a smile")
	await go(Faces.matrix(), {"eyeLookOutLeft": 0.8, "eyeLookInRight": 0.8})
	check(face.weight("lookleft") > 0.7 and face.weight("lookright") < 0.01, "looks to its left")
	close()


func test_simple_character() -> void:
	await open(SIMPLE)
	await go(Faces.matrix(), {
		"jawOpen": 0.7, "mouthFunnel": 0.8, "eyeBlinkLeft": 0.7, "eyeBlinkRight": 0.7,
		"eyeLookOutLeft": 0.9, "eyeLookInRight": 0.9,
	})
	check(shape("blink") > 0.95, "both eyes")
	check(shape("aa") > 0.9, "every sound opens the only mouth: %s" % shape("aa"))
	near(angles_of("LeftEye").y, 0.9 * AvatarRig.EYE_TURN, 1, "the bones of the eyes")
	var missing := avatar().missing()
	for part: String in ["separate eyes", "smile", "eyebrows", "emotion “Happy”"]:
		check(part in missing, "misses %s: %s" % [part, missing])
	check("mouth" not in missing and "blinking" not in missing, "has the rest: %s" % missing)
	close()


func test_perfect_sync() -> void:
	await open(PERFECT)
	check(avatar().face.is_perfect, "recognized")
	await go(Faces.matrix(), {
		"jawOpen": 0.5, "eyeBlinkLeft": 0.6, "mouthSmileLeft": 0.8, "mouthSmileRight": 0.8,
		"browInnerUp": 0.4,
	})
	near(shape("jawOpen"), 0.5, 0.01, "as it is")
	near(shape("eyeBlinkLeft"), 0.6, 0.01, "one eye")
	near(shape("browInnerUp"), 0.4, 0.01, "eyebrows")
	for name: String in ["aa", "oh", "blink", "blinkLeft", "happy", "eyeBlinkRight"]:
		near(shape(name), 0.0, 0.01, name + " is not used twice")
	check_eq(Array(avatar().missing()), [
		"emotion “Sad”", "emotion “Relaxed”", "emotion “Surprised”", "fingers"
	], "missing")
	close()


## The voice for some time, with the face of the camera or without it.
func speak(vowel: String, loud: float, face: Dictionary, has_face := true) -> void:
	for i in 45:
		var values := {"voice": loud}
		for name in VoiceAnalyzer.VOWELS:
			values["voice_" + name] = loud if name == vowel else 0.0
		tracking.receive_voice(values)
		step(Faces.matrix() if has_face else PackedFloat32Array(), face)
		await tree.process_frame


func test_mouth_by_the_voice() -> void:
	await open(GODETTE, {"mouth": "voice"})
	var face := avatar().face
	await speak("oh", 0.8, {}, false)
	near(face.weight("oh"), 0.8, 0.03, "speaks without a face")
	check(face.weight("aa") < 0.02, "only one vowel")
	await speak("oh", 0.0, {"jawOpen": 0.7})
	check(face.weight("aa") < 0.02 and face.weight("oh") < 0.02, "the camera does not open the mouth")
	close()

	await open(GODETTE, {"mouth": "both"})
	face = avatar().face
	await speak("ih", 0.8, {})
	near(face.weight("ih"), 0.8, 0.03, "a hand is in front of the mouth")
	await speak("ih", 0.0, {"jawOpen": 0.6})
	check(face.weight("aa") > 0.7, "silent, but open")
	await speak("aa", 0.8, {"jawOpen": 0.56})
	near(face.weight("aa"), 0.8, 0.05, "not twice")
	close()

	await open(GODETTE)
	await speak("aa", 1.0, {})
	check(avatar().face.weight("aa") < 0.02, "the camera is the default")
	close()

	await open(SIMPLE, {"mouth": "voice"})
	await speak("ou", 1.0, {})
	near(shape("aa"), 0.4, 0.03, "the only mouth opens a little")
	close()

	await open(PERFECT, {"mouth": "both"})
	await speak("ou", 1.0, {"mouthSmileLeft": 0.8, "mouthSmileRight": 0.8})
	near(shape("mouthPucker"), 0.7, 0.02, "movements of ARKit")
	near(shape("mouthSmileLeft"), 0.8, 0.02, "the smile is of the camera")
	near(shape("ou"), 0.0, 0.01, "not twice")
	close()


func test_emotions() -> void:
	await open(PERFECT)
	var talk := {"jawOpen": 0.5, "eyeBlinkLeft": 0.8}
	await go(Faces.matrix(), talk)
	runtime.set_temporary({"me": {"expression": "angry"}})
	step(Faces.matrix(), talk)
	check(shape("angry") > 0.0 and shape("angry") < 0.5, "smoothly: %s" % shape("angry"))
	await go(Faces.matrix(), talk)
	near(shape("angry"), 1.0, 0.01, "angry")
	near(shape("jawOpen"), 0.5, 0.01, "talks on")
	near(shape("eyeBlinkLeft"), 0.8, 0.01, "blinks on")
	runtime.set_temporary({"me": {"expression": "happy"}})
	await go(Faces.matrix(), talk)
	near(shape("angry"), 0.0, 0.01, "not angry")
	near(shape("happy"), 1.0, 0.01, "happy")
	near(shape("eyeBlinkLeft"), 0.0, 0.01, "this emotion does not let it blink")
	near(shape("jawOpen"), 0.5, 0.01, "but lets it talk")
	runtime.set_temporary({"me": {"expression": "sad"}})
	await go(Faces.matrix(), talk)
	near(shape("happy"), 0.0, 0.01, "an unknown emotion is not an error")
	runtime.set_temporary({})
	close()


func test_own_expressions() -> void:
	await open(SIMPLE)
	check_eq(avatar().expressions(), {"blush": "Blush", "glasses": "Glasses"}, "listed by title")
	runtime.set_temporary({"me": {"expression": "Blush"}})
	step(Faces.matrix())
	check(shape("Blush") > 0.0 and shape("Blush") < 0.5, "smoothly: %s" % shape("Blush"))
	await go(Faces.matrix())
	near(shape("Blush"), 1.0, 0.01, "in any case")
	runtime.set_temporary({"me": {"expression": "glasses"}})
	await go(Faces.matrix())
	near(shape("Blush"), 0.0, 0.01, "one at a time")
	near(shape("Glasses"), 1.0, 0.01, "glasses")
	# Expressions that tracking moves are not emotions, an unknown one is not an error.
	for name: String in ["aa", "blink", "bored", "angry"]:
		runtime.set_temporary({"me": {"expression": name}})
		await go(Faces.matrix(), {}, 0.5)
		near(shape("Glasses") + shape("aa") + shape("blink"), 0.0, 0.01, name + " shows nothing")
	runtime.set_temporary({})
	close()
	# Expressions of ARKit and of VRM 0.x belong to tracking.
	for file: String in [PERFECT, GODETTE]:
		await open(file)
		check_eq(avatar().expressions(), {}, file + " has none of its own")
		close()


func test_things_in_the_hands() -> void:
	var others := [
		{"id": "palm", "type": "hand", "parent": "me", "side": "left"},
		{
			"id": "toy", "type": "model", "model": "builtin:hats/santa_hat.glb", "parent": "palm",
			"appear": "none",
		},
		{"id": "other", "type": "hand", "parent": "me", "side": "right"},
	]
	for file: String in [GODETTE, SIMPLE]:
		tracking = Tracking.new()
		await open(file, {}, others)
		var toy := func() -> Transform3D: return (runtime.objects["toy"].pivot as Node3D).global_transform
		var other := func() -> Transform3D: return (runtime.objects["other"].pivot as Node3D).global_transform
		await go(Faces.matrix())
		near(toy.call().origin.distance_to(point_of("LeftHand")), 0.0, 0.15, file + ": in the hanging hand")
		check(toy.call().origin.y < point_of("LeftHand").y, file + ": the fingers point down")
		near(other.call().origin.distance_to(point_of("RightHand")), 0.0, 0.15, file + ": and in the right one")
		check_eq(runtime.objects["toy"].drawn_opacity, 1.0, file + ": shown without the hands")
		# The palm to the viewer next to the face, the fingers up.
		await hold({"left": palm(Vector3(28, -8, -45), Vector3.UP, Vector3.BACK)})
		var place: Transform3D = toy.call().orthonormalized()
		check(place.basis.y.dot(Vector3.UP) > 0.9, "%s: along the fingers: %s" % [file, place.basis.y])
		check(place.basis.z.dot(Vector3.BACK) > 0.9, "%s: out of the palm: %s" % [file, place.basis.z])
		check(place.origin.y > point_of("LeftHand").y, file + ": above the wrist")
		near(place.origin.distance_to(point_of("LeftHand")), 0.0, 0.15, file + ": in the raised hand")
		near(other.call().origin.distance_to(point_of("RightHand")), 0.0, 0.15, file + ": the other one hangs")
		# The hand is lost: the character still holds the toy.
		await go(Faces.matrix())
		check_eq(runtime.objects["toy"].drawn_opacity, 1.0, file + ": still shown")
		near(toy.call().origin.distance_to(point_of("LeftHand")), 0.0, 0.15, file + ": goes down with the hand")
		close()


func test_nobody_is_there() -> void:
	await open(GODETTE)
	var pose := Faces.matrix(40, 10, 10)
	await go(pose)
	var last := turn_of("Head").get_rotation_quaternion()
	var worst := 0.0
	var is_seen := func(found: bool, seconds: float) -> void:
		for i in roundi(seconds * 30):
			step(pose if found else PackedFloat32Array())
			var turn := turn_of("Head").get_rotation_quaternion()
			worst = maxf(worst, rad_to_deg(last.angle_to(turn)))
			last = turn
	is_seen.call(false, 1.5)
	near(angles_of("Head").y, 0, 1, "looks forward")
	var blinks := 0
	var was_closed := false
	var low := INF
	var high := -INF
	for i in 30 * 12:
		step(PackedFloat32Array())
		var is_closed := avatar().face.weight("blinkleft") > 0.7
		blinks += int(is_closed and not was_closed)
		was_closed = is_closed
		low = minf(low, angles_of(avatar().rig._body).x)
		high = maxf(high, angles_of(avatar().rig._body).x)
	check(blinks >= 2 and blinks <= 6, "blinks: %d" % blinks)
	near(high - low, 2 * AvatarRig.BREATH, 0.2, "breathes")
	last = turn_of("Head").get_rotation_quaternion()
	is_seen.call(true, 0.5)
	near(angles_of("Head").y, 40, 4, "back in half a second")
	check(worst < 5.0, "no jumps: %.1f degrees" % worst)
	close()


## Ends of all hair, in metres.
func tails() -> PackedVector3Array:
	var result: PackedVector3Array = []
	for state: Variant in avatar().springs._nodes[0].spring_bones_internal:
		for verlet: Variant in state.verlets:
			result.append(verlet.current_tail)
	return result


static func distance(a: PackedVector3Array, b: PackedVector3Array) -> float:
	var worst := 0.0
	for i in a.size():
		worst = maxf(worst, a[i].distance_to(b[i]))
	return worst


func test_hair() -> void:
	var results: Array = []
	for fps: int in [30, 60]:
		tracking = Tracking.new()
		await open(GODETTE)
		check(avatar().springs.has_any(), "has hair")
		await go(Faces.matrix(), {}, 1.0, fps)
		var before := tails()
		await go(Faces.matrix(40), {}, 0.4, fps)
		var early := tails()
		await go(Faces.matrix(40), {}, 1.0, fps)
		results.append(tails())
		check(distance(before, tails()) > 0.02, "moves with the head")
		check(distance(early, tails()) > 0.001, "comes later than the head")
		if fps == 30:
			close()
	var way := distance(results[0], results[1])
	check(way < 0.05 * 0.1, "the same at 30 and 60 frames: %.4f m" % way)
	# Nothing was drawn for two seconds.
	var calm := tails()
	runtime.advance(2.0)
	for i in 10:
		await tree.process_frame
		check(distance(calm, tails()) < 0.03, "no jerk after a pause: %.3f" % distance(calm, tails()))
		step(Faces.matrix(40))
	runtime.apply(scene_of(GODETTE, {"physics": false}))
	calm = tails()
	await go(Faces.matrix(-40))
	check_eq(distance(calm, tails()), 0.0, "switched off")
	close()


func test_hat_on_the_character() -> void:
	await open(GODETTE)
	var hat := func() -> Transform3D: return (runtime.objects["hat"].pivot as Node3D).global_transform
	await go(Faces.matrix(30))
	var turn: Vector3 = hat.call().basis.get_euler() * (180.0 / PI)
	near(turn.y, 30, 3, "turns with the head")
	var height: float = hat.call().origin.y
	near(height, AvatarLoader.head_height(GODETTE), 0.05, "on the bone")
	await go(PackedFloat32Array())
	check_eq(runtime.objects["hat"].drawn_opacity, 1.0, "stays without a face")
	near((hat.call().basis.get_euler() * (180.0 / PI)).y, 0, 1, "and goes back with the head")
	var node: Node = runtime.objects["hat"].pivot
	runtime.apply(scene_of(SIMPLE))
	check(await until(func() -> bool: return not avatar().is_loading(), 20000), "another character")
	await go(PackedFloat32Array())
	check(is_same(runtime.objects["hat"].pivot, node), "the same hat")
	near(hat.call().origin.y, 1.45, 0.05, "on the new head")
	check_eq(runtime.head_place("head").origin.snapped(Vector3.ONE).y, 145.0, "for scripts")
	close()


func test_another_file_while_loading() -> void:
	# A suite that failed before may have left its nodes.
	var lost := Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)
	await open(SIMPLE)
	var first := avatar().model
	runtime.apply(scene_of(GODETTE))
	check(avatar().is_loading() and is_same(avatar().model, first), "the old one stays")
	await frames(2)
	runtime.apply(scene_of(PERFECT))
	var seen := {}
	avatar().model_changed.connect(
		func() -> void: seen[avatar().face.is_perfect] = seen.get(avatar().face.is_perfect, 0) + 1
	)
	check(await until(func() -> bool: return not avatar().is_loading(), 20000), "loaded")
	await frames(20)
	check_eq(seen, {true: 1}, "only the last one was shown")
	# The object is gone before its file is ready.
	runtime.apply(scene_of(GODETTE))
	close()
	check(await until(func() -> bool: return AvatarLoader._jobs.is_empty(), 20000), "nothing is left")
	await frames(3)
	check_eq(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT) - lost, 0.0, "no lost nodes")


func test_broken_inside() -> void:
	var path := OS.get_cache_dir().path_join("vtube-broken-%d.vrm" % OS.get_process_id())
	var bytes := FileAccess.get_file_as_bytes(GODETTE)
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_buffer(bytes.slice(0, 40000))  # the description is whole, the meshes are not
	file.close()
	check_eq(AvatarLoader.check(path), "", "it looks good")
	await open(SIMPLE)
	var first := avatar().model
	runtime.apply(scene_of(path))
	check(await until(func() -> bool: return not avatar().is_loading(), 20000), "tried")
	check(is_same(avatar().model, first), "the old one stays")
	var errors := runtime.load_errors()
	check_eq(errors.size(), 1, "one error")
	for part: String in ["'main'", "'me'", path, AvatarLoader.DAMAGED]:
		check(part in "".join(errors), "the error has %s: %s" % [part, errors])
	runtime.apply(scene_of(SIMPLE))
	check(await until(func() -> bool: return not avatar().is_loading(), 20000), "repaired")
	check(runtime.load_errors().is_empty(), "no error")
	close()
	DirAccess.remove_absolute(path)


## The other thread needs this one to finish its work, so both waited for each other for ever.
func test_quitting_while_loading() -> void:
	var pid := OS.create_process(OS.get_executable_path(), [
		"--audio-driver", "Dummy", "--path", ProjectSettings.globalize_path("res://"),
		"--script", "res://tests/quit_while_loading.gd",
	])
	check(pid > 0, "started")
	var is_over := await until(func() -> bool: return not OS.is_process_running(pid), 30000)
	check(is_over, "the application is closed")
	if not is_over:
		OS.kill(pid)
	else:
		check_eq(OS.get_process_exit_code(pid), 0, "without a crash")


## The matrix of a palm at this place in centimetres, see `Protocol.Hand`.
static func palm(at: Vector3, to_fingers: Vector3, out: Vector3) -> PackedFloat32Array:
	var x := to_fingers.cross(out)
	return PackedFloat32Array([
		x.x, x.y, x.z, 0, to_fingers.x, to_fingers.y, to_fingers.z, 0, out.x, out.y, out.z, 0,
		at.x, at.y, at.z, 1,
	])


## The user with these hands for some time: side -> matrix. `bends` are for all fingers of both hands.
func hold(hands: Dictionary, bends: Dictionary = {}, seconds := 1.5, has_face := true) -> void:
	for i in roundi(seconds * 30):
		hold_step(hands, bends, has_face)
		await tree.process_frame


func hold_step(hands: Dictionary, bends: Dictionary = {}, has_face := true) -> void:
	var packet := {}
	for side: String in hands:
		var hand := Protocol.Hand.new()
		hand.is_found = true
		hand.matrix = hands[side]
		hand.numbers.resize(Protocol.HAND_NUMBERS.size())
		for finger: String in bends:
			hand.numbers[Protocol.HAND_NUMBERS.find(finger)] = bends[finger]
		packet[side] = hand
	tracking.receive_hands(packet)
	step(Faces.matrix() if has_face else PackedFloat32Array())


func point_of(bone: String) -> Vector3:
	var skeleton := avatar().model.get_node(AvatarLoader.SKELETON) as Skeleton3D
	return (
		skeleton.global_transform * skeleton.get_bone_global_pose(skeleton.find_bone(bone))
	).origin


## The rest pose has the palms down.
func palm_of(side: String) -> Vector3:
	return turn_of(side + "Hand") * Vector3.DOWN


func test_arms_follow_the_hands() -> void:
	for file: String in [GODETTE, SIMPLE]:
		tracking = Tracking.new()
		await open(file)
		# Both palms to the camera next to the face, 60 cm from the camera as the head is.
		var both := {
			"left": palm(Vector3(28, -8, -45), Vector3.UP, Vector3.BACK),
			"right": palm(Vector3(-28, -8, -45), Vector3.UP, Vector3.BACK),
		}
		await hold(both)
		for side: String in ["Left", "Right"]:
			var sign := 1.0 if side == "Left" else -1.0
			var name := "%s of %s" % [side, file]
			var shoulder := point_of(side + "UpperArm")
			var elbow := point_of(side + "LowerArm")
			var hand := point_of(side + "Hand")
			check(hand.x * sign > shoulder.x * sign, "%s is on its side: %s" % [name, hand])
			check(hand.y > shoulder.y and hand.z > shoulder.z, "%s is up and in front: %s" % [name, hand])
			check(elbow.y < shoulder.y and elbow.y < hand.y, "%s: the elbow is below: %s" % [name, elbow])
			check(elbow.x * sign > shoulder.x * sign - 0.01, "%s: the elbow is outside: %s" % [name, elbow])
			check(palm_of(side).z > 0.95, "%s: the palm is to the viewer: %s" % [name, palm_of(side)])
			# The arm along X in the rest pose now goes from the elbow to the hand, and nothing is torn.
			var along := turn_of(side + "LowerArm") * Vector3(sign, 0, 0)
			check(along.dot((hand - elbow).normalized()) > 0.97, "%s: the forearm" % name)
			var fingers := turn_of(side + "Hand") * Vector3(sign, 0, 0)
			check(fingers.y > 0.95, "%s: the fingers are up: %s" % [name, fingers])
		# A hand higher in the picture is higher here too, the other one stays.
		var before := [point_of("LeftHand"), point_of("RightHand")]
		both["left"] = palm(Vector3(28, 4, -45), Vector3.UP, Vector3.BACK)
		await hold(both)
		check(point_of("LeftHand").y > before[0].y + 0.03, file + ": went up")
		check(point_of("RightHand").distance_to(before[1]) < 0.01, file + ": the other one stays")
		close()


func test_wrong_hands_do_not_break_the_arm() -> void:
	await open(GODETTE)
	var length := point_of("LeftLowerArm").distance_to(point_of("LeftHand"))
	for at: Vector3 in [
		Vector3(0, 0, -60), Vector3(0, 0, -200), Vector3(150, 80, -60), Vector3(17, -27, -63),
		Vector3(0, 60, -50), Vector3(-60, -30, -20),
	]:
		for axes: Array in [
			[Vector3.UP, Vector3.BACK], [Vector3.UP, Vector3.FORWARD], [Vector3.DOWN, Vector3.BACK],
			[Vector3.LEFT, Vector3.UP], [Vector3.RIGHT, Vector3.BACK],
		]:
			await hold({"left": palm(at, axes[0], axes[1])}, {}, 0.7)
			var hand := point_of("LeftHand")
			check(hand.is_finite(), "%s %s: a number" % [at, axes])
			near(point_of("LeftLowerArm").distance_to(hand), length, 0.001, "%s: the length" % at)
			var bend := (turn_of("LeftHand") * turn_of("LeftLowerArm").inverse()).get_rotation_quaternion()
			var angle := rad_to_deg(bend.angle_to(Quaternion.IDENTITY))
			check(angle < 125.0, "%s %s: the wrist is bent by %s" % [at, axes, angle])
			check(hand.z > point_of("LeftUpperArm").z - 0.02, "%s: not behind the body" % at)
	close()


func test_fingers_bend_one_by_one() -> void:
	await open(GODETTE)
	var one := {"left": palm(Vector3(28, -8, -45), Vector3.UP, Vector3.BACK)}
	var bend := func(bone: String) -> float:
		var turn := turn_of("LeftHand").inverse() * turn_of(bone)
		return rad_to_deg(turn.get_rotation_quaternion().angle_to(Quaternion.IDENTITY))
	await hold(one)
	near(bend.call("LeftIndexProximal"), 0, 1, "straight")
	await hold(one, {"index": 1.0})
	near(bend.call("LeftIndexProximal"), AvatarArm.FINGER_BEND[0], 2, "bent")
	near(bend.call("LeftMiddleProximal"), 0, 1, "the others are not")
	var tip := turn_of("LeftIndexProximal") * Vector3.RIGHT
	check(tip.z > 0.8, "bends to the palm: %s" % tip)
	close()


func test_a_lost_hand_goes_down() -> void:
	await open(GODETTE)
	await hold({}, {}, 0.5)
	var hanging := point_of("LeftHand")
	var one := {"left": palm(Vector3(28, -8, -45), Vector3.UP, Vector3.BACK)}
	var last := hanging
	var fastest := 0.0
	for i in 150:  # found, lost and found again on the way down
		hold_step(one if i < 45 or i > 70 else {})
		fastest = maxf(fastest, point_of("LeftHand").distance_to(last))
		last = point_of("LeftHand")
		await tree.process_frame
	check(fastest < 0.12, "no jumps: %s m in a frame" % fastest)
	check(last.distance_to(hanging) > 0.2, "is up")
	# A hand in front of the face hides it, but not the hand.
	await hold(one, {}, 1.5, false)
	check(point_of("LeftHand").distance_to(last) < 0.03, "stays without the face")
	await hold({})
	check(point_of("LeftHand").distance_to(hanging) < 0.01, "hangs again")
	runtime.apply(scene_of(GODETTE, {"hands": false}))
	await hold(one)
	check(point_of("LeftHand").distance_to(hanging) < 0.01, "the user has turned it off")
	close()
