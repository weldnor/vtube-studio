class_name NodeLinkField
extends LinkField
## The link of one number of a sound node, the same as that of a field in the inspector.


## `type` is a type of `NodeRegistry`, `field` is a parameter that `NodeLinks.can_link`.
func setup(type: String, field: String, tracking: Tracking) -> void:
	_type = type
	_field = field
	_tracking = tracking
	_spec = NodeRegistry.TYPES[type]["params"][field]
	visible = false
	add_theme_constant_override("separation", 6)
	button.toggle_mode = true
	button.theme_type_variation = "ModeButton"
	button.custom_minimum_size = Vector2(30, 24)
	button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	button.toggled.connect(func(is_on: bool) -> void: visible = is_on)
	_add_row("")
	_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_note.custom_minimum_size.x = 160
	add_child(_note)
	show_links([], true)


func _choose(row: Row, index: int) -> void:
	var channel: String = row.channel.get_item_metadata(index)
	if channel == "":
		link_edited.emit("", {})
	elif channel != str(row.link.get("channel", "")):
		link_edited.emit("", NodeLinks.suggest(_type, _field, channel))


func _show_row(row: Row) -> void:
	var channel := str(row.link.get("channel", ""))
	row.channel.select(0)
	for i in row.channel.item_count:
		if row.channel.get_item_metadata(i) == channel:
			row.channel.select(i)
	# A link with a mistake can only be chosen again.
	row.settings.visible = NodeLinks.check(_type, [row.link]).is_empty()
	if not row.settings.visible:
		return
	row.channel.tooltip_text = "%s: %s" % [channel, Tracking.describe(channel).get("about", "from 0 to 1")]
	for i in 4:
		row.ranges[i].set_value_no_signal(row.link["from" if i < 2 else "to"][i % 2])
