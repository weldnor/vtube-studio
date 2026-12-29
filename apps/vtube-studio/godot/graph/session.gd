class_name Session
extends Node
## A running project: talks to the tracker and the output, draws frames and sends them out.
## Knows nothing about windows, the editor and the preview only listen to it.

## A video frame waits this long for its own mask, with another one the edge of the person flickers.
const MASK_WAIT_US := 15_000

## A character goes on by itself when the camera sends nothing for so long.
const CAMERA_SILENCE_US := 500_000

## Where the picture of the `Output` node and the sound of `AudioOutput` can go: id -> title for the user. They are not part of the
## project, so a running output goes on when another project is opened.
const OUTPUTS: Dictionary = {
	VIRTUAL_CAMERA: "Virtual camera",
	BROWSER_SOURCE: "Browser source",
	VIRTUAL_MICROPHONE: "Virtual microphone",
}
const VIRTUAL_CAMERA := "virtual_camera"
## A web page on this computer that keeps the transparent places, for OBS.
const BROWSER_SOURCE := "browser_source"
## Takes the sound of the `AudioOutput` node and no picture.
const VIRTUAL_MICROPHONE := "virtual_microphone"
## Goes on and off like an output, but by itself: "Start all" must not fill the disk.
const RECORDING := "recording"

## `audio_delay` that follows the measured latencies.
const AUTO_DELAY := -1.0
const MAX_AUDIO_DELAY_MS := 1000.0
## The output process keeps the frames of this time in memory.
const MAX_VIDEO_DELAY_MS := 1000.0
## The automatic delay moves only by more than this: every change of it is heard.
const DELAY_STEP_MS := 15.0

## The reports of the virtual camera are about the last second.
const OLD_REPORTS := 2
const ADVICE_STEP_MS := 10.0

enum OutputState { OFF, STARTING, ON, FAILED }

## `runner` of `live` was replaced: take its textures again.
signal picture_replaced
## State or error of an output changed.
signal output_changed(id: String)
## Answer to `request_cameras`: a list of {"index", "name"}.
signal cameras_listed(cameras: Array)
## A frame is about to be drawn: the last moment to change something in it.
signal frame_due
signal project_closed
## A photo or a video is in this file, or the photo could not be taken because of the error.
signal captured(path: String, error: String)
## A video frame, a mask, a pose, an expression or hands came.
signal packet_received(packet: Protocol.Packet)
## The tracker works with this camera now.
signal camera_opened(name: String)
## Error of the tracker, of the camera or of an analysis appeared or disappeared.
signal tracker_error_changed
## A helper process is gone, it will be connected again. `title` is for the user.
signal process_lost(title: String)
## The delay of the virtual microphone, chosen or measured, is another one.
signal audio_delay_changed


class Output:
	## The id that the output process knows.
	var channel := ""
	var state := OutputState.OFF
	## Name of the virtual camera, address of the page or path of the video while it is on.
	var device := ""
	## When it got this device.
	var started_ms := 0
	## Nobody looks at the page of a browser source until the output process tells so.
	var is_watched := true
	var error := ""
	## Only for the recording. It keeps the choice of its start: another one would begin a new file.
	var has_sound := false
	## What the output process can install to repair the error, or an empty string.
	var installable := ""
	## Progress of the installation, or an empty string.
	var installing := ""


var live := LiveGraph.new()
## The last project that worked, without the nodes that do not. It is what the picture shows.
var project: Project
## No picture comes because of this.
var camera_error := ""
## Analysis -> error text. The picture goes on without its results.
var analysis_errors := {}
## All of the above as one text.
var tracker_error: String:
	get:
		var lines := PackedStringArray([camera_error] if camera_error != "" else [])
		lines.append_array(PackedStringArray(analysis_errors.values()))
		return "\n".join(lines)
var rendered := 0
var mask_wait_us := MASK_WAIT_US
## The camera of this computer from the settings, by name; empty is the camera of the project.
var camera_override := ""
## The virtual camera from the settings; empty is the first one that the output finds.
var virtual_camera := ""
## Delay of the virtual microphone in ms from the settings, or `AUTO_DELAY`.
var audio_delay := AUTO_DELAY
## Delay of the virtual camera in ms from the settings, for a voice that is later than the picture.
var video_delay := 0.0
## The next recording gets the sound of `AudioOutput` too.
var record_sound := false
## How much later than the sound the picture leaves, as measured last.
var measured_delay := 0.0
## Where photos and videos go.
var captures_folder := AppSettings.default_captures_folder()
## The last answer to `request_cameras`.
var cameras: Array = []

