extends "res://tests/test_voice.gd"
## What the parameters of the sound nodes do to the effects of Godot, and the noise gate.

## Type -> {parameter -> [value, property -> expected value]}.
const EXPECTED: Dictionary = {
	"AudioEq":
	{
		"gain_32": [1.0, {"band_db/32_hz": 1.0}],
		"gain_100": [2.0, {"band_db/100_hz": 2.0}],
		"gain_320": [3.0, {"band_db/320_hz": 3.0}],
		"gain_1000": [-4.0, {"band_db/1000_hz": -4.0}],
		"gain_3200": [-5.0, {"band_db/3200_hz": -5.0}],
		"gain_10000": [6.0, {"band_db/10000_hz": 6.0}],
	},
	"AudioLowPass":
	{"cutoff": [900.0, {"cutoff_hz": 900.0}], "resonance": [0.25, {"resonance": 0.25}]},
	"AudioHighPass":
	{"cutoff": [300.0, {"cutoff_hz": 300.0}], "resonance": [0.75, {"resonance": 0.75}]},
	"AudioCompressor":
	{
		"threshold": [-30.0, {"threshold": -30.0}],
		"ratio": [8.0, {"ratio": 8.0}],
		"gain": [5.0, {"gain": 5.0}],
		"attack": [1.5, {"attack_us": 1500.0}],
		"release": [400.0, {"release_ms": 400.0}],
	},
	"AudioLimiter":
	{
		"ceiling": [-3.0, {"ceiling_db": -3.0}],
		"gain": [6.0, {"pre_gain_db": 6.0}],
		"release": [500.0, {"release": 0.5}],
	},
	"AudioReverb":
	{
		"room_size": [0.4, {"room_size": 0.4}],
		"damping": [0.2, {"damping": 0.2}],
		"spread": [0.6, {"spread": 0.6}],
		"dry": [0.7, {"dry": 0.7}],
		"wet": [0.9, {"wet": 0.9}],
	},
	"AudioDelay":
	{
		"time": [400.0, {"tap1_delay_ms": 400.0, "feedback_delay_ms": 400.0}],
		"level": [-12.0, {"tap1_level_db": -12.0}],
		"feedback": [-9.0, {"feedback_level_db": -9.0, "feedback_active": true}],
	},
	"AudioChorus":
	{
		"rate": [4.0, {"voice/1/rate_hz": 4.0, "voice/2/rate_hz": 6.0}],
		"depth": [7.0, {"voice/1/depth_ms": 7.0, "voice/2/depth_ms": 7.0}],
		"dry": [0.3, {"dry": 0.3}],
		"wet": [0.8, {"wet": 0.8}],
	},
	"AudioDistortion":
	{
		"mode": ["lofi", {"mode": AudioEffectDistortion.MODE_LOFI}],
		"drive": [0.6, {"drive": 0.6}],
		"keep_highs": [5000.0, {"keep_hf_hz": 5000.0}],
		"gain": [-7.0, {"post_gain": -7.0}],
	},
	"AudioPitchShift":
	{
		"semitones": [12.0, {"pitch_scale": 2.0}],
		"quality": ["fast", {"fft_size": AudioEffectPitchShift.FFT_SIZE_1024}],
	},
	"AudioFormantShift": {"semitones": [-5.0, {"semitones": -5.0}]},
	"AudioRobot": {"frequency": [120.0, {"frequency": 120.0}], "mix": [0.4, {"mix": 0.4}]},
}
const STEP := 480  # frames, 10 ms


static func defaults(type: String) -> Dictionary:
	var result := {}
	var specs: Dictionary = NodeRegistry.TYPES[type]["params"]
	for key: String in specs:
		result[key] = specs[key]["default"]
	return result


func check_property(effect: AudioEffect, property: String, expected: Variant, message: String) -> void:
	var value: Variant = effect.get(property)
	var is_same_value: bool = (
		is_equal_approx(value, expected) if expected is float else value == expected
	)
	check(is_same_value, "%s: %s is %s, expected %s" % [message, property, value, expected])


