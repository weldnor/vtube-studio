extends TestCase
## The sound nodes on the buses. The microphone is a tone here, and the time is real.

const RATE := AudioGraphRunner.RATE

var runner: AudioGraphRunner
var microphone: Microphone
var device: FakeInput
var heard := PackedVector2Array()
var sequences: Array[int] = []
var times: Array[int] = []


## An open microphone. What the buses get is `create_input` of the runner.
class FakeInput:
	extends Microphone.Device
	var log: Array[String] = []
	## What it hears again and again, at the pace of the real time.
	var frames := PackedVector2Array([Vector2.ONE * 0.1])
	## Of the clock: more than 1 sends more sound than the buses play.
	var speed := 1.0
	var _heard := 0.0
	var _read_us := Time.get_ticks_usec()

	func start(_name: String) -> bool:
		log.append("start")
		return true

	func stop() -> void:
		log.append("stop")

	func resume() -> void:
		log.append("resume")

	func rate() -> float:
		return RATE

	func read() -> PackedVector2Array:
		var now := Time.get_ticks_usec()
		_heard += (now - _read_us) / 1e6 * RATE * speed
		_read_us = now
		var result := PackedVector2Array()
		for i in int(_heard):
			result.append(frames[i % frames.size()])
		_heard -= int(_heard)
		return result


static func tone(hz: float, loud := 0.25, seconds := 1.0, is_loop := true) -> AudioStreamWAV:
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = int(RATE)
	var count := int(seconds * RATE)
	var data := PackedByteArray()
	data.resize(count * 2)
	for i in count:
		data.encode_s16(i * 2, int(sin(TAU * hz * i / RATE) * loud * 32767.0))
	stream.data = data
	if is_loop:
		stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
		stream.loop_end = count
	return stream


## `items`: id -> [type, params, inputs], `inputs` as port -> id. Muted ids are in `muted`.
static func graph(items: Dictionary, muted: Array = []) -> Project:
	var project := Project.new()
	for id: String in items:
		var node := Project.GraphNodeData.new()
		node.id = id
		node.type = items[id][0]
		var specs: Dictionary = NodeRegistry.TYPES[node.type]["params"]
		for key: String in specs:
			node.params[key] = specs[key]["default"]
		node.params.merge(items[id][1], true)
		for port: String in items[id][2]:
			node.inputs[port] = [items[id][2][port], "audio"]
		node.muted = id in muted
		project.nodes[id] = node
	return project


static func voice(effects: Dictionary = {}, muted: Array = []) -> Project:
	var items := {"mic": ["AudioMicrophone", {}, {}]}
	var last := "mic"
	for id: String in effects:
		items[id] = [effects[id][0], effects[id][1], {"audio": last}]
		last = id
	items["out"] = ["AudioOutput", {}, {"audio": last}]
	return graph(items, muted)


func start() -> void:
	microphone = Microphone.new()
	device = FakeInput.new()
	microphone.device = device
	runner = AudioGraphRunner.new()
	runner.microphone = microphone
	var voice_tone := tone(1000.0)
	runner.create_input = func() -> AudioStream: return voice_tone
	runner.block_captured.connect(
		func(sequence: int, timestamp_us: int, frames: PackedVector2Array) -> void:
			sequences.append(sequence)
			times.append(timestamp_us)
			heard.append_array(frames)
	)
	tree.root.add_child(runner)
	AudioServer.set_bus_mute(0, true)  # with a real driver nobody has to hear the tests


func stop() -> void:
	runner.free()
	AudioServer.set_bus_mute(0, false)
	check_eq(AudioServer.bus_count, 1, "no buses are left")


## Waits for new sound and returns it.
func listen(seconds: float) -> PackedVector2Array:
	heard.clear()
	var wanted := int(seconds * RATE)
	check(await until(func() -> bool: return heard.size() >= wanted), "sound comes")
	return heard.duplicate()


## Strength of one tone.
static func strength(frames: PackedVector2Array, hz: float, rate := RATE) -> float:
	var sum := Vector2.ZERO
	for i in frames.size():
		sum += Vector2.from_angle(TAU * hz * i / rate) * frames[i].x
	return 2.0 * sum.length() / maxi(frames.size(), 1)


