class_name SoundPlace
extends RefCounted
## What is known about the sound at one place of the graph, from an `AudioEffectCapture` there.

## The picture of the sound: the last 3 s, a pair for every 10 ms.
const PAIRS := 300
const PAIRS_IN_SECOND := 100.0

## (lowest, highest) values, the newest last.
var waveform := PackedVector2Array()

var _low := Vector2.ZERO
var _high := Vector2.ZERO
var _count := 0
var _peak := 0.0
var _is_new := false


func add(frames: PackedVector2Array, rate: float) -> void:
	var size := int(rate / PAIRS_IN_SECOND)
	for frame in frames:
		_low = _low.min(frame)
		_high = _high.max(frame)
		_count += 1
		if _count >= size:
			_add_pair()
	if waveform.size() > PAIRS:
		waveform = waveform.slice(-PAIRS)


## The loudest value from 0 to 1 since the last call. When nothing came since then, it is the same.
func take_peak() -> float:
	_is_new = false
	return _peak


func _add_pair() -> void:
	var pair := Vector2(minf(_low.x, _low.y), maxf(_high.x, _high.y))
	waveform.append(pair)
	var loud := maxf(-pair.x, pair.y)
	_peak = maxf(_peak, loud) if _is_new else loud
	_is_new = true
	_low = Vector2.ZERO
	_high = Vector2.ZERO
	_count = 0
