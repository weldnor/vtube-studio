class_name NoiseGate
extends RefCounted
## Makes the pauses of speech silent. `VoiceAnalyzer` knows the noise of the room, and the gate turns
## the volume of an effect on the bus: down in a pause, up when the sound is louder than the noise.

## An open gate closes only when the sound is this much quieter than what opens it, or it would
## flutter at the border.
const HYSTERESIS := 3.0
## And not between two syllables.
const HOLD_S := 0.1

var effect: AudioEffectAmplify
## Open until something is known about the noise: a voice must not be lost for no reason.
var is_open := true

var _threshold := 9.0
var _attack_s := 0.005
var _release_s := 0.15
var _reduction := -60.0
var _quiet_s := 0.0


func _init(driven: AudioEffectAmplify) -> void:
	effect = driven


## The parameters of an `AudioGate` node.
func set_params(params: Dictionary) -> void:
	_threshold = params["threshold"]
	_attack_s = params["attack"] / 1000.0
	_release_s = params["release"] / 1000.0
	_reduction = params["reduction"]


## Keeps the state of the gate that this one replaces.
func take_over(old: NoiseGate) -> void:
	is_open = old.is_open
	_quiet_s = old._quiet_s
	effect.volume_db = old.effect.volume_db


## `db` and `floor_db` come from `VoiceAnalyzer`, `seconds` passed since the last call. Without new
## sound call it with the old values, so that the volume goes on.
func advance(db: float, floor_db: float, seconds: float) -> void:
	if is_nan(db) or is_nan(floor_db):
		return
	var above := db - floor_db
	if above >= _threshold:
		is_open = true
		_quiet_s = 0.0
	elif above < _threshold - HYSTERESIS:
		_quiet_s += seconds
		if _quiet_s >= HOLD_S:
			is_open = false
	else:
		_quiet_s = 0.0
	# The whole way takes the time of the attack or of the release.
	var way := -_reduction * seconds / (_attack_s if is_open else _release_s)
	var target := 0.0 if is_open else _reduction
	if _reduction == 0.0:
		effect.volume_db = 0.0
	else:
		effect.volume_db = move_toward(effect.volume_db, target, way)