var transfer_stats := LatencyStats.new()
var render_stats := LatencyStats.new()
var preview_stats := LatencyStats.new()
var remote_stats := {}

var _tracker: BridgeClient
var _output: BridgeClient
# Whether the process has greeted us; before that nothing is sent, as the greeting sends it all.
var _tracker_ready := false
var _output_ready := false
var _extra_analyses: PackedStringArray = []
var _tracker_settings := {}  # what the tracker was told last
var _outputs: Dictionary = {}  # id from OUTPUTS or RECORDING -> Output, only those the user turned on
var _closing_video := ""  # the output process is finishing this file
var _photo_tasks: Array[int] = []  # of the WorkerThreadPool
var _drawing: BridgeClient.Received  # the camera frame being drawn now
var _waiting: BridgeClient.Received  # the camera frame that waits for its mask
var _waiting_since_us := 0
var _has_own_clock := false  # the graph does not use the camera, so nobody else sets the pace
var _next_tick_us := 0
var _tick := 0
var _mask_frame_id := -1
var _masks_are_late := false  # then waiting would only add latency
# The last frame that was drawn, to see whether its mask came in time.
var _drawn_frame_id := -1
var _drawn_received_us := 0
var _video_ms := 0.0  # from the camera to the virtual camera, 0 when it is not known
var _audio_ms := 0.0  # the same for the sound, without the delay of the virtual microphone
var _old_reports := 0  # of the virtual camera that may still be about the video delay before
var _transfer := {}  # frame_id and time of the last "sent" message


func _init(tracker_port: int = 7710, output_port: int = 7711) -> void:
	_tracker = BridgeClient.new("tracker", tracker_port)
	_output = BridgeClient.new("output", output_port)


func _ready() -> void:
	add_child(live)
	RenderingServer.frame_post_draw.connect(_on_frame_drawn)
	_tracker.start()
	_output.start()


func _exit_tree() -> void:
	RenderingServer.frame_post_draw.disconnect(_on_frame_drawn)
	_tracker.stop()
	_output.stop()
	for task in _photo_tasks:
		WorkerThreadPool.wait_for_task_completion(task)


## Shows the project; null means that errors keep it from working, then the last good frame stays
## everywhere.
## Outputs go on working, unless the project has no `Output` node.
## Returns an error text, or an empty string.
func apply(new_project: Project) -> String:
	var error := update(new_project)
	if new_project == null or error != "":
		return error
	for id: String in _outputs.keys():
		if not has_source(id):
			stop_output(id)
	for id: String in _outputs:
		if _outputs[id].state != OutputState.FAILED:
			_open_output(id)
	return ""


## The same for changes that do not concern the outputs. They may come with every frame.
func update(new_project: Project) -> String:
	var error := live.apply(new_project)
	if new_project == null or error != "":
		return error
	project = live.shown
	_has_own_clock = not project.follows_camera()
	if _has_own_clock:
		_waiting = null
	_configure_tracker()
	return ""


## Analyses that the project itself does not ask for.
func set_extra_analyses(analyses: PackedStringArray) -> void:
	if analyses != _extra_analyses:
		_extra_analyses = analyses
		_configure_tracker()


## The camera from the settings goes in at once, the project stays as it is.
func set_camera_override(camera: String) -> void:
	camera_override = camera
	_configure_tracker()


## A virtual camera that is on is opened again at once, also after an error.
func set_virtual_camera(device: String) -> void:
	if device == virtual_camera:
		return
	virtual_camera = device
	if _outputs.has(VIRTUAL_CAMERA):
		_open_output(VIRTUAL_CAMERA)


func request_cameras() -> void:
	if _tracker_ready:
		_tracker.send_control({"type": "list_cameras"})


## Whether the project has the node that gives something to this output.
func has_source(id: String) -> bool:
	if project == null:
		return false
	if id == VIRTUAL_MICROPHONE:
		return project.has_audio_output()
	return project.find_type("Output") != null


