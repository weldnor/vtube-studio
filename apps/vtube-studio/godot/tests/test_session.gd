extends TestCase
## Session against a fake tracker and a fake output in the same process.

const SIZE := Vector2i(64, 36)
const CAMERA := "virtual_camera"
const BROWSER := "browser_source"
const MICROPHONE := "virtual_microphone"


## Accepts one client and remembers what it sends.
class Peer:
	var server := TCPServer.new()
	var stream: StreamPeerTCP
	var controls: Array[Dictionary] = []
	var frames: Array[Dictionary] = []  # {"output", "color"}, and "pixels" when they are kept
	var keeps_pixels := false
	var sound_blocks := 0
	var _header: Protocol.Packet

	func _init() -> void:
		server.listen(0, "127.0.0.1")

	func poll() -> void:
		if stream == null:
			if not server.is_connection_available():
				return
			stream = server.take_connection()
		stream.poll()
		while true:
			if _header == null:
				if stream.get_available_bytes() < Protocol.HEADER_SIZE:
					return
				_header = Protocol.Packet.new()
				Protocol.parse_header(stream.get_data(Protocol.HEADER_SIZE)[1], _header)
			if stream.get_available_bytes() < _header.length:
				return
			var payload: PackedByteArray = stream.get_data(_header.length)[1]
			if _header.type == Protocol.PacketType.CONTROL:
				controls.append(Protocol.unpack_control(payload))
			elif _header.type == Protocol.PacketType.AUDIO:
				sound_blocks += 1
			else:
				var color := Color8(payload[0], payload[1], payload[2])
				for output: String in controls[-1].get("outputs", []):
					frames.append({"output": output, "color": color})
					if keeps_pixels:
						frames[-1]["pixels"] = payload
			_header = null

	func send(message: Dictionary) -> void:
		stream.put_data(Protocol.pack_control(message))

	func send_video(id: int, color: Color) -> void:
		var image := Image.create_empty(SIZE.x, SIZE.y, false, Image.FORMAT_RGB8)
		image.fill(color)
		var data := image.get_data()
		var now := Protocol.now_us()
		var header := Protocol.pack_header(1, 1, id, now, SIZE.x, SIZE.y, data.size())
		stream.put_data(header + data)

	func send_mask(id: int) -> void:
		var header := Protocol.pack_header(
			Protocol.PacketType.MASK, Protocol.PixelFormat.R8, id, Protocol.now_us(), 1, 1, 1
		)
		stream.put_data(header + PackedByteArray([255]))

	func of_type(type: String) -> Array:
		return controls.filter(func(m: Dictionary) -> bool: return m.get("type") == type)


var tracker := Peer.new()
var output := Peer.new()
var session: Session
var model := ProjectModel.new()


func link(from: String, to: String) -> Dictionary:
	return {"from": Array(from.split(".")), "to": Array(to.split("."))}


func poll() -> void:
	tracker.poll()
	output.poll()


func start() -> void:
	var data := {
		"format_version": 5,
		"output": {"width": SIZE.x, "height": SIZE.y},
		"nodes":
		[
			{"id": "cam", "type": "CameraSource"},
			{"id": "mask", "type": "PersonMask"},
			{"id": "blur", "type": "BackgroundBlur"},
			{"id": "view", "type": "Output"},
		],
		"links":
		[
			link("cam.video", "mask.video"),
			link("cam.video", "blur.video"),
			link("mask.mask", "blur.mask"),
			link("blur.video", "view.video"),
		],
	}
	check_eq(model.load_text(JSON.stringify(data), "res://t.vtube"), PackedStringArray(), "open")
	session = Session.new(tracker.server.get_local_port(), output.server.get_local_port())
	tree.root.add_child(session)
	check_eq(session.apply(model.project), "", "apply")
	var connected := func() -> bool: return tracker.stream != null and output.stream != null
	check(await until(connected), "connected")
	tracker.send({"type": "hello"})
	output.send({"type": "hello", "open": ["ghost"]})
	check(
		await until(func() -> bool: return not tracker.of_type("configure").is_empty()),
		"the tracker gets settings"
	)
	check(
		await until(func() -> bool: return not output.of_type("close").is_empty()),
		"an output of another project is closed"
	)
	check_eq(output.of_type("close")[0]["output"], "ghost", "its id")


func stop() -> void:
	session.free()
	model.free()


