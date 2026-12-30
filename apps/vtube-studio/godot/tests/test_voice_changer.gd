extends "res://tests/test_audio_graph.gd"
## The "Voice changer" node. The process that changes the voice is a fake one: it makes it quieter.

const QUIETER := 0.4


class FakeProcess:
	extends RefCounted
	var server := TCPServer.new()
	var stream: StreamPeerTCP
	var controls: Array[Dictionary] = []
	var sequences: Array[int] = []
	var sound := PackedVector2Array()  # all that came
	var given := 0
	## Frames that it needs to hear before it answers, and that it converts at once.
	var delay := 2000
	var portion := 3900
	var is_silent := false
	var _header: Protocol.Packet

	func _init() -> void:
		server.listen(0, "127.0.0.1")

	func poll() -> void:
		if stream == null:
			if not server.is_connection_available():
				return
			stream = server.take_connection()
			send({"type": "hello", "role": "voice"})
		stream.poll()
		while stream.get_status() == StreamPeerTCP.STATUS_CONNECTED:
			if _header == null:
				if stream.get_available_bytes() < Protocol.HEADER_SIZE:
					break
				_header = Protocol.Packet.new()
				Protocol.parse_header(stream.get_data(Protocol.HEADER_SIZE)[1], _header)
			if stream.get_available_bytes() < _header.length:
				break
			var payload: PackedByteArray = stream.get_data(_header.length)[1] if _header.length > 0 else PackedByteArray()
			if _header.type == Protocol.PacketType.AUDIO:
				sequences.append(_header.frame_id)
				sound.append_array(Protocol.unpack_audio(payload))
			else:
				controls.append(Protocol.unpack_control(payload))
			_header = null
		while sound.size() - given >= delay + portion:
			var block := sound.slice(given, given + portion)
			for i in block.size():
				block[i] *= 0.0 if is_silent else QUIETER
			stream.put_data(Protocol.pack_audio(0, Protocol.now_us(), block))
			given += portion

	func send(message: Dictionary) -> void:
		stream.put_data(Protocol.pack_control(message))

	func tell(state: String, more := {}) -> void:
		var message := {"type": "state", "state": state, "model": "openvoice", "title": "OpenVoice V2"}
		send(message.merged(more, true))

	func leave() -> void:
		stream.disconnect_from_host()
		stream = null
		_header = null
		sound.clear()
		given = 0


var process := FakeProcess.new()
var link := VoiceLink.new()
var request := OS.get_cache_dir().path_join("vtube-voice-test-%d" % OS.get_process_id())


func poll() -> void:
	link.poll()
	process.poll()


func begin(project: Project = changed_voice()) -> void:
	start()
	link.connect_to(process.server.get_local_port(), request)
	runner.changer = link
	check_eq(runner.apply(project), "", "applied")
	link.use("auto", "C:/voice.wav")
	check(await until(func() -> bool: return process.controls.size() >= 2), "the process is told")


func end() -> void:
	link.stop()
	stop()
	check(not FileAccess.file_exists(request), "the process is not needed any more")


func to_state(state: String, more := {}) -> void:
	process.tell(state, more)
	check(await until(func() -> bool: return link.state == state), state)


static func changed_voice(after := {}, muted: Array = []) -> Project:
	var effects := {"changer": ["AudioVoice", {}]}
	effects.merge(after)
	return voice(effects, muted)


## Of a tone. Unlike `strength` it is the same while the microphone catches up and the tone is a bit higher.
static func level(frames: PackedVector2Array) -> float:
	var sum := 0.0
	for frame in frames:
		sum += frame.x * frame.x
	return sqrt(2.0 * sum / maxi(frames.size(), 1))


static func loudest(frames: PackedVector2Array) -> float:
	var result := 0.0
	for frame in frames:
		result = maxf(result, absf(frame.x))
	return result


func test_the_voice_is_changed() -> void:
	await begin()
	check(FileAccess.file_exists(request), "the launcher is asked for the process")
	check_eq(process.controls[1], {"type": "configure", "model": "auto", "sample": "C:/voice.wav"}, "settings")
	await to_state("working")
	check(process.sound.is_empty(), "no output, so the voice goes nowhere")
	runner.set_running(true, false)
	await listen(1.0)
	var frames := await listen(1.0)
	check(absf(strength(frames, 1000.0) - 0.25 * QUIETER) < 0.004, "changed: %s" % strength(frames, 1000.0))
	check_eq(process.sequences, range(process.sequences.size()) as Array[int], "every block once")
	var came := process.sound.slice(process.sound.size() - 24_000)
	check(absf(strength(came, 1000.0) - 0.25) < 0.004, "it gets the voice as it is")
	runner.set_running(false, false)
	stop()
	link.use_nothing()
	link.stop()