func test_plain_voice() -> void:
	start()
	check_eq(runner.apply(voice()), "", "applied")
	check_eq(device.log, [] as Array[String], "the microphone waits")
	check(not runner.is_running(), "nothing runs")
	runner.set_running(true, false)
	check_eq(device.log, ["start"] as Array[String], "open")
	await listen(0.2)
	var frames := await listen(0.2)
	check(absf(strength(frames, 1000.0) - 0.25) < 0.01, "unchanged: %s" % strength(frames, 1000.0))
	check_eq(sequences, range(sequences.size()) as Array[int], "blocks in order")
	check(times[-1] < Protocol.now_us() and times[-1] > Protocol.now_us() - 400_000, "time")
	for i in range(1, times.size()):
		check(absi(times[i] - times[i - 1] - 10_000) < 3_000, "even clock: %d" % (times[i] - times[i - 1]))
	runner.set_running(false, false)
	microphone.poll(100.0, false)
	check_eq(device.log[-1], "stop", "closed")
	stop()


func test_speakers_are_silent_without_monitor() -> void:
	start()
	var speakers := AudioEffectCapture.new()
	AudioServer.add_bus_effect(0, speakers)
	runner.apply(voice())
	runner.set_running(true, false)
	await listen(0.3)
	var played := speakers.get_buffer(speakers.get_frames_available())
	check_eq(played.count(Vector2.ZERO), played.size(), "silence")
	runner.set_running(true, true)
	await listen(0.2)
	speakers.clear_buffer()
	await listen(0.2)
	played = speakers.get_buffer(speakers.get_frames_available())
	check(strength(played, 1000.0, AudioServer.get_mix_rate()) > 0.2, "monitor")
	heard.clear()
	runner.set_running(false, true)
	await until(func() -> bool: return false, 100)
	check(heard.is_empty(), "no blocks for the monitor alone")
	runner.set_running(true, false)
	await listen(0.1)
	speakers.clear_buffer()
	runner.set_running(false, false)
	await until(func() -> bool: return AudioServer.bus_count == 1)
	played = speakers.get_buffer(speakers.get_frames_available())
	check_eq(played.count(Vector2.ZERO), played.size(), "silence at the end")
	stop()
	AudioServer.remove_bus_effect(0, AudioServer.get_bus_effect_count(0) - 1)


func test_params_and_muting() -> void:
	start()
	runner.apply(voice({"low": ["AudioLowPass", {"cutoff": 20000.0}]}))
	runner.set_running(true, false)
	await listen(0.2)
	check(strength(await listen(0.1), 1000.0) > 0.2, "passes")
	var buses := AudioServer.bus_count
	var made := runner._made
	runner.apply(voice({"low": ["AudioLowPass", {"cutoff": 50.0}]}))
	check_eq(runner._made, made, "the same buses")
	await listen(0.2)
	check(strength(await listen(0.1), 1000.0) < 0.02, "filtered")
	runner.apply(voice({"low": ["AudioLowPass", {"cutoff": 50.0}]}, ["low"]))
	await listen(0.2)
	check(strength(await listen(0.1), 1000.0) > 0.2, "a muted node lets the sound through")
	check_eq(AudioServer.bus_count, buses, "old buses are removed")
	stop()


func test_change_without_a_gap() -> void:
	start()
	runner.apply(voice())
	runner.set_running(true, false)
	await listen(0.3)
	heard.clear()
	for effects: Dictionary in [
		{"reverb": ["AudioReverb", {}]},
		{"reverb": ["AudioReverb", {}], "pitch": ["AudioPitchShift", {"semitones": 5.0}]},
		{"reverb": ["AudioEq", {}]},  # another type with the same id
		{},
	]:
		runner.apply(voice(effects))
		var size := heard.size()
		await until(func() -> bool: return heard.size() > size + RATE * 0.3)
	var longest := 0
	var quiet := 0
	for frame in heard:
		quiet = quiet + 1 if absf(frame.x) < 0.001 else 0
		longest = maxi(longest, quiet)
	print("     audio graph: the longest gap is %.0f ms" % (longest / RATE * 1000.0))
	check(longest < 0.1 * RATE, "gap of %.0f ms" % (longest / RATE * 1000.0))
	check_eq(device.log, ["start"] as Array[String], "the microphone stays open")
	check_eq(sequences, range(sequences.size()) as Array[int], "no blocks are lost")
	stop()