func test_muting_stops_the_mask() -> void:
	await start()
	check_eq(tracker.of_type("configure")[-1]["analyses"], ["mask"], "before")
	tracker.controls.clear()
	model.set_param("blur", "radius", 3)
	session.apply(model.project)
	model.set_muted(["blur"], true)
	session.apply(model.project)
	check(
		await until(func() -> bool: return not tracker.of_type("configure").is_empty()), "sent"
	)
	var messages := tracker.of_type("configure")
	check_eq(messages.size(), 1, "a radius does not concern the tracker")
	check_eq(messages[0]["analyses"], [], "nobody needs the mask")

	tracker.controls.clear()
	model.remove_nodes(["cam", "mask", "blur", "view"])
	session.apply(model.project)
	check(
		await until(func() -> bool: return not tracker.of_type("close").is_empty()),
		"without a camera node the camera is released"
	)
	stop()


func test_output_is_switched_and_fed() -> void:
	await start()
	tracker.send_video(1, Color.RED)
	check(await until(func() -> bool: return session.rendered > 0), "the picture is live")
	check(output.of_type("open").is_empty(), "opening a project starts no outputs")
	check(output.frames.is_empty(), "and sends no frames")

	session.start_output(CAMERA)
	check_eq(session.output(CAMERA).state, Session.OutputState.STARTING, "starting")
	check(await until(func() -> bool: return not output.of_type("open").is_empty()), "open")
	check_eq(output.of_type("open")[0]["width"], float(SIZE.x), "size")
	output.send({"type": "ack", "of": "open", "output": CAMERA, "device": "Fake"})
	check(
		await until(
			func() -> bool: return session.output(CAMERA).state == Session.OutputState.ON
		),
		"on"
	)
	check_eq(session.output(CAMERA).device, "Fake", "device")
	tracker.send_video(2, Color.GREEN)
	check(await until(func() -> bool: return not output.frames.is_empty()), "a frame")
	check_eq(output.frames[-1], {"output": CAMERA, "color": Color.GREEN}, "its content")

	# A broken graph sends nothing: the output repeats the last frame.
	output.frames.clear()
	model.disconnect_input("blur", "mask")
	session.apply(model.project)
	tracker.send_video(3, Color.BLUE)
	var later := Time.get_ticks_msec() + 300
	await until(func() -> bool: return Time.get_ticks_msec() > later)
	check(output.frames.is_empty(), "held")
	check_eq(session.output(CAMERA).state, Session.OutputState.ON, "still on")

	model.undo()
	session.apply(model.project)
	output.controls.clear()
	model.remove_nodes(["view"])
	session.apply(model.project)
	check(await until(func() -> bool: return not output.of_type("close").is_empty()), "removed")
	session.start_all_outputs()
	check(session.enabled_outputs().is_empty(), "nothing is started without an Output node")
	stop()


func test_mirror_of_the_output() -> void:
	await start()
	# The left half is red, the right one is green. The fake output looks at the first pixel.
	var image := Image.create_empty(SIZE.x, SIZE.y, false, Image.FORMAT_RGB8)
	image.fill(Color.GREEN)
	image.fill_rect(Rect2i(0, 0, SIZE.x / 2, SIZE.y), Color.RED)
	image.save_png(OS.get_cache_dir().path_join("vtube-mirror-%d.png" % OS.get_process_id()))
	var path := OS.get_cache_dir().path_join("vtube-mirror-%d.png" % OS.get_process_id())
	model.add_node("ImageSource", Vector2.ZERO)
	model.set_param("image_source", "image", path)
	model.connect_ports("image_source", "video", "view", "video")
	check_eq(session.apply(model.project), "", "apply")
	session.start_output(CAMERA)
	var last := func(color: Color) -> bool:
		return not output.frames.is_empty() and output.frames[-1]["color"] == color
	check(await until(last.bind(Color.RED)), "as it is")
	model.set_param("view", "mirror_preview", false)
	model.set_param("view", "mirror_output", true)
	session.apply(model.project)
	check(await until(last.bind(Color.GREEN)), "mirrored")
	DirAccess.remove_absolute(path)
	stop()


