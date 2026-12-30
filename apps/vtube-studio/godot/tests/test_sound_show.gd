extends "res://tests/test_audio_graph.gd"
## The sound from the project to the output process, with everything in between.

const Peer := preload("res://tests/test_session.gd").Peer
const Files := preload("res://tests/test_project_files.gd")


var output := Peer.new()
var tracker := Peer.new()
var session: Session
var show_: LiveShow
var model := ProjectModel.new()
var input: FakeInput


func poll() -> void:
	tracker.poll()
	output.poll()


func open(params := {}, links := []) -> void:
	var data := {
		"format_version": 5,
		"output": {"width": 64, "height": 36},
		"nodes": [
			{"id": "mic", "type": "AudioMicrophone"},
			{"id": "pitch", "type": "AudioPitchShift", "links": links},
			{"id": "sounds", "type": "AudioSounds"},
			{"id": "look", "type": "AudioPreview"},
			{"id": "take", "type": "AudioRecorder"},
			{"id": "mix", "type": "AudioMix"},
			{"id": "voice", "type": "AudioOutput", "params": params},
		],
		"links": [
			{"from": ["mic", "audio"], "to": ["pitch", "audio"]},
			{"from": ["pitch", "audio"], "to": ["look", "audio"]},
			{"from": ["look", "audio"], "to": ["take", "audio"]},
			{"from": ["take", "audio"], "to": ["mix", "a"]},
			{"from": ["sounds", "audio"], "to": ["mix", "b"]},
			{"from": ["mix", "audio"], "to": ["voice", "audio"]},
		],
	}
	check_eq(model.load_text(JSON.stringify(data), "res://t.vtube"), PackedStringArray(), "open")
	check_eq(Array(model.errors), [], "no errors")
	session = Session.new(tracker.server.get_local_port(), output.server.get_local_port())
	tree.root.add_child(session)
	show_ = LiveShow.new(session)
	input = FakeInput.new()
	show_.microphone.device = input
	show_.sound.create_input = func() -> AudioStream: return tone(440.0)
	show_.sound.block_captured.connect(
		func(sequence: int, _time: int, frames: PackedVector2Array) -> void:
			sequences.append(sequence)
			heard.append_array(frames)
	)
	tree.root.add_child(show_)
	await until(func() -> bool: return output.stream != null and tracker.stream != null)
	tracker.send({"type": "hello"})
	output.send({"type": "hello", "open": []})
	check_eq(show_.apply(model.working), "", "apply")
	await wait(0.4)


func close() -> void:
	show_.free()
	session.free()
	model.free()


func wait(seconds: float) -> void:
	var end := Time.get_ticks_msec() + int(seconds * 1000)
	await until(func() -> bool: return Time.get_ticks_msec() >= end)


func test_microphone_is_closed_until_the_sound_goes_somewhere() -> void:
	# The link to the voice must not open the microphone either.
	await open({}, [{"field": "semitones", "channel": "voice", "from": [0, 1], "to": [0, 5]}])
	check_eq(input.log, [], "closed")
	check(not show_.sound.is_running() and heard.is_empty(), "no sound")
	check(output.frames.is_empty(), "no packet is sent")
	session.start_output("virtual_microphone")
	check(await until(func() -> bool: return not heard.is_empty()), "sound")
	check_eq(input.log, ["start"], "open")
	check(await until(func() -> bool: return output.sound_blocks > 0), "packets are sent")
	session.stop_output("virtual_microphone")
	check(await until(func() -> bool: return "stop" in input.log), "closed again")
	check(not show_.sound.is_running(), "silence")
	await wait(0.1)
	var sent := output.sound_blocks
	await wait(0.3)
	check_eq(output.sound_blocks, sent, "no more packets")
	close()