func test_strength_goes_to_the_process() -> void:
	await begin()
	var strengths := func() -> Array:
		return process.controls.filter(
			func(it: Dictionary) -> bool: return it["type"] == "strength"
		).map(func(it: Dictionary) -> float: return it["value"])
	check_eq(strengths.call(), [1.0], "at the beginning")
	var count := process.controls.size()
	link.use("auto", "C:/voice.wav", 0.7)
	check(await until(func() -> bool: return strengths.call() == [1.0, 0.7]), "changed")
	link.use("auto", "C:/voice.wav", 0.7)
	for i in 20:
		await tree.process_frame
		poll()
	check_eq(process.controls.size(), count + 1, "once, and nothing is loaded again")
	end()


func test_nobody_hears_the_real_voice_by_accident() -> void:
	await begin()
	runner.set_running(true, false)
	process.is_silent = true
	check_eq(link.state, VoiceLink.STARTING, "the process starts")
	await listen(0.3)
	check_eq(loudest(await listen(0.3)), 0.0, "starting")
	for state: String in ["loading", "learning"]:
		await to_state(state)
		check_eq(loudest(await listen(0.4)), 0.0, state)
	process.is_silent = false
	await to_state("working")
	await listen(0.8)
	check(absf(level(await listen(0.3)) - 0.25 * QUIETER) < 0.01, "the new voice")
	process.leave()
	process.is_silent = true
	check(await until(func() -> bool: return link.state == VoiceLink.STARTING), "it has crashed")
	await listen(0.5)
	check_eq(loudest(await listen(0.3)), 0.0, "still not the real voice")
	check(await until(func() -> bool: return process.controls.size() >= 2), "told again")
	process.is_silent = false
	await to_state("working")
	await listen(0.8)
	var again := level(await listen(0.3))
	check(absf(again - 0.25 * QUIETER) < 0.01, "it goes on: %s" % again)
	link.use_nothing()
	end()


func test_the_voice_is_unchanged_when_it_cannot_work() -> void:
	await begin()
	process.is_silent = true
	runner.set_running(true, false)
	for state: String in ["consent", "downloading", "no_sample", "bad_sample", "failed"]:
		await to_state("loading")
		await listen(0.3)
		check_eq(loudest(await listen(0.2)), 0.0, "silent before " + state)
		await to_state(state)
		await listen(0.3)
		var now := level(await listen(0.2))
		check(absf(now - 0.25) < 0.01, "%s: %s" % [state, now])
	check_eq(runner.apply(changed_voice({}, ["changer"])), "", "muted")
	link.use_nothing()
	await listen(0.2)
	check(absf(level(await listen(0.2)) - 0.25) < 0.01, "a muted node")
	end()


func test_a_process_that_does_not_start() -> void:
	start()
	var closed := TCPServer.new()
	closed.listen(0, "127.0.0.1")
	var port := closed.get_local_port()
	closed.stop()
	link.connect_to(port, request)
	runner.changer = link
	runner.apply(changed_voice())
	link.use("auto", "")
	link._wanted_since_ms -= VoiceLink.START_TIMEOUT_MS
	check(await until(func() -> bool: return link.state == VoiceLink.FAILED), "given up")
	check_eq(link.about["message"], VoiceLink.NOT_STARTED, "why")
	link.retry()
	check_eq(link.state, VoiceLink.STARTING, "again")
	check(not FileAccess.file_exists(request), "the launcher forgets the old request")
	check(await until(func() -> bool: return FileAccess.file_exists(request)), "and gets a new one")
	link.use_nothing()
	check_eq(link.state, VoiceLink.OFF, "not needed")
	end()


func test_without_the_launcher() -> void:
	link.use("auto", "")
	check_eq(link.state, VoiceLink.FAILED, "failed")
	check(link.passes(), "the voice goes through")