func test_mix_and_sounds() -> void:
	start()
	var items := {
		"mic": ["AudioMicrophone", {}, {}],
		"sounds": ["AudioSounds", {}, {}],
		"low": ["AudioLowPass", {"cutoff": 20000.0}, {"audio": "mic"}],
		"mix": ["AudioMix", {"volume_b": -6.0206, "volume_c": -60.0}, {"a": "mic", "b": "sounds", "c": "low"}],
		"out": ["AudioOutput", {}, {"audio": "mix"}],
	}
	check(not runner.play_sound(tone(3000.0)), "nothing to play into")
	runner.apply(graph(items))
	runner.set_running(true, false)
	check(runner.play_sound(tone(3000.0), 0.0), "played")
	await listen(0.2)
	var frames := await listen(0.2)
	check(absf(strength(frames, 1000.0) - 0.25) < 0.02, "voice: %s" % strength(frames, 1000.0))
	check(absf(strength(frames, 3000.0) - 0.125) < 0.02, "sound: %s" % strength(frames, 3000.0))
	items["mix"][1] = {"volume_a": -60.0, "volume_c": 0.0}
	runner.apply(graph(items))
	await listen(0.2)
	frames = await listen(0.2)
	check(absf(strength(frames, 1000.0) - 0.25) < 0.03, "other branch: %s" % strength(frames, 1000.0))
	check(absf(strength(frames, 3000.0) - 0.25) < 0.02, "louder: %s" % strength(frames, 3000.0))
	runner.stop_sounds()
	await listen(0.2)
	check(strength(await listen(0.1), 3000.0) < 0.01, "stopped")
	stop()


func test_sounds_only_never_open_the_microphone() -> void:
	start()
	runner.apply(graph({"s": ["AudioSounds", {}, {}], "out": ["AudioOutput", {}, {"audio": "s"}]}))
	runner.set_running(true, false)
	await listen(2.5)  # Godot turns off quiet buses after 2 s
	check(heard.size() >= 2.5 * RATE, "blocks go on in silence")
	check_eq(device.log, [] as Array[String], "closed")
	runner.play_sound(tone(3000.0, 0.25, 0.1, false))
	await listen(0.3)
	await frames(3)
	check_eq(runner.get_child_count(), 2, "a sound that ended is removed")
	stop()


func test_microphone_is_forbidden_or_lost() -> void:
	start()
	microphone.choice = Microphone.OFF
	runner.apply(voice())
	runner.set_running(true, false)
	var frames := await listen(1.0)
	check_eq(frames.count(Vector2.ZERO), frames.size(), "off in the settings")
	check_eq(device.log, [] as Array[String], "not opened")
	microphone.choice = "USB"
	await listen(0.2)
	check(strength(await listen(0.1), 1000.0) > 0.2, "on again")
	microphone.choice = Microphone.OFF
	await listen(0.2)
	frames = await listen(0.1)
	check_eq(frames.count(Vector2.ZERO), frames.size(), "off at once")
	stop()


func test_the_channels_keep_the_microphone() -> void:
	start()
	microphone.poll(0.0, true)
	runner.apply(voice())
	runner.set_running(true, false)
	runner.set_running(false, false)
	check(microphone.is_on, "the mouth still needs it")
	await until(func() -> bool: return device.log.size() > 1)
	check_eq(device.log, ["start", "resume"] as Array[String], "opened again after the players")
	stop()


func test_gate_follows_the_microphone() -> void:
	start()
	runner.apply(voice({"gate": ["AudioGate", {"threshold": 10.0}]}))
	runner.set_running(true, false)
	device.frames = PackedVector2Array()
	device.frames.resize(400)
	for i in 400:
		device.frames[i] = Vector2.ONE * sin(i * 0.3) * 0.0005
	await listen(0.6)
	check(strength(await listen(0.1), 1000.0) < 0.01, "closed in the noise of the room")
	for i in 400:
		device.frames[i] *= 400.0
	await listen(0.2)
	check(strength(await listen(0.1), 1000.0) > 0.2, "open for speech")
	stop()


