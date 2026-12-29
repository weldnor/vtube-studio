extends TestCase
## Channels of the face, the calibration and the links in a project. Time is given by the tests.

var tracking := Tracking.new()
var now := 10.0


## A head that looks along `turn`, `nod` and `tilt` (degrees) from this place in centimetres.
static func matrix(turn := 0.0, nod := 0.0, tilt := 0.0, at := Vector3(0, 0, -60)) -> PackedFloat32Array:
	var b := Basis.from_euler(Vector3(deg_to_rad(-nod), deg_to_rad(turn), deg_to_rad(-tilt)))
	return PackedFloat32Array([
		b.x.x, b.x.y, b.x.z, 0, b.y.x, b.y.y, b.y.z, 0, b.z.x, b.z.y, b.z.z, 0, at.x, at.y, at.z, 1,
	])


static func movements(values: Dictionary) -> PackedFloat32Array:
	var result := PackedFloat32Array()
	result.resize(Protocol.FACE_MOVEMENTS.size())
	for name: String in values:
		result[Protocol.FACE_MOVEMENTS.find(name)] = values[name]
	return result


## The same face for some time, 30 times in a second.
func see(pose: PackedFloat32Array, face: Dictionary = {}, seconds := 0.6) -> void:
	for i in roundi(seconds * 30.0):
		tracking.receive_pose(pose, true)
		tracking.receive_expression(movements(face), true)
		wait(1 / 30.0)


func wait(seconds: float) -> void:
	now += seconds
	tracking.advance(now)


func near(channel: String, expected: float, error := 0.5) -> void:
	var value := tracking.number(channel)
	check(absf(value - expected) <= error, "%s is %.3f, expected %.3f" % [channel, value, expected])


func test_every_channel_is_described() -> void:
	var of_hands := Protocol.HAND_SIDES.size() * Tracking.HAND.size()
	check_eq(Tracking.names().size(), Tracking.NUMBERS.size() + of_hands + 51, "numbers")
	for name in Tracking.names():
		var about := Tracking.describe(name)
		check(about["group"] in Tracking.GROUPS, name)
		check(about["min"] <= about["span"][0] and about["span"][1] <= about["max"], "span of " + name)
		check(about["span"][0] <= 0.0 and tracking.number(name) == 0.0, "the rest of " + name)
	check(Tracking.why_not("head") != "" and Tracking.why_not("smlie") != "", "not numbers")


func test_signs_of_the_head() -> void:
	# In space, without the tracker: +X is to the right in the picture, +Z is to the camera.
	var right := matrix(20)
	check(right[8] > 0.3, "the face looks to the right of the picture")
	see(right)
	near("head_turn", 20)
	near("head_nod", 0)
	near("head_tilt", 0)
	see(matrix(0, 15))
	check(matrix(0, 15)[9] > 0.2, "the face looks up")
	near("head_nod", 15)
	see(matrix(0, 0, 25))
	check(matrix(0, 0, 25)[4] > 0.3, "the top of the head goes to the right: clockwise")
	near("head_tilt", 25)
	near("head_turn", 0)
	see(matrix(10, -10, 20))
	near("head_turn", 10)
	near("head_nod", -10)
	near("head_tilt", 20)


func test_place_of_the_head() -> void:
	# 20 cm to the side, still looking into the camera.
	see(matrix(-rad_to_deg(atan2(20, 60)), 0, 0, Vector3(20, 0, -60)))
	near("head_turn", 0)
	near("head_x", 20.0 / (2.0 * 60.0 * tan(deg_to_rad(31.5))) * 100.0)
	near("head_y", 0)
	see(matrix(0, 0, 0, Vector3(0, 5, -30)))
	check(tracking.number("head_y") > 5.0, "up")
	near("head_near", 1.0, 0.01)


