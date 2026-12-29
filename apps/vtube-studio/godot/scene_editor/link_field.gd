class_name LinkField
extends VBoxContainer
## The links of one field in the inspector: a channel for every axis, its range or threshold and the
## value that it has now.

const NONE := "Not linked"
const NO_CAMERA := "The project has no Camera node, so the channels stay at rest."

## `link` is empty when the user takes the link away.
signal link_edited(axis: String, link: Dictionary)


class Row:
	var axis := ""
	var link: Dictionary = {}
	var channel := OptionButton.new()
	var settings := VBoxContainer.new()
	var ranges: Array[SpinBox] = []  # from, from, to, to, or the threshold
	var side: OptionButton  # above or below
	var meter := ChannelMeter.new()


## Opens and closes this, and tells whether the field is linked.
var button := Button.new()
## Axis -> Row, an empty axis for a field with one value.
var rows: Dictionary = {}

var _type := ""
var _field := ""
var _spec: Dictionary
var _tracking: Tracking
var _note := AppTheme.label(NO_CAMERA, 13, 400, AppTheme.TEXT_DIM)
var _is_marked := false


func setup(type: String, field: String, tracking: Tracking) -> void:
	_type = type
	_field = field
	_tracking = tracking
	_spec = SceneRegistry.field(type, field)
	visible = false
	add_theme_constant_override("separation", 6)
	button.toggle_mode = true
	button.theme_type_variation = "ModeButton"
	button.custom_minimum_size = Vector2(30, 24)
	button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	button.icon = AppTheme.link_icon(AppTheme.TEXT_OFF)
	button.toggled.connect(func(is_on: bool) -> void: visible = is_on)
	for axis in ObjectLinks.axes(type, field):
		_add_row(axis)
	_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_note.custom_minimum_size.x = 200
	add_child(_note)
	show_links([], true)


## `links` are all links of the object.
func show_links(links: Array, has_camera: bool) -> void:
	var titles: PackedStringArray = []
	for axis: String in rows:
		var row: Row = rows[axis]
		row.link = ObjectLinks.find(links, _field, axis)
		_show_row(row)
		if not row.link.is_empty():
			titles.append((axis.to_upper() + ": " if axis != "" else "") + str(row.link.get("channel")))
	_is_marked = not titles.is_empty()
	button.icon = AppTheme.link_icon(AppTheme.LIVE_TEXT if _is_marked else AppTheme.TEXT_OFF)
	button.tooltip_text = (
		"Follows you: %s" % ", ".join(titles) if _is_marked else "Make this follow your face, voice or hands"
	)
	_note.visible = _is_marked and not has_camera


func is_marked() -> bool:
	return _is_marked


func _process(_delta: float) -> void:
	if not is_visible_in_tree():
		return
	for row: Row in rows.values():
		var channel := str(row.link.get("channel", ""))
		if not Tracking.describe(channel).is_empty():
			var threshold: Variant = row.link.get("above", row.link.get("below", NAN))
			row.meter.show_channel(
				channel, _tracking.number(channel), threshold if ParamSpec.is_number(threshold) else NAN
			)


func _add_row(axis: String) -> void:
	var row := Row.new()
	row.axis = axis
	rows[axis] = row
	var line := HBoxContainer.new()
	var title := AppTheme.label(axis.to_upper() if axis != "" else "Follows", 13, 400, AppTheme.TEXT_DIM)
	title.custom_minimum_size.x = 16 if axis != "" else 54
	line.add_child(title)
	row.channel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.channel.fit_to_longest_item = false
	row.channel.clip_text = true
	row.channel.add_theme_font_size_override("font_size", 13)
	_fill_channels(row.channel)
	row.channel.item_selected.connect(func(index: int) -> void: _choose(row, index))
	line.add_child(row.channel)
	add_child(line)
	row.settings.add_theme_constant_override("separation", 4)
	if _spec["kind"] == "bool":
		_add_threshold(row)
	else:
		_add_pair(row, "Channel", 0)
		_add_pair(row, "Adds", 2)
	row.settings.add_child(row.meter)
	add_child(row.settings)