func test_late_microphone_catches_up() -> void:
	start()
	runner.apply(voice())
	runner.set_running(true, false)
	await listen(1.5)
	check(absf(runner._late_s) < 0.03, "in time: %s" % runner._late_s)
	var first: AudioStreamPlayer = runner._inputs[0][0].players[0]
	device.speed = 1.03
	await until(func() -> bool: return first.pitch_scale > 1.0005)
	check(first.pitch_scale > 1.0005, "faster: %s" % first.pitch_scale)
	check(first.pitch_scale <= 1.003, "but not much")
	device.speed = 1.5
	await until(func() -> bool: return not is_instance_valid(first))
	check(not is_instance_valid(first), "played anew")
	for slot: AudioGraphRunner.Slot in runner._inputs[0]:
		check(slot.is_playing(), "all of them")
	check_eq(device.log.count("start"), 1, "the microphone is not opened again")
	stop()


## mic -> look -> low -> take -> out, and a file that goes nowhere by default.
static func studio(changes: Dictionary = {}, muted: Array = []) -> Project:
	var items := {
		"mic": ["AudioMicrophone", {}, {}],
		"look": ["AudioPreview", {}, {"audio": "mic"}],
		"low": ["AudioLowPass", {"cutoff": 20000.0}, {"audio": "look"}],
		"take": ["AudioRecorder", {}, {"audio": "low"}],
		"out": ["AudioOutput", {}, {"audio": "take"}],
		"file": ["AudioFile", {}, {}],
	}
	items.merge(changes, true)
	for id: String in items.keys():
		if items[id].is_empty():
			items.erase(id)
	return graph(items, muted)


## Writes a tone to a new WAV file and returns the path.
func sound_file(hz: float, seconds: float) -> String:
	var path := new_path()
	tone(hz, 0.25, seconds, false).save_to_wav(path)
	return path


var _paths: PackedStringArray = []


func new_path() -> String:
	var name := "vtube-sound-%d-%d.wav" % [OS.get_process_id(), Time.get_ticks_usec()]
	_paths.append(OS.get_cache_dir().path_join(name))
	return _paths[-1]


func remove_files() -> void:
	for path in _paths:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)


func pause(seconds: float) -> void:
	var end := Time.get_ticks_msec() + int(seconds * 1000)
	await until(func() -> bool: return Time.get_ticks_msec() >= end)


func ear() -> AudioEffectCapture:
	var speakers := AudioEffectCapture.new()
	speakers.buffer_length = 3.0
	AudioServer.add_bus_effect(0, speakers)
	return speakers


func no_ear() -> void:
	AudioServer.remove_bus_effect(0, AudioServer.get_bus_effect_count(0) - 1)


## Strength of the tone in the speakers from now on.
func played(speakers: AudioEffectCapture, hz: float, seconds := 0.4) -> float:
	speakers.clear_buffer()
	await pause(seconds)
	var frames := speakers.get_buffer(speakers.get_frames_available())
	return strength(frames, hz, AudioServer.get_mix_rate())


func test_listening_only() -> void:
	start()
	var speakers := ear()
	runner.apply(studio({"out": []}))
	check(not runner.is_running() and not runner.needs_running(), "nothing runs")
	runner.set_listening("look", true)
	check(runner.is_running() and runner.needs_running(), "runs without an output")
	check_eq(runner.listening, ["look"] as Array[String], "listens")
	check_eq(device.log, ["start"] as Array[String], "the microphone is needed")
	await pause(0.3)
	var loud := await played(speakers, 1000.0)
	check(absf(loud - 0.25) < 0.03, "heard once: %s" % loud)
	check(heard.is_empty(), "nothing is sent")
	runner.set_listening("low", true)
	check_eq(runner.listening, ["look"] as Array[String], "only at a preview")
	runner.set_listening("look", false)
	check(not runner.is_running(), "off")
	microphone.poll(100.0, false)
	check_eq(device.log[-1], "stop", "closed")
	stop()
	no_ear()


func test_listening_changes_nothing_on_the_air() -> void:
	start()
	var speakers := ear()
	runner.apply(studio())
	runner.set_running(true, true)
	await listen(0.3)
	check(absf(await played(speakers, 1000.0) - 0.25) < 0.03, "monitor")
	heard.clear()
	for on: bool in [true, false, true]:
		runner.set_listening("look", on)
		await pause(0.3)
	var loud := await played(speakers, 1000.0)
	check(absf(loud - 0.25) < 0.03, "the voice is not doubled by the monitor: %s" % loud)
	var longest := 0
	var quiet := 0
	for frame in heard:
		quiet = quiet + 1 if absf(frame.x) < 0.001 else 0
		longest = maxi(longest, quiet)
	print("     audio graph: listening on the air, the longest gap is %.0f ms" % (longest / RATE * 1000.0))
	check(longest < 0.1 * RATE, "gap of %.0f ms" % (longest / RATE * 1000.0))
	check(absf(strength(heard.slice(-9600), 1000.0) - 0.25) < 0.01, "the output is the same")
	check_eq(device.log, ["start"] as Array[String], "the microphone stays open")
	runner.set_listening("look", false)
	var level := 0.0
	for i in 5:  # a busy computer needs longer
		level = await played(speakers, 1000.0)
		if absf(level - 0.25) < 0.03:
			break
	check(absf(level - 0.25) < 0.03, "the monitor is back: %s" % level)
	stop()
	no_ear()


