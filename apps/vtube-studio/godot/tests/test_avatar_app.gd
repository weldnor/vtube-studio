extends AppCase
## The tracking panel, the calibration and the templates with avatars in the whole application.

const Faces := preload("res://tests/test_tracking.gd")
const VIDEO := Color(1, 0, 1)


func send(type: int, payload: PackedByteArray) -> void:
	var header := Protocol.pack_header(type, 0, 1, Protocol.now_us(), 0, 0, payload.size())
	tracker.stream.put_data(header + payload)


func see(matrix: PackedFloat32Array, face: Dictionary, found := true) -> void:
	for i in 25:
		var pose := matrix.to_byte_array()
		pose.append(int(found))
		send(Protocol.PacketType.POSE, pose)
		var expression := Faces.movements(face).to_byte_array()
		expression.append(int(found))
		send(Protocol.PacketType.EXPRESSION, expression)
		await tree.create_timer(0.03).timeout


func analyses() -> Array:
	return tracker.of_type("configure")[-1]["analyses"]


func test_panel_and_calibration() -> void:
	await start()
	var path := await create("Plain")
	await until(func() -> bool: return not tracker.of_type("configure").is_empty())
	check_eq(analyses(), [], "nobody needs the face")
	var text := FileAccess.get_file_as_string(path)
	var project := app.editor.model.to_text()
	var panel := app.editor.scene.tracking_panel
	var tracking := app.editor.live_show.tracking
	tracker.send({
		"type": "ack", "of": "configure",
		"camera": {"name": "Side camera", "width": 64, "height": 36, "fps": 30},
	})
	panel.open(true)
	await frames(5)
	check_eq(analyses(), [], "the panel is on another tab")
	app.editor.show_tab(EditorScreen.Tab.SCENE)
	check(await until(func() -> bool: return analyses() == ["pose", "expression"]), "the open panel asks")
	panel.neutral_button.pressed.emit()
	check_eq(panel.message.text, Tracking.NO_FACE, "why not")

	await see(Faces.matrix(25), {"jawOpen": 0.7})
	check(panel.meters["head_turn"].value > 20.0, "a meter: %s" % panel.meters["head_turn"].value)
	check_eq(panel.face.text, "Your face is visible.", "the face")
	panel.neutral_button.pressed.emit()
	check_eq(panel.message.text, TrackingPanel.DONE, "done")
	await see(Faces.matrix(25), {})
	check(absf(tracking.number("head_turn")) < 0.1, "the new rest")
	var settings := AppSettings.open(app.data_dir.path_join("settings.json"))
	check_eq(settings.get_value("neutral_poses").keys(), ["Side camera"], "saved for the camera")
	check_eq(FileAccess.get_file_as_string(path), text, "not in the project")
	check_eq(app.editor.model.to_text(), project, "nothing to save")

	# Another camera has another rest, and this one keeps its own.
	for item: Array in [["Front", true], ["Side camera", false]]:
		tracker.send({"type": "ack", "of": "configure", "camera": {"name": item[0]}})
		check(
			await until(func() -> bool: return tracking.neutral.is_empty() == item[1]), str(item[0])
		)
	panel.reset_button.pressed.emit()
	settings = AppSettings.open(app.data_dir.path_join("settings.json"))
	check_eq(settings.get_value("neutral_poses"), {}, "forgotten")
	panel.open(false)
	check(await until(func() -> bool: return analyses() == []), "a closed panel asks for nothing")
	stop()