func test_every_parameter_reaches_its_effect() -> void:
	for type: String in EXPECTED:
		check(AudioEffects.handles(type), "%s is an effect" % type)
		check_eq(
			EXPECTED[type].keys(), NodeRegistry.TYPES[type]["params"].keys(), "all parameters of " + type
		)
		var running := AudioEffects.create(type, defaults(type))
		if not AudioEffects.is_available(type):  # the library is not built here
			check(running.is_empty(), "%s lets the sound through" % type)
			AudioEffects.apply(type, defaults(type), running)
			continue
		check_eq(running.size(), 1, type)
		for key: String in EXPECTED[type]:
			var case: Array = EXPECTED[type][key]
			var params := defaults(type)
			check(params[key] != case[0], "%s.%s is not tested with its default" % [type, key])
			params[key] = case[0]
			AudioEffects.apply(type, params, running)
			var fresh := AudioEffects.create(type, params)
			for property: String in case[1]:
				check_property(running[0], property, case[1][property], "%s.%s, running" % [type, key])
				check_property(fresh[0], property, case[1][property], "%s.%s, new" % [type, key])


func test_all_effect_nodes_are_handled() -> void:
	for type: String in NodeRegistry.TYPES:
		var spec: Dictionary = NodeRegistry.TYPES[type]
		var is_effect: bool = spec["inputs"].has("audio") and spec["outputs"].has("audio")
		is_effect = is_effect and type not in AudioGraphRunner.TAPS  # they only look at the sound
		# Another process does it.
		is_effect = is_effect and type not in [AudioGraphRunner.CHANGER, AudioGraphRunner.DENOISER]
		check_eq(AudioEffects.handles(type), is_effect, type)
	check_eq(AudioEffects.create("AudioMix", {}).size(), 0, "not an effect")


## Some values that Godot accepts make its effects silent, so this listens to them.
func test_every_effect_sounds() -> void:
	var cases: Array[Array] = []
	for type: String in NodeRegistry.TYPES:
		if AudioEffects.handles(type) and type != "AudioGate" and AudioEffects.is_available(type):
			cases.append([type, {}])
			for key: String in NodeRegistry.TYPES[type]["params"]:
				for option: String in NodeRegistry.TYPES[type]["params"][key].get("options", {}):
					cases.append([type, {key: option}])
					if type == "AudioPitchShift":
						cases.append([type, {key: option, "semitones": 7.0}])
						cases.append([type, {key: option, "semitones": -7.0}])
	var wave := AudioStreamWAV.new()
	wave.format = AudioStreamWAV.FORMAT_16_BITS
	wave.mix_rate = 48000
	var bytes := PackedByteArray()
	bytes.resize(96000)
	for i in 48000:
		bytes.encode_s16(i * 2, int(sin(TAU * 500.0 * i / 48000.0) * 8000.0))
	wave.data = bytes
	var first := AudioServer.bus_count
	var captures: Array[AudioEffectCapture] = []
	var players: Array[AudioStreamPlayer] = []
	for i in cases.size():
		AudioServer.add_bus()
		var bus := first + i
		AudioServer.set_bus_name(bus, "effect_%d" % i)
		AudioServer.set_bus_volume_db(bus, -80.0)  # after the effects: only the capture hears it
		var params: Dictionary = defaults(cases[i][0])
		params.merge(cases[i][1], true)
		for effect in AudioEffects.create(cases[i][0], params):
			AudioServer.add_bus_effect(bus, effect)
		captures.append(AudioEffectCapture.new())
		captures[i].buffer_length = 2.0
		AudioServer.add_bus_effect(bus, captures[i])
		players.append(AudioStreamPlayer.new())
		players[i].stream = wave
		players[i].bus = AudioServer.get_bus_name(bus)
		tree.root.add_child(players[i])
		players[i].play()
	await tree.create_timer(0.8).timeout
	for i in cases.size():
		var peak := 0.0
		for frame in captures[i].get_buffer(captures[i].get_frames_available()):
			peak = maxf(peak, absf(frame.x))
		check(peak > 0.05 and peak < 2.0, "%s: peak %.3f" % [cases[i], peak])
		players[i].free()
	for i in cases.size():
		AudioServer.remove_bus(first)