## The virtual microphone that is on moves to the new delay without a break.
func set_audio_delay(delay: float) -> void:
	if delay == audio_delay:
		return
	audio_delay = delay
	if output(VIRTUAL_MICROPHONE).state in [OutputState.STARTING, OutputState.ON]:
		_open_output(VIRTUAL_MICROPHONE)
	audio_delay_changed.emit()


## The virtual camera that is on is not opened again, so a call does not lose it.
func set_video_delay(delay: float) -> void:
	if delay == video_delay:
		return
	video_delay = delay
	_old_reports = OLD_REPORTS
	if output(VIRTUAL_CAMERA).state in [OutputState.STARTING, OutputState.ON]:
		_open_output(VIRTUAL_CAMERA)


## The video delay for a voice that is later than the picture, 0 when the present one is good.
func advised_video_delay() -> float:
	var is_known := _video_ms > 0.0 and _audio_ms > 0.0 and _old_reports == 0
	for id: String in [VIRTUAL_CAMERA, VIRTUAL_MICROPHONE]:
		is_known = is_known and output(id).state == OutputState.ON
	if not is_known or _audio_ms - _video_ms < DELAY_STEP_MS:
		return 0.0
	var wanted := snappedf(video_delay + _audio_ms - _video_ms, ADVICE_STEP_MS)
	return wanted if wanted <= MAX_VIDEO_DELAY_MS else 0.0


func current_audio_delay() -> float:
	return measured_delay if audio_delay < 0.0 else audio_delay


## Whether the sound of the project may leave the application now.
func is_sending_sound() -> bool:
	return (
		output(VIRTUAL_MICROPHONE).state in [OutputState.STARTING, OutputState.ON]
		or is_recording() and output(RECORDING).has_sound
	)


## A block of the processed sound, see `AudioGraphRunner`.
func send_sound(sequence: int, timestamp_us: int, frames: PackedVector2Array) -> void:
	if is_sending_sound() and _output_ready:
		_output.send_audio(sequence, timestamp_us, frames)


## Does nothing without a node that feeds the output. After a crash `channel` finds the output that still works.
func start_output(id: String, channel: String = "") -> void:
	if not OUTPUTS.has(id) and id != RECORDING or not has_source(id):
		return
	var started := Output.new()
	started.channel = channel if channel != "" else id
	started.is_watched = id != BROWSER_SOURCE
	started.has_sound = id == RECORDING and record_sound and project.has_audio_output()
	_outputs[id] = started
	_open_output(id)


func stop_output(id: String) -> void:
	if not _outputs.has(id):
		return
	if _output_ready:
		_output.send_control({"type": "close", "output": _outputs[id].channel})
	if id == RECORDING:
		_closing_video = _outputs[id].device
	_outputs.erase(id)
	output_changed.emit(id)


## Installs the driver that a failed output needs, then opens the output again.
func install_driver(id: String) -> void:
	if not _output_ready or output(id).installable == "" or output(id).installing != "":
		return
	_outputs[id].installing = "Preparing the installation."
	_output.send_control({"type": "install_driver", "output": _outputs[id].channel})
	output_changed.emit(id)


func start_all_outputs() -> void:
	for id: String in OUTPUTS:
		if output(id).state in [OutputState.OFF, OutputState.FAILED]:
			start_output(id)


func stop_all_outputs() -> void:
	for id in enabled_outputs():
		stop_output(id)


## Everything that needs the picture. The virtual microphone goes on.
func stop_picture() -> void:
	for id: String in _outputs.keys():
		if id != VIRTUAL_MICROPHONE:
			stop_output(id)


## The outputs and the recording.
func stop_everything() -> void:
	for id: String in _outputs.keys():
		stop_output(id)


func is_recording() -> bool:
	return output(RECORDING).state in [OutputState.STARTING, OutputState.ON]


## Writes the current picture to a PNG file as the outputs get it, `captured` tells the result.
func take_photo() -> void:
	var image := _picture()
	if image == null:
		captured.emit("", "There is no picture yet.")
		return
	image.convert(Image.FORMAT_RGB8)
	var error := DirAccess.make_dir_recursive_absolute(captures_folder)
	var path := _free_photo_path()
	# An empty file keeps the name for this photo.
	var file := FileAccess.open(path, FileAccess.WRITE) if error == OK else null
	if file == null:
		if error == OK:
			error = FileAccess.get_open_error()
		captured.emit("", "Cannot create the file '%s': %s." % [path, error_string(error)])
		return
	file.close()
	# Packing a big picture takes longer than a frame.
	_photo_tasks.append(WorkerThreadPool.add_task(_write_photo.bind(image, path)))