func test_template_follows_the_face() -> void:
	await start()
	await create("Me", "avatar-2d")
	check(await until(func() -> bool: return analyses() == ["pose", "expression"]), "analyses")
	tracker.send_video(1, Color(1, 0, 1))
	var data := func(id: String, field: String) -> Variant:
		return app.session.live.stage.runtimes["main"].objects[id].data[field]
	var visible := func() -> Array:
		return ["mouth_open", "mouth_closed", "eyes_open", "eyes_closed"].filter(
			func(id: String) -> bool: return data.call(id, "visible")
		)
	await see(Faces.matrix(), {})
	check_eq(visible.call(), ["mouth_closed", "eyes_open"], "calm")
	await see(Faces.matrix(0, 0, 20), {"jawOpen": 0.6, "eyeBlinkLeft": 0.8, "eyeBlinkRight": 0.8})
	check_eq(visible.call(), ["mouth_open", "eyes_closed"], "talks and blinks")
	check(data.call("head", "rotation") < -10.0, "the head leans clockwise too")
	# Pictures of the user keep the links of the layers.
	var picture := folder.path_join("mine.png")
	Image.create_empty(20, 20, false, Image.FORMAT_RGBA8).save_png(picture)
	app.editor.model.scenes.set_object_value("main", "mouth_open", "image", picture)
	await see(Faces.matrix(), {"jawOpen": 0.6})
	check_eq(visible.call(), ["mouth_open", "eyes_open"], "another picture")
	check_eq(data.call("mouth_open", "image"), picture, "on the air")
	await see(Faces.matrix(), {}, false)
	await tree.create_timer(0.5).timeout
	check_eq(visible.call(), ["mouth_closed", "eyes_open"], "nobody is there")
	check(absf(data.call("head", "rotation")) < 0.1, "straight")
	stop()


## The template "3D avatar" with a small picture, so that every pixel of every frame can be looked at.
func open_small() -> void:
	var path := folder.path_join("Small.vtube")
	check_eq(ProjectLibrary.create(path, "avatar-3d"), "", "create")
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	data["output"] = {"width": 160, "height": 90, "fps": 30}
	FileAccess.open(path, FileAccess.WRITE).store_string(JSON.stringify(data))
	app.open(path)
	await frames(5)


func character() -> SceneAvatar:
	return app.session.live.stage.runtimes["main"].objects["avatar"].content


## Video of one bright color for some time, with a face or without it.
func film(count: int, found: bool) -> void:
	var pose := Faces.matrix(30).to_byte_array()
	pose.append(int(found))
	var expression := Faces.movements({}).to_byte_array()
	expression.append(int(found))
	for i in count:
		tracker.send_video(1000 + i, VIDEO)
		send(Protocol.PacketType.POSE, pose)
		send(Protocol.PacketType.EXPRESSION, expression)
		poll()
		await tree.create_timer(0.03).timeout
	poll()


## Looks at the frames of the virtual camera since the last call: how many there were, and that none of
## them has the video, also half transparent over the background.
func check_no_video(what: String) -> int:
	var count := output.frames.size()
	check(count > 0, "%s: there are frames" % what)
	for frame: Dictionary in output.frames:
		var pixels: PackedByteArray = frame["pixels"]
		var bright := 0
		for i in range(0, pixels.size(), 3):
			if pixels[i] > 150 and pixels[i + 2] > 150 and pixels[i + 1] < 90:
				bright += 1
		if bright > 0 or not frame["color"].is_equal_approx(Color("#35506b")):
			check(false, "%s: %d pixels of the video, the corner is %s" % [what, bright, frame["color"]])
			break
	output.frames.clear()
	return count