## A half transparent picture without a camera: the page gets it with alpha, the virtual camera on black.
func test_browser_source_keeps_transparency() -> void:
	await start()
	var image := Image.create_empty(SIZE.x, SIZE.y, false, Image.FORMAT_RGBA8)
	image.fill(Color(1.0, 0.0, 0.0, 0.5))
	var path := OS.get_cache_dir().path_join("vtube-half-%d.png" % OS.get_process_id())
	image.save_png(path)
	model.add_node("ImageSource", Vector2.ZERO)
	model.set_param("image_source", "image", path)
	model.connect_ports("image_source", "video", "view", "video")
	check_eq(session.apply(model.project), "", "apply")
	output.keeps_pixels = true
	session.start_output(BROWSER)
	check(await until(func() -> bool: return not output.of_type("open").is_empty()), "open")
	check_eq(output.of_type("open")[0].get("transparent"), true, "asks for alpha")
	check(not output.of_type("open")[0].has("device"), "and for no device")
	output.send({"type": "ack", "of": "open", "output": BROWSER, "device": "http://127.0.0.1:7714/"})
	await until(func() -> bool: return session.output(BROWSER).state == Session.OutputState.ON)
	session.rendered = 0
	await until(func() -> bool: return session.rendered > 5)
	check(output.frames.is_empty(), "nobody has opened the page")

	output.send({"type": "watched", "output": BROWSER, "watched": true})
	session.start_output(CAMERA)
	var of := func(id: String) -> Array:
		return output.frames.filter(func(it: Dictionary) -> bool: return it["output"] == id)
	var both := func() -> bool: return not (of.call(BROWSER).is_empty() or of.call(CAMERA).is_empty())
	check(await until(both), "both get frames")
	if both.call():
		var clear: PackedByteArray = of.call(BROWSER)[-1]["pixels"]
		check_eq(clear.size(), SIZE.x * SIZE.y * 4, "RGBA")
		check(absi(clear[3] - 128) <= 1, "alpha %d" % clear[3])
		check(absi(clear[0] - 128) <= 1 and clear[1] == 0, "multiplied by alpha: %d" % clear[0])
		var solid: PackedByteArray = of.call(CAMERA)[-1]["pixels"]
		check_eq(solid.size(), SIZE.x * SIZE.y * 3, "RGB")
		check(absi(solid[0] - 128) <= 1, "on black: %d" % solid[0])

	output.send({"type": "watched", "output": BROWSER, "watched": false})
	await until(func() -> bool: return not session.output(BROWSER).is_watched)
	await frames(10)
	output.frames.clear()
	await until(func() -> bool: return output.frames.size() > 5)
	check(of.call(BROWSER).is_empty(), "the page is closed")
	DirAccess.remove_absolute(path)
	stop()


func test_camera_of_this_computer() -> void:
	await start()
	check_eq(tracker.of_type("configure")[-1]["camera"], 0.0, "the camera of the node")
	tracker.controls.clear()
	session.set_camera_override("Logitech C920")
	check(
		await until(func() -> bool: return not tracker.of_type("configure").is_empty()), "sent"
	)
	check_eq(tracker.of_type("configure")[-1]["camera"], "Logitech C920", "from the settings")
	check(not model.is_modified(), "the project is not changed")
	check(model.param("cam", "device") == 0, "the node keeps its camera")

	tracker.controls.clear()
	model.set_param("blur", "radius", 4)
	session.apply(model.project)
	model.set_param("cam", "pose_smoothing", 0.2)
	session.apply(model.project)
	check(
		await until(func() -> bool: return not tracker.of_type("configure").is_empty()),
		"a change of the node"
	)
	check_eq(tracker.of_type("configure")[-1]["camera"], "Logitech C920", "keeps the override")

	tracker.controls.clear()
	session.set_camera_override("")
	check(
		await until(func() -> bool: return not tracker.of_type("configure").is_empty()), "back"
	)
	check_eq(tracker.of_type("configure")[-1]["camera"], 0.0, "as in the project")
	stop()


func test_virtual_camera_device() -> void:
	await start()
	session.start_output("virtual_camera")
	check(await until(func() -> bool: return not output.of_type("open").is_empty()), "open")
	check(not output.of_type("open")[0].has("device"), "automatic sends no device")
	output.send({"type": "ack", "of": "open", "output": "virtual_camera", "device": "OBS Virtual Camera"})
	await until(func() -> bool: return session.output("virtual_camera").state == Session.OutputState.ON)

	output.controls.clear()
	session.set_virtual_camera("Unity Video Capture")
	check(await until(func() -> bool: return not output.of_type("open").is_empty()), "again")
	check_eq(output.of_type("open")[0]["device"], "Unity Video Capture", "the device")
	check_eq(output.of_type("open")[0]["output"], "virtual_camera", "the same output")

	output.controls.clear()
	session.set_virtual_camera("Unity Video Capture")
	session.stop_output("virtual_camera")
	await until(func() -> bool: return not output.of_type("close").is_empty())
	check(output.of_type("open").is_empty(), "the same device does not reopen")
	stop()