func _write_photo(image: Image, path: String) -> void:
	var error := image.save_png(path)
	if error != OK:
		DirAccess.remove_absolute(path)
	_on_photo_written.call_deferred(path, error)


func _on_photo_written(path: String, error: Error) -> void:
	for task: int in _photo_tasks.duplicate():
		if WorkerThreadPool.is_task_completed(task):
			WorkerThreadPool.wait_for_task_completion(task)
			_photo_tasks.erase(task)
	if error == OK:
		captured.emit(path, "")
	else:
		captured.emit("", "Cannot write the photo '%s': %s." % [path, error_string(error)])


func _free_photo_path() -> String:
	var time := Time.get_datetime_string_from_system(false, true).replace(":", "-")
	var start := "%s %s" % [_captures_start(), time]
	var path := start + ".png"
	var number := 1
	while FileAccess.file_exists(path):
		number += 1
		path = "%s (%d).png" % [start, number]
	return path


## The folder and the beginning of the name of a photo or a video.
func _captures_start() -> String:
	return captures_folder.path_join(project.path.get_file().get_basename())


## What another size or rate of the picture does to the running outputs, or an empty string.
func reopening_text() -> String:
	var lines: PackedStringArray = []
	if Array(enabled_outputs()).any(func(id: String) -> bool: return id != VIRTUAL_MICROPHONE):
		lines.append("The outputs will be opened again, a call may lose the camera for a moment.")
	if is_recording():
		lines.append("The recording will go on in a new file.")
	return "\n".join(lines)


## Forgets the project and releases the camera and the outputs.
func close_project() -> void:
	stop_everything()
	project = null
	camera_error = ""
	analysis_errors.clear()
	_tracker_settings = {}
	if _tracker_ready:
		_tracker.send_control({"type": "close"})
	live.clear()
	_has_own_clock = false
	_drawing = null
	_waiting = null
	project_closed.emit()


## The state of an output. Do not change it.
func output(id: String) -> Output:
	return _outputs[id] if _outputs.has(id) else Output.new()


## Outputs that the user turned on, also those that do not work because of an error.
## The recording is not one of them.
func enabled_outputs() -> PackedStringArray:
	return PackedStringArray(
		_outputs.keys().filter(func(id: String) -> bool: return OUTPUTS.has(id))
	)


## Id -> channel of the same outputs and of the recording.
func output_channels() -> Dictionary:
	var result := {}
	for id: String in _outputs:
		result[id] = _outputs[id].channel
	return result


func _find_channel(channel: String) -> String:
	for id: String in _outputs:
		if _outputs[id].channel == channel:
			return id
	return ""


func _process(_delta: float) -> void:
	for message in _tracker.take_controls():
		_on_tracker_control(message)
	for message in _output.take_controls():
		_on_output_control(message)
	var mask := _tracker.take(Protocol.PacketType.MASK)
	var pose := _tracker.take(Protocol.PacketType.POSE)
	var video := _tracker.take(Protocol.PacketType.VIDEO)
	if video != null:
		if _transfer.get("frame_id") == video.packet.frame_id:
			transfer_stats.add_us(video.received_us - _transfer["time_us"])
		packet_received.emit(video.packet)
		if not _has_own_clock:
			# Newer frames do not prolong the waiting, or a slow mask would stop the picture.
			if _waiting == null:
				_waiting_since_us = video.received_us
			_waiting = video
	if mask != null:
		_mask_frame_id = mask.packet.frame_id
		if _waiting != null and _waiting.packet.frame_id == _mask_frame_id:
			_masks_are_late = mask.received_us - _waiting.received_us > mask_wait_us
		elif _drawn_frame_id == _mask_frame_id:
			_masks_are_late = mask.received_us - _drawn_received_us > mask_wait_us
		live.update_mask(mask.packet)
		packet_received.emit(mask.packet)
	if pose != null:
		live.update_pose(pose.packet)
		packet_received.emit(pose.packet)
	var expression := _tracker.take(Protocol.PacketType.EXPRESSION)
	if expression != null:
		packet_received.emit(expression.packet)
	var hands := _tracker.take(Protocol.PacketType.HANDS)
	if hands != null:
		live.update_hands(hands.packet)
		packet_received.emit(hands.packet)
	if _waiting != null and not _must_wait():
		_drawing = _waiting
		_waiting = null
		_drawn_frame_id = _drawing.packet.frame_id
		_drawn_received_us = _drawing.received_us
		frame_due.emit()
		if _has_own_clock:
			_drawing = null  # the graph has just stopped using the camera
		else:
			live.update_video(_drawing.packet)
			live.render()
	if _has_own_clock or _goes_on_alone():
		_follow_own_clock()
	# Godot does not draw a minimized window, but the output still needs frames.
	if _drawing != null and not DisplayServer.window_can_draw():
		RenderingServer.force_draw(false)


