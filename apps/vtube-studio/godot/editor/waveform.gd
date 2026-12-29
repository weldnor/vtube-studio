class_name Waveform
extends Control
## The last seconds of a sound, newest on the right. It is drawn again only when the picture changes, so
## silence costs nothing.

const HEIGHT := 48.0

## What is drawn: ends of the vertical lines, in pixels.
var lines := PackedVector2Array()


func _init() -> void:
	custom_minimum_size = Vector2(0, HEIGHT)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mouse_filter = Control.MOUSE_FILTER_IGNORE  # the node is dragged by the picture too
	clip_contents = true
	resized.connect(queue_redraw)


## Pairs of the lowest and the highest sample from -1 to 1, newest last.
func show_wave(pairs: PackedVector2Array) -> void:
	var width := int(size.x)
	var count := mini(pairs.size(), width)
	var first := pairs.size() - count
	var middle := size.y / 2.0
	var next := PackedVector2Array()
	for i in count:
		var low := roundf(clampf(pairs[first + i].x, -1.0, 1.0) * middle)
		var high := roundf(clampf(pairs[first + i].y, -1.0, 1.0) * middle)
		if low == 0.0 and high == 0.0:
			continue  # the middle line is there anyway
		var x := width - count + i + 0.5
		next.append(Vector2(x, middle - high))
		next.append(Vector2(x, middle - low + 1.0))
	if next != lines:
		lines = next
		queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), AppTheme.WINDOW)
	var middle := size.y / 2.0
	draw_line(Vector2(0, middle), Vector2(size.x, middle), Color(AppTheme.METER, 0.4), 1.0)
	if not lines.is_empty():
		draw_multiline(lines, AppTheme.METER, 1.0)
