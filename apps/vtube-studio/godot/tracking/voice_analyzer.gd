class_name VoiceAnalyzer
extends RefCounted
## Turns sound into the channels of the voice: how loud the speech is and which vowel it is like. It
## learns the noise of the room and the usual loudness of the user by itself. The sound is not kept.

const VOWELS: Array[String] = ["aa", "ih", "ou", "ee", "oh"]
## The first two formants of the vowels, in Hz, between those of low and high voices.
const FORMANTS: Dictionary = {
	"aa": [800.0, 1250.0], "ih": [310.0, 2450.0], "ou": [340.0, 950.0], "ee": [500.0, 2000.0],
	"oh": [500.0, 850.0],
}
## How far from its place, as a logarithm, a formant still belongs to the vowel.
const FORMANT_WIDTH := 0.25
## Vowels need no more than 4 kHz, so the sound is made about this slow.
const RATE := 8000.0
const WINDOW := 256
const HOP := 128
const ORDER := 10
const LOW_HZ := 200.0
const HIGH_HZ := 3400.0
const STEP_HZ := 50.0
## After a pause of the application only the last sound matters.
const MAX_BACKLOG_S := 0.25

## Decibels of the full scale. The floor is the noise of the room.
const FLOOR := Vector2(-70.0, -35.0)
const FLOOR_RISE := 1.0  # in a second, so that long speech does not become noise
const PEAK_FALL := 2.0
const GATE := 10.0  # speech is so much louder than the noise
const QUIETEST := -58.0  # and never quieter than this
const MIN_SPAN := 18.0  # from the gate to the full strength
const ATTACK_S := 0.02
const RELEASE_S := 0.07
const VOWEL_S := 0.05
## Quieter sound says nothing about its vowel.
const CLEAR := 0.1

var level := 0.0
## The loudest part of the sound in the last `feed`, in decibels of the full scale, and the noise of the
## room. NAN before the first sound. For `NoiseGate`.
var db := NAN
var floor_db: float:
	get:
		return _floor
var vowels: Dictionary = {"aa": 1.0, "ih": 0.0, "ou": 0.0, "ee": 0.0, "oh": 0.0}

var _rate := 0.0  # of `_samples`
var _step := 1
var _samples := PackedFloat32Array()
var _sum := 0.0
var _summed := 0
var _last := 0.0
var _filtered := 0.0
var _floor := NAN
var _peak := 0.0
var _hamming := PackedFloat32Array()
var _cos := PackedFloat32Array()  # for every frequency and every coefficient
var _sin := PackedFloat32Array()


func _init() -> void:
	_hamming.resize(WINDOW)
	for i in WINDOW:
		_hamming[i] = 0.54 - 0.46 * cos(TAU * i / (WINDOW - 1))


## Whether there was enough sound for new values.
func feed(frames: PackedVector2Array, rate: float) -> bool:
	_set_rate(rate)
	var most := int(MAX_BACKLOG_S * rate)
	for i in range(maxi(frames.size() - most, 0), frames.size()):
		_sum += frames[i].x + frames[i].y
		_summed += 1
		if _summed < _step:
			continue
		var value := _sum / (2.0 * _step)
		_sum = 0.0
		_summed = 0
		_filtered = value - _last + 0.93 * _filtered  # without the hum below 100 Hz
		_last = value
		_samples.append(_filtered)
	if not frames.is_empty() and _samples.size() >= HOP:
		# Also the sound that is not enough for a new window yet, or a gate would open too late.
		db = _decibels(_samples.slice(-HOP))
	var start := 0
	while _samples.size() - start >= WINDOW:
		_hear(_samples.slice(start, start + WINDOW))
		start += HOP
	if start > 0:
		_samples = _samples.slice(start)
	return start > 0


## The values of the channels.
func values() -> Dictionary:
	var result := {"voice": level}
	for name in VOWELS:
		result["voice_" + name] = level * vowels[name]
	return result


func _set_rate(rate: float) -> void:
	var step := maxi(roundi(rate / RATE), 1)
	if is_equal_approx(rate / step, _rate) and step == _step:
		return
	_step = step
	_rate = rate / step
	_samples.clear()
	_cos.clear()
	_sin.clear()
	for i in _count():
		for k in range(1, ORDER + 1):
			var angle := TAU * (LOW_HZ + i * STEP_HZ) * k / _rate
			_cos.append(cos(angle))
			_sin.append(sin(angle))


static func _count() -> int:
	return int((HIGH_HZ - LOW_HZ) / STEP_HZ) + 1


