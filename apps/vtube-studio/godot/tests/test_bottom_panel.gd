extends TestCase
## The line of tabs under the scene.

var column := VBoxContainer.new()
var panel: BottomPanel
var saved := 0


func open(height := 664.0) -> void:
	column.theme = AppTheme.get_theme()
	tree.root.add_child(column)
	column.size = Vector2(620, height)
	panel = make()
	column.add_child(panel)
	await frames()


func make() -> BottomPanel:
	var result := BottomPanel.new()
	result.add_tab("One", Label.new())
	result.add_tab("Two", Label.new())
	result.state_changed.connect(func() -> void: saved += 1)
	return result


func click(title: String) -> void:
	panel.buttons[title].pressed.emit()
	await frames()


func test_tabs_and_arrow() -> void:
	await open()
	check(not panel.is_open("One") and panel.size.y <= BottomPanel.LINE_HEIGHT, "closed at first: %s" % panel.size)
	check_eq(panel.arrow.tooltip_text, "Expand panel", "the arrow")
	panel.arrow.pressed.emit()
	check(panel.is_open("One"), "the arrow opens the first tab")
	await click("Two")
	check(panel.is_open("Two") and not panel._tabs["One"].visible, "another tab")
	check(panel.buttons["Two"].button_pressed and not panel.buttons["One"].button_pressed, "the buttons")
	await click("Two")
	check(not panel.is_open("Two") and not panel._content.visible, "closed")
	panel.arrow.pressed.emit()
	check(panel.is_open("Two"), "the arrow opens the last tab")
	check_eq(panel.arrow.tooltip_text, "Collapse panel", "the arrow")
	check_eq(saved, 4, "every change is told")
	column.free()


func test_height_and_state() -> void:
	await open()
	await click("Two")
	check_eq(panel._content.size.y, BottomPanel.HEIGHT, "the height")
	for step: Array in [[true, 0.0], [false, 0.0]]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = step[0]
		if not step[0]:
			var motion := InputEventMouseMotion.new()
			motion.position.y = 53.0
			panel.edge.gui_input.emit(motion)
		panel.edge.gui_input.emit(event)
	await frames()
	check_eq(panel._content.size.y, 280.0, "after a drag")
	var state: Dictionary = JSON.parse_string(JSON.stringify(panel.state()))
	var next := make()
	next.restore(state)
	check(next.is_open("Two") and next.state() == panel.state(), "after a restart: %s" % next.state())
	next.restore({"tab": "Log", "is_open": true, "height": 250.0})
	check(not next.state()["is_open"], "an unknown tab")
	next._on_arrow()
	check(next.is_open("One"), "the first one opens")
	next.restore({"tab": 5, "height": "x"})
	check_eq(next.state(), {"tab": "", "is_open": false, "height": BottomPanel.HEIGHT}, "mistakes")
	next.free()
	# A low window takes the place of the panel, but does not change the wish of the user.
	panel.restore({"tab": "One", "is_open": true, "height": 500.0})
	column.size.y = 500
	await frames()
	check_eq(panel._content.size.y, 240.0, "a low window")
	check_eq(panel.state()["height"], 500.0, "the wanted height")
	column.free()
