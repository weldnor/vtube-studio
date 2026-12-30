class_name Detour
extends RefCounted
## The way of a sound out of the graph to the process of a node and back, see `AudioGraphRunner`. It keeps
## enough of the sound in stock for the players, and not more than needed: a stock makes the voice late.

## `passes` is another one.
signal passing_changed

const RATE := Resampler.RATE
## The sound comes back in portions, and the frames of the application are not even. So much of it is in
## stock when the next portion comes.
const STOCK_S := 0.04
## A bigger stock only makes the voice late. It gets smaller in the pauses of the speech.
const BIG_STOCK_S := 0.12
const HUGE_STOCK_S := 0.5
const STOCK_WINDOW_S := 3.0
const BUFFER_S := 2.0  # of a player
const PAUSE_LEVEL := 0.003  # -50 dB

## Key of the end that goes to the process.
var end: String
var link: ProcessLink:
	set(value):
		if link != null:
			link.changed.disconnect(_on_state)
		link = value
		link.changed.connect(_on_state)
		_on_state()
## The node is like a muted one.
var passes := true

var _capture: AudioEffectCapture  # what goes to the process, null while nobody needs it
var _resampler := Resampler.new()
var _given := PackedVector2Array()  # the last frames that the players got
var _old_frames := 0  # of what was said before the node was needed again
var _least_stock := INF  # in frames, in this window
var _extra_stock := 0  # frames that make the voice late for nothing
var _window_s := 0.0


func _init(end_key: String) -> void:
	end = end_key


func open(capture: AudioEffectCapture) -> void:
	_capture = capture
	_resampler.clear()
	link.take_sound()
	_old_frames = link.waiting


func close() -> void:
	_capture = null


func is_working() -> bool:
	return _capture != null and link.state == ProcessLink.WORKING


func send() -> void:
	if _capture != null:
		var frames := _capture.get_buffer(_capture.get_frames_available())
		link.send_sound(_resampler.convert(frames, AudioServer.get_mix_rate()))


## What came back and is not too old. Take it also when there are no players.
func take() -> PackedVector2Array:
	var frames := link.take_sound()
	if _old_frames > 0:
		var count := mini(_old_frames, frames.size())
		_old_frames = mini(_old_frames - count, link.waiting)
		frames = frames.slice(count)
	return frames


## What the players get now, when they have `stock` frames and `frames` came back.
func portion(frames: PackedVector2Array, stock: int, delta: float) -> PackedVector2Array:
	_least_stock = minf(_least_stock, stock)
	_window_s += delta
	if _window_s >= STOCK_WINDOW_S:
		_extra_stock = int(_least_stock - STOCK_S * RATE) if _least_stock > BIG_STOCK_S * RATE else 0
		_forget_least_stock()
	if frames.is_empty():
		return frames
	if stock > HUGE_STOCK_S * RATE:
		_extra_stock = stock - int(STOCK_S * RATE)
	if stock == 0:
		var result := PackedVector2Array()
		result.resize(int(STOCK_S * RATE))
		result.append_array(frames)
		frames = result
	elif _extra_stock > 0:
		var count := mini(_extra_stock, frames.size())
		if _is_pause(frames, count) or stock > 2.0 * HUGE_STOCK_S * RATE:
			frames = frames.slice(count)
			_extra_stock -= count
			_forget_least_stock()
	_given.append_array(frames)
	var most := int(BUFFER_S * RATE)
	if _given.size() > 2 * most:
		_given = _given.slice(_given.size() - most)
	return frames


## The players start anew. Gives what the old ones have not played: the last `stock` frames.
func restart_players(stock: int) -> PackedVector2Array:
	_extra_stock = 0
	_forget_least_stock()
	return _given.slice(_given.size() - mini(stock, _given.size()))


## There are no players any more.
func forget_players() -> void:
	_given.clear()


func _on_state() -> void:
	if link.passes() == passes:
		return
	passes = link.passes()
	passing_changed.emit()


func _forget_least_stock() -> void:
	_least_stock = INF
	_window_s = 0.0


static func _is_pause(frames: PackedVector2Array, count: int) -> bool:
	for i in count:
		if absf(frames[i].x) > PAUSE_LEVEL:
			return false
	return true
