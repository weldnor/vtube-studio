extends TestCase
## The microphone and what it says about the mouth. Voices are made of pulses here.

const RATE := 48000.0
## Formants of a low voice, in Hz.
const VOICES: Dictionary = {
	"aa": [730.0, 1150.0, 2500.0], "ih": [280.0, 2250.0, 2900.0], "ou": [310.0, 870.0, 2250.0],
	"ee": [480.0, 1900.0, 2500.0], "oh": [480.0, 820.0, 2500.0],
}


class FakeDevice:
	extends Microphone.Device
	var is_working := true
	var frames := PackedVector2Array()
	var log: Array = []

	func start(name: String) -> bool:
		log.append(name)
		return is_working

	func stop() -> void:
		log.append("stop")

	func resume() -> void:
		log.append("resume")

	func rate() -> float:
		return RATE

	func read() -> PackedVector2Array:
		return frames


var random := RandomNumberGenerator.new()


## `pitch` in Hz, `scale` moves the formants: a small head has higher ones.
func sing(vowel: String, seconds: float, pitch := 120.0, scale := 1.0, loud := 0.2) -> PackedVector2Array:
	var sound := PackedFloat32Array()
	sound.resize(int(seconds * RATE))
	var phase := 0.0
	var breath := 0.0
	for i in sound.size():
		phase += pitch / RATE
		if phase >= 1.0:
			phase -= 1.0
			breath += 1.0
		breath *= 0.985  # the throat is softer than a pulse
		sound[i] = breath
	for hz: float in VOICES[vowel]:
		var radius := exp(-PI * 90.0 / RATE)
		var a := 2.0 * radius * cos(TAU * hz * scale / RATE)
		var b := -radius * radius
		var one := 0.0
		var two := 0.0
		for i in sound.size():
			var next := (1.0 - a - b) * sound[i] + a * one + b * two
			two = one
			one = next
			sound[i] = next
	var top := 0.0
	for value in sound:
		top = maxf(top, absf(value))
	var result := PackedVector2Array()
	for value in sound:
		result.append(Vector2.ONE * (value / top * loud + random.randfn(0.0, 0.0005)))
	return result


func noise(seconds: float, loud: float) -> PackedVector2Array:
	var result := PackedVector2Array()
	for i in int(seconds * RATE):
		result.append(Vector2.ONE * random.randfn(0.0, loud))
	return result


## As it comes from the system: a part for every frame.
func hear(analyzer: VoiceAnalyzer, sound: PackedVector2Array, rate := RATE) -> void:
	for start in range(0, sound.size(), 1600):
		analyzer.feed(sound.slice(start, start + 1600), rate)


func test_vowels() -> void:
	for voice: Array in [[110.0, 1.0], [150.0, 1.05], [210.0, 1.15]]:
		for vowel in VoiceAnalyzer.VOWELS:
			var analyzer := VoiceAnalyzer.new()
			hear(analyzer, noise(0.3, 0.0005))
			hear(analyzer, sing(vowel, 0.5, voice[0], voice[1]))
			var values := analyzer.values()
			var best := ""
			for name in VoiceAnalyzer.VOWELS:
				if best == "" or values["voice_" + name] > values["voice_" + best]:
					best = name
			check_eq(best, vowel, "voice of %s Hz, %s" % [voice[0], values])
			check(values["voice"] > 0.6, "loud: %s" % values["voice"])


func test_loudness() -> void:
	for room: float in [0.00001, 0.0005, 0.004]:
		var analyzer := VoiceAnalyzer.new()
		hear(analyzer, noise(1.0, room))
		check(analyzer.level < 0.05, "silence with noise %s: %s" % [room, analyzer.level])
		hear(analyzer, sing("aa", 0.4))
		check(analyzer.level > 0.6, "speech with noise %s: %s" % [room, analyzer.level])
		hear(analyzer, noise(0.4, room))
		check(analyzer.level < 0.05, "silence again: %s" % analyzer.level)
	# A quiet microphone and a loud one.
	for loud: float in [0.03, 0.9]:
		var analyzer := VoiceAnalyzer.new()
		hear(analyzer, noise(0.3, 0.0003))
		for i in 6:
			hear(analyzer, sing("aa", 0.4, 120, 1, loud))
			check(analyzer.level > 0.5, "speech of %s: %s" % [loud, analyzer.level])
			hear(analyzer, noise(0.15, 0.0003))