func _hear(window: PackedFloat32Array) -> void:
	var seconds := HOP / _rate
	var heard_db := _decibels(window)
	db = maxf(db, heard_db)
	var now := _loudness(heard_db, seconds)
	level = lerpf(level, now, 1.0 - exp(-seconds / (ATTACK_S if now > level else RELEASE_S)))
	if now < CLEAR:
		return
	var heard := weigh(formants(window))
	var way := 1.0 - exp(-seconds / VOWEL_S)
	for name in VOWELS:
		vowels[name] = lerpf(vowels[name], heard[name], way)


static func _decibels(sound: PackedFloat32Array) -> float:
	var power := 0.0
	for value in sound:
		power += value * value
	return 10.0 * log(power / sound.size() + 1e-12) / log(10.0)


## From 0 to 1 between the noise and the usual speech.
func _loudness(heard_db: float, seconds: float) -> float:
	if is_nan(_floor):
		_floor = heard_db
		_peak = -INF
	_floor = lerpf(_floor, heard_db, 0.3) if heard_db < _floor else _floor + FLOOR_RISE * seconds
	_floor = clampf(_floor, FLOOR.x, FLOOR.y)
	var gate := maxf(_floor + GATE, QUIETEST)
	# A clap is too short to change what is loud.
	_peak = maxf(_peak - PEAK_FALL * seconds, gate + MIN_SPAN)
	if heard_db > _peak:
		_peak = lerpf(_peak, heard_db, 0.1)
	return clampf((heard_db - gate) / (_peak - gate), 0.0, 1.0)


## The first two resonances of the mouth in Hz, by linear prediction: unlike the spectrum, it does not
## see the pitch of the voice.
func formants(window: PackedFloat32Array) -> Vector2:
	var sound := PackedFloat32Array()
	sound.resize(WINDOW)
	var before := 0.0
	for i in WINDOW:
		sound[i] = (window[i] - 0.9 * before) * _hamming[i]
		before = window[i]
	var likeness := PackedFloat64Array()
	for lag in ORDER + 1:
		var sum := 0.0
		for i in range(lag, WINDOW):
			sum += sound[i] * sound[i - lag]
		likeness.append(sum)
	return _peaks(_predict(likeness))


## Levinson-Durbin: the coefficients after the first one, which is 1.
static func _predict(likeness: PackedFloat64Array) -> PackedFloat64Array:
	var result := PackedFloat64Array()
	result.resize(ORDER)
	var error := likeness[0] * 1.0001 + 1e-12
	for i in ORDER:
		var sum := likeness[i + 1]
		for k in i:
			sum += result[k] * likeness[i - k]
		var reflection := -sum / error
		var old := result.duplicate()
		for k in i:
			result[k] = old[k] + reflection * old[i - 1 - k]
		result[i] = reflection
		error *= 1.0 - reflection * reflection
		if error <= 0.0:
			break
	return result


func _peaks(coefficients: PackedFloat64Array) -> Vector2:
	var damping := PackedFloat64Array()  # the smaller, the louder
	for i in _count():
		var real := 1.0
		var imaginary := 0.0
		for k in ORDER:
			real += coefficients[k] * _cos[i * ORDER + k]
			imaginary += coefficients[k] * _sin[i * ORDER + k]
		damping.append(real * real + imaginary * imaginary)
	var first := 0.0
	for i in range(1, damping.size() - 1):
		if damping[i] > damping[i - 1] or damping[i] >= damping[i + 1]:
			continue
		var hz := LOW_HZ + i * STEP_HZ
		if first > 0.0:
			# Between the resonances of E and I it is quiet. Otherwise two near ones look like one.
			var between := int((maxf(first * 1.7, 900.0) - LOW_HZ) / STEP_HZ)
			if between < i and damping[between] < damping[i]:
				break
			return Vector2(first, hz)
		if hz > 1200.0:  # the first one is below the band
			return Vector2(LOW_HZ, hz)
		first = hz
	return Vector2(first * 0.85, first * 1.4) if first > 0.0 else Vector2(LOW_HZ, 1000.0)


## How much the formants are like each vowel, 1 in total.
static func weigh(found: Vector2) -> Dictionary:
	var distances := {}
	var nearest := INF
	for name in VOWELS:
		var place: Array = FORMANTS[name]
		var off := Vector2(log(found.x / place[0]), log(found.y / place[1])) / FORMANT_WIDTH
		distances[name] = off.length_squared() / 2.0
		nearest = minf(nearest, distances[name])
	var result := {}
	var total := 0.0
	for name in VOWELS:
		result[name] = exp(nearest - distances[name])
		total += result[name]
	for name in VOWELS:
		result[name] /= total
	return result
