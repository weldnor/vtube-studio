extends TestCase
## The effects of native/. Without the built library there is nothing to test: CI builds it first and
## sets VTUBE_NATIVE=1, then a missing library is a failure.

const EFFECTS: Array[String] = ["AudioEffectFormantShift", "AudioEffectRobot"]
const SECONDS := 0.6


func is_built() -> bool:
	var found := EFFECTS.all(func(name: String) -> bool: return ClassDB.class_exists(name))
	if not found and OS.get_environment("VTUBE_NATIVE") == "1":
		check(false, "the library of the voice effects is not loaded")
	elif not found:
		print("     voice_dsp: not built, skipped")
	return found


## Plays a tone through the effect on a bus of its own and returns what comes out.
func play(effect: AudioEffect) -> PackedVector2Array:
	var bus := AudioServer.bus_count
	AudioServer.add_bus(bus)
	AudioServer.set_bus_name(bus, "VoiceDspTest")
	AudioServer.set_bus_volume_db(bus, 0.0)
	AudioServer.add_bus_effect(bus, effect)
	var capture := AudioEffectCapture.new()
	capture.buffer_length = 2.0
	AudioServer.add_bus_effect(bus, capture)
	# Nothing goes to the speakers.
	var silence := AudioEffectAmplify.new()
	silence.volume_db = -80.0
	AudioServer.add_bus_effect(bus, silence)
	var rate := int(AudioServer.get_mix_rate())
	var data := PackedByteArray()
	data.resize(rate * 2)
	for i in rate:
		data.encode_s16(i * 2, int(8000.0 * sin(TAU * 440.0 * i / rate)))
	var tone := AudioStreamWAV.new()
	tone.format = AudioStreamWAV.FORMAT_16_BITS
	tone.mix_rate = rate
	tone.data = data
	var player := AudioStreamPlayer.new()
	player.stream = tone
	player.bus = "VoiceDspTest"
	tree.root.add_child(player)
	player.play()
	await tree.create_timer(SECONDS).timeout
	var result := capture.get_buffer(capture.get_frames_available())
	player.free()
	AudioServer.remove_bus(AudioServer.get_bus_index("VoiceDspTest"))
	return result


## Strength of a tone in the last part of the sound.
func level(sound: PackedVector2Array, hz: float) -> float:
	var rate := AudioServer.get_mix_rate()
	var count := 8192
	var start := sound.size() - count
	if start < 0:
		return -1.0
	var sum := Vector2.ZERO
	for i in count:
		sum += Vector2.from_angle(TAU * hz * i / rate) * sound[start + i].x
	return sum.length() * 2.0 / count


func test_parameters() -> void:
	if not is_built():
		return
	var shift: AudioEffect = ClassDB.instantiate("AudioEffectFormantShift")
	check_eq(shift.get("semitones"), 0.0, "no shift at first")
	shift.set("semitones", 5.0)
	check_eq(shift.get("semitones"), 5.0, "semitones")
	shift.set("semitones", 40.0)
	check_eq(shift.get("semitones"), 12.0, "not over the limit")
	shift.set("semitones", NAN)
	check_eq(shift.get("semitones"), 12.0, "not a number")
	var latency: float = shift.call("get_latency_ms")
	check(latency > 0.0 and latency < 50.0, "latency of %s ms" % latency)
	var robot: AudioEffect = ClassDB.instantiate("AudioEffectRobot")
	check_eq([robot.get("frequency"), robot.get("mix")], [50.0, 1.0], "defaults")
	robot.set("frequency", 80.0)
	robot.set("mix", 0.5)
	check_eq([robot.get("frequency"), robot.get("mix")], [80.0, 0.5], "robot")


func test_robot_on_a_bus() -> void:
	if not is_built():
		return
	var robot: AudioEffect = ClassDB.instantiate("AudioEffectRobot")
	robot.set("frequency", 100.0)
	var sound := await play(robot)
	check(level(sound, 440.0) < 0.03, "the tone is gone: %s" % level(sound, 440.0))
	check(level(sound, 340.0) > 0.08, "the lower side: %s" % level(sound, 340.0))
	check(level(sound, 540.0) > 0.08, "the upper side: %s" % level(sound, 540.0))


func test_formant_shift_on_a_bus() -> void:
	if not is_built():
		return
	for semitones: float in [0.0, 5.0]:
		var shift: AudioEffect = ClassDB.instantiate("AudioEffectFormantShift")
		shift.set("semitones", semitones)
		var sound := await play(shift)
		var kept := level(sound, 440.0)
		check(kept > 0.15 and kept < 0.35, "the tone stays with %s: %s" % [semitones, kept])
		check(Array(sound).all(func(f: Vector2) -> bool: return f.is_finite()), "finite")
