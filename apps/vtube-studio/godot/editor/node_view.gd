class_name NodeView
extends GraphNode
## One node of the project on the canvas. Shows the model and reports what the user does.

signal param_edited(id: String, key: String, value: Variant)
## Only from a Scene node.
signal scene_requested(scene: String)
## A color parameter wants the eyedropper.
signal pick_requested(id: String, key: String)

const PORT_TYPES: Dictionary = {"video": 0, "mask": 1}
const PORT_COLORS: Dictionary = {"video": Color("f0c75e"), "mask": Color("d8d8dc")}
const UNKNOWN_COLOR := Color("e05a5a")
const MUTED_ALPHA := 0.55
const RADIUS := 7
const WIDTH := 200
const PICTURE := Vector2(240, 135)

var id: String
## Port names in the order that `GraphEdit` numbers them.
var inputs: PackedStringArray = []
var outputs: PackedStringArray = []
var params: Dictionary = {}  # key -> ParamControl
var outside_notes: Dictionary = {}  # key -> OutsideNote, only for files
var edit_button: Button  # only on a Scene node
var picture: TextureRect  # only on nodes with `has_view`

var _category := ""  # empty for an unknown type
var _status: Label  # only on an Output node
var _note := AppTheme.label("", 13, 400, AppTheme.TEXT_DIM)  # what else decides for the node
var _error := Label.new()
var _error_box := PanelContainer.new()
var _error_text := ""
var _is_muted := false


func setup(model: ProjectModel, node_id: String) -> void:
	id = node_id
	var type := model.node_type(id)
	custom_minimum_size.x = WIDTH
	if NodeRegistry.TYPES.has(type):
		title = NodeRegistry.title(type)
		tooltip_text = id
		var spec: Dictionary = NodeRegistry.TYPES[type]
		_category = spec["category"]
		for port: String in spec["outputs"]:
			_add_port(port, spec["outputs"][port], false)
		for port: String in spec["inputs"]:
			_add_port(port, spec["inputs"][port]["type"], true)
		if type == "Output":
			_add_status()
		if NodeRegistry.has_view(type):
			_add_picture()
		for key: String in spec["params"]:
			var control := ParamControl.new()
			control.setup(key, spec["params"][key], model.param(id, key))
			control.value_edited.connect(
				func(value: Variant) -> void: param_edited.emit(id, key, value)
			)
			control.pick_requested.connect(func() -> void: pick_requested.emit(id, key))
			params[key] = control
			_add_row(control)
			if control.is_file():
				control.use_files(model.files)
				_add_outside_note(model, key)
			if spec["params"][key]["kind"] == "scene":
				edit_button = Button.new()
				edit_button.text = "Edit"
				edit_button.tooltip_text = "Open this scene in the Scene tab"
				edit_button.pressed.connect(
					func() -> void: scene_requested.emit(str(model.param(id, key)))
				)
				_add_row(edit_button)
	else:
		title = type if type != "" else id
		# The ports of an unknown node are only known from its links.
		for link: Dictionary in model.links():
			if link["from"][0] == id and link["from"][1] not in outputs:
				_add_port(link["from"][1], "", false)
			if link["to"][0] == id and link["to"][1] not in inputs:
				_add_port(link["to"][1], "", true)
	_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_note.custom_minimum_size.x = WIDTH - 40
	_note.visible = false
	_add_row(_note)
	_error.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_error.custom_minimum_size.x = WIDTH - 40
	_error.add_theme_font_size_override("font_size", 13)
	_error.add_theme_color_override("font_color", AppTheme.ERROR_TEXT)
	_error_box.add_theme_stylebox_override("panel", AppTheme.box(AppTheme.ERROR_FILL, 4, 8, 6))
	_error_box.add_child(_error)
	_error_box.visible = false
	_add_row(_error_box)
	# A muted node is crossed out.
	var label := _title_label()
	label.draw.connect(
		func() -> void:
			if _is_muted:
				var width := minf(label.get_minimum_size().x, label.size.x)
				var y := label.size.y / 2.0 + 1.0
				label.draw_line(Vector2(0, y), Vector2(width, y), Color.WHITE, 1.5)
	)
	_update_style()


func show_params(model: ProjectModel) -> void:
	for key: String in params:
		params[key].show_value(model.param(id, key))
	for key: String in outside_notes:
		outside_notes[key].show_value(model.param(id, key), model.files)


func show_muted(muted: bool) -> void:
	_is_muted = muted
	modulate.a = MUTED_ALPHA if muted else 1.0
	_title_label().queue_redraw()