func test_voice_changer_gets_its_sample() -> void:
	var request := OS.get_cache_dir().path_join("vtube-voice-show-%d" % OS.get_process_id())
	var me := Files.tone(OS.get_cache_dir().path_join("vtube-voice-show/me.wav"))
	var other := Files.tone(OS.get_cache_dir().path_join("vtube-voice-show/other.wav"))
	var process := Peer.new()
	await open()
	show_.use_voice(process.server.get_local_port(), request)
	check(not FileAccess.file_exists(request), "no node, no process")
	var file := model.add_node("AudioFile", Vector2.ZERO)
	model.set_param(file, "file", me)
	var changer := model.add_node("AudioVoice", Vector2.ZERO)
	model.connect_ports("mic", "audio", changer, "audio")
	model.connect_ports(changer, "audio", "pitch", "audio")
	var told := func(sample: String) -> bool:
		show_.apply(model.working)
		return await until(
			func() -> bool:
				process.poll()
				return not process.controls.is_empty() and process.controls[-1].get("sample") == sample
		)
	show_.apply(model.working)
	check(await until(func() -> bool: return FileAccess.file_exists(request)), "the process is needed")
	check(await until(func() -> bool: process.poll(); return process.stream != null), "connected")
	process.send({"type": "hello", "role": "voice"})
	check(await told.call(""), "no sample")
	check_eq(process.controls[-1]["model"], "auto", "the model")
	model.connect_ports(file, "audio", changer, "sample")
	check(await told.call(me), "the linked file")
	model.set_param(file, "file", other)
	check(await told.call(other), "another voice")
	check_eq(process.sound_blocks, 0, "no output, no sound")
	model.set_muted([changer], true)
	show_.apply(model.working)
	check(await until(func() -> bool: return not FileAccess.file_exists(request)), "a muted node needs nothing")
	model.set_muted([changer], false)
	show_.apply(model.working)
	check(await until(func() -> bool: return FileAccess.file_exists(request)), "again")
	show_.clear()
	check(not FileAccess.file_exists(request), "the project is closed")
	close()
	for path: String in [me, other, me.get_base_dir()]:
		DirAccess.remove_absolute(path)


func test_noise_removal_gets_its_amount() -> void:
	var request := OS.get_cache_dir().path_join("vtube-noise-show-%d" % OS.get_process_id())
	var process := Peer.new()
	await open()
	show_.use_noise(process.server.get_local_port(), request)
	show_.apply(model.working)
	await wait(0.2)
	check(not FileAccess.file_exists(request), "no node, no process")
	var id := model.add_node("AudioDenoise", Vector2.ZERO)
	model.connect_ports("mic", "audio", id, "audio")
	model.connect_ports(id, "audio", "pitch", "audio")
	show_.apply(model.working)
	check(await until(func() -> bool: return FileAccess.file_exists(request)), "the process is needed")
	check(await until(func() -> bool: process.poll(); return process.stream != null), "connected")
	process.send({"type": "hello", "role": "noise"})
	var told := func(message: Dictionary) -> bool:
		return await until(
			func() -> bool:
				process.poll()
				return not process.controls.is_empty() and process.controls[-1] == message
		)
	check(await told.call({"type": "configure"}), "it gets ready")
	check_eq(process.controls[0], {"type": "amount", "value": 1.0}, "everything by default")
	model.set_param(id, "amount", 0.5)
	show_.apply(model.working)
	check(await told.call({"type": "amount", "value": 0.5}), "only the amount changes")
	model.set_muted([id], true)
	show_.apply(model.working)
	check(await until(func() -> bool: return not FileAccess.file_exists(request)), "a muted node needs nothing")
	model.set_muted([id], false)
	show_.apply(model.working)
	check(await until(func() -> bool: return FileAccess.file_exists(request)), "again")
	show_.clear()
	check(not FileAccess.file_exists(request), "the project is closed")
	close()


func test_monitor_sends_nothing() -> void:
	await open({"monitor": true})
	check(show_.sound.is_running() and show_.sound.is_monitoring, "monitor")
	check_eq(input.log, ["start"], "the microphone is open")
	check_eq(output.sound_blocks, 0, "but nothing leaves the application")
	model.set_param("voice", "monitor", false)
	show_.apply(model.working)
	check(await until(func() -> bool: return "stop" in input.log), "closed")
	close()


func test_semitones_follow_a_channel() -> void:
	await open({"monitor": true}, [
		{"field": "semitones", "channel": "voice", "from": [0, 1], "to": [0, 12]}
	])
	var shift := func() -> float:
		for bus in AudioServer.bus_count:
			for i in AudioServer.get_bus_effect_count(bus):
				if AudioServer.get_bus_effect(bus, i) is AudioEffectPitchShift:
					return AudioServer.get_bus_effect(bus, i).pitch_scale
		return 0.0
	input.frames = PackedVector2Array([Vector2.ZERO, Vector2.ONE * 0.0001])
	check(await until(func() -> bool: return is_equal_approx(shift.call(), 1.0)), "quiet")
	var loud := PackedVector2Array()
	for i in int(RATE / 200.0):
		loud.append(Vector2.ONE * 0.4 * sin(TAU * i * 200.0 / RATE))
	input.frames = loud
	check(await until(func() -> bool: return shift.call() > 1.2), "higher: %s" % shift.call())
	close()