## Whether a character is shown and the camera or the tracker has stopped. Without new frames it would
## freeze in the last pose instead of going back to rest.
func _goes_on_alone() -> bool:
	return (
		_drawing == null
		and _waiting == null
		and project != null
		and project.shows_avatar()
		and absi(Protocol.now_us() - _drawn_received_us) > CAMERA_SILENCE_US
	)


## Draws a frame when it is time, at the rate of the project.
func _follow_own_clock() -> void:
	var now := Protocol.now_us()
	var period := roundi(1e6 / project.fps)
	# Late or the clock of the computer was set: start again instead of catching up.
	if absi(now - _next_tick_us) > 2 * period:
		_next_tick_us = now
	if now < _next_tick_us:
		return
	_next_tick_us += period
	frame_due.emit()
	_tick += 1
	_drawing = BridgeClient.Received.new()
	_drawing.packet = Protocol.Packet.new()
	_drawing.packet.frame_id = _tick
	_drawing.packet.timestamp_us = now
	_drawing.received_us = now
	live.render()


## Whether the mask of the waiting frame is still expected.
func _must_wait() -> bool:
	if (
		_masks_are_late
		or _waiting.packet.frame_id == _mask_frame_id
		or "mask" not in _tracker_settings.get("analyses", [])
		or analysis_errors.has("mask")
	):
		return false
	# abs: the clock of the computer may be set back.
	if absi(Protocol.now_us() - _waiting_since_us) < mask_wait_us:
		return true
	_masks_are_late = true
	return false


func _on_frame_drawn() -> void:
	if live.finish_frame():
		picture_replaced.emit()
	if _drawing == null:
		return
	var frame := _drawing
	_drawing = null
	# A held picture is not sent: the output repeats the last frame itself.
	if live.runner == null or live.is_held:
		return
	_send_frames(frame.packet)
	var now := Protocol.now_us()
	rendered += 1
	render_stats.add_us(now - frame.received_us)
	preview_stats.add_us(now - frame.packet.timestamp_us)


## The picture as the outputs get it, or null.
func _picture() -> Image:
	if live.runner == null or project == null:
		return null
	# While new passes wait for their first frame, the picture still belongs to the old project.
	var shown := live.runner.project
	var node := shown.find_type("Output")
	if shown.path != project.path or node == null:
		return null
	var image := live.runner.input_texture(node).get_image()
	if image != null and node.params["mirror_output"]:
		image.flip_x()
	return image


func _send_frames(packet: Protocol.Packet) -> void:
	var fed := _fed_outputs()
	if fed.is_empty():
		return  # reading the picture back is slow
	var image := _picture()
	if image == null:
		return
	var opaque: PackedStringArray = []  # channels that get no transparency
	for id in fed:
		if id == BROWSER_SOURCE:
			image.convert(Image.FORMAT_RGBA8)
			var channels: PackedStringArray = [_outputs[id].channel]
			_output.send_frame(channels, packet.frame_id, packet.timestamp_us, image)
		else:
			opaque.append(_outputs[id].channel)
	if not opaque.is_empty():
		image.convert(Image.FORMAT_RGB8)
		_output.send_frame(opaque, packet.frame_id, packet.timestamp_us, image)


## Whether another application gets the picture. A video file is not live, its delay says nothing.
func _is_on_air() -> bool:
	return Array(_fed_outputs()).any(func(id: String) -> bool: return OUTPUTS.has(id))