func test_file_alone_never_opens_the_microphone() -> void:
	start()
	var speakers := ear()
	var finished: Array[String] = []
	runner.file_finished.connect(func(id: String) -> void: finished.append(id))
	runner.apply(studio({"file": ["AudioFile", {"file": sound_file(3000.0, 0.8)}, {}]}))
	runner.play_file("file", true)
	check(runner.is_playing_file("file") and runner.needs_running(), "plays")
	await pause(0.2)
	check(await played(speakers, 3000.0, 0.3) > 0.2, "in the speakers")
	check(runner.file_position("file") > 0.1, "place: %s" % runner.file_position("file"))
	check(await until(func() -> bool: return not finished.is_empty()), "ends")
	check_eq(finished, ["file"] as Array[String], "once")
	check(not runner.is_running() and not runner.is_playing_file("file"), "all is off")
	# The same file through a preview.
	runner.apply(
		studio(
			{
				"file": ["AudioFile", {"file": _paths[0], "loop": true}, {}],
				"look": ["AudioPreview", {}, {"audio": "file"}],
			}
		)
	)
	runner.set_listening("look", true)
	runner.play_file("file", true)
	await pause(1.2)
	check(runner.is_playing_file("file"), "goes round")
	check(await played(speakers, 3000.0) > 0.2, "heard at the preview")
	runner.play_file("file", false)
	check(not runner.is_playing_file("file"), "stopped")
	check_eq(device.log, [] as Array[String], "the microphone was closed all the time")
	stop()
	no_ear()
	remove_files()


func test_file_keeps_its_place() -> void:
	start()
	var path := sound_file(3000.0, 4.0)
	var with := func(effects: Dictionary) -> Project:
		var project := voice(effects)
		var items := graph({"file": ["AudioFile", {"file": path, "plays": "always"}, {}]})
		project.nodes["file"] = items.nodes["file"]
		project.nodes.erase("mic")
		for node: Project.GraphNodeData in project.nodes.values():
			if node.inputs.get("audio", [""])[0] == "mic":
				node.inputs["audio"] = ["file", "audio"]
		return project
	runner.apply(with.call({}))
	check(not runner.is_running() and not runner.needs_running(), "alone it starts nothing")
	runner.set_running(true, false)
	await listen(0.6)
	var place := runner.file_position("file")
	check(place > 0.05, "plays by itself: %s" % place)
	runner.apply(with.call({"low": ["AudioLowPass", {"cutoff": 20000.0}]}))
	check(runner.file_position("file") >= place, "goes on")
	await listen(0.3)
	check(strength(await listen(0.2), 3000.0) > 0.2, "heard")
	check(runner.file_position("file") > place, "further")
	check(runner.file_position("file") < 0.8, "not too far")
	check_eq(runner.levels().has("file"), true, "has a level")
	runner.play_file("file", false)
	await listen(0.3)
	check(strength(await listen(0.2), 3000.0) < 0.01, "the button stops it")
	stop()
	remove_files()


func test_loop_has_no_seam() -> void:
	start()
	runner.apply(
		graph(
			{
				"file": ["AudioFile", {"file": sound_file(1000.0, 0.1), "plays": "always"}, {}],
				"out": ["AudioOutput", {}, {"audio": "file"}],
			}
		)
	)
	runner.set_running(true, false)
	await listen(0.2)
	var frames := await listen(0.6)
	var biggest := 0.0
	for i in range(1, frames.size()):
		biggest = maxf(biggest, absf(frames[i].x - frames[i - 1].x))
	check(biggest < 0.25 * TAU * 1000.0 / RATE * 1.1, "no click: %s" % biggest)
	stop()
	remove_files()


