class_name ChannelMeter
extends Control
## The value of a channel now, as a bar from its rest. A link with a threshold has a mark there.

var value := 0.0
var threshold := NAN

var _low := 0.0
var _high := 1.0


func _init() -> void:
	custom_minimum_size = Vector2(80, 16)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_SHRINK_CENTER


func show_channel(channel: String, new_value: float, new_threshold := NAN) -> void:
	var about := Tracking.describe(channel)
	var low: float = about["span"][0] * 1.5 if about["min"] < 0.0 else 0.0
	low = maxf(low, about["min"])
	var high := minf(about["span"][1] * 1.5, about["max"])
	var is_same_mark := threshold == new_threshold or is_nan(threshold) and is_nan(new_threshold)
	if value == new_value and is_same_mark and low == _low and high == _high:
		return
	value = new_value
	threshold = new_threshold
	_low = low
	_high = high
	queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(0, 3, size.x, size.y - 6), AppTheme.CANVAS)
	var rest := _at(0.0)
	var end := _at(value)
	draw_rect(Rect2(minf(rest, end), 3, absf(end - rest), size.y - 6), AppTheme.LIGHT)
	if _low < 0.0:
		draw_rect(Rect2(rest - 0.5, 1, 1, size.y - 2), AppTheme.TRACK)
	if not is_nan(threshold):
		draw_rect(Rect2(clampf(_at(threshold), 1.5, size.x - 1.5) - 1.5, 0, 3, size.y), AppTheme.LIVE_TEXT)


func _at(number: float) -> float:
	return clampf(inverse_lerp(_low, _high, number), 0.0, 1.0) * size.x