## Long instructions are next to the graph, the node only tells what is wrong.
func show_error(text: String) -> void:
	_error_text = text
	var lines := text.split("\n")
	var is_long := "\n  1. " in text
	_error.text = lines[0].get_slice(". ", 0).trim_suffix(".") + ". See the steps on the right." \
		if is_long else text
	_error_box.visible = text != ""
	_update_style()
	size.y = 0  # shrink back to the content


## A dim line under the parameters, for example that the settings choose the camera.
func show_note(text: String) -> void:
	_note.text = text
	_note.visible = text != ""
	size.y = 0


func note_text() -> String:
	return _note.text if _note.visible else ""


## The full text, also when the node shows only its beginning.
func error_text() -> String:
	return _error_text


## Only for nodes with `has_view`; null when there is nothing to show.
func show_picture(texture: Texture2D, is_mirrored: bool) -> void:
	picture.texture = texture
	picture.flip_h = is_mirrored


## Only for an Output node.
func show_status(status: String) -> void:
	_status.text = status


func _title_label() -> Label:
	return get_titlebar_hbox().get_child(0)


## The outline is drawn outside of the node: white when selected, red with an error.
func _update_style() -> void:
	var color: Color = AppTheme.CATEGORY_COLORS.get(_category, UNKNOWN_COLOR.darkened(0.4))
	for selected_suffix: String in ["", "_selected"]:
		var titlebar := AppTheme.box(color, 0, 12, 7)
		var panel := AppTheme.box(AppTheme.NODE, 0, 0, 6)
		titlebar.corner_radius_top_left = RADIUS
		titlebar.corner_radius_top_right = RADIUS
		panel.corner_radius_bottom_left = RADIUS
		panel.corner_radius_bottom_right = RADIUS
		var has_error := _error_text != ""
		if has_error or selected_suffix != "":
			for style: StyleBoxFlat in [titlebar, panel]:
				style.border_color = AppTheme.ERROR_LINE if has_error else Color.WHITE
				for side: Side in [SIDE_LEFT, SIDE_RIGHT, SIDE_TOP, SIDE_BOTTOM]:
					if side != (SIDE_BOTTOM if style == titlebar else SIDE_TOP):
						style.set_border_width(side, 2)
						style.set_expand_margin(side, 2)
		add_theme_stylebox_override("titlebar" + selected_suffix, titlebar)
		add_theme_stylebox_override("panel" + selected_suffix, panel)


## Sockets are on the very edge of the node, so the rows have the margins, not the panel.
func _add_row(content: Control) -> MarginContainer:
	var row := MarginContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE  # links are dropped on the canvas below
	row.add_theme_constant_override("margin_left", 12)
	row.add_theme_constant_override("margin_right", 12)
	row.add_child(content)
	row.visible = content.visible
	content.visibility_changed.connect(func() -> void: row.visible = content.visible)
	add_child(row)
	return row


func _add_outside_note(model: ProjectModel, key: String) -> void:
	var note := OutsideNote.new(WIDTH - 40)
	note.copy_requested.connect(func() -> void: param_edited.emit(id, key, model.param(id, key)))
	note.show_requested.connect(func() -> void: model.files.show_file(model.param(id, key)))
	note.visibility_changed.connect(func() -> void: size.y = 0)  # shrink back to the content
	outside_notes[key] = note
	_add_row(note)


func _add_port(port: String, type: String, is_input: bool) -> void:
	var label := AppTheme.label(port, 13)
	label.custom_minimum_size.y = 24
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	if is_input:
		inputs.append(port)
	else:
		outputs.append(port)
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	var row := _add_row(label)
	var kind: int = PORT_TYPES.get(type, -1)
	var color: Color = PORT_COLORS.get(type, UNKNOWN_COLOR)
	set_slot(row.get_index(), is_input, kind, color, not is_input, kind, color)


func _add_picture() -> void:
	var area := ColorRect.new()
	area.color = AppTheme.EDGE
	area.custom_minimum_size = PICTURE
	area.mouse_filter = Control.MOUSE_FILTER_IGNORE  # the node is dragged by the picture too
	picture = TextureRect.new()
	picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	picture.set_anchors_preset(Control.PRESET_FULL_RECT)
	var material := ShaderMaterial.new()
	material.shader = preload("res://shaders/opaque.gdshader")
	picture.material = material
	area.add_child(picture)
	_add_row(area)


func _add_status() -> void:
	_status = AppTheme.label("", 13)
	_status.clip_text = true
	_status.add_theme_stylebox_override("normal", AppTheme.box(AppTheme.CANVAS, 4, 8, 3))
	_add_row(_status)
