class_name FrameView
extends GraphFrame
## A frame around nodes on the canvas. `GraphEdit` fits it to the nodes attached to it.

signal rename_requested(id: String)

const MARGIN := 24

var id: String


func setup(frame_id: String) -> void:
	id = frame_id
	autoshrink_enabled = true
	autoshrink_margin = MARGIN
	drag_margin = MARGIN
	var label: Label = get_titlebar_hbox().get_child(0)
	label.add_theme_font_override("font", AppTheme.font(600))
	label.add_theme_font_size_override("font_size", 15)
	label.add_theme_color_override("font_color", Color.WHITE)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	gui_input.connect(
		func(event: InputEvent) -> void:
			if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
				if event.pressed and event.double_click:
					rename_requested.emit(id)
	)


## `frame` is an item of `ProjectModel.frames`.
func show_frame(frame: Dictionary) -> void:
	title = frame["title"]
	var color: Color = AppTheme.FRAME_COLORS[frame["color"]]
	for suffix: String in ["", "_selected"]:
		# The two parts look like one box.
		var titlebar := AppTheme.box(Color(color, 0.28), 8, 14, 6)
		var panel := AppTheme.box(Color(color, 0.28), 8, 0, 0)
		for style: StyleBoxFlat in [titlebar, panel]:
			style.border_color = Color.WHITE if suffix != "" else Color(color.lightened(0.2), 0.7)
			style.set_border_width_all(2 if suffix != "" else 1)
		titlebar.border_width_bottom = 0
		titlebar.corner_radius_bottom_left = 0
		titlebar.corner_radius_bottom_right = 0
		panel.border_width_top = 0
		panel.corner_radius_top_left = 0
		panel.corner_radius_top_right = 0
		add_theme_stylebox_override("titlebar" + suffix, titlebar)
		add_theme_stylebox_override("panel" + suffix, panel)