static func _fill_channels(list: OptionButton) -> void:
	list.add_item(NONE)
	list.set_item_metadata(0, "")
	var group := ""
	for name in Tracking.names():
		var next: String = Tracking.describe(name)["group"]
		if next != group:
			group = next
			list.add_separator(group)
		list.add_item(Tracking.title(name))
		list.set_item_metadata(list.item_count - 1, name)


func _add_pair(row: Row, title: String, first: int) -> void:
	var line := HBoxContainer.new()
	line.add_child(_small(title))
	for i in 2:
		if i == 1:
			line.add_child(AppTheme.label("to", 13, 400, AppTheme.TEXT_DIM))
		var spin := _spin(-100000.0, 100000.0)
		spin.value_changed.connect(
			func(value: float) -> void:
				var link := row.link.duplicate(true)
				link["from" if first == 0 else "to"][i] = _rounded(value)
				link_edited.emit(row.axis, link)
		)
		row.ranges.append(spin)
		line.add_child(spin)
	row.settings.add_child(line)


func _add_threshold(row: Row) -> void:
	var line := HBoxContainer.new()
	line.add_child(_small("On when"))
	row.side = OptionButton.new()
	row.side.add_theme_font_size_override("font_size", 13)
	for text: String in ["above", "below"]:
		row.side.add_item(text)
	line.add_child(row.side)
	var spin := _spin(-100.0, 100.0)
	row.ranges.append(spin)
	line.add_child(spin)
	var report := func(_value: Variant) -> void:
		var link := row.link.duplicate(true)
		link.erase("above")
		link.erase("below")
		link[row.side.get_item_text(row.side.selected)] = _rounded(spin.value)
		link_edited.emit(row.axis, link)
	row.side.item_selected.connect(report)
	spin.value_changed.connect(report)
	row.settings.add_child(line)


static func _small(text: String) -> Label:
	var label := AppTheme.label(text, 13, 400, AppTheme.TEXT_DIM)
	label.custom_minimum_size.x = 60
	return label


## A step of a field is not exact, and the number goes into the project file.
static func _rounded(value: float) -> float:
	return String.num(value, 2).to_float()


static func _spin(low: float, high: float) -> SpinBox:
	var spin := SpinBox.new()
	spin.min_value = low
	spin.max_value = high
	spin.step = 0.01
	spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var field := spin.get_line_edit()
	field.add_theme_font_size_override("font_size", 13)
	field.add_theme_constant_override("minimum_character_width", 3)
	field.add_theme_stylebox_override("normal", AppTheme.box(AppTheme.CANVAS, 4, 5, 3))
	return spin


func _choose(row: Row, index: int) -> void:
	var channel: String = row.channel.get_item_metadata(index)
	if channel == "":
		link_edited.emit(row.axis, {})
	elif channel != str(row.link.get("channel", "")):
		link_edited.emit(row.axis, ObjectLinks.suggest(_type, _field, row.axis, channel))


func _show_row(row: Row) -> void:
	var channel := str(row.link.get("channel", ""))
	row.channel.select(0)
	for i in row.channel.item_count:
		if row.channel.get_item_metadata(i) == channel:
			row.channel.select(i)
	# A link with a mistake can only be chosen again.
	var is_good := ObjectLinks.check(_type, [row.link]).is_empty()
	row.settings.visible = is_good
	if not is_good:
		return
	row.channel.tooltip_text = "%s: %s" % [channel, Tracking.describe(channel).get("about", "from 0 to 1")]
	if row.side != null:
		var is_above := row.link.has("above")
		row.side.select(0 if is_above else 1)
		row.ranges[0].set_value_no_signal(row.link["above" if is_above else "below"])
		return
	for i in 4:
		row.ranges[i].set_value_no_signal(row.link["from" if i < 2 else "to"][i % 2])
