class_name BottomPanel
extends VBoxContainer
## Tabs under the graph, the scene and the events. A click on a tab opens it, another one leaves only the line of tabs. Knows
## nothing about what is in the tabs.

## The user has opened or closed a tab or changed the height, see `state`.
signal state_changed

const LINE_HEIGHT := 34
const HEIGHT := 330.0
const MIN_HEIGHT := 180.0
## For everything else in the column: the toolbar, the view and the hints.
const OTHERS := 260.0
const EDGE := 6

var arrow := Button.new()
var buttons: Dictionary = {}  # title -> Button
var edge := Control.new()

var _line := HBoxContainer.new()
var _space := Control.new()
var _content := MarginContainer.new()
var _tabs: Dictionary = {}  # title -> Control
var _last := ""  # the tab that was open last
var _unavailable: Array[String] = []
var _is_open := false
var _height := HEIGHT  # as the user wants it, a low window may show less
var _is_dragging := false
var _down := AppTheme.icon(12, 8, '<path d="M2 2l4 4 4-4" fill="none" stroke="#b9b9be" stroke-width="1.5"/>')
var _up := AppTheme.icon(12, 8, '<path d="M2 6l4-4 4 4" fill="none" stroke="#b9b9be" stroke-width="1.5"/>')


func _init() -> void:
	add_theme_constant_override("separation", 0)
	edge.custom_minimum_size.y = EDGE
	edge.mouse_default_cursor_shape = Control.CURSOR_VSIZE
	edge.gui_input.connect(_on_edge_input)
	add_child(edge)
	var back := PanelContainer.new()
	back.add_theme_stylebox_override("panel", AppTheme.box(AppTheme.WINDOW, 0, 0, 0))
	back.add_child(_line)
	add_child(back)
	_line.custom_minimum_size.y = LINE_HEIGHT
	_line.add_theme_constant_override("separation", 0)
	_space.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_space.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_line.add_child(_space)
	arrow.custom_minimum_size.x = 40
	arrow.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	arrow.theme_type_variation = "TextButton"
	arrow.pressed.connect(_on_arrow)
	_line.add_child(arrow)
	add_child(_content)
	_show()


func _notification(what: int) -> void:
	if what == NOTIFICATION_PARENTED:
		var parent := get_parent() as Control
		if parent != null:
			parent.resized.connect(_fit)
	elif what == NOTIFICATION_UNPARENTED or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		_is_dragging = false


func add_tab(title: String, content: Control) -> void:
	var button := Button.new()
	button.text = title
	button.toggle_mode = true
	button.add_theme_font_override("font", AppTheme.font(600))
	for state: String in ["normal", "hover", "pressed", "hover_pressed"]:
		var is_current := "pressed" in state
		var style := AppTheme.box(AppTheme.PANEL if is_current else AppTheme.WINDOW, 0, 16, 4)
		if state == "hover":
			style.bg_color = AppTheme.PANEL_DARK
		style.border_width_top = 2
		style.border_color = AppTheme.LIGHT if is_current else Color.TRANSPARENT
		button.add_theme_stylebox_override(state, style)
	button.add_theme_color_override("font_color", AppTheme.TEXT_DIM)
	button.pressed.connect(
		func() -> void:
			if is_open(title):
				collapse()
			else:
				open(title)
			state_changed.emit()
	)
	buttons[title] = button
	_line.add_child(button)
	_line.move_child(button, _space.get_index())
	_tabs[title] = content
	_content.add_child(content)
	_show()


func is_open(title: String) -> bool:
	return _is_open and _last == title and title not in _unavailable


## Hides a tab that has nothing to do with what is above. When it comes back, it is as it was.
func set_available(title: String, is_available: bool) -> void:
	_unavailable.erase(title)
	if not is_available:
		_unavailable.append(title)
	_show()


## A number next to the title, for what is new there. Nothing for 0.
func show_count(title: String, count: int) -> void:
	var button: Button = buttons[title]
	button.text = title if count == 0 else "%s (%s)" % [title, "99+" if count > 99 else str(count)]
	button.add_theme_color_override("font_color", AppTheme.TEXT_DIM if count == 0 else AppTheme.ERROR_LINE)


func open(title: String) -> void:
	_last = title
	_is_open = true
	_show()


func collapse() -> void:
	_is_open = false
	_show()


## For the settings of the application.
func state() -> Dictionary:
	return {"tab": _last, "is_open": _is_open, "height": _height}


## `saved` may be empty or have mistakes: it comes from a file.
func restore(saved: Dictionary) -> void:
	var tab: Variant = saved.get("tab")
	_last = tab if tab is String and _tabs.has(tab) else ""
	_is_open = _last != "" and is_same(saved.get("is_open"), true)
	var height: Variant = saved.get("height")
	_height = maxf(height, MIN_HEIGHT) if ParamSpec.is_number(height) else HEIGHT
	_show()


func _on_arrow() -> void:
	var titles := _tabs.keys().filter(func(title: String) -> bool: return title not in _unavailable)
	if is_open(_last):
		collapse()
	elif not titles.is_empty():
		open(_last if _last in titles else titles[0])
	state_changed.emit()


func _show() -> void:
	for title: String in _tabs:
		(_tabs[title] as Control).visible = is_open(title)
		(buttons[title] as Button).set_pressed_no_signal(is_open(title))
		(buttons[title] as Button).visible = title not in _unavailable
	var is_shown := is_open(_last)
	_content.visible = is_shown
	edge.mouse_filter = Control.MOUSE_FILTER_STOP if is_shown else Control.MOUSE_FILTER_IGNORE
	edge.visible = is_shown
	arrow.icon = _down if is_shown else _up
	arrow.tooltip_text = "Collapse panel" if is_shown else "Expand panel"
	_fit()


## What is shown of the wanted height in the column that there is.
func _fit() -> void:
	var parent := get_parent() as Control
	var most := parent.size.y - OTHERS if parent != null and parent.size.y > 0.0 else HEIGHT
	_content.custom_minimum_size.y = clampf(_height, MIN_HEIGHT, maxf(most, MIN_HEIGHT))


func _on_edge_input(event: InputEvent) -> void:
	var button := event as InputEventMouseButton
	if button != null and button.button_index == MOUSE_BUTTON_LEFT:
		if _is_dragging and not button.pressed:
			state_changed.emit()
		_is_dragging = button.pressed
		if button.pressed:
			_height = _content.custom_minimum_size.y  # what the user sees
	elif event is InputEventMouseMotion and _is_dragging:
		# The edge moves with the panel, so the mouse is always counted from it.
		_height = _content.custom_minimum_size.y - (event as InputEventMouseMotion).position.y + EDGE / 2.0
		_fit()
		_height = _content.custom_minimum_size.y