func test_device_error_stays_on_its_output() -> void:
	await start()
	session.start_all_outputs()
	await until(func() -> bool: return not output.of_type("open").is_empty())
	output.send({"type": "error", "output": CAMERA, "message": "Install OBS Studio"})
	check(
		await until(
			func() -> bool: return session.output(CAMERA).state == Session.OutputState.FAILED
		),
		"failed"
	)
	check_eq(session.output(CAMERA).error, "Install OBS Studio", "text")
	output.controls.clear()
	model.set_param("blur", "radius", 3)
	session.apply(model.project)
	session.start_all_outputs()
	check(await until(func() -> bool: return not output.of_type("open").is_empty()), "retry")
	var retried := output.of_type("open").filter(
		func(m: Dictionary) -> bool: return m["output"] == CAMERA
	)
	check_eq(retried.size(), 1, "only when the user asks")
	stop()


func test_analysis_error_stays_until_it_works() -> void:
	await start()
	var failed := {"type": "error", "code": "analysis_failed", "analysis": "mask", "message": "No model"}
	tracker.send(failed)
	tracker.send({"type": "error", "code": "camera_unavailable", "message": "Busy"})
	check(await until(func() -> bool: return session.camera_error == "Busy"), "both errors")
	check_eq(session.tracker_error, "Busy\nNo model", "text")
	tracker.send({"type": "ack", "of": "configure"})
	check(await until(func() -> bool: return session.camera_error == ""), "the camera works")
	check_eq(session.tracker_error, "No model", "the analysis still does not")
	tracker.send({"type": "ack", "of": "analysis", "analysis": "mask"})
	check(await until(func() -> bool: return session.tracker_error == ""), "it works again")

	tracker.send(failed)
	check(await until(func() -> bool: return session.tracker_error != ""), "failed again")
	model.set_muted(["blur"], true)
	session.apply(model.project)
	check_eq(session.tracker_error, "", "nobody needs the mask")
	stop()


func pause(ms: int) -> void:
	var later := Time.get_ticks_msec() + ms
	await until(func() -> bool: return Time.get_ticks_msec() > later)


func test_frame_waits_for_its_own_mask() -> void:
	await start()
	session.mask_wait_us = 60_000_000
	tracker.send_video(1, Color.RED)
	await pause(150)
	check_eq(session.rendered, 0, "the mask is not there yet")
	tracker.send_mask(1)
	check(await until(func() -> bool: return session.rendered == 1), "drawn with the mask")
	tracker.send_video(2, Color.RED)
	await pause(150)
	check_eq(session.rendered, 1, "the mask of another frame does not count")
	tracker.send_video(3, Color.RED)
	tracker.send_mask(3)
	check(await until(func() -> bool: return session.rendered == 2), "the newest frame")

	tracker.send_video(4, Color.RED)
	await pause(50)
	tracker.send({"type": "error", "code": "analysis_failed", "analysis": "mask", "message": "x"})
	check(await until(func() -> bool: return session.rendered == 3), "no mask will come")
	stop()


func test_late_masks_do_not_hold_the_picture() -> void:
	await start()
	session.mask_wait_us = 50_000
	tracker.send_video(1, Color.RED)
	check(await until(func() -> bool: return session.rendered == 1), "drawn after the limit")
	session.mask_wait_us = 60_000_000
	tracker.send_video(2, Color.RED)
	check(await until(func() -> bool: return session.rendered == 2), "the next one at once")
	tracker.send_mask(2)
	await pause(50)
	tracker.send_video(3, Color.RED)
	await pause(150)
	check_eq(session.rendered, 2, "a mask came in time, so frames wait again")
	stop()


func test_project_without_a_mask_does_not_wait() -> void:
	await start()
	session.mask_wait_us = 60_000_000
	model.set_muted(["blur"], true)
	session.apply(model.project)
	tracker.send_video(1, Color.RED)
	check(await until(func() -> bool: return session.rendered > 0), "drawn")
	stop()


