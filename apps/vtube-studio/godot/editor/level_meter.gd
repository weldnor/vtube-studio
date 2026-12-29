class_name LevelMeter
extends Control
## How loud a sound is now, from -60 to 0 dB. It rises at once and falls slowly, so that short words
## can be seen. The end of the bar turns red for a while when the sound is clipped.

const SILENCE := -60.0
## A block with samples at the very top has probably lost its peaks.
const CLIP := -0.1
const FALL := 30.0  # dB in a second
const CLIP_S := 2.0
const LOUD := -6.0
const CLIP_WIDTH := 6.0
const HEIGHT := 12.0

## What the bar shows now, in dB.
var shown := SILENCE
var is_clipped := false

var _level := SILENCE
var _clip_left := 0.0


func _init() -> void:
	custom_minimum_size = Vector2(0, HEIGHT)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mouse_filter = Control.MOUSE_FILTER_IGNORE  # the node is dragged by the meter too
	set_process(false)


## The peak in dB, -INF for silence.
func show_level(db: float) -> void:
	_level = SILENCE if is_nan(db) else clampf(db, SILENCE, 0.0)
	if db >= CLIP:
		_clip_left = CLIP_S
		if not is_clipped:
			is_clipped = true
			queue_redraw()
	if _level > shown:
		_show(_level)
	if shown > _level or is_clipped:
		set_process(true)


func _process(delta: float) -> void:
	if shown > _level:
		_show(maxf(shown - FALL * delta, _level))
	if is_clipped:
		_clip_left -= delta
		if _clip_left <= 0.0:
			is_clipped = false
			queue_redraw()
	if shown <= _level and not is_clipped:
		set_process(false)


func _show(db: float) -> void:
	var before := roundi(_width(shown))
	shown = db
	if roundi(_width(shown)) != before:
		queue_redraw()


func _width(db: float) -> float:
	return (db - SILENCE) / -SILENCE * size.x


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), AppTheme.WINDOW)
	var color := AppTheme.METER_LOUD if shown > LOUD else AppTheme.METER
	draw_rect(Rect2(0, 0, roundf(_width(shown)), size.y), color)
	if is_clipped:
		draw_rect(Rect2(size.x - CLIP_WIDTH, 0, CLIP_WIDTH, size.y), AppTheme.ERROR_LINE)