func test_formulas_of_the_face() -> void:
	see(matrix(), {"jawOpen": 0.75, "mouthSmileLeft": 0.05, "eyeBlinkLeft": 0.7})
	near("mouth_open", 1.0, 0.001)
	near("smile", 0.031, 0.002)
	near("brows", 0.0, 0.001)
	near("blink_left", 1.0, 0.001)
	near("blink_right", 0.0, 0.001)
	near("blink", 0.5, 0.001)
	near("jawOpen", 0.75, 0.001)
	see(matrix(), {"mouthSmileLeft": 0.8, "mouthSmileRight": 0.8, "browInnerUp": 0.45})
	near("smile", 1.0, 0.001)
	near("brows", 0.5, 0.001)
	# Both eyes look to the left side of the user, which is on the right of the picture.
	see(matrix(), {"eyeLookOutLeft": 0.6, "eyeLookInRight": 0.6, "eyeLookUpLeft": 0.4, "eyeLookUpRight": 0.4})
	near("look_x", 0.6, 0.001)
	near("look_y", 0.4, 0.001)


func test_a_lost_face() -> void:
	see(matrix(30), {"jawOpen": 0.7})
	near("face", 1, 0)
	for i in 6:  # a hand is in front of the face
		tracking.receive_pose(matrix(), false)
		tracking.receive_expression(movements({}), false)
		wait(1 / 30.0)
		near("head_turn", 30, 0.01)
		near("mouth_open", 1, 0.001)
	see(matrix(30), {"jawOpen": 0.7})
	# The same when the tracker is gone and sends nothing.
	for is_silent: bool in [false, true]:
		var last := tracking.number("head_turn")
		for i in 30:
			if not is_silent:
				tracking.receive_pose(matrix(), false)
				tracking.receive_expression(movements({}), false)
			wait(1 / 30.0)
			check(last - tracking.number("head_turn") < 6.0, "no jump on the way to the rest")
			last = tracking.number("head_turn")
		for channel: String in ["face", "head_turn", "mouth_open"]:
			near(channel, 0, 0.0001)
		last = 0.0
		for i in 15:
			see(matrix(30), {"jawOpen": 0.7}, 1 / 30.0)
			check(absf(tracking.number("head_turn") - last) < 6.0, "no jump on the way back")
			last = tracking.number("head_turn")
		near("head_turn", 30, 0.01)
	check(tracking.is_face_found, "found")
	wait(1.0)
	check(not tracking.is_face_found, "nobody says anything")


func test_calibration() -> void:
	check_eq(tracking.set_neutral(), Tracking.NO_FACE, "without a face")
	check(tracking.neutral.is_empty(), "nothing has changed")
	var told := [0]
	tracking.neutral_changed.connect(func() -> void: told[0] += 1)
	var at := Vector3(10, -4, -70)
	see(matrix(25, 5, 3, at), {"mouthSmileLeft": 0.3, "mouthSmileRight": 0.3, "jawOpen": 0.9})
	var place := tracking.place("head")
	check_eq(tracking.set_neutral(), "", "set")
	check_eq(told[0], 1, "told")
	wait(0.03)
	for channel: String in ["head_turn", "head_nod", "head_tilt", "head_x", "head_y"]:
		near(channel, 0, 0.01)
	for channel: String in ["head_near", "smile"]:
		near(channel, 0, 0.001)
	check(tracking.number("mouth_open") > 0.9, "an open mouth is never the rest")
	check_eq(tracking.place("head"), place, "the hat stays on the head")
	# The head turns around itself, wherever the camera is.
	var nod := TrackedPlace.matrix_to_transform(matrix(25, 5, 3, at))
	nod.basis = nod.basis * Basis(Vector3.RIGHT, deg_to_rad(-15))
	var b := nod.basis
	see(PackedFloat32Array([
		b.x.x, b.x.y, b.x.z, 0, b.y.x, b.y.y, b.y.z, 0, b.z.x, b.z.y, b.z.z, 0, at.x, at.y, at.z, 1,
	]), {"mouthSmileLeft": 0.65, "mouthSmileRight": 0.65})
	near("head_nod", 15)
	near("head_turn", 0)
	near("mouthSmileLeft", 0.5, 0.001)

	# As it comes from the settings file.
	var copy := Tracking.new()
	copy.neutral = JSON.parse_string(JSON.stringify(tracking.neutral))
	check(not copy.neutral.is_empty(), "read back")
	copy.neutral = {"rotation": [0, 0, 0, 1], "position": [0, 0, 0], "movements": []}
	check(copy.neutral.is_empty(), "a damaged one is not used")
	tracking.reset_neutral()
	see(matrix(25, 5, 3, Vector3(0, 0, -60)))
	near("head_turn", 25)