## The picture goes to the output instead of the camera.
func show_picture(is_shown: bool) -> void:
	if model.node("image_source").is_empty():
		model.add_node("ImageSource", Vector2.ZERO)
		model.set_param("image_source", "image", "builtin:backgrounds/evening_room.jpg")
	var source := "image_source" if is_shown else "cam"
	model.connect_ports(source, "video", "view", "video")
	check_eq(session.apply(model.project), "", "apply")


func test_graph_without_a_camera_has_its_own_clock() -> void:
	await start()
	show_picture(true)
	session.start_output(CAMERA)
	output.send({"type": "ack", "of": "open", "output": CAMERA, "device": "Fake"})
	check(await until(func() -> bool: return session.rendered > 0), "no camera is needed")
	await pause(200)
	session.rendered = 0
	output.frames.clear()
	var from := Time.get_ticks_usec()
	await pause(1500)
	var expected := (Time.get_ticks_usec() - from) / 1e6 * 30.0
	check(absf(session.rendered - expected) <= 3, "30 FPS: %d, not %.1f" % [session.rendered, expected])
	check(absf(output.frames.size() - expected) <= 4, "and in the output: %d" % output.frames.size())

	# Frames of the camera change nothing.
	session.rendered = 0
	from = Time.get_ticks_usec()
	for i in 20:
		tracker.send_video(100 + i, Color.RED)
		await pause(25)
	expected = (Time.get_ticks_usec() - from) / 1e6 * 30.0
	check(absf(session.rendered - expected) <= 3, "the same pace: %d, not %.1f" % [session.rendered, expected])
	check(output.frames.all(func(it: Dictionary) -> bool: return it["color"] != Color.RED), "no camera")

	# Back to the camera: nothing until its frame, and then only its frames.
	show_picture(false)
	await pause(100)
	session.rendered = 0
	output.frames.clear()
	await pause(300)
	check_eq(session.rendered, 0, "the clock has stopped")
	for i in 3:
		tracker.send_video(200 + i, Color.RED)
		var count := i + 1
		check(await until(func() -> bool: return session.rendered == count), "frame %d" % i)
	await pause(100)
	check_eq(session.rendered, 3, "no other frames")
	check(output.frames.size() > 0, "the output works")
	for frame in output.frames:
		check_eq(frame["color"], Color.RED, "no empty frames")
	stop()


func test_quality_of_the_mask_goes_to_the_tracker() -> void:
	await start()
	check_eq(tracker.of_type("configure")[-1]["mask_quality"], "fast", "by default")
	tracker.controls.clear()
	model.set_param("mask", "quality", "accurate")
	session.apply(model.project)
	check(
		await until(func() -> bool: return not tracker.of_type("configure").is_empty()), "sent"
	)
	check_eq(tracker.of_type("configure")[-1]["mask_quality"], "accurate", "at once")
	model.disconnect_input("blur", "mask")
	model.disconnect_input("blur", "video")
	model.connect_ports("cam", "video", "view", "video")
	check_eq(model.working.mask_quality(), "fast", "a mask that nobody uses does not count")
	stop()


func test_recording_is_not_one_of_the_outputs() -> void:
	await start()
	session.captures_folder = "C:/videos"
	session.start_all_outputs()
	check(not session.is_recording(), "'Start all' does not record")
	session.stop_all_outputs()
	output.controls.clear()
	session.start_output(Session.RECORDING)
	check(session.is_recording() and session.enabled_outputs().is_empty(), "it is by itself")
	check("new file" in session.reopening_text() and "call" not in session.reopening_text(), "a new format")
	var opened := func() -> bool:
		return output.of_type("open").any(func(m: Dictionary) -> bool: return m["output"] == "recording")
	check(await until(opened), "opened")
	var message: Dictionary = output.of_type("open")[-1]
	check_eq(message.get("file"), "C:/videos/t", "the folder and the name of the project")
	output.send({"type": "ack", "of": "open", "output": "recording", "device": "C:/videos/t 1.mp4"})
	var is_on := func() -> bool:
		return session.output(Session.RECORDING).state == Session.OutputState.ON
	check(await until(is_on), "on")
	tracker.send_video(1, Color.RED)
	tracker.send_mask(1)
	check(await until(func() -> bool: return not output.frames.is_empty()), "a frame")
	check_eq(output.frames[0]["output"], "recording", "for the file")
	check(not session._is_on_air(), "nobody watches live")
	session.stop_all_outputs()
	check(session.is_recording(), "'Stop all' does not stop it")
	model.remove_nodes(["view"])
	session.apply(model.project)
	check(not session.is_recording(), "nothing to record")
	stop()