func test_video_never_replaces_the_character() -> void:
	await start()
	output.keeps_pixels = true
	AvatarLoader.is_held = true  # the character must not come before the checks
	await open_small()
	app.editor.toggle_all_outputs()
	await opened()
	check(await until(func() -> bool: return not tracker.of_type("configure").is_empty()), "configured")
	check_eq(analyses(), ["pose", "expression", "hands"], "no mask")

	# The character is not here yet.
	check(character().model == null, "it is still loading")
	await film(10, true)
	check(character().model == null, "it has not come yet")
	AvatarLoader.is_held = false
	check_no_video("while loading")
	var is_ready := func() -> bool: return character().model != null and not character().is_loading()
	while not is_ready.call() and output.frames.size() < 600:
		await film(1, true)
	await film(30, true)
	check(is_ready.call(), "loaded")
	check(character().rig.head_place().basis.get_euler().y > 0.4, "follows the face")
	check_no_video("with a face")

	# A file that is broken inside, and then one that is not there.
	var first := character().model
	var broken := folder.path_join("broken.vrm")
	var file := FileAccess.open(broken, FileAccess.WRITE)
	file.store_buffer(FileAccess.get_file_as_bytes("res://assets/avatars/godette.vrm").slice(0, 40000))
	file.close()
	var scenes := app.editor.model.scenes
	scenes.set_object_value("main", "avatar", "avatar", broken)
	while character().error == "" and output.frames.size() < 600:
		await film(1, true)
	check_eq(character().error, AvatarLoader.DAMAGED, "the error")
	check(is_same(character().model, first), "the old one stays")
	await film(5, true)
	check_no_video("a broken character")
	app.editor.model.undo()

	await film(40, false)
	check(absf(character().rig.head_place().basis.get_euler().y) < 0.05, "at rest without a face")
	check_no_video("without a face")
	await film(30, true)
	check(character().rig.head_place().basis.get_euler().y > 0.4, "the face is back")
	check_no_video("the face is back")

	# The tracker is gone in the middle of a turn.
	tracker.stream.disconnect_from_host()
	tracker.stream = null
	tracker._header = null
	tracker.server.stop()
	await until(func() -> bool: return false, 2000)
	check(absf(character().rig.head_place().basis.get_euler().y) < 0.05, "at rest without the tracker")
	var count := check_no_video("without the tracker")
	check(count > 20, "it breathes, the picture does not freeze: %d frames" % count)
	stop()


## Speaks for the microphone of the application.
class FakeDevice:
	extends Microphone.Device
	var is_open := false

	func start(_name: String) -> bool:
		is_open = true
		return true

	func stop() -> void:
		is_open = false

	func rate() -> float:
		return 48000.0

	func read() -> PackedVector2Array:
		var result := PackedVector2Array()
		for i in 1600:
			result.append(Vector2.ONE * randfn(0.0, 0.1 if Time.get_ticks_msec() % 1000 < 700 else 0.0005))
		return result


func test_the_microphone() -> void:
	await start()
	var device := FakeDevice.new()
	app.editor.live_show.microphone.device = device
	await open_small()
	await until(func() -> bool: return not tracker.of_type("configure").is_empty())
	await frames(20)
	check(not device.is_open, "the camera is enough")
	var scenes := app.editor.model.scenes
	scenes.set_object_value("main", "avatar", "mouth", "both")
	check(await until(func() -> bool: return device.is_open), "the character needs it")
	check_eq(analyses(), ["pose", "expression", "hands"], "the tracker knows nothing about it")
	var tracking := app.editor.live_show.tracking
	check(await until(func() -> bool: return tracking.number("voice") > 0.4), "a voice")
	check(await until(func() -> bool: return not character().is_loading(), 20000), "loaded")
	tracker.send_video(1, VIDEO)
	var speaks := func() -> bool:
		return AvatarFace.VISEMES.any(
			func(name: String) -> bool: return character().face.weight(name) > 0.2
		)
	check(await until(speaks), "it speaks")
	scenes.set_object_value("main", "avatar", "mouth", "camera")
	check(await until(func() -> bool: return not device.is_open), "closed again")

	var panel := app.editor.scene.tracking_panel
	app.editor.show_tab(EditorScreen.Tab.SCENE)
	panel.open(true)
	await frames(20)
	check(not device.is_open, "the panel alone does not open it")
	panel.voice_button.button_pressed = true
	check(await until(func() -> bool: return device.is_open), "the group does")
	check(await until(func() -> bool: return panel.meters["voice"].value > 0.2), "the meter")
	app.settings.set_value("microphone", Microphone.OFF)
	check(await until(func() -> bool: return panel.voice_note.visible), "a note")
	check_eq(panel.voice_note.text, Microphone.IS_OFF, "why there is no voice")
	check(not device.is_open, "off")
	app.settings.set_value("microphone", "")
	check(await until(func() -> bool: return device.is_open), "on again")
	app.show_start()
	await frames(5)
	check(not device.is_open, "no project, no microphone")
	stop()