func test_latency() -> void:
	process.delay = 8100  # with the portion of 3900 it is a converter of 250 ms
	await begin()
	check(is_nan(runner.changer_latency_ms()), "nothing runs")
	await to_state("working")
	runner.set_running(true, false)
	await listen(1.5)
	var latency := runner.changer_latency_ms()
	check(latency > 250.0 and latency < 420.0, "latency: %s" % latency)
	var age := (Protocol.now_us() - times[-1]) / 1000.0
	check(age > 250.0 and age < 600.0, "the blocks know it: %s" % age)
	# A stall makes the stock bigger, and a pause of the speech brings it back.
	var silence := PackedVector2Array()
	silence.resize(int(0.6 * RATE))
	runner._give_to_players(runner._slots_of_type("AudioVoice"), silence)
	process.is_silent = true
	check(runner.changer_latency_ms() > latency + 400.0, "late")
	check(
		await until(func() -> bool: return runner.changer_latency_ms() < latency + 150.0),
		"in time again: %s" % runner.changer_latency_ms()
	)
	link.use_nothing()
	end()


func test_two_ways_of_the_changed_voice() -> void:
	var items := {
		"mic": ["AudioMicrophone", {}, {}],
		"changer": ["AudioVoice", {}, {"audio": "mic"}],
		"mix": ["AudioMix", {}, {"a": "changer", "b": "changer"}],
		"out": ["AudioOutput", {}, {"audio": "mix"}],
	}
	await begin(graph(items))
	await to_state("working")
	runner.set_running(true, false)
	await listen(1.0)
	check(absf(level(await listen(0.5)) - 0.5 * QUIETER) < 0.01, "in step")
	items["mix"][2]["c"] = "changer"
	runner.apply(graph(items))
	await listen(0.8)
	check(absf(level(await listen(0.5)) - 0.75 * QUIETER) < 0.015, "also a new way")
	link.use_nothing()
	end()


func test_a_phrase_is_recorded_before_the_changer() -> void:
	await begin()
	await to_state("working")
	var path := OS.get_cache_dir().path_join("vtube-phrase-%d.wav" % OS.get_process_id())
	DirAccess.remove_absolute(path)
	check_eq(runner.start_recording("changer", path), "", "started")
	check(await until(func() -> bool: return runner.recorded_s("changer") > 0.5), "it records")
	check(heard.is_empty() and process.sound.is_empty(), "nothing goes to an output or to the stream")
	check(AudioServer.is_bus_mute(AudioServer.get_bus_index(runner._ends["record changer"].bus)), "nor to the speakers")
	check_eq(runner.stop_recording("changer"), path, "stopped")
	check(not runner.is_running(), "and nothing runs")
	var wav := AudioStreamWAV.load_from_file(path)
	var frames := PackedVector2Array()
	for i in range(4800, 19_200):
		frames.append(Vector2.ONE * wav.data.decode_s16(i * 4) / 32768.0)
	check(absf(strength(frames, 1000.0) - 0.25) < 0.01, "the real voice: %s" % strength(frames, 1000.0))
	DirAccess.remove_absolute(path)
	link.use_nothing()
	end()


func test_constant_sound() -> void:
	var refused := func(source: String, input: String) -> bool:
		return not NodeRegistry.check_link(source, "audio", "AudioVoice", input).is_empty()
	check(not refused.call("AudioFile", "sample"), "a file is known as a whole")
	check(not refused.call("AudioFile", "audio"), "and may flow")
	check(NodeRegistry.check_link("AudioFile", "audio", "AudioReverb", "audio").is_empty(), "into an effect")
	for type: String in NodeRegistry.TYPES:
		if type != "AudioFile" and NodeRegistry.TYPES[type]["outputs"].has("audio"):
			check(refused.call(type, "sample"), "%s is a stream" % type)
			check(not refused.call(type, "audio"), "%s flows" % type)
	var loader := ProjectLoader.new()
	loader.load_text(JSON.stringify({
		"format_version": 7,
		"nodes": [
			{"id": "mic", "type": "AudioMicrophone"}, {"id": "changer", "type": "AudioVoice"},
			{"id": "out", "type": "AudioOutput"},
		],
		"links": [
			{"from": ["mic", "audio"], "to": ["changer", "audio"]},
			{"from": ["mic", "audio"], "to": ["changer", "sample"]},
			{"from": ["changer", "audio"], "to": ["out", "audio"]},
		],
	}), "res://t.vtube")
	var text := "\n".join(loader.errors)
	check("'changer'" in text and "'sample'" in text, "a wrong link in a file: " + text)


func test_gaps_of_a_dashed_line() -> void:
	var gaps := ConstantLinks.gaps(PackedVector2Array([Vector2.ZERO, Vector2(20, 0), Vector2(20, 30)]))
	check_eq(gaps.size(), 3, "gaps")
	check_eq(gaps[0], PackedVector2Array([Vector2(9, 0), Vector2(16, 0)]), "the first")
	check_eq(gaps[1], PackedVector2Array([Vector2(20, 5), Vector2(20, 12)]), "after the corner")