func test_recording() -> void:
	start()
	runner.apply(studio({"out": []}))
	var path := new_path()
	check_eq(runner.start_recording("look", path), "There is no such node.", "not a recorder")
	check_eq(runner.start_recording("take", path), "", "starts")
	check(runner.start_recording("take", path) != "", "once")
	check(await until(func() -> bool: return runner.recorded_s("take") > 0.6), "goes on")
	# It goes on when the way of the sound changes.
	runner.apply(studio())
	runner.set_running(true, false)
	await listen(0.5)
	runner.set_running(false, false)
	var seconds := runner.recorded_s("take")
	check(await until(func() -> bool: return runner.recorded_s("take") > seconds + 0.3), "without the output")
	check_eq(runner.stop_recording("take"), path, "path")
	check_eq(runner.recorded_s("take"), 0.0, "stopped")
	check(not runner.is_running(), "all is off")
	var wav := AudioStreamWAV.load_from_file(path)
	check_eq([wav.mix_rate, wav.stereo, wav.format], [48000, true, AudioStreamWAV.FORMAT_16_BITS], "format")
	check(wav.get_length() >= seconds + 0.25, "length %s of %s" % [wav.get_length(), seconds])
	var data := wav.data
	var frames := PackedVector2Array()
	for i in range(24000, 33600):
		frames.append(Vector2(data.decode_s16(i * 4), data.decode_s16(i * 4 + 2)) / 32767.0)
	check(absf(strength(frames, 1000.0) - 0.25) < 0.02, "the tone: %s" % strength(frames, 1000.0))
	check(runner.start_recording("take", path).contains("exists"), "a take is not replaced")
	stop()
	remove_files()


func test_a_file_node_records_the_microphone() -> void:
	start()
	var old := OS.get_cache_dir().path_join("vtube-old-%d.wav" % OS.get_process_id())
	tone(300.0).save_to_wav(old)
	var file := ["AudioFile", {"file": old, "plays": "always"}, {}]
	runner.apply(graph({"file": file, "out": ["AudioOutput", {}, {"audio": "file"}]}))
	runner.set_running(true, false)
	check(await until(func() -> bool: return runner.is_playing_file("file")), "plays")
	check(not microphone.is_held, "the microphone is closed")
	var path := new_path()
	check_eq(runner.start_recording("file", path), "", "starts without a microphone node")
	check(not runner.is_playing_file("file"), "the microphone does not hear the old file")
	check(microphone.is_held, "the microphone is open")
	check(await until(func() -> bool: return runner.recorded_s("file") > 0.6), "goes on")
	check(not runner.is_playing_file("file"), "still silent")
	check_eq(runner.stop_recording("file"), path, "path")
	check(not microphone.is_held, "the microphone is closed again")
	check(runner.is_playing_file("file"), "plays on")
	var data := AudioStreamWAV.load_from_file(path).data
	var frames := PackedVector2Array()
	for i in range(14400, 24000):
		frames.append(Vector2(data.decode_s16(i * 4), data.decode_s16(i * 4 + 2)) / 32767.0)
	check(absf(strength(frames, 1000.0) - 0.25) < 0.02, "the voice: %s" % strength(frames, 1000.0))
	check(strength(frames, 300.0) < 0.01, "and nothing else")
	stop()
	remove_files()
	DirAccess.remove_absolute(old)


func test_recording_without_sound_or_disk() -> void:
	start()
	microphone.choice = Microphone.OFF
	runner.apply(studio({"out": []}))
	var path := new_path()
	check_eq(runner.start_recording("take", path), "", "starts")
	await until(func() -> bool: return runner.recorded_s("take") > 0.2)
	check_eq(runner.stop_recording("take"), "", "nothing was heard")
	check(not FileAccess.file_exists(path), "no file")
	var failed: Array[String] = []
	runner.recording_failed.connect(func(id: String, error: String) -> void: failed.append(id + error))
	microphone.choice = ""
	runner.start_recording("take", path)
	await until(func() -> bool: return runner.recorded_s("take") > 0.3)
	runner._writers["take"]._fail("full")
	await until(func() -> bool: return not failed.is_empty())
	check_eq(failed, ["takefull"] as Array[String], "tells")
	check(not runner.needs_running(), "ended")
	check_eq(runner.stop_recording("take"), path, "what was written stays")
	check_eq(runner.start_recording("take", new_path()), "", "again")
	await until(func() -> bool: return runner.recorded_s("take") > 0.3)
	runner.apply(studio({"take": [], "out": []}))
	check(not runner.is_running(), "the node is gone")
	check(AudioStreamWAV.load_from_file(_paths[-1]).get_length() > 0.2, "but the take is finished")
	stop()
	remove_files()