func test_choices() -> void:
	for mode: String in NodeRegistry.TYPES["AudioDistortion"]["params"]["mode"]["options"]:
		check(AudioEffects.DISTORTIONS.has(mode), "distortion " + mode)
	for quality: String in NodeRegistry.TYPES["AudioPitchShift"]["params"]["quality"]["options"]:
		check(AudioEffects.PITCH_WINDOWS.has(quality), "pitch quality " + quality)
	var delay: AudioEffectDelay = AudioEffects.create("AudioDelay", defaults("AudioDelay"))[0]
	check(not delay.feedback_active, "no feedback by default")
	check(not delay.tap2_active, "one echo")


## Gives the sound to the analyzer and the gate in blocks. Returns the volume after every block.
func pass_gate(gate: NoiseGate, analyzer: VoiceAnalyzer, sound: PackedVector2Array) -> Array[float]:
	var volumes: Array[float] = []
	for start in range(0, sound.size(), STEP):
		analyzer.feed(sound.slice(start, start + STEP), RATE)
		gate.advance(analyzer.db, analyzer.floor_db, STEP / RATE)
		volumes.append(gate.effect.volume_db)
	return volumes


func create_gate(changes := {}) -> NoiseGate:
	var params := defaults("AudioGate")
	params.merge(changes, true)
	var gate := NoiseGate.new(AudioEffects.create("AudioGate", params)[0] as AudioEffectAmplify)
	gate.set_params(params)
	return gate


func test_gate_silences_the_room_and_passes_speech() -> void:
	for room: float in [0.0005, 0.004]:
		var gate := create_gate()
		var analyzer := VoiceAnalyzer.new()
		var quiet := pass_gate(gate, analyzer, noise(3.0, room))
		check_eq(quiet.slice(100).max(), -60.0, "noise %s is silent after a second" % room)
		var speech := pass_gate(gate, analyzer, sing("aa", 0.5))
		var opened := speech.find(0.0)
		# One step of the analyzer is 16 ms, so it is the second block of 10 ms.
		var most := ceili(VoiceAnalyzer.HOP / VoiceAnalyzer.RATE * RATE / STEP)
		print("     gate: open after %d ms with noise %s" % [(opened + 1) * 10, room])
		check(opened >= 0 and opened < most, "open after block %d of %d" % [opened, most])
		check_eq(speech.slice(maxi(opened, 0)).min(), 0.0, "speech stays open")
		# A gap between two syllables.
		var gap := pass_gate(gate, analyzer, noise(0.08, room))
		check_eq(gap.min(), 0.0, "open in a short gap")
		var after := pass_gate(gate, analyzer, noise(1.0, room))
		check_eq(after[-1], -60.0, "closed after the speech")


func test_gate_times_and_reduction() -> void:
	var gate := create_gate({"attack": 100.0, "release": 200.0, "reduction": -40.0})
	for i in 10:
		gate.advance(-60.0, -60.0, 0.01)
	check(gate.effect.volume_db >= -2.1, "open during the hold")
	for i in 10:
		gate.advance(-60.0, -60.0, 0.01)
	check(absf(gate.effect.volume_db + 20.0) < 2.1, "half: %s" % gate.effect.volume_db)
	for i in 20:
		gate.advance(-60.0, -60.0, 0.01)
	check_eq(gate.effect.volume_db, -40.0, "the reduction")
	gate.advance(-51.5, -60.0, 0.01)
	check(not gate.is_open, "8.5 dB is not enough")
	gate.advance(-51.0, -60.0, 0.05)
	check(is_equal_approx(gate.effect.volume_db, -20.0), "half of the attack")
	gate.advance(-53.0, -60.0, 0.5)
	check(gate.is_open, "stays open near the border")
	var next := create_gate({"reduction": 0.0})
	next.take_over(gate)
	check(next.is_open, "the state goes on")
	for i in 50:
		next.advance(-60.0, -60.0, 0.01)
	check_eq(next.effect.volume_db, 0.0, "no reduction")


func test_gate_is_open_before_the_first_sound() -> void:
	var gate := create_gate()
	var analyzer := VoiceAnalyzer.new()
	for i in 100:
		gate.advance(analyzer.db, analyzer.floor_db, 0.01)
	check_eq(gate.effect.volume_db, 0.0, "nothing is known yet")