## Ids of the outputs that need frames: they work and somebody watches them.
func _fed_outputs() -> PackedStringArray:
	var result: PackedStringArray = []
	for id: String in _outputs:
		if id == VIRTUAL_MICROPHONE:
			continue
		if _outputs[id].state != OutputState.FAILED and _outputs[id].is_watched:
			result.append(id)
	return result


## Sends the settings only when they changed: the tracker acknowledges every message.
func _configure_tracker(force: bool = false) -> void:
	if project == null or not _tracker_ready:
		return
	var settings := {"type": "close"}
	var camera := project.find_type("CameraSource")
	if camera != null:
		var analyses := project.analyses()
		for name in _extra_analyses:
			if name not in analyses:
				analyses.append(name)
		var voice := analyses.find("voice")
		if voice >= 0:  # not from the camera, see `Microphone`
			analyses.remove_at(voice)
		settings = {
			"type": "configure",
			"camera": camera_override if camera_override != "" else camera.params["device"],
			"pose_smoothing": camera.params["pose_smoothing"],
			"mask_quality": project.mask_quality(),
			"analyses": analyses,
		}
		settings.merge(_video_settings())
	if force or settings != _tracker_settings:
		_tracker_settings = settings
		_tracker.send_control(settings)
		for name: String in analysis_errors.keys():
			if name not in settings.get("analyses", []):
				_set_analysis_error(name, "")
		if camera == null:
			_set_camera_error("")


func _open_output(id: String) -> void:
	var current: Output = _outputs[id]
	if current.state != OutputState.ON:
		current.state = OutputState.STARTING
		current.error = ""
		current.installable = ""
		current.installing = ""
	var message := {"type": "open", "output": current.channel}
	if id == VIRTUAL_MICROPHONE:
		message.merge({"kind": "audio", "device": "", "delay_ms": current_audio_delay()})
	else:
		message.merge(_video_settings())
	if id == BROWSER_SOURCE:
		message["transparent"] = true
	elif id == RECORDING:
		message["file"] = _captures_start()
		if current.has_sound:
			message["sound"] = true
	elif id == VIRTUAL_CAMERA:
		message["delay_ms"] = video_delay
		if virtual_camera != "":
			message["device"] = virtual_camera
	if _output_ready:
		_output.send_control(message)
	output_changed.emit(id)


## FPS and latencies since the last call: {"fps", "total", "stages": {name -> stats}}.
func take_stats(seconds: float) -> Dictionary:
	var preview := preview_stats.take()
	# Without an output that gets frames the path ends at the preview.
	var total: Dictionary = remote_stats.get("total", {}) if _is_on_air() else preview
	var result := {
		"fps": rendered / seconds,
		"total": total,
		"stages":
		{
			"capture->tracker": remote_stats.get("capture_tracker", {}),
			"tracker->godot": transfer_stats.take(),
			"render": render_stats.take(),
			"godot->output": remote_stats.get("godot_output", {}),
		}
	}
	rendered = 0
	remote_stats.clear()
	return result


func _video_settings() -> Dictionary:
	return {"width": project.size.x, "height": project.size.y, "fps": project.fps}


## Settings go out after every greeting, so a restarted process gets them again.
func _on_tracker_control(message: Dictionary) -> void:
	match message.get("type"):
		"hello":
			_tracker_ready = true
			for name: String in analysis_errors.keys():
				_set_analysis_error(name, "")  # a new process starts them again
			_configure_tracker(true)
			request_cameras()
		"cameras":
			cameras = message.get("cameras", [])
			cameras_listed.emit(cameras)
		"sent":
			# JSON numbers are floats; both values fit into them exactly.
			_transfer = {"frame_id": int(message["frame_id"]), "time_us": message["time_us"]}
		"ack":
			if message.get("of") == "analysis":
				_set_analysis_error(str(message.get("analysis")), "")
			else:
				_set_camera_error("")
				var opened: Variant = message.get("camera")
				if opened is Dictionary and opened.get("name") is String:
					camera_opened.emit(opened["name"])
		"error":
			var text := str(message.get("message", "unknown error"))
			if message.get("code") == "analysis_failed":
				_set_analysis_error(str(message.get("analysis")), text)
			else:
				_set_camera_error(text)
		"stats":
			remote_stats.merge(message, true)
		"disconnected":
			_tracker_ready = false
			_mask_frame_id = -1  # a new process counts from the beginning
			_drawn_frame_id = -1
			print("tracker disconnected, connecting again")
			process_lost.emit("camera")


