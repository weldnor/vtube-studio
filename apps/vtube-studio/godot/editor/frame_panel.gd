class_name FramePanel
extends VBoxContainer
## The title and the color of the selected frame. Keeps no state of its own.

## Before a change by the user: it may be a part of a drag.
signal edit_started

## The frame on the panel, or an empty string.
var frame := ""
var title_field := LineEdit.new()
var colors: Dictionary = {}  # name of the color -> Button

var _model: ProjectModel


func _init(model: ProjectModel) -> void:
	_model = model
	visible = false
	add_theme_constant_override("separation", 8)
	add_child(AppTheme.label("Frame", 17, 600))
	title_field.placeholder_text = "Title"
	title_field.text_submitted.connect(func(text: String) -> void: _edit("title", text))
	title_field.focus_exited.connect(func() -> void: _edit("title", title_field.text))
	add_child(title_field)
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 8)
	add_child(line)
	for color: String in AppTheme.FRAME_COLORS:
		var button := Button.new()
		button.toggle_mode = true
		button.tooltip_text = color.capitalize()
		button.custom_minimum_size = Vector2(36, 28)
		for state: String in ["normal", "hover", "pressed", "hover_pressed"]:
			var style := AppTheme.box(AppTheme.FRAME_COLORS[color], 6, 0, 0)
			style.border_color = Color.WHITE
			style.set_border_width_all(2 if "pressed" in state else 0)
			button.add_theme_stylebox_override(state, style)
		button.pressed.connect(func() -> void: _edit("color", color))
		colors[color] = button
		line.add_child(button)


## An empty id hides the panel.
func show_frame(id: String) -> void:
	if id != frame and title_field.has_focus():
		title_field.release_focus()  # saves the text into the old frame
	frame = id
	visible = id != ""
	refresh()


func refresh() -> void:
	var data := _model.frame(frame)
	if data.is_empty():
		return
	if not title_field.is_editing():
		title_field.text = data["title"]
	for color: String in colors:
		colors[color].set_pressed_no_signal(color == data["color"])


func start_renaming() -> void:
	title_field.grab_focus()
	title_field.edit()
	title_field.select_all()


func _edit(key: String, value: String) -> void:
	if not _model.frame(frame).is_empty() and _model.frame(frame)[key] != value:
		edit_started.emit()
		_model.set_frame_value(frame, key, value)
	refresh()  # a pressed color stays pressed
