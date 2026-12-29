class_name NumberField
extends HSlider
## A number with its name inside of a slider: drag to change it, or click the number to type.

const NUMBER_WIDTH := 58

var number := LineEdit.new()

var _title := Label.new()


func setup(title: String) -> void:
	scrollable = false  # the wheel zooms the graph
	custom_minimum_size = Vector2(120, 24)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title.text = title
	_title.add_theme_font_size_override("font_size", 13)
	_title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_title.clip_text = true
	_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_title.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_title.offset_left = 8
	_title.offset_right = -NUMBER_WIDTH
	add_child(_title)
	number.theme_type_variation = "NumberText"
	number.add_theme_font_size_override("font_size", 13)
	number.alignment = HORIZONTAL_ALIGNMENT_RIGHT
	number.context_menu_enabled = false
	number.set_anchors_and_offsets_preset(Control.PRESET_RIGHT_WIDE)
	number.offset_left = -NUMBER_WIDTH
	number.grow_vertical = Control.GROW_DIRECTION_BOTH
	number.text_submitted.connect(func(_text: String) -> void: _apply_text())
	number.focus_exited.connect(_apply_text)
	number.editing_toggled.connect(
		func(is_on: bool) -> void:
			if is_on:
				number.select_all.call_deferred()  # after the click has placed the caret
	)
	add_child(number)
	value_changed.connect(func(_value: float) -> void: _show_number())
	_show_number()


## Without `value_changed`.
func show_value(new_value: float) -> void:
	set_value_no_signal(new_value)
	if not number.is_editing():
		_show_number()


func _apply_text() -> void:
	var text := number.text.replace(",", ".").strip_edges()
	# Compare texts: leaving the field untouched must not round the value.
	if text != _text() and text.is_valid_float():
		value = text.to_float()
	_show_number()


func _show_number() -> void:
	number.text = _text()


func _text() -> String:
	return String.num(value, step_decimals(step)).pad_decimals(step_decimals(step))
