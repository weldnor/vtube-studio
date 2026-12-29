class_name FormatPanel
extends HBoxContainer
## The size and the FPS of the picture that the outputs get.

signal format_chosen(size: Vector2i, fps: int)

const SIZES: Array[Vector2i] = [
	Vector2i(640, 360), Vector2i(960, 540), Vector2i(1280, 720), Vector2i(1920, 1080),
	Vector2i(2560, 1440), Vector2i(3840, 2160), Vector2i(720, 1280), Vector2i(1080, 1920),
	Vector2i(1080, 1080),
]
const RATES: Array[int] = [15, 24, 25, 30, 50, 60]

var size_list := OptionButton.new()
var rate_list := OptionButton.new()

var _size := Vector2i.ZERO
var _fps := 0
var _sizes: Array = []  # the value of every item
var _rates: Array = []


func _init() -> void:
	add_theme_constant_override("separation", 8)
	var title := AppTheme.label("Format", 14, 600)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(title)
	size_list.tooltip_text = "Size of the picture in the outputs, the camera is asked for the same"
	rate_list.tooltip_text = "Frames per second"
	for list: OptionButton in [size_list, rate_list]:
		list.add_theme_font_size_override("font_size", 13)
		add_child(list)
	size_list.item_selected.connect(func(i: int) -> void: _choose(_sizes[i], _fps))
	rate_list.item_selected.connect(func(i: int) -> void: _choose(_size, _rates[i]))


func show_format(size: Vector2i, fps: int) -> void:
	_size = size
	_fps = fps
	_sizes = _fill(size_list, SIZES, size, func(it: Vector2i) -> String: return "%d×%d" % [it.x, it.y])
	_rates = _fill(rate_list, RATES, fps, func(it: int) -> String: return "%d fps" % it)


## The lists show the old format until the project really has the new one.
func _choose(size: Vector2i, fps: int) -> void:
	var is_new := size != _size or fps != _fps
	show_format(_size, _fps)
	if is_new:
		format_chosen.emit(size, fps)


## A value from the file that is not among the usual ones gets an item too.
static func _fill(list: OptionButton, usual: Array, current: Variant, text: Callable) -> Array:
	var values := usual.duplicate()
	if current not in values:
		values.append(current)
	list.clear()
	for value: Variant in values:
		list.add_item(text.call(value))
	list.select(values.find(current))
	return values