func test_time_and_rates() -> void:
	var analyzer := VoiceAnalyzer.new()
	hear(analyzer, noise(0.3, 0.0005))
	hear(analyzer, sing("aa", 0.08))
	check(analyzer.level > 0.5, "opens in 80 ms: %s" % analyzer.level)
	for rate: float in [16000.0, 44100.0, 96000.0]:
		var other := VoiceAnalyzer.new()
		other.feed(noise(0.1, 0.0005), rate)
		check(is_finite(other.level), "rate %s" % rate)
	var second := sing("aa", 1.0)
	var start := Time.get_ticks_usec()
	hear(analyzer, second)
	var spent := (Time.get_ticks_usec() - start) / 30.0 / 1000.0
	print("     voice: %.2f ms for a frame" % spent)
	check(spent < 5.0, "%.2f ms for a frame" % spent)


func test_microphone_opens_only_when_needed() -> void:
	var device := FakeDevice.new()
	var microphone := Microphone.new()
	microphone.device = device
	check_eq(microphone.poll(0.0, false), {}, "nobody needs it")
	check_eq(device.log, [], "closed")
	device.frames = noise(0.1, 0.001)
	check(microphone.poll(0.1, true).has("voice_aa"), "values")
	check_eq(device.log, ["Default"], "open")
	microphone.choice = "USB"
	microphone.poll(0.2, true)
	check_eq(device.log, ["Default", "stop", "USB"], "another one")
	microphone.poll(0.3, false)
	check_eq(device.log[-1], "stop", "closed at once")
	check(not microphone.is_on, "off")
	device.log.clear()
	microphone.choice = Microphone.OFF
	check_eq(microphone.poll(0.4, true), {}, "forbidden")
	check_eq(device.log, [], "not opened")
	check_eq(microphone.error, Microphone.IS_OFF, "why")


## Effects change what others hear, not how the mouth moves.
func test_channels_are_of_the_dry_sound() -> void:
	random.seed = 7
	var sound := noise(0.3, 0.0005)
	sound.append_array(sing("ee", 0.4))
	var results: Array = []
	for effects: Dictionary in [{}, {"pitch": ["AudioPitchShift", {"semitones": 7.0}]}]:
		var device := FakeDevice.new()
		var microphone := Microphone.new()
		microphone.device = device
		var runner := AudioGraphRunner.new()
		runner.microphone = microphone
		runner.create_input = func() -> AudioStream: return AudioStreamGenerator.new()
		tree.root.add_child(runner)
		runner.set_process(false)  # the test gives the time
		runner.apply(preload("res://tests/test_audio_graph.gd").voice(effects))
		runner.set_running(true, false)
		var values: Array = []
		for start in range(0, sound.size(), 1600):
			device.frames = sound.slice(start, start + 1600)
			values.append(microphone.poll(start / RATE, true))
		check(values[-1].get("voice", 0.0) > 0.5, "speech is heard: %s" % [values[-1]])
		results.append(values)
		runner.free()
	check_eq(results[0], results[1], "the same with pitch shift")


func test_microphone_errors() -> void:
	var device := FakeDevice.new()
	var microphone := Microphone.new()
	microphone.device = device
	device.is_working = false
	microphone.poll(0.0, true)
	check_eq(microphone.error, Microphone.CANNOT_OPEN, "cannot open")
	microphone.poll(1.0, true)
	check_eq(device.log.count("Default"), 1, "not every frame")
	device.is_working = true
	microphone.poll(6.0, true)
	check(microphone.is_on, "tries again")
	device.frames.resize(1600)  # zeros
	microphone.poll(7.0, true)
	microphone.poll(9.5, true)
	check_eq(microphone.error, Microphone.SILENT, "muted")
	device.frames = noise(0.05, 0.001)
	microphone.poll(9.6, true)
	check_eq(microphone.error, "", "works")
	device.frames = PackedVector2Array()
	microphone.poll(13.0, true)
	check_eq(microphone.error, Microphone.SILENT, "unplugged")
	check(not microphone.is_on, "opened again later")
	microphone.poll(13.1, false)
	check_eq(microphone.error, "", "nobody needs it, so nothing is wrong")


func test_channels() -> void:
	var tracking := Tracking.new()
	var now := 5.0
	for i in 20:
		now += 0.033
		tracking.receive_voice({"voice": 0.6, "voice_aa": 0.5})
		tracking.advance(now)
	check(is_equal_approx(tracking.number("voice"), 0.6), "loudness")
	check(is_equal_approx(tracking.number("voice_aa"), 0.5), "a vowel")
	check(is_equal_approx(tracking.number("talk"), 0.6), "the mouth without a face")
	check_eq(tracking.number("mouth_open"), 0.0, "the camera has its own channel")
	for i in 40:
		now += 0.033
		tracking.advance(now)
	check_eq(tracking.number("talk"), 0.0, "no microphone, no speech")
	check_eq(Array(Tracking.analyses(["voice"])), ["voice"], "no camera is needed")
	check_eq(Array(Tracking.analyses(["talk"])), ["pose", "expression", "voice"], "both")