func test_levels_and_waveform() -> void:
	start()
	runner.apply(studio())
	check_eq(runner.levels(), {}, "nothing works")
	runner.set_running(true, false)
	await listen(0.6)
	runner.levels()
	await listen(0.3)
	var levels := runner.levels()
	for id: String in ["mic", "look", "out"]:
		check(absf(levels.get(id, 0.0) - linear_to_db(0.25)) < 0.5, "%s: %s" % [id, levels.get(id)])
	check(not levels.has("take") and not levels.has("file"), "only those that are needed")
	var form := runner.waveform("look")
	check(form.size() > 30 and form.size() <= SoundPlace.PAIRS, "pairs: %d" % form.size())
	check(absf(form[-1].x + 0.25) < 0.02 and absf(form[-1].y - 0.25) < 0.02, "swing: %s" % form[-1])
	var begin := Time.get_ticks_usec()
	for i in 144:
		runner.levels()
		runner.waveform("look")
	var spent := Time.get_ticks_usec() - begin
	print("     audio graph: levels and a waveform take %d us" % (spent / 144))
	check(spent < 72_000, "%d us for a second" % spent)
	stop()


func test_microphone_for_many_places() -> void:
	start()
	var items := {"mic": ["AudioMicrophone", {}, {}], "out": ["AudioOutput", {}, {"audio": "mic"}]}
	for i in 6:
		items["r%d" % i] = ["AudioRecorder", {}, {"audio": "mic"}]
	runner.apply(graph(items))
	runner.set_running(true, false)
	for i in 6:
		check_eq(runner.start_recording("r%d" % i, new_path()), "", "recorder %d" % i)
	await listen(0.6)
	for i in 6:
		check(runner.stop_recording("r%d" % i) != "", "take %d" % i)
	check(strength(await listen(0.2), 1000.0) > 0.2, "the output goes on")
	check_eq(device.log, ["start"] as Array[String], "one microphone")
	stop()
	remove_files()


func test_needs_voice() -> void:
	start()
	var project := studio({"out": [], "file": ["AudioFile", {"file": sound_file(3000.0, 2.0)}, {}]})
	project.nodes["low"].links = [
		{"field": "cutoff", "channel": "voice", "from": [0, 1], "to": [0, 5]}
	]
	runner.apply(project)
	runner.play_file("file", true)
	check(not runner.needs_voice(), "a file alone does not")
	runner.set_listening("look", true)
	check(not runner.needs_voice(), "before the linked effect")
	runner.start_recording("take", new_path())
	check(runner.needs_voice(), "after it")
	stop()
	remove_files()


func test_wrong_graphs() -> void:
	start()
	runner.set_running(true, true)
	check(not runner.is_running(), "no project")
	runner.apply(graph({"mic": ["AudioMicrophone", {}, {}]}))
	check(not runner.is_running(), "no output")
	var items := {"mic": ["AudioMicrophone", {}, {}]}
	for id: String in ["m", "n"]:
		items[id] = ["AudioMix", {}, {"a": "mic", "b": "mic", "c": "mic"}]
	items["mix"] = ["AudioMix", {}, {"a": "m", "b": "n"}]
	items["out"] = ["AudioOutput", {}, {"audio": "mix"}]
	check(runner.apply(graph(items)).contains("more than 4"), "too many branches")
	runner.apply(voice())
	check(runner.is_running(), "runs")
	runner.apply(voice({}, ["out"]))
	check(not runner.is_running(), "a muted output is off")
	stop()


func test_other_mix_rate() -> void:
	var other := Resampler.new()
	var result := PackedVector2Array()
	for part in 100:
		var frames := PackedVector2Array()
		for i in 441:
			frames.append(Vector2.ONE * 0.5 * sin(TAU * 1000.0 * (part * 441 + i) / 44100.0))
		result.append_array(other.convert(frames, 44100.0))
	check(absi(result.size() - 48000) < 5, "one second: %d" % result.size())
	check(absf(strength(result.slice(0, 47952), 1000.0) - 0.5) < 0.005, "the same tone")
