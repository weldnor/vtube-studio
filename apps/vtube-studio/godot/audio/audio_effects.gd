class_name AudioEffects
extends RefCounted
## The effects of Godot behind the sound nodes. The parameters are described in `NodeRegistry`, here
## they get the units and the names that Godot uses.

## Parameter -> [property, factor], where a value only changes its unit.
const PROPERTIES: Dictionary = {
	"AudioEq":
	{
		"gain_32": ["band_db/32_hz", 1.0],
		"gain_100": ["band_db/100_hz", 1.0],
		"gain_320": ["band_db/320_hz", 1.0],
		"gain_1000": ["band_db/1000_hz", 1.0],
		"gain_3200": ["band_db/3200_hz", 1.0],
		"gain_10000": ["band_db/10000_hz", 1.0],
	},
	"AudioLowPass": {"cutoff": ["cutoff_hz", 1.0], "resonance": ["resonance", 1.0]},
	"AudioHighPass": {"cutoff": ["cutoff_hz", 1.0], "resonance": ["resonance", 1.0]},
	"AudioCompressor":
	{
		"threshold": ["threshold", 1.0],
		"ratio": ["ratio", 1.0],
		"gain": ["gain", 1.0],
		"attack": ["attack_us", 1000.0],
		"release": ["release_ms", 1.0],
	},
	"AudioLimiter":
	{
		"ceiling": ["ceiling_db", 1.0],
		"gain": ["pre_gain_db", 1.0],
		"release": ["release", 0.001],
	},
	"AudioReverb":
	{
		"room_size": ["room_size", 1.0],
		"damping": ["damping", 1.0],
		"spread": ["spread", 1.0],
		"dry": ["dry", 1.0],
		"wet": ["wet", 1.0],
	},
	"AudioDelay": {"time": ["tap1_delay_ms", 1.0], "level": ["tap1_level_db", 1.0]},
	"AudioChorus":
	{
		"rate": ["voice/1/rate_hz", 1.0],
		"depth": ["voice/1/depth_ms", 1.0],
		"dry": ["dry", 1.0],
		"wet": ["wet", 1.0],
	},
	"AudioDistortion":
	{
		"drive": ["drive", 1.0],
		"keep_highs": ["keep_hf_hz", 1.0],
		"gain": ["post_gain", 1.0],
	},
	"AudioFormantShift": {"semitones": ["semitones", 1.0]},
	"AudioRobot": {"frequency": ["frequency", 1.0], "mix": ["mix", 1.0]},
}
## Effects of our own library. A copy that was started from the sources may have been built without it.
const NATIVE: Dictionary = {
	"AudioFormantShift": "AudioEffectFormantShift",
	"AudioRobot": "AudioEffectRobot",
}
const NO_LIBRARY := "This effect is not in this build, so the sound goes through unchanged."
const DISTORTIONS: Dictionary = {
	"clip": AudioEffectDistortion.MODE_CLIP,
	"atan": AudioEffectDistortion.MODE_ATAN,
	"lofi": AudioEffectDistortion.MODE_LOFI,
	"overdrive": AudioEffectDistortion.MODE_OVERDRIVE,
	"waveshape": AudioEffectDistortion.MODE_WAVESHAPE,
}
## The bigger the window, the later the sound: 1024 samples are 21 ms at 48 kHz.
## 4096 is silent in Godot 4.7.2 ("Invalid FFT frame size"), smaller ones spoil a low voice.
const PITCH_WINDOWS: Dictionary = {
	"fast": AudioEffectPitchShift.FFT_SIZE_1024,
	"best": AudioEffectPitchShift.FFT_SIZE_2048,
}
## A feedback this quiet is off.
const NO_FEEDBACK := -60.0
## The second voice of a chorus is faster, or both would move together.
const SECOND_VOICE := 1.5
const MAX_RATE := 20.0


## Whether nodes of the type are effects on a bus.
static func handles(type: String) -> bool:
	return PROPERTIES.has(type) or type in ["AudioGate", "AudioPitchShift"]


## Whether the effect of the node exists here. Without it the node lets the sound through.
static func is_available(type: String) -> bool:
	return not NATIVE.has(type) or ClassDB.class_exists(NATIVE[type])


## New effects for a node, in the order of the bus. Nothing for other types.
static func create(type: String, params: Dictionary) -> Array[AudioEffect]:
	var effects: Array[AudioEffect] = []
	match type:
		"AudioGate":
			effects.append(AudioEffectAmplify.new())  # `NoiseGate` turns its volume
		"AudioEq":
			effects.append(AudioEffectEQ6.new())
		"AudioLowPass":
			effects.append(AudioEffectLowPassFilter.new())
		"AudioHighPass":
			effects.append(AudioEffectHighPassFilter.new())
		"AudioCompressor":
			effects.append(AudioEffectCompressor.new())
		"AudioLimiter":
			effects.append(AudioEffectHardLimiter.new())
		"AudioReverb":
			effects.append(AudioEffectReverb.new())
		"AudioDelay":
			var delay := AudioEffectDelay.new()
			delay.tap1_pan = 0.0
			delay.tap2_active = false
			effects.append(delay)
		"AudioChorus":
			effects.append(AudioEffectChorus.new())
		"AudioDistortion":
			effects.append(AudioEffectDistortion.new())
		"AudioPitchShift":
			effects.append(AudioEffectPitchShift.new())
		"AudioFormantShift", "AudioRobot":
			if is_available(type):
				effects.append(ClassDB.instantiate(NATIVE[type]))
	apply(type, params, effects)
	return effects


## Gives complete parameters to the effects that `create` made. The sound goes on.
static func apply(type: String, params: Dictionary, effects: Array[AudioEffect]) -> void:
	if effects.is_empty():
		return
	var effect := effects[0]
	var properties: Dictionary = PROPERTIES.get(type, {})
	for key: String in properties:
		_put(effect, properties[key][0], params[key] * properties[key][1])
	match type:
		"AudioDelay":
			_put(effect, "feedback_active", params["feedback"] > NO_FEEDBACK)
			_put(effect, "feedback_delay_ms", params["time"])
			_put(effect, "feedback_level_db", params["feedback"])
		"AudioChorus":
			_put(effect, "voice/2/rate_hz", minf(params["rate"] * SECOND_VOICE, MAX_RATE))
			_put(effect, "voice/2/depth_ms", params["depth"])
		"AudioDistortion":
			_put(effect, "mode", DISTORTIONS[params["mode"]])
		"AudioPitchShift":
			_put(effect, "pitch_scale", pow(2.0, params["semitones"] / 12.0))
			_put(effect, "fft_size", PITCH_WINDOWS[params["quality"]])


## Links call this in every frame, and some effects start again when a property is set.
static func _put(effect: AudioEffect, property: String, value: Variant) -> void:
	if effect.get(property) != value:
		effect.set(property, value)