func test_calibration_in_the_settings() -> void:
	var file := OS.get_cache_dir().path_join("vtube-neutral-%d.json" % OS.get_process_id())
	see(matrix(25))
	tracking.set_neutral()
	var settings := AppSettings.open(file)
	check_eq(settings.set_value("neutral_poses", {"Side": tracking.neutral}), "", "saved")
	var again := AppSettings.open(file)
	check_eq(again.warnings, PackedStringArray(), "warnings")
	tracking.neutral = again.get_value("neutral_poses").get("Side", {})
	see(matrix(25))
	near("head_turn", 0)
	tracking.neutral = again.get_value("neutral_poses").get("Front", {})
	near("head_turn", 0)
	wait(0.03)
	near("head_turn", 25)
	DirAccess.remove_absolute(file)


## A scene "main" with a picture that has these links.
func project(links: Variant, more: Array = []) -> ProjectModel:
	var main := SceneRegistry.new_scene("main", "Main")
	main["objects"] = [
		main["objects"][0],
		{
			"id": "mouth", "type": "image", "image": "builtin:particles/snowflake.png",
			"rotation": 10, "position": [1, 2], "links": links,
		},
		{"id": "beat", "type": "timer"},
	] + more
	var model := ProjectModel.new()
	model.load_text(JSON.stringify({
		"format_version": 7,
		"nodes": [
			{"id": "cam", "type": "CameraSource"}, {"id": "view", "type": "Output"},
			{"id": "show", "type": "SceneRender", "params": {"scene": "main"}},
		],
		"links": [
			{"from": ["cam", "video"], "to": ["show", "video"]},
			{"from": ["show", "video"], "to": ["view", "video"]},
		],
		"scenes": [main],
	}), "C:/p/a.vtube")
	return model


const TILT := {"field": "rotation", "channel": "head_tilt", "from": [-30, 30], "to": [-15, 15]}
const OPEN := {"field": "visible", "channel": "mouth_open", "above": 0.3}
const UP := {"field": "position", "axis": "y", "channel": "head_nod", "from": [-20, 20], "to": [-2, 2]}


func test_links_in_a_project() -> void:
	var cases := {
		"'rotation': unknown channel 'mouth_opne'": [TILT.merged({"channel": "mouth_opne"}, true)],
		"'rotation': the channel 'head' is a place": [TILT.merged({"channel": "head"}, true)],
		"'image': this field cannot be linked": [TILT.merged({"field": "image"}, true)],
		"'colour': there is no such field": [TILT.merged({"field": "colour"}, true)],
		"'rotation': there is another link": [TILT, TILT],
		"'position': 'axis' must be one of: x, y": [TILT.merged({"field": "position"}, true)],
		"'rotation.x': the field has no axes": [TILT.merged({"axis": "x"})],
		"'rotation': 'from' must begin with the smaller": [TILT.merged({"from": [5, 5]}, true)],
		"'rotation': 'to' must be a list of 2 numbers": [TILT.merged({"to": [5]}, true)],
		"'rotation': unknown setting 'above'": [TILT.merged({"above": 1})],
		"'visible': needs either": [OPEN.merged({"below": 0.3})],
		"'visible': the threshold must be a number": [OPEN.merged({"above": "x"}, true)],
		"link number 1 has no text 'field'": [{"channel": "smile"}],
		"must be a list of links": {"field": "rotation"},
	}
	for text: String in cases:
		var model := project(cases[text])
		var found := "\n".join(model.errors)
		check(text in found and "scene 'main': object 'mouth'" in found, "%s: %s" % [text, found])
		model.free()
	var both := project([
		TILT.merged({"channel": "a"}, true), UP.merged({"channel": "b"}, true)
	])
	check("'a'" in "\n".join(both.errors) and "'b'" in "\n".join(both.errors), "all mistakes at once")
	both.free()
	var timer := project([], [{"id": "t", "type": "timer", "links": []}])
	check("unknown field 'links'" in "\n".join(timer.errors), "a timer has no links")
	timer.free()

	var good := project([TILT, UP, OPEN])
	check_eq(good.errors, PackedStringArray(), "good links")
	var copy := good.scenes.duplicate_object("main", "mouth")
	check_eq(good.scenes.object_value("main", copy, "links").size(), 3, "a copy of the object")
	var scene := good.scenes.duplicate_scene("main")
	check_eq(good.scenes.object_value(scene, "mouth", "links").size(), 3, "a copy of the scene")
	check_eq(good.errors, PackedStringArray(), "the copies are good")
	good.free()


