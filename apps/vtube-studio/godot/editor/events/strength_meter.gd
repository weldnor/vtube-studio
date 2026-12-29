class_name StrengthMeter
extends Control
## How strong an expression or a gesture is now, with a mark at the level that starts the event.

var value := 0.0
var level := 0.5


func _init() -> void:
	custom_minimum_size = Vector2(120, 26)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tooltip_text = "The event starts when the bar stays over the mark"


func show_strength(new_value: float, new_level: float) -> void:
	if new_value == value and new_level == level:
		return
	value = new_value
	level = new_level
	queue_redraw()


func _draw() -> void:
	var bar := Rect2(0, 5, size.x, size.y - 10)
	draw_rect(bar, AppTheme.CANVAS)
	bar.size.x *= clampf(value, 0.0, 1.0)
	draw_rect(bar, AppTheme.LIGHT if value >= level else AppTheme.TRACK)
	draw_rect(Rect2(clampf(level, 0.0, 1.0) * size.x - 1.5, 0, 3, size.y), AppTheme.LIVE_TEXT)