func _on_output_control(message: Dictionary) -> void:
	var id := _find_channel(str(message.get("output", "")))
	match message.get("type"):
		"hello":
			_output_ready = true
			# Outputs may still work from before a crash of this application.
			for open: String in message.get("open", []):
				if _find_channel(open) == "":
					_output.send_control({"type": "close", "output": open})
			for own: String in _outputs:
				_open_output(own)
		"ack":
			if message.get("of") == "open" and _outputs.has(id):
				var opened: Output = _outputs[id]
				var device := str(message.get("device", ""))
				if opened.state != OutputState.ON or opened.device != device:
					opened.started_ms = Time.get_ticks_msec()
				opened.state = OutputState.ON
				opened.device = device
				output_changed.emit(id)
			elif message.get("of") == "close" and _closing_video != "" and id == "":
				# A recording without a single frame leaves no file.
				if message.get("output") == RECORDING:
					if FileAccess.file_exists(_closing_video):
						captured.emit(_closing_video, "")
					_closing_video = ""
		"error":
			var text := str(message.get("message", "unknown error"))
			printerr("output: ", text)
			if _outputs.has(id):
				_outputs[id].state = OutputState.FAILED
				_outputs[id].error = text
				_outputs[id].installable = str(message.get("installable", ""))
				output_changed.emit(id)
		"driver":
			if _outputs.has(id) and _outputs[id].state == OutputState.FAILED:
				_on_driver(id, str(message.get("state", "")), str(message.get("message", "")))
		"watched":
			if _outputs.has(id):
				_outputs[id].is_watched = bool(message.get("watched", true))
		"stats":
			# An output without frames has only zeros.
			if id == VIRTUAL_MICROPHONE:
				_measure_delay(message)
			elif id == VIRTUAL_CAMERA:
				_video_ms = float(message.get("total", {}).get("mean", 0.0))
				_old_reports = maxi(_old_reports - 1, 0)
			if OUTPUTS.has(id) and id in _fed_outputs():
				remote_stats.merge(message, true)
		"disconnected":
			_output_ready = false
			print("output disconnected, connecting again")
			process_lost.emit("output")
			for own: String in _outputs:
				_outputs[own].state = OutputState.STARTING
				output_changed.emit(own)


## The picture takes longer than the sound, so the sound has to wait for it.
func _measure_delay(stats: Dictionary) -> void:
	var audio_ms := float(stats.get("audio_ms", {}).get("mean", 0.0))
	_audio_ms = audio_ms
	if audio_ms <= 0.0:
		return
	var wanted := 0.0
	if _video_ms > 0.0 and output(VIRTUAL_CAMERA).state == OutputState.ON:
		wanted = clampf(_video_ms - audio_ms, 0.0, MAX_AUDIO_DELAY_MS)
	if absf(wanted - measured_delay) < DELAY_STEP_MS:
		return
	measured_delay = roundf(wanted)
	if audio_delay < 0.0:
		_open_output(VIRTUAL_MICROPHONE)
	audio_delay_changed.emit()


func _on_driver(id: String, state: String, text: String) -> void:
	var failed: Output = _outputs[id]
	if state == "installing":
		failed.installing = text
	elif state == "installed" and text == "":
		_open_output(id)
		return
	else:
		# The user has to do something: after a failure, or the last step on macOS.
		failed.installing = ""
		failed.error = text
		if state == "installed":
			failed.installable = ""
	output_changed.emit(id)


func _set_analysis_error(analysis: String, text: String) -> void:
	if text == analysis_errors.get(analysis, ""):
		return
	if text == "":
		analysis_errors.erase(analysis)
	elif analysis in _tracker_settings.get("analyses", []):
		analysis_errors[analysis] = text
		printerr("tracker: ", text)
	else:
		return  # it was turned off meanwhile
	tracker_error_changed.emit()


func _set_camera_error(text: String) -> void:
	if text == camera_error:
		return
	camera_error = text
	if text != "":
		printerr("tracker: ", text)
	tracker_error_changed.emit()