func test_analyses_of_links() -> void:
	for item: Array in [
		[[], []], [[TILT], ["pose"]], [[TILT, OPEN], ["pose", "expression"]],
		[[OPEN.merged({"channel": "jawOpen"}, true)], ["pose", "expression"]],
	]:
		var model := project(item[0])
		check_eq(Array(model.project.analyses()), item[1], "analyses of %s" % [item[0]])
		model.remove_nodes(PackedStringArray(["cam"]))
		model.free()


func test_values_of_links() -> void:
	var closed := {"field": "visible", "channel": "mouth_open", "below": 0.3}
	var model := project([TILT, UP, OPEN], [
		{"id": "shut", "type": "text", "links": [closed]},
		{"id": "wide", "type": "text", "links": [
			{"field": "size", "channel": "jawOpen", "from": [0, 1], "to": [0, -100]},
		]},
	])
	check_eq(model.errors, PackedStringArray(), "errors")
	var scene: Dictionary = model.project.scenes["main"]
	var links := LinkHost.new(tracking)
	var rest := links.evaluate(scene)
	check_eq(rest["mouth"], {"rotation": 10.0, "position": [1.0, 2.0], "visible": false}, "at rest")
	check_eq(rest["shut"], {"visible": true}, "the other mouth")
	see(matrix(0, 0, 20), {"jawOpen": 0.7})
	var turned := links.evaluate(scene)
	check(absf(turned["mouth"]["rotation"] - 20.0) < 0.01, "the half of 20 degrees over 10: %s" % turned)
	check(is_equal_approx(turned["wide"]["size"], 0.1), "not below the limit of the field")
	see(matrix(0, 10, 80))
	turned = links.evaluate(scene)
	check(absf(turned["mouth"]["rotation"] - 25.0) < 0.01, "the end of the range")
	check(absf(turned["mouth"]["position"][1] - 3.0) < 0.01, "the axis: %s" % turned)
	check_eq(turned["mouth"]["position"][0], 1.0, "the other axis")
	check_eq(scene["objects"][1]["position"], [1.0, 2.0], "the scene is the same")

	# Exactly one mouth in every frame, and no blinking near the level.
	var changes := 0
	var last := false
	for i in 60:
		var level := 0.3 + (0.02 if i % 2 == 0 else -0.02)
		if i == 20:
			level = 0.36
		see(matrix(), {"jawOpen": level * 0.7}, 1 / 30.0)
		var values := links.evaluate(scene)
		check(values["mouth"]["visible"] != values["shut"]["visible"], "one mouth in frame %d" % i)
		if i > 0 and values["mouth"]["visible"] != last:
			changes += 1
		last = values["mouth"]["visible"]
	check(changes <= 1, "the mouth switched %d times" % changes)
	model.free()


func test_suggested_links_are_good() -> void:
	for type: String in SceneRegistry.TYPES:
		for field: String in SceneRegistry.fields(type):
			for axis in ObjectLinks.axes(type, field):
				for channel in Tracking.names():
					var link := ObjectLinks.suggest(type, field, axis, channel)
					var errors := ObjectLinks.check(type, [link])
					check(errors.is_empty(), "%s %s: %s" % [type, link, errors])
	# A picture turns the same way as the head: its own rotation is counter-clockwise.
	check_eq(ObjectLinks.suggest("image", "rotation", "", "head_tilt")["to"], [15.0, -15.0], "tilt")