func test_captured_files() -> void:
	await start()
	var folder := OS.get_cache_dir().path_join("vtube-captures-%d" % OS.get_process_id())
	session.captures_folder = folder
	var results: Array = []
	session.captured.connect(func(path: String, error: String) -> void: results.append([path, error]))
	model.set_param("view", "mirror_output", true)
	session.apply(model.project)
	tracker.send_video(1, Color.RED)
	tracker.send_mask(1)
	check(await until(func() -> bool: return session.rendered > 0), "a picture")
	session.take_photo()
	session.take_photo()
	check(await until(func() -> bool: return results.size() == 2), "two photos")
	check(results[0][0] != results[1][0], "in the same second they have different names")
	for result: Array in results:
		check_eq(result[1], "", "no error")
		var image := Image.load_from_file(result[0])
		check(image != null and image.get_size() == SIZE, "the size of the output")
		check(image != null and image.get_pixel(5, 5).is_equal_approx(Color.RED), "the picture")
		check(image != null and image.get_format() == Image.FORMAT_RGB8, "without transparency")

	# The end of a recording: only a file that is there is announced.
	for path: String in [results[0][0], folder.path_join("nothing.mp4")]:
		session.start_output(Session.RECORDING)
		output.send({"type": "ack", "of": "open", "output": "recording", "device": path})
		var is_on := func() -> bool:
			return session.output(Session.RECORDING).state == Session.OutputState.ON
		check(await until(is_on), "on")
		session.stop_output(Session.RECORDING)
		output.send({"type": "ack", "of": "close", "output": "recording"})
		await until(func() -> bool: return session._closing_video == "")
	check_eq(results.size(), 3, "one video")
	check_eq(results[2], [results[0][0], ""], "its path")

	session.captures_folder = String(results[0][0]).path_join("folder")
	session.take_photo()
	check("Cannot create the file" in results[3][1], "a folder that cannot be made")
	for file in DirAccess.get_files_at(folder):
		DirAccess.remove_absolute(folder.path_join(file))
	DirAccess.remove_absolute(folder)
	stop()


## The project of `start` with a microphone that goes to the voice output.
func start_with_sound() -> void:
	await start()
	var mic := model.add_node("AudioMicrophone", Vector2.ZERO)
	var voice := model.add_node("AudioOutput", Vector2.ZERO)
	model.connect_ports(mic, "audio", voice, "audio")
	check_eq(session.apply(model.project), "", "apply with sound")


func opened_microphone() -> Array:
	return output.of_type("open").filter(
		func(m: Dictionary) -> bool: return m["output"] == MICROPHONE
	)


func camera_delay() -> float:
	var opened := output.of_type("open").filter(
		func(m: Dictionary) -> bool: return m["output"] == CAMERA
	)
	return opened[-1]["delay_ms"] if not opened.is_empty() else -1.0


func test_advice_about_the_video_delay() -> void:
	await start_with_sound()
	for id: String in [MICROPHONE, CAMERA]:
		session.start_output(id)
		output.send({"type": "ack", "of": "open", "output": id, "device": "Fake"})
		await until(func() -> bool: return session.output(id).state == Session.OutputState.ON)
	var report := func(video: float, audio: float) -> void:
		output.send({"type": "stats", "output": CAMERA, "total": {"mean": video, "p95": video}})
		output.send({"type": "stats", "output": MICROPHONE, "kind": "audio", "audio_ms": {"mean": audio, "p95": audio}})
		await until(func() -> bool: return session._video_ms == video and session._audio_ms == audio)
	await report.call(120.0, 60.0)
	check_eq(session.advised_video_delay(), 0.0, "the voice is not late")
	check_eq(session.current_audio_delay(), 60.0, "it waits")
	await report.call(120.0, 250.0)
	check_eq(session.advised_video_delay(), 130.0, "advice")
	check_eq(session.current_audio_delay(), 0.0, "the voice does not wait")
	check_eq(session.video_delay, 0.0, "only the user changes it")
	session.set_video_delay(130.0)
	check_eq(session.advised_video_delay(), 0.0, "the reports are old")
	await report.call(121.0, 250.0)
	await report.call(250.0, 251.0)
	check_eq(session.advised_video_delay(), 0.0, "good")
	await report.call(252.0, 300.0)
	check_eq(session.advised_video_delay(), 180.0, "the voice became later")
	session.stop_output(CAMERA)
	check_eq(session.advised_video_delay(), 0.0, "nobody sees the lips")
	stop()


