class_name Resampler
extends RefCounted
## Brings sound that comes in portions to the rate of the blocks and of the recordings.

const RATE := 48000.0

var _tail := PackedVector2Array()  # the last frames that are still needed
var _place := 0.0  # of the next frame in `_tail`


func clear() -> void:
	_tail.clear()
	_place = 0.0


func convert(frames: PackedVector2Array, rate: float) -> PackedVector2Array:
	if rate == RATE:
		return frames
	_tail.append_array(frames)
	var result := PackedVector2Array()
	var step := rate / RATE
	var last := _tail.size() - 3
	while _place + 1.0 <= last:
		var at := int(_place)
		result.append(
			_tail[at + 1].cubic_interpolate(_tail[at + 2], _tail[at], _tail[at + 3], _place - at)
		)
		_place += step
	var used := mini(int(_place), _tail.size())
	_tail = _tail.slice(used)
	_place -= used
	return result
