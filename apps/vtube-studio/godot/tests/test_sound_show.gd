extends "res://tests/test_audio_graph.gd"
## The sound from the project to the output process, with everything in between.

const Peer := preload("res://tests/test_session.gd").Peer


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