func test_virtual_microphone_needs_a_voice_output() -> void:
	await start()
	session.start_output(MICROPHONE)
	check(session.enabled_outputs().is_empty(), "no sound to send")
	stop()


func test_virtual_microphone() -> void:
	await start_with_sound()
	var block := PackedVector2Array()
	block.resize(480)
	session.send_sound(0, 1, block)
	session.start_output(MICROPHONE)
	check(await until(func() -> bool: return not opened_microphone().is_empty()), "open")
	var message: Dictionary = opened_microphone()[0]
	check_eq(message["kind"], "audio", "kind")
	check_eq(message["delay_ms"], 0.0, "no delay is measured yet")
	check(not message.has("width"), "no picture")
	check(output.frames.is_empty(), "nothing was sent while it was off")
	output.send({"type": "ack", "of": "open", "output": MICROPHONE, "device": "CABLE Output"})
	await until(func() -> bool: return session.output(MICROPHONE).state == Session.OutputState.ON)

	# The picture is later than the sound by 80 ms.
	session.start_output(CAMERA)
	output.send({"type": "ack", "of": "open", "output": CAMERA, "device": "Fake"})
	await until(func() -> bool: return session.output(CAMERA).state == Session.OutputState.ON)
	output.send({"type": "stats", "output": CAMERA, "total": {"mean": 120.0, "p95": 130.0}})
	output.send(
		{"type": "stats", "output": MICROPHONE, "kind": "audio", "audio_ms": {"mean": 40.0, "p95": 45.0}}
	)
	check(await until(func() -> bool: return session.measured_delay == 80.0), "measured")
	check(
		await until(func() -> bool: return opened_microphone()[-1]["delay_ms"] == 80.0), "sent"
	)
	session.set_audio_delay(25.0)
	check(
		await until(func() -> bool: return opened_microphone()[-1]["delay_ms"] == 25.0), "by hand"
	)

	session.set_video_delay(130.0)
	check(await until(func() -> bool: return camera_delay() == 130.0), "video delay")
	check_eq(session.output(CAMERA).state, Session.OutputState.ON, "the camera stays on")

	model.remove_nodes(["view"])
	session.apply(model.project)
	check_eq(Array(session.enabled_outputs()), [MICROPHONE], "it does not need the picture")
	model.remove_nodes([session.project.find_type("AudioOutput").id])
	session.apply(model.project)
	check(session.enabled_outputs().is_empty(), "nothing to send")
	stop()


func test_virtual_microphone_error_keeps_the_camera() -> void:
	await start_with_sound()
	session.start_all_outputs()
	await until(func() -> bool: return not opened_microphone().is_empty())
	output.send({"type": "error", "output": MICROPHONE, "message": "Install VB-CABLE"})
	check(
		await until(
			func() -> bool: return session.output(MICROPHONE).state == Session.OutputState.FAILED
		),
		"failed"
	)
	check(session.output(CAMERA).state != Session.OutputState.FAILED, "the camera goes on")
	check(not session.is_sending_sound(), "no sound is sent")
	stop()


func test_recording_with_sound() -> void:
	await start_with_sound()
	var opened := func() -> Array:
		return output.of_type("open").filter(
			func(m: Dictionary) -> bool: return m["output"] == Session.RECORDING
		)
	session.start_output(Session.RECORDING)
	await until(func() -> bool: return not opened.call().is_empty())
	check(not opened.call()[0].has("sound"), "off by default")
	check(not session.is_sending_sound(), "nothing is sent")
	session.record_sound = true
	check(not session.is_sending_sound(), "not in the middle of a file")
	session.stop_output(Session.RECORDING)
	output.controls.clear()
	session.start_output(Session.RECORDING)
	await until(func() -> bool: return not opened.call().is_empty())
	check_eq(opened.call()[0].get("sound"), true, "with sound")
	check(session.is_sending_sound(), "sent without the virtual microphone")
	session.stop_output(Session.RECORDING)
	check(not session.is_sending_sound(), "until the end")
	stop()