func test_a_sound_goes_to_the_output() -> void:
	await open()
	session.start_output("virtual_microphone")
	await until(func() -> bool: return not heard.is_empty())
	await wait(0.2)
	var quiet := strength(heard.slice(-4800), 1000.0)
	check(show_.commands.sound_out.call(tone(1000.0, 0.5, 1.0, false), 0.0), "played")
	var is_heard := func() -> bool: return strength(heard.slice(-4800), 1000.0) > 0.4
	check(quiet < 0.05 and await until(is_heard), "heard over the voice")
	show_.reset()
	check(await until(func() -> bool: return not is_heard.call()), "reset stops it")
	close()


func test_sound_of_a_scene() -> void:
	var path := OS.get_cache_dir().path_join("vtube-scene-%d.wav" % OS.get_process_id())
	tone(1000.0, 0.5, 0.5, false).save_to_wav(path)
	await open()
	var scenes := [SceneRegistry.new_scene("main", "Main"), SceneRegistry.new_scene("break", "Break")]
	for scene: Dictionary in scenes:
		scene["objects"] = [scene["objects"][0]]
	scenes[0]["objects"].append(
		{"id": "music", "type": "sound", "file": path, "loop": true, "volume": 6.0, "fade_out": 0.2}
	)
	var data: Dictionary = model.copy_state()
	data["scenes"] = scenes
	data["nodes"].append_array([
		{"id": "color", "type": "ColorSource"},
		{"id": "show", "type": "SceneRender", "params": {"scene": "main"}},
		{"id": "view", "type": "Output"},
	])
	data["links"].append_array([
		{"from": ["color", "video"], "to": ["show", "video"]},
		{"from": ["show", "video"], "to": ["view", "video"]},
	])
	check_eq(model.load_text(JSON.stringify(data), "res://t.vtube"), PackedStringArray(), "open")
	check_eq(Array(model.errors), [], "no errors")
	check_eq(show_.apply(model.working), "", "apply")
	await wait(0.3)
	check(show_.sounds.is_playing("main", "music"), "it goes also while nobody hears")
	var is_heard := func() -> bool: return strength(heard.slice(-4800), 1000.0) > 0.1
	session.start_output("virtual_microphone")
	check(await until(is_heard), "heard when the output starts")
	await wait(0.8)
	check(is_heard.call(), "in a loop")
	show_.commands.show_scene("test", "break")
	check(await until(func() -> bool: return not is_heard.call()), "silent with another scene")
	check(show_.sounds.voices().is_empty(), "nothing plays")
	show_.commands.show_scene("test", "main")
	check(await until(is_heard), "again")
	show_.clear()
	check(show_.sounds.voices().is_empty(), "the project is closed")
	close()
	DirAccess.remove_absolute(path)


func test_an_empty_file_node_records() -> void:
	await open()
	var id := model.add_node("AudioFile", Vector2.ZERO)
	check_eq(Array(model.errors), [], "a node without a file is no mistake")
	show_.apply(model.working)
	show_.run_sound()
	check(show_.sound.knows(id), "the sound has the node")
	var path := OS.get_cache_dir().path_join("vtube-empty-%d.wav" % OS.get_process_id())
	check_eq(show_.sound.start_recording(id, path), "", "recording")
	check(await until(func() -> bool: return show_.sound.recorded_s(id) > 0.4), "it goes on")
	check_eq(show_.sound.stop_recording(id), path, "the file")
	DirAccess.remove_absolute(path)
	close()


func test_listen_and_record_without_an_output() -> void:
	await open()
	var before := AudioServer.is_bus_mute(0)
	AudioServer.set_bus_mute(0, true)  # not to the speakers of the one who runs the tests
	show_.sound.set_listening("look", true)
	check(await until(func() -> bool: return input.log == ["start"]), "listening opens the microphone")
	check(await until(func() -> bool: return show_.sound.levels().get("look", -INF) > -40.0), "a level")
	check(not show_.sound.waveform("look").is_empty(), "a waveform")
	show_.sound.set_listening("look", false)
	check(await until(func() -> bool: return "stop" in input.log), "closed")

	var path := OS.get_cache_dir().path_join("vtube-take-%d.wav" % OS.get_process_id())
	check_eq(show_.sound.start_recording("take", path), "", "recording")
	check(await until(func() -> bool: return show_.sound.recorded_s("take") > 0.4), "it goes on")
	check_eq(show_.sound.stop_recording("take"), path, "the file")
	var stream: AudioStream = null
	for i in 100:
		stream = SoundFiles.read(path) if FileAccess.file_exists(path) else null
		if stream != null:
			break
		await wait(0.02)
	check(stream != null and stream.get_length() > 0.3, "it can be read")
	DirAccess.remove_absolute(path)
	check_eq(output.sound_blocks, 0, "nothing is sent")
	AudioServer.set_bus_mute(0, before)
	close()
