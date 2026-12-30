extends TestCase
## The graph editor with real mouse and keyboard events.

const Files := preload("res://tests/test_project_files.gd")

var model := ProjectModel.new()
var view: GraphView
var screen := SubViewport.new()


func link(from: String, to: String) -> Dictionary:
	return {"from": Array(from.split(".")), "to": Array(to.split("."))}


## Two nodes get the picture of the scene.
func open_with_preview() -> void:
	await open(
		[{"id": "preview", "type": "VideoPreview", "position": [1180, 200]}],
		[link("scene.video", "preview.video")]
	)


func open(extra_nodes: Array = [], extra_links: Array = [], path := "C:/p/a.vtube") -> void:
	var text := FileAccess.get_file_as_string("res://templates/new-year.vtube")
	var data: Dictionary = JSON.parse_string(text)
	data["nodes"].append_array(extra_nodes)
	data["links"].append_array(extra_links)
	check_eq(model.load_text(JSON.stringify(data), path), PackedStringArray(), "open")
	view = GraphView.new()
	view.theme = AppTheme.get_theme()
	view.size = Vector2(1280, 720)
	# In a viewport of its own the real mouse does not interfere. Losing the focus, for example
	# to another program that starts, would break a drag.
	tree.root.unfocusable = true
	screen.size = Vector2i(view.size)
	screen.gui_embed_subwindows = true
	screen.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	tree.root.add_child(screen)
	screen.add_child(view)
	view.edit(model)
	view.grab_focus()
	await frames()


func close() -> void:
	screen.free()
	model.free()


func key(code: Key, shift := false, control := false) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.physical_keycode = code
		event.shift_pressed = shift
		event.ctrl_pressed = control
		event.pressed = pressed
		if code < 128 and not control:
			event.unicode = String.chr(code).to_lower().unicode_at(0)
		screen.push_input(event)
	await frames()


func mouse(at: Vector2, pressed: bool, alt := false) -> void:
	var event := InputEventMouseButton.new()
	event.alt_pressed = alt
	event.button_index = MOUSE_BUTTON_LEFT
	event.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
	event.position = at
	event.global_position = at
	event.pressed = pressed
	screen.push_input(event)
	await frames()


func move(from: Vector2, to: Vector2, alt := false) -> void:
	for i in range(1, 9):
		var event := InputEventMouseMotion.new()
		event.alt_pressed = alt
		event.button_mask = MOUSE_BUTTON_MASK_LEFT
		event.position = from.lerp(to, i / 8.0)
		event.global_position = event.position
		event.relative = (to - from) / 8.0
		screen.push_input(event)
		await tree.process_frame


func drag(from: Vector2, to: Vector2) -> void:
	await mouse(from, true)
	await move(from, to)
	await mouse(to, false)


func right(at: Vector2, pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_RIGHT
	event.button_mask = MOUSE_BUTTON_MASK_RIGHT if pressed else 0
	event.position = at
	event.global_position = at
	event.ctrl_pressed = true
	event.pressed = pressed
	screen.push_input(event)
	await frames()


## Draws the knife of Blender, Ctrl and the right button, from one point to another.
func knife(from: Vector2, to: Vector2, cancel := false) -> void:
	await right(from, true)
	for i in range(1, 9):
		var event := InputEventMouseMotion.new()
		event.button_mask = MOUSE_BUTTON_MASK_RIGHT
		event.ctrl_pressed = true
		event.position = from.lerp(to, i / 8.0)
		event.global_position = event.position
		event.relative = (to - from) / 8.0
		screen.push_input(event)
		await tree.process_frame
	if cancel:
		await key(KEY_ESCAPE)
	await right(to, false)


func output_at(id: String, port: String) -> Vector2:
	var node: NodeView = view.views[id]
	var at := node.get_output_port_position(node.outputs.find(port))
	return node.get_global_transform() * at


func input_at(id: String, port: String) -> Vector2:
	var node: NodeView = view.views[id]
	return node.get_global_transform() * node.get_input_port_position(node.inputs.find(port))


## The middle of the line of the link on the canvas.
func line_middle(wanted: Dictionary) -> Vector2:
	for item: Dictionary in view._link_lines():
		if item["link"] == wanted:
			var line: PackedVector2Array = item["line"]
			return view.get_global_transform() * line[line.size() / 2]
	check(false, "the canvas has no line for %s" % [wanted])
	return Vector2.ZERO


## Where to grab the node to drag it.
func title_of(id: String) -> Vector2:
	return view.views[id].get_titlebar_hbox().get_global_rect().position + Vector2(20, 8)


func test_template_is_shown() -> void:
	await open()
	check_eq(view.views.size(), 5, "nodes")
	check_eq(view.get_connection_list().size(), 6, "links")
	check_eq(view.views["scene"].position_offset, Vector2(700, 0), "position")
	var canvas := view.get_global_rect()
	for id: String in view.views:
		check(canvas.encloses(view.views[id].get_global_rect()), "%s is visible" % id)
		for other: String in view.views:
			var overlap: bool = view.views[id].get_global_rect().intersects(
				view.views[other].get_global_rect()
			)
			check(id == other or not overlap, "%s covers %s" % [id, other])
	var blur: NodeView = view.views["blur"]
	check(
		blur.get_input_port_color(0) != blur.get_input_port_color(1), "video and mask differ in colour"
	)
	close()


func test_every_node_gets_controls() -> void:
	await open()
	for type: String in NodeRegistry.TYPES:
		var id := model.add_node(type, Vector2.ZERO)
		if id == "":
			id = model.project.find_type(type).id if model.project != null else ""
			for other in model.node_ids():
				if model.node_type(other) == type:
					id = other
		var node: NodeView = view.views[id]
		check_eq(node.params.keys(), NodeRegistry.TYPES[type]["params"].keys(), type)
		check_eq(Array(node.inputs), NodeRegistry.TYPES[type]["inputs"].keys(), type)
		for control: ParamControl in node.params.values():
			check(control.get_child(-1) is not Label, "%s has a control" % type)
	close()


func test_controls_show_exact_values() -> void:
	var specs: Dictionary = SceneRegistry.fields("model")
	var seen: Array = []
	var control := ParamControl.new()
	control.setup("scale", specs["scale"], 1.0)
	check_eq((control.get_child(1) as SpinBox).value, 1.0, "scale")
	control.free()
	control = ParamControl.new()
	tree.root.add_child(control)
	control.setup("position", specs["position"], [1.0, 2.0, 3.25])
	control.value_edited.connect(func(value: Variant) -> void: seen.append(value))
	(control.get_child(1) as SpinBox).value = 5.0
	check_eq(seen, [[5.0, 2.0, 3.25]], "only one component changes")
	control.free()
	screen.free()
	model.free()


func test_connecting_with_the_mouse() -> void:
	await open_with_preview()
	model.move_nodes({"preview": Vector2(460, 400)})
	await frames()
	var before := model.links()
	await drag(output_at("mask", "mask"), input_at("preview", "video"))
	check_eq(model.links(), before, "mask does not fit video")

	await drag(output_at("camera", "video"), input_at("preview", "video"))
	check(link("camera.video", "preview.video") in model.links(), "a new link")
	check(link("scene.video", "preview.video") not in model.links(), "replaces the old one")
	check(link("camera.video", "blur.video") in model.links(), "other links of the output stay")
	check_eq(view.get_connection_list().size(), 7, "the canvas shows the same")
	model.undo()
	await frames()
	check(link("scene.video", "preview.video") in model.links(), "undone in one step")

	# Pull the link out of the input and drop it on the empty canvas.
	await drag(input_at("preview", "video"), input_at("preview", "video") + Vector2(-60, 90))
	check(link("scene.video", "preview.video") not in model.links(), "disconnected")
	check("not connected" in view.views["preview"].error_text(), "the error is on the node")
	check_eq(view.views["blur"].error_text(), "", "and only there")
	model.undo()
	await frames()
	check_eq(view.views["preview"].error_text(), "", "no error after undo")
	close()


func test_cutting_links_with_the_knife() -> void:
	await open_with_preview()
	var before := model.to_text()
	var at := input_at("preview", "video") - Vector2(30, 0)
	await knife(at - Vector2(0, 30), at + Vector2(0, 30), true)
	check_eq(model.to_text(), before, "Escape cancels the cut")

	await knife(at - Vector2(0, 30), at + Vector2(0, 30))
	check(link("scene.video", "preview.video") not in model.links(), "the crossed link is cut")
	check(link("scene.video", "output.video") in model.links(), "the other one stays")
	check_eq(view.get_connection_list().size(), 6, "the canvas shows the same")
	check(not view.menu.visible, "the knife does not open the menu")
	await key(KEY_Z, false, true)
	check_eq(model.to_text(), before, "one undo")

	# One cut across both links of the mask.
	# Right of the output, where both links still leave it side by side.
	var mask := output_at("mask", "mask") + Vector2(8, 0)
	await knife(mask - Vector2(0, 40), mask + Vector2(0, 40))
	check(link("mask.mask", "blur.mask") not in model.links(), "the mask of the blur")
	check(link("mask.mask", "scene.mask") not in model.links(), "the mask of the scene")
	check(link("camera.video", "blur.video") in model.links(), "the video stays")
	await key(KEY_Z, false, true)
	check_eq(model.to_text(), before, "both come back in one step")
	close()


func test_dissolve_and_detach_keys() -> void:
	await open_with_preview()
	var before := model.to_text()
	view.select_only(["blur"])
	await key(KEY_X, false, true)
	check(model.node("blur").is_empty(), "Ctrl+X removes the node")
	check(link("camera.video", "scene.video") in model.links(), "and links around it")
	check_eq(view.get_connection_list().size(), 5, "the canvas shows the same")
	await key(KEY_Z, false, true)
	check_eq(model.to_text(), before, "one undo")

	view.select_only(["scene"])
	var event := InputEventKey.new()
	event.keycode = KEY_D
	event.physical_keycode = KEY_D
	event.alt_pressed = true
	event.pressed = true
	screen.push_input(event)
	await frames()
	check(not model.node("scene").is_empty(), "Alt+D keeps the node")
	check(link("blur.video", "preview.video") in model.links(), "the preview gets the blur")
	check(link("blur.video", "output.video") in model.links(), "so does the camera output")
	check(
		model.links().all(func(l: Dictionary) -> bool: return "scene" not in [l["from"][0], l["to"][0]]),
		"the node has no links"
	)
	close()


func test_dropping_a_node_on_a_link() -> void:
	await open([{"id": "grade", "type": "ColorCorrection", "position": [700, 420]}])
	var before := model.to_text()
	var into := link("scene.video", "output.video")
	var mask_position := model.node_position("mask")
	var from := title_of("grade")
	var to := line_middle(into)
	await mouse(from, true)
	await move(from, to)
	await frames()
	check_eq(view.insert_link, into, "the link under the node is highlighted")
	await mouse(to, false)
	check(into not in model.links(), "the link is replaced: %s" % [model.links()])
	check(link("scene.video", "grade.video") in model.links(), "the scene goes into the node")
	check(link("grade.video", "output.video") in model.links(), "the node goes into the output")
	check(link("mask.mask", "scene.mask") in model.links(), "the other links stay")
	check_eq(view.get_connection_list().size(), 7, "the canvas shows the same")
	check_eq(view.insert_link, {}, "no highlight after the drop")
	var grade: NodeView = view.views["grade"]
	check(
		model.node_position("output").x >= grade.position_offset.x + grade.size.x,
		"the output moves out of the way: %s" % model.node_position("output")
	)
	check_eq(model.node_position("mask"), mask_position, "nodes that are not after it stay")
	await key(KEY_Z, false, true)
	check_eq(model.to_text(), before, "the move and the links are one undo")
	await frames()

	# Alt keeps the node out of the link, as in Blender.
	from = title_of("grade")
	await mouse(from, true, true)
	await move(from, to, true)
	await frames()
	check_eq(view.insert_link, {}, "nothing is highlighted with Alt")
	await mouse(to, false, true)
	check(into in model.links(), "Alt: the link stays")
	check(model.node_position("grade").y < 420, "but the node moves")
	model.undo()
	await frames()

	# A node that has links only moves, like in Blender.
	var links := model.links()
	from = title_of("blur")
	await drag(from, to)
	check_eq(model.links(), links, "a node with links does not go in")
	close()


func test_moving_a_node_is_one_step() -> void:
	await open()
	var before := model.to_text()
	var title: Control = view.views["scene"].get_titlebar_hbox()
	var from := title.get_global_rect().position + Vector2(20, 8)
	await drag(from, from + Vector2(60, 90))
	check(model.node_position("scene").y > 50, "moved to %s" % model.node_position("scene"))
	await key(KEY_Z, false, true)
	check_eq(model.to_text(), before, "one undo")
	check_eq(view.views["scene"].position_offset, Vector2(700, 0), "on the canvas too")
	close()


func test_drag_ends_when_the_window_loses_focus() -> void:
	await open()
	var from: Vector2 = view.views["scene"].get_titlebar_hbox().get_global_rect().position + Vector2(20, 8)
	await mouse(from, true)
	await move(from, from + Vector2(60, 90))
	view.notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_OUT)
	await frames()
	var moved := model.node_position("scene")
	check(moved.y > 50, "the model knows the new position: %s" % moved)
	check_eq(view.views["scene"].position_offset, moved, "the same on the canvas")
	model.set_param("blur", "radius", 3)
	model.undo()
	check_eq(model.node_position("scene"), moved, "later edits are steps of their own")
	close()


func test_slider_drag_is_one_step() -> void:
	await open()
	var seen: Array = []
	model.params_changed.connect(
		func(_ids: PackedStringArray) -> void: seen.append(model.param("blur", "radius"))
	)
	var control: ParamControl = view.views["blur"].params["radius"]
	var slider: NumberField = control.get_child(0)
	var area := slider.get_global_rect()
	var from := Vector2(area.position.x + area.size.x * 12 / 64, area.get_center().y)
	await drag(from, from + Vector2(40, 0))
	check(seen.size() > 2, "the picture follows the slider: %s" % [seen])
	check(model.param("blur", "radius") > 20, "radius %s" % model.param("blur", "radius"))
	check_eq(slider.number.text.to_float(), model.param("blur", "radius"), "number")
	view.grab_focus()
	await key(KEY_Z, false, true)
	check_eq(model.param("blur", "radius"), 12.0, "one undo")
	check_eq(slider.value, 12.0, "the slider is back")
	check(not model.can_undo(), "nothing more")
	await key(KEY_Z, true, true)
	check(model.param("blur", "radius") > 20, "redo")
	close()


func test_typing_a_number() -> void:
	await open()
	var slider: NumberField = view.views["blur"].params["radius"].get_child(0)
	check_eq(slider.number.text, "12.0", "the number is shown")
	var at := slider.number.get_global_rect().get_center()
	await mouse(at, true)
	await mouse(at, false)
	check(slider.number.is_editing(), "a click on the number starts typing")
	check_eq(model.param("blur", "radius"), 12.0, "and does not move the slider")
	for letter: Key in [KEY_2, KEY_0]:
		await key(letter)
	await key(KEY_ENTER)
	check_eq(model.param("blur", "radius"), 20.0, "typed")
	slider.number.text = "abc"
	slider.number.text_submitted.emit("abc")
	check_eq(slider.number.text, "20.0", "not a number")
	slider.number.text = "999"
	slider.number.text_submitted.emit("999")
	check_eq(model.param("blur", "radius"), 64.0, "the range is kept")
	close()


func test_long_error_is_short_on_the_node() -> void:
	await open()
	view.set_runtime_error("output", "OBS is not available. To set it up:\n  1. Install OBS")
	var node: NodeView = view.views["output"]
	check("1. Install OBS" in node.error_text(), "the full text is kept")
	check_eq(node.get("_error").text, "OBS is not available. See the steps on the right.", "short")
	close()


func test_menu_finds_blur() -> void:
	await open()
	var search := func(text: String) -> PackedStringArray: return NodeRegistry.search(text)
	check_eq(Array(search.call("blur")), ["BackgroundBlur"], "search")
	await move(Vector2(400, 400), Vector2(500, 400))
	await key(KEY_A, true)
	check(view.menu.visible, "Shift+A opens the menu")
	for type: String in ["CameraSource", "Output"]:
		check(type not in view.menu.available_types(), "a second %s is not offered" % type)
	for type: String in ["PersonMask", "MaskInvert", "VideoPreview", "Blend"]:
		check(type in view.menu.available_types(), "%s is offered without a search" % type)
	for letter: Key in [KEY_B, KEY_L, KEY_U, KEY_R]:
		await key(letter)
	check_eq(Array(view.menu.available_types()), ["BackgroundBlur"], "typed text")
	await key(KEY_ENTER)
	check(not view.menu.visible, "closed")
	check_eq(model.node_type("background_blur"), "BackgroundBlur", "added")
	check_eq(model.node("background_blur").has("params"), false, "with default parameters")
	var at := view.views["background_blur"].position_offset as Vector2
	check(at.distance_to(view.to_graph(Vector2(500, 400))) < 2, "under the cursor: %s" % at)
	check_eq(Array(view.selected_ids()), ["background_blur"], "selected")
	close()


func test_menu_tabs() -> void:
	await open()
	await key(KEY_A, true)
	var menu := view.menu
	var list: ItemList = menu.get("_list")
	var tabs: Dictionary = menu.get("_tabs")
	var all := menu.available_types()
	check(list.get_v_scroll_bar().max_value > list.size.y, "the whole list is scrolled")
	check(menu.size.y < view.size.y, "the menu fits: %s" % menu.size)
	var height := menu.size.y
	var in_tabs: PackedStringArray = []
	for category: String in tabs:
		if category == AddNodeMenu.ALL:
			continue
		await click_tab(tabs[category])
		check(tabs[category].button_pressed, "%s is the current tab" % category)
		check_eq(menu.size.y, height, "the same height")
		for type in menu.available_types():
			check_eq(NodeRegistry.TYPES[type]["category"], category, type)
			in_tabs.append(type)
	check_eq(Array(in_tabs), Array(all), "every node has a tab")
	await click_tab(tabs["Masks"])
	for letter: Key in [KEY_B, KEY_L, KEY_U, KEY_R]:
		await key(letter)
	check_eq(Array(menu.available_types()), ["BackgroundBlur"], "the search looks in all tabs")
	check(tabs["Sound"].disabled and not tabs["Effects"].disabled, "tabs without results are off")
	await key(KEY_TAB)
	check(tabs["Effects"].button_pressed, "Tab goes to the next one with results")
	await key(KEY_TAB, true)
	check(tabs[AddNodeMenu.ALL].button_pressed, "Shift+Tab goes back")
	await key(KEY_ESCAPE)
	await key(KEY_A, true)
	for i in all.size() - 1:
		await key(KEY_DOWN)
	check(list.get_v_scroll_bar().value > 0, "the keyboard scrolls the list")
	await key(KEY_ENTER)
	check(
		Array(model.node_ids()).any(func(id: String) -> bool: return model.node_type(id) == all[-1]),
		"the last one is added"
	)
	close()


func click_tab(button: Button) -> void:
	var at := Vector2(view.menu.position) + button.get_global_rect().get_center()
	await mouse(at, true)
	await mouse(at, false)


func test_keys() -> void:
	await open()
	view.select_only(["blur", "output"])
	await key(KEY_M)
	check(model.is_muted("blur") and not model.is_muted("output"), "M mutes, but not the output")
	check(view.views["blur"].modulate.a < 1.0, "it is visible")
	await key(KEY_M)
	check(not model.is_muted("blur"), "M again")
	view.select_only(["scene"])
	await key(KEY_D, true)
	check_eq(Array(view.selected_ids()), ["scene_2"], "Shift+D")
	await key(KEY_X)
	check(model.node("scene_2").is_empty() and not view.views.has("scene_2"), "X")
	view.select_only(["scene"])
	await key(KEY_DELETE)
	check(model.node("scene").is_empty(), "Delete")
	check_eq(view.get_connection_list().size(), 3, "its links are gone")
	await key(KEY_Z, false, true)
	check_eq(view.get_connection_list().size(), 6, "undo brings them back")
	close()


func test_typing_does_not_edit_the_graph() -> void:
	await open()
	view.select_only(["blur"])
	var before := model.to_text()
	var field: LineEdit = (view.views["blur"].params["radius"].get_child(0) as NumberField).number
	for is_editing: bool in [true, false]:
		field.grab_focus()
		if is_editing:
			field.edit()
		else:
			field.unedit()
		for code: Key in [KEY_M, KEY_X, KEY_DELETE]:
			await key(code)
		await key(KEY_A, true)
		await key(KEY_D, true)
		check_eq(model.to_text(), before, "typing, editing=%s" % is_editing)
		check(not view.menu.visible, "no menu")
	# A field outside of the graph.
	var other := LineEdit.new()
	screen.add_child(other)
	other.grab_focus()
	await key(KEY_X)
	check_eq(model.to_text(), before, "another field")
	other.free()
	close()


func test_unknown_node_is_shown_with_its_links() -> void:
	await open([{"id": "fog", "type": "Fog"}], [link("camera.video", "fog.input")])
	var node: NodeView = view.views["fog"]
	check_eq(node.title, "Fog", "title")
	check("unknown type" in node.error_text(), "error")
	check_eq(view.get_connection_list().size(), 7, "its link")
	view.set_runtime_error("camera", "Camera is busy")
	check_eq(view.views["camera"].error_text(), "Camera is busy", "errors of devices")
	view.set_runtime_error("camera", "")
	check_eq(view.views["camera"].error_text(), "", "cleared")
	close()


func test_camera_list() -> void:
	await open()
	var control: ParamControl = view.views["camera"].params["device"]
	var list: OptionButton = control.get_child(1)
	check_eq(list.text, "Camera 0", "before the tracker answers")
	view.set_cameras(
		[{"index": 0.0, "name": "Front"}, {"index": 1.0, "name": "Cam"}, {"index": 2.0, "name": "Cam"}]
	)
	check_eq(list.item_count, 3, "cameras")
	check_eq(list.text, "Front", "the current one")
	list.item_selected.emit(2)
	check_eq(model.param("camera", "device"), 2.0, "equal names need the index")
	list.item_selected.emit(0)
	check_eq(model.param("camera", "device"), "Front", "a unique name")
	view.set_cameras([{"index": 1.0, "name": "Cam"}])
	check_eq(list.text, "Front (not found)", "unplugged")
	close()


func test_choosing_and_opening_a_scene() -> void:
	await open()
	var second := model.scenes.add_scene()
	model.scenes.set_value(second, "name", "Close")
	var node: NodeView = view.views["scene"]
	var list: OptionButton = node.params["scene"].get_child(1)
	check_eq(list.text, "New Year", "the current scene")
	check_eq(list.item_count, 2, "all scenes: %d" % list.item_count)
	var opened: Array = []
	view.scene_requested.connect(func(id: String) -> void: opened.append(id))
	node.edit_button.pressed.emit()
	list.item_selected.emit(1)
	check_eq(model.param("scene", "scene"), second, "chosen")
	node.edit_button.pressed.emit()
	check_eq(opened, ["main", second], "Edit opens the scene of the node")

	# The list has the cameras of the scene that the node shows now.
	var cameras: OptionButton = node.params["camera"].get_child(1)
	check_eq(cameras.item_count, 2, "the active camera and the only one")
	check_eq(cameras.text, "Active camera", "by default")
	model.scenes.add_object(second, "camera", {"name": "Side"}, "side")
	check_eq(cameras.item_count, 3, "one more")
	cameras.item_selected.emit(2)
	check_eq(model.param("scene", "camera"), "side", "chosen")
	check_eq(cameras.text, "Side", "by its name")
	list.item_selected.emit(0)
	check_eq(cameras.text, "Active camera", "another scene does not have it")
	close()


func test_files_of_the_project_are_relative() -> void:
	await open()
	check_eq(model.to_project_path("C:/p/assets/a.glb"), "assets/a.glb", "inside")
	check_eq(model.to_project_path("C:/q/a.glb"), "C:/q/a.glb", "outside")
	check_eq(model.to_project_path("builtin:a.glb"), "builtin:a.glb", "built-in")
	close()


## A project in a temporary folder with an Image and a LUT node. Returns the folder.
func open_with_files() -> String:
	_folders += 1
	var base := OS.get_cache_dir().path_join("vtube-editor-%d-%d" % [OS.get_process_id(), _folders])
	DirAccess.make_dir_recursive_absolute(base.path_join("p"))
	DirAccess.make_dir_recursive_absolute(base.path_join("outside"))
	await open(
		[
			{"id": "picture", "type": "ImageSource", "position": [0, 500]},
			{"id": "look", "type": "ApplyLut", "position": [300, 500]},
		],
		[link("picture.video", "look.video")], base.path_join("p/a.vtube")
	)
	return base


static var _folders := 0


func save_image(path: String, color := Color.RED) -> String:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var image := Image.create_empty(8, 8, false, Image.FORMAT_RGBA8)
	image.fill(color)
	image.save_png(path)
	return path


## The texts of a list after the user has opened it.
func texts_of(control: ParamControl) -> Array:
	var list: OptionButton = control.get_child(1)
	list.get_popup().about_to_popup.emit()
	return range(list.item_count).map(func(i: int) -> String: return list.get_item_text(i))


func imported() -> void:
	check(await until(func() -> bool: return not model.files.is_busy()), "the import ends")
	await frames()


func test_a_file_from_elsewhere_is_copied() -> void:
	var base := await open_with_files()
	var node: NodeView = view.views["picture"]
	var control: ParamControl = node.params["image"]
	control.value_edited.emit(save_image(base.path_join("outside/logo.png")))
	check_eq(model.param("picture", "image"), "", "not before it is ready")
	await imported()
	check_eq(model.param("picture", "image"), "assets/logo.png", "a relative path")
	check(FileAccess.file_exists(base.path_join("p/assets/logo.png")), "it is copied")
	check_eq((control.get_child(1) as OptionButton).text, "logo.png", "the control shows it")
	check(not node.outside_notes["image"].visible, "no warning")
	model.undo()
	check_eq(model.param("picture", "image"), "", "one step back")
	check(not model.can_undo(), "only one step")

	# The node is deleted, or the project is closed, before the file is ready.
	control.value_edited.emit(save_image(base.path_join("outside/late.png")))
	model.remove_nodes(["picture"])
	await imported()
	check(model.can_undo() and "picture" not in model.node_ids(), "only the deletion")
	model.undo()
	await frames()
	var text := JSON.stringify(model.copy_state())
	view.views["picture"].params["image"].value_edited.emit(save_image(base.path_join("outside/third.png")))
	check(model.files.is_busy(), "copying")
	model.load_text(text, base.path_join("p/b.vtube"))
	await frames(30)
	check_eq(model.param("picture", "image"), "", "the new project is as it was")
	check(not model.can_undo(), "without a change")
	check(not FileAccess.file_exists(base.path_join("p/assets/third.png")), "nothing is copied")
	close()
	AppCase._remove(base)


func test_lists_have_files_of_the_project() -> void:
	var base := await open_with_files()
	save_image(base.path_join("p/assets/logo.png"))
	for name: String in ["look.cube", "gift.glb", "hero.vrm"]:
		FileAccess.open(base.path_join("p/assets").path_join(name), FileAccess.WRITE).store_string("x")
	var image: ParamControl = view.views["picture"].params["image"]
	var lut: ParamControl = view.views["look"].params["lut"]
	var texts := texts_of(image)
	check_eq(
		texts.slice(texts.find("Project"), texts.find("Built-in")), ["Project", "logo.png"], "only images"
	)
	check_eq(texts.slice(-2), ["Import file...", "Show in folder"], "the last items")
	check_eq(
		texts_of(lut), ["Choose a .cube file", "Project", "look.cube", "", "Import file...", "Show in folder"],
		"only color tables"
	)
	save_image(base.path_join("p/assets/new.png"))
	texts = texts_of(image)
	check("new.png" in texts, "a file that was put into the folder")
	var list: OptionButton = image.get_child(1)
	check(list.is_item_disabled(list.item_count - 1), "nothing to show in a folder")
	list.item_selected.emit(texts.find("new.png"))
	await imported()
	check_eq(model.param("picture", "image"), "assets/new.png", "chosen")
	var shown: Array = []
	model.files.show_in_system = shown.append
	list.item_selected.emit(texts_of(image).size() - 1)
	check_eq(shown, [base.path_join("p/assets/new.png")], "Show in folder")
	check_eq(model.param("picture", "image"), "assets/new.png", "the value stays")
	close()
	AppCase._remove(base)


func test_warning_about_a_file_outside() -> void:
	var base := await open_with_files()
	var path := save_image(base.path_join("outside/logo.png"))
	var node: NodeView = view.views["picture"]
	var note: OutsideNote = node.outside_notes["image"]
	await frames()
	check(not note.is_visible_in_tree(), "no file, no warning")
	model.set_param("picture", "image", save_image(base.path_join("p/near.png")))
	await frames()
	check(not note.is_visible_in_tree(), "a file of the project, no warning")
	var height := node.size.y
	model.set_param("picture", "image", path)
	await frames()
	check(note.is_visible_in_tree() and note.path() == path, "the warning")
	check(node.size.y > height and node.size.x < 260, "it fits: %s" % node.size)
	check(not model.node_errors.has("picture"), "it is not an error")
	var shown: Array = []
	model.files.show_in_system = shown.append
	note.show_file.pressed.emit()
	check_eq(shown, [path], "Show in folder")
	note.copy.pressed.emit()
	await imported()
	check_eq(model.param("picture", "image"), "assets/logo.png", "copied")
	check(not note.is_visible_in_tree(), "the warning is gone")
	check_eq(node.size.y, height, "the node has its old size")
	model.undo()
	await frames()
	check_eq(model.param("picture", "image"), path, "Ctrl+Z returns the path")
	check(note.is_visible_in_tree(), "and the warning")
	close()
	AppCase._remove(base)


func test_frames_with_keys_and_mouse() -> void:
	await open()
	var unframed := model.to_text()
	view.select_only(["mask", "blur"])
	await key(KEY_J, false, true)
	check_eq(view.frames.keys(), ["frame"], "Ctrl+J")
	check_eq(Array(view.selected_frames()), ["frame"], "selected")
	var frame: FrameView = view.frames["frame"]
	for id: String in ["mask", "blur"]:
		check(frame.get_global_rect().encloses(view.views[id].get_global_rect()), "%s is inside" % id)

	# The frame moves with its nodes.
	var before := model.to_text()
	var mask := model.node_position("mask")
	var camera := model.node_position("camera")
	var size_before := frame.size
	var from := frame.get_global_rect().position + Vector2(30, 12)
	await drag(from, from + Vector2(0, 60))
	check(model.node_position("mask").y > mask.y + 30, "moved: %s" % model.node_position("mask"))
	check_eq(model.node_position("camera"), camera, "others stay")
	check(frame.size.distance_to(size_before) < 3, "the same size")
	view.grab_focus()
	await key(KEY_Z, false, true)
	check_eq(model.to_text(), before, "one undo")
	check_eq(view.views["mask"].position_offset, mask, "on the canvas too")

	# A node dropped on the frame gets into it.
	var title: Control = view.views["scene"].get_titlebar_hbox()
	from = title.get_global_rect().position + Vector2(10, 6)
	await drag(from, frame.get_global_rect().position + Vector2(40, 60))
	check("scene" in model.frame("frame")["nodes"], "dropped: %s" % [model.frames()])
	view.grab_focus()
	await key(KEY_Z, false, true)
	check_eq(model.to_text(), before, "moving and dropping is one step")

	view.select_only(["mask"])
	var event := InputEventKey.new()
	event.keycode = KEY_P
	event.alt_pressed = true
	event.pressed = true
	screen.push_input(event)
	await frames()
	check_eq(model.frame("frame")["nodes"], ["blur"], "Alt+P")
	check(frame.size.y < size_before.y, "the frame shrinks")
	view.select_only([], ["frame"])
	await key(KEY_D, true)
	check(model.node_ids().has("blur_2") and view.frames.has("frame_2"), "Shift+D")
	view.select_only([], ["frame"])
	await key(KEY_X)
	check(not view.frames.has("frame") and view.views.has("blur"), "X leaves the nodes")
	while model.can_undo():
		model.undo()
	await frames()
	check_eq(model.to_text(), unframed, "all undone")
	check(view.frames.is_empty(), "no frames")
	close()


func test_pictures_on_nodes() -> void:
	await open([{"id": "seen", "type": "MaskPreview"}], [link("mask.mask", "seen.mask")])
	var node: NodeView = view.views["seen"]
	check(node.picture != null and view.views["blur"].picture == null, "only previews have one")
	var effect := EffectNode.new()
	effect.view = ImageTexture.create_from_image(Image.create_empty(8, 8, false, Image.FORMAT_RGB8))
	view.show_pictures({"seen": effect})
	check_eq(node.picture.texture, effect.view, "the picture")
	check(node.picture.flip_h, "mirrored like the main preview")
	model.set_param("seen", "mirror", false)
	view.show_pictures({})
	check(node.picture.texture == null and not node.picture.flip_h, "a node that does not run")
	check_eq(Array(NodeRegistry.search("reverse")), ["MaskInvert"], "found by another word")
	close()


func test_color_nodes_in_the_menu() -> void:
	check_eq(Array(NodeRegistry.search("green")), ["ColorKey"], "green screen")
	check("ColorCorrection" in NodeRegistry.search("exposure"), "by a word of the parameters")
	check("ApplyLut" in NodeRegistry.search("cube"), "by the file")


func test_pick_takes_a_color_in_one_step() -> void:
	await open([{"id": "key", "type": "ColorKey"}])
	var asked: Array = []
	view.pick_requested.connect(func(id: String, key: String) -> void: asked.append([id, key]))
	var control: ParamControl = view.views["key"].params["color"]
	var pick := control.get_child(-1) as Button
	check_eq(pick.text, "Pick", "the button")
	pick.pressed.emit()
	check_eq(asked, [["key", "color"]], "the node asks for the eyedropper")
	# A picture of a red pixel field with a blue spot under the cursor.
	var image := Image.create_empty(16, 9, false, Image.FORMAT_RGBA8)
	image.fill(Color.RED)
	image.fill_rect(Rect2i(6, 2, 5, 5), Color.BLUE)
	var picture := TextureRect.new()
	picture.texture = ImageTexture.create_from_image(image)
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	picture.size = Vector2(160, 90)
	tree.root.add_child(picture)
	var eyedropper := Eyedropper.new()
	var targets: Array[TextureRect] = [picture]
	eyedropper.start(
		targets,
		func(color: Color) -> void: control.value_edited.emit("#" + color.to_html(false))
	)
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	click.global_position = Vector2(85, 45)  # pixel (8, 4)
	check(eyedropper.handle(click), "the click is used")
	check(not eyedropper.is_active(), "one click ends it")
	check_eq(model.param("key", "color"), "#0000ff", "the color of the spot")
	model.undo()
	check_eq(model.param("key", "color"), "#00b140", "one step of the history")
	model.redo()
	# Esc ends it without a change.
	eyedropper.start(targets, func(_color: Color) -> void: check(false, "no color after Esc"))
	var escape := InputEventKey.new()
	escape.keycode = KEY_ESCAPE
	escape.pressed = true
	check(eyedropper.handle(escape), "Esc is used")
	check(not eyedropper.is_active(), "Esc ends it")
	check_eq(model.param("key", "color"), "#0000ff", "unchanged")
	picture.free()
	close()


func test_sound_nodes() -> void:
	await open([
		{"id": "mic", "type": "AudioMicrophone", "position": [0, 700]},
		{"id": "voice", "type": "AudioOutput", "position": [600, 700]},
	])
	var mic: NodeView = view.views["mic"]
	var voice: NodeView = view.views["voice"]
	var blur: NodeView = view.views["blur"]
	for port in 2:
		check(mic.get_output_port_color(0) != blur.get_input_port_color(port), "its own color")
	await drag(output_at("mic", "audio"), input_at("blur", "video"))
	await drag(output_at("mic", "audio"), input_at("blur", "mask"))
	check(not model.links().any(func(it: Dictionary) -> bool: return it["from"][0] == "mic"), "refused")
	await drag(output_at("mic", "audio"), input_at("voice", "audio"))
	check(link("mic.audio", "voice.audio") in model.links(), "linked: %s" % [model.links()])
	check_eq(model.param("voice", "monitor"), false, "monitor is off")
	check_eq(voice.note_text(), "", "no warning")
	check("headphones" in voice.params["monitor"].tooltip_text, "the hint")
	voice.param_edited.emit("voice", "monitor", true)
	check_eq(voice.note_text(), NodeView.MONITOR_WARNING, "the warning")
	model.undo()
	check_eq(voice.note_text(), "", "no warning again")
	close()


func test_parameter_of_a_sound_node_follows_a_channel() -> void:
	await open([{"id": "pitch", "type": "AudioPitchShift", "position": [0, 700]}])
	var node: NodeView = view.views["pitch"]
	check_eq(node.link_fields.keys(), ["semitones"], "only numbers")
	check(view.views["blur"].link_fields.is_empty(), "not for the picture")
	var field: NodeLinkField = node.link_fields["semitones"]
	var closed := node.size.y
	field.button.button_pressed = true
	await frames()
	check(field.is_visible_in_tree() and node.size.y > closed, "unfolded")
	var list: OptionButton = field.rows[""].channel
	for i in list.item_count:
		if list.get_item_metadata(i) == "smile":
			list.item_selected.emit(i)
	await frames()
	check_eq(model.param_links("pitch").size(), 1, "linked")
	check(field.is_marked() and field.rows[""].settings.visible, "shown")
	field.rows[""].ranges[3].value = 4.0
	check_eq(model.param_links("pitch")[0]["to"], [0.0, 4.0], "another range")
	list.item_selected.emit(0)
	check_eq(model.param_links("pitch"), [], "not linked")
	field.button.button_pressed = false
	await frames()
	check_eq(node.size.y, closed, "folded")
	close()


func test_reason_of_a_refused_link() -> void:
	await open([
		{"id": "mic", "type": "AudioMicrophone", "position": [0, 700]},
		{"id": "voice", "type": "AudioOutput", "position": [600, 700]},
		{"id": "color", "type": "ColorSource", "position": [0, 1000]},
		{"id": "shape", "type": "ShapeMask", "position": [0, 1300]},
		{"id": "blend", "type": "Blend", "position": [600, 1000]},
	])
	view.fit()
	await frames()
	var links := model.links().size()
	for case: Array in [
		["mic", "audio", "blend", "video", "Sound cannot go into a video input."],
		["mic", "audio", "blend", "mask", "Sound cannot go into a mask input."],
		["color", "video", "voice", "audio", "A picture cannot go into an audio input."],
		["color", "video", "blend", "mask", "A picture cannot go into a mask input."],
		["shape", "mask", "blend", "video", "A mask cannot go into a video input."],
		["shape", "mask", "voice", "audio", "A mask cannot go into an audio input."],
	]:
		var from := output_at(case[0], case[1])
		var to := input_at(case[2], case[3])
		for path: Array in [[from, to], [to, from]]:
			view.refusal.visible = false
			await drag(path[0], path[1])
			check(view.refusal.visible, "%s is refused" % [case])
			check_eq(view._refusal_text.text, case[4], "why")
			check(
				view.get_global_rect().encloses(view.refusal.get_global_rect()), "inside of the canvas"
			)
	check_eq(model.links().size(), links, "no links")
	await drag(output_at("mic", "audio"), output_at("mic", "audio") + Vector2(60, 90))
	check(not view.refusal.visible, "the empty canvas needs no reason")
	await drag(output_at("mic", "audio"), input_at("voice", "audio"))
	check(not view.refusal.visible, "a good link")
	check_eq(model.links().size(), links + 1, "linked")
	close()


func test_links_into_a_constant_input() -> void:
	await open([
		{"id": "mic", "type": "AudioMicrophone", "position": [0, 700]},
		{"id": "robot", "type": "AudioRobot", "position": [0, 900]},
		{"id": "file", "type": "AudioFile", "position": [0, 1150]},
		{"id": "changer", "type": "AudioVoice", "position": [600, 700]},
	], [link("mic.audio", "robot.audio")])
	view.fit()
	await frames()
	var links := model.links().size()
	for id: String in ["mic", "robot"]:
		for path: Array in [
			[output_at(id, "audio"), input_at("changer", "sample")],
			[input_at("changer", "sample"), output_at(id, "audio")],
		]:
			view.refusal.visible = false
			await drag(path[0], path[1])
			check(view.refusal.visible, "%s is refused" % id)
			check("“sample” needs a “Sound file”" in view._refusal_text.text, view._refusal_text.text)
	check_eq(model.links().size(), links, "no links")
	await drag(output_at("mic", "audio"), input_at("changer", "audio"))
	check_eq(view.constant_lines(), [], "the voice flows")
	await drag(output_at("file", "audio"), input_at("changer", "sample"))
	check(not view.refusal.visible, "a file is good")
	check(link("file.audio", "changer.sample") in model.links(), "linked")
	await frames()
	check_eq(view._constant_links.lines.size(), 1, "one dashed line")
	var order := view.get_children(true)
	var place := order.find(view._constant_links)
	check(place > order.find(view.get_node("_connection_layer")), "above the links")
	check(
		view.views.values().all(func(node: NodeView) -> bool: return order.find(node) > place), "under the nodes"
	)
	close()


func test_level_meters() -> void:
	await open([
		{"id": "mic", "type": "AudioMicrophone", "position": [0, 700]},
		{"id": "voice", "type": "AudioOutput", "position": [600, 700]},
	])
	check(view.views["blur"].meter == null, "only for sound")
	var mic: LevelMeter = view.views["mic"].meter
	var voice: LevelMeter = view.views["voice"].meter
	var before: Vector2 = view.views["mic"].size
	var drawn := [0]
	mic.draw.connect(func() -> void: drawn[0] += 1)
	view.show_levels({"mic": -20.0})
	check_eq(mic.shown, -20.0, "rises at once")
	check_eq(voice.shown, LevelMeter.SILENCE, "silent")
	await frames()
	check(drawn[0] > 0, "drawn")
	drawn[0] = 0
	view.show_levels({"mic": -20.0})
	await frames()
	check_eq(drawn[0], 0, "nothing changed")
	check(not mic.is_processing(), "nothing to do")
	view.show_levels({"mic": -INF})
	mic._process(0.1)
	check(mic.shown < -20.0 and mic.shown > -30.0, "falls slowly: %s" % mic.shown)
	mic._process(5.0)
	check_eq(mic.shown, LevelMeter.SILENCE, "empty")
	view.show_levels({"mic": 0.0})
	check(mic.is_clipped, "too loud")
	view.show_levels({})
	mic._process(1.0)
	check(mic.is_clipped, "the mark stays for a while")
	mic._process(1.5)
	check(not mic.is_clipped, "and goes away")
	check_eq(view.views["mic"].size, before, "the node keeps its size")
	close()


func test_page_of_a_missing_cable() -> void:
	var panel := OutputsPanel.new()
	tree.root.add_child(panel)
	var card: NoticeCard = panel.rows[Session.VIRTUAL_MICROPHONE].card
	var opened: Array = []
	card.open_page = func(address: String) -> void: opened.append(address)
	var output := Session.Output.new()
	output.state = Session.OutputState.FAILED
	for address: String in OutputsPanel.PAGES:
		output.error = "It is not found.\n  1. Install it from %s and restart the computer." % address
		panel.show_output(Session.VIRTUAL_MICROPHONE, output)
		check(card.page_button.is_visible_in_tree(), "a button for " + address)
		check_eq(card.page_button.text, OutputsPanel.PAGES[address], "its text")
		card.page_button.pressed.emit()
		check_eq(opened[-1], address, "opened")
		# The address must be the one that the output process writes.
		var source := FileAccess.get_file_as_string(
			ProjectSettings.globalize_path("res://").path_join(
				"../python/packages/vtube-output/src/vtube_output/audio_device.py"
			)
		)
		check(address in source, "audio_device.py names " + address)
	output.error = "The audio device was disconnected."
	panel.show_output(Session.VIRTUAL_MICROPHONE, output)
	check(card.visible and card.button.visible, "the card stays")
	check(not card.page_button.visible, "nothing to install")
	panel.free()


## An `AudioGraphRunner` that only remembers.
class FakeRunner:
	extends Node
	signal recording_failed(id: String, error: String)
	var listening: Array[String] = []
	var playing := {}  # id -> position
	var recording := {}  # id -> path
	var seconds := 5.0
	var wave := PackedVector2Array()
	var error := ""
	var is_silent := false
	var loud := {}

	func knows(_id: String) -> bool:
		return true

	func play_file(id: String, on: bool) -> void:
		if on and error == "":
			playing[id] = 0.25
		else:
			playing.erase(id)

	func is_playing_file(id: String) -> bool:
		return playing.has(id)

	func file_position(id: String) -> float:
		return playing.get(id, 0.0)

	func set_listening(id: String, on: bool) -> void:
		listening.assign([id] if on else [])

	func start_recording(id: String, path: String) -> String:
		if error == "":
			recording[id] = path
		return error

	func stop_recording(id: String) -> String:
		var path: String = recording.get(id, "")
		recording.erase(id)
		if is_silent or path == "":
			return ""
		return Files.tone(path)

	func recorded_s(_id: String) -> float:
		return seconds

	func changer_latency_ms() -> float:
		return 291.0

	func noise_latency_ms() -> float:
		return 134.0

	func levels() -> Dictionary:
		return loud

	func waveform(_id: String) -> PackedVector2Array:
		return wave


var runner: FakeRunner
var sounds: SoundNodes
var folder := ""


func open_sounds() -> void:
	folder = OS.get_cache_dir().path_join("vtube-studio-sounds-%d" % OS.get_process_id())
	Files.tone(folder.path_join("project/assets/bell.wav"), 2.0)
	runner = FakeRunner.new()
	tree.root.add_child(runner)
	await open([
		{"id": "mic", "type": "AudioMicrophone", "position": [0, 700]},
		{"id": "file", "type": "AudioFile", "position": [0, 900], "params": {"file": "assets/bell.wav"}},
		{"id": "wave", "type": "AudioPreview", "position": [300, 700]},
		{"id": "wave2", "type": "AudioPreview", "position": [300, 900]},
		{"id": "take", "type": "AudioRecorder", "position": [600, 700]},
	], [
		link("mic.audio", "wave.audio"), link("wave.audio", "take.audio"), link("file.audio", "wave2.audio"),
	], folder.path_join("project/a.vtube"))
	sounds = SoundNodes.new(view, model)
	sounds.folder = func() -> String: return folder.path_join("captures")
	tree.root.add_child(sounds)
	sounds.start(runner)
	model.graph_changed.emit()
	await frames()


func close_sounds() -> void:
	sounds.free()
	runner.free()
	close()
	AppCase._remove(folder)


func panel_of(id: String) -> SoundPanel:
	return view.views[id].sound_panel


func press(button: Button) -> void:
	check(not button.disabled, "the button '%s' works" % button.text)
	button.pressed.emit()
	await frames()


var voice_process: VoiceProcess


## Answers "Try it" and remembers what it was told.
class VoiceProcess:
	extends VoiceLink
	var log: Array = []

	func to(new_state: String, more := {}) -> void:
		_set_state(new_state, {"model": "openvoice", "title": "OpenVoice V2"}.merged(more, true))

	func agree() -> void:
		log.append("agree")

	func retry() -> void:
		log.append("retry")

	func try_phrase(file: String, result: String) -> void:
		log.append([file, result])


func open_voice() -> VoicePanel:
	await open_sounds()
	voice_process = VoiceProcess.new()
	sounds.voice = voice_process
	voice_process.converted.connect(sounds._on_converted)
	sounds.temporary_folder = folder
	model.add_node("AudioVoice", Vector2(900, 700))
	await frames()
	for id: String in view.views:
		if model.node_type(id) == "AudioVoice":
			return view.views[id].voice_panel
	return null


func test_voice_changer_node() -> void:
	var panel := await open_voice()
	var show := func(state: String, more := {}) -> String:
		voice_process.to(state, more)
		await frames()
		return panel.status.text + "\n" + (panel.details.text if panel.details.visible else "")
	var text: String = await show.call("consent", {"bytes": 91_400_000})
	check("OpenVoice V2 has to be downloaded" in text and VoicePanel.UNCHANGED in text, text)
	check_eq(panel.button.text, "Download 92 MB", "the size is known before")
	check(panel.try_button.disabled, "nothing to try yet")
	await press(panel.button)
	text = await show.call("downloading", {"bytes": 91_400_000, "done": 45_700_000})
	check("45 of 92 MB" in text, text)
	check(panel.progress.visible and is_equal_approx(panel.progress.value, 0.5), "progress")
	text = await show.call("failed", {"message": "The file is damaged."})
	check("The file is damaged." in text and VoicePanel.UNCHANGED in text, text)
	await press(panel.button)
	check_eq(voice_process.log, ["agree", "retry"], "the buttons")
	text = await show.call("no_sample")
	check("“sample”" in text and "Sound file" in text, text)
	text = await show.call("learning")
	check(VoicePanel.SILENT in text and not panel.button.visible, text)
	text = await show.call("working", {"speech_s": 7.2, "is_short": true})
	check("290 ms" in text and "7 s of speech" in text and not VoicePanel.LESS_CLEAR in text, text)
	text = await show.call("working", {"model": "meanvc2", "title": "MeanVC2"})
	check("MeanVC2 works" in text and VoicePanel.LESS_CLEAR in text, text)

	check(not panel.delay_button.is_visible_in_tree(), "the picture has not to wait")
	sounds.advised_delay = func() -> float: return 130.0
	var asked: Array = []
	sounds.video_delay_requested.connect(func(delay: float) -> void: asked.append(delay))
	await frames()
	check("130 ms" in panel.delay_text.text, "the advice")
	await press(panel.delay_button)
	check_eq(asked, [130.0], "the button sets it")
	close_sounds()


## Remembers what it was told.
class NoiseProcess:
	extends DenoiseLink
	var log: Array = []

	func to(new_state: String, more := {}) -> void:
		_set_state(new_state, {"model": "dpdfnet", "title": "DPDFNet"}.merged(more, true))

	func agree() -> void:
		log.append("agree")

	func retry() -> void:
		log.append("retry")


func test_noise_removal_node() -> void:
	await open_voice()
	var noise := NoiseProcess.new()
	sounds.noise = noise
	var id := model.add_node("AudioDenoise", Vector2(900, 1100))
	await frames()
	var panel: DenoisePanel = view.views[id].process_panel
	var show := func(state: String, more := {}) -> String:
		noise.to(state, more)
		await frames()
		return panel.status.text + "\n" + (panel.details.text if panel.details.visible else "")
	var text: String = await show.call("starting")
	check("Getting ready" in text and DenoisePanel.NOT_REMOVED in text, text)
	text = await show.call("consent", {"bytes": 35_605_267})
	check("DPDFNet has to be downloaded" in text and DenoisePanel.NOT_REMOVED in text, text)
	check_eq(panel.button.text, "Download 36 MB", "with the runtime")
	await press(panel.button)
	await show.call("consent", {"bytes": 10_493_337})
	check_eq(panel.button.text, "Download 11 MB", "the runtime is here")
	text = await show.call("downloading", {"bytes": 10_000_000, "done": 5_000_000})
	check("5 of 10 MB" in text and DenoisePanel.NOT_REMOVED in text, text)
	check(panel.progress.visible and is_equal_approx(panel.progress.value, 0.5), "progress")
	check(not panel.button.visible, "nothing to press")
	text = await show.call("loading")
	check("Getting ready" in text and DenoisePanel.NOT_REMOVED in text, text)
	text = await show.call("failed", {"message": "This computer is too slow for DPDFNet."})
	check("too slow" in text and DenoisePanel.NOT_REMOVED in text, text)
	await press(panel.button)
	check_eq(noise.log, ["agree", "retry"], "the buttons")
	check_eq(voice_process.log, [], "not those of the voice changer")
	text = await show.call("working")
	check("DPDFNet works, 130 ms late" in text and not DenoisePanel.NOT_REMOVED in text, text)
	check(not panel.button.visible and not panel.progress.visible, "nothing to do")
	check_eq(await show.call("off"), SoundPanel.MUTED + "\n", "muted")
	close_sounds()


func test_trying_a_voice() -> void:
	var panel := await open_voice()
	voice_process.to("working")
	var is_on := [true]
	sounds.is_sending = func() -> bool: return is_on[0]
	await frames()
	check(panel.try_button.disabled, "not in a call")
	is_on[0] = false
	await frames()
	var before := model.to_text()
	await press(panel.try_button)
	check_eq(runner.recording.size(), 1, "records")
	check("0:05" in panel.try_button.text, panel.try_button.text)
	await press(panel.try_button)
	check_eq(runner.recording.size(), 0, "recorded")
	var paths: Array = voice_process.log[-1]
	check(FileAccess.file_exists(paths[0]), "the phrase")
	check(panel.try_button.disabled and panel.try_button.text == VoicePanel.CONVERTING, "waits")
	Files.tone(paths[1], 0.3)
	voice_process.converted.emit(paths[1], "")
	await frames()
	check(sounds._player.playing, "it is heard here")
	check_eq(panel.try_button.text, "Stop", "and can be stopped")
	for path: String in paths:
		check(not FileAccess.file_exists(path), "nothing is kept")
	check(await until(func() -> bool: return panel.try_button.text == "Try it"), "over")

	await press(panel.try_button)
	await press(panel.try_button)
	voice_process.converted.emit(voice_process.log[-1][1], "No speech was heard.")
	await frames()
	var id: String = model.node_ids()[-1]
	check("No speech was heard." in view.views[id].error_text(), "why not: " + view.views[id].error_text())
	await press(panel.try_button)
	is_on[0] = true
	await frames()
	check(runner.recording.is_empty(), "an output stops it")
	check_eq(model.to_text(), before, "nothing for the project")
	close_sounds()


func test_sound_file_node() -> void:
	await open_sounds()
	var before := model.to_text()
	var panel := panel_of("file")
	check(await until(func() -> bool: return panel.time.text == "0:00 / 0:02"), "the length: " + panel.time.text)
	await press(panel.button)
	check(runner.is_playing_file("file"), "plays")
	check_eq(panel.button.text, "Stop", "can be stopped")
	runner.playing["file"] = 0.5
	await frames()
	check_eq(panel.time.text, "0:01 / 0:02", "the position")
	await press(panel.button)
	check(not runner.is_playing_file("file"), "stopped")
	await press(panel.button)
	runner.playing.erase("file")
	await frames()
	check_eq(panel.button.text, "Play", "it came to the end")
	check_eq(model.to_text(), before, "nothing for the project")
	check(not model.can_undo(), "nothing for the history")

	runner.error = "no"
	await press(panel.button)
	check_eq(view.views["file"].error_text(), SoundNodes.CANNOT_PLAY, "the error is on the node")
	runner.error = ""
	await press(panel.button)
	check_eq(view.views["file"].error_text(), "", "and goes away")
	model.remove_nodes(["file"])
	check(not runner.is_playing_file("file"), "a deleted node stops")
	var empty := model.add_node("AudioFile", Vector2.ZERO)
	await frames()
	check_eq(panel_of(empty).button.tooltip_text, SoundPanel.NO_FILE, "no file yet")
	check(panel_of(empty).button.disabled, "nothing to play")
	var broken := FileAccess.open(folder.path_join("project/assets/broken.wav"), FileAccess.WRITE)
	broken.store_string("RIFF")
	broken.close()
	model.set_param(empty, "file", "assets/broken.wav")
	check(
		await until(func() -> bool: return SoundNodes.DAMAGED in view.views[empty].error_text()),
		"a damaged file: " + view.views[empty].error_text()
	)
	close_sounds()


func test_recording_into_a_sound_file_node() -> void:
	await open_sounds()
	var saved := []
	sounds.recorded.connect(func(path: String) -> void: saved.append(path))
	var id := model.add_node("AudioFile", Vector2(0, 1200))
	await frames()
	var panel := panel_of(id)
	check(panel.button.disabled and not panel.record.disabled, "an empty node can record")
	var count := model.node_ids().size()
	await press(panel.record)
	check_eq(panel.record.text, "Stop 0:05", "the time")
	check_eq(panel.button.tooltip_text, SoundPanel.RECORDING, "no playing meanwhile")
	await press(panel.record)
	check(await until(func() -> bool: return not model.files.is_busy()), "copied")
	await frames()
	check_eq(saved.size(), 1, "one recording")
	check_eq(model.param(id, "file"), "assets/" + saved[0].get_file(), "it is the file of the node")
	check_eq(model.node_ids().size(), count, "no other node")
	check(not panel.button.disabled, "it can be played")
	model.undo()
	check_eq(model.param(id, "file"), "", "one step of the history")

	runner.is_silent = true
	await press(panel_of("file").record)
	await press(panel_of("file").record)
	check_eq(view.views["file"].error_text(), SoundNodes.NOTHING_HEARD, "silence")
	check_eq(model.param("file", "file"), "assets/bell.wav", "the old file stays")
	runner.is_silent = false
	await press(panel_of("file").record)
	model.remove_nodes(["file"])
	await frames()
	check(runner.recording.is_empty() and saved.size() == 2, "a deleted node saves and stops")
	model.undo()
	check_eq(model.param("file", "file"), "assets/bell.wav", "and keeps its file")
	close_sounds()


func test_sound_preview_node() -> void:
	await open_sounds()
	var before := model.to_text()
	var panel := panel_of("wave")
	await press(panel.button)
	check_eq(runner.listening, ["wave"] as Array[String], "listens")
	check_eq(panel.button.text, "Stop listening", "it is seen")
	check_eq(view.views["wave"].note_text(), SoundNodes.HEADPHONES, "the microphone is before it")
	await press(panel_of("wave2").button)
	check_eq(panel.button.text, "Listen", "the runner has turned the first one off")
	check_eq(view.views["wave"].note_text(), "", "no warning")
	check_eq(view.views["wave2"].note_text(), "", "no microphone before the second one")
	check_eq(model.to_text(), before, "nothing for the project")
	var drawn := [0]
	panel.wave.draw.connect(func() -> void: drawn[0] += 1)
	runner.wave = PackedVector2Array([Vector2(-0.5, 0.5), Vector2(-1, 1)])
	await frames()
	check_eq(panel.wave.lines.size(), 4, "two lines")
	check(drawn[0] > 0, "drawn")
	runner.wave = PackedVector2Array([Vector2.ZERO, Vector2(-0.001, 0.001)])
	await frames()
	check(panel.wave.lines.is_empty(), "silence")
	drawn[0] = 0
	runner.wave.append(Vector2(0.001, 0.002))
	await frames()
	check_eq(drawn[0], 0, "silence is not drawn again")
	model.disconnect_input("wave2", "audio")
	await frames()
	check(not panel_of("wave2").button.disabled, "it can be turned off")
	await press(panel_of("wave2").button)
	check(panel_of("wave2").button.disabled, "nothing to hear")
	await press(panel.button)
	check_eq(model.load_text(model.to_text(), model.path), PackedStringArray(), "open again")
	await frames()
	check(runner.listening.is_empty(), "another project is silent")
	close_sounds()


func test_sound_recording_node() -> void:
	await open_sounds()
	var saved := []
	sounds.recorded.connect(func(path: String) -> void: saved.append(path))
	var panel := panel_of("take")
	check(not panel.take.visible, "no recording yet")
	for i in 3:
		await press(panel.button)
		check_eq(panel.button.text, "Stop 0:05", "the time")
		check(panel.play_take.disabled, "the recording would hear it")
		await press(panel.button)
	check_eq(saved.size(), 3, "three files")
	for path: String in saved:
		check_eq(saved.count(path), 1, "another name: %s" % path)
		check(path.begins_with(folder.path_join("captures/a ")) and FileAccess.file_exists(path), path)
	check(panel.take.visible, "the last one is shown")
	check_eq(panel.take_name.text, saved[-1].get_file(), "its name")
	check(not model.can_undo(), "nothing for the history")

	await press(panel.play_take)
	check(await until(func() -> bool: return sounds._player.playing), "heard")
	check(await until(func() -> bool: return panel.play_take.text == "Play"), "to the end")
	var shown := []
	model.files.show_in_system = func(path: String) -> void: shown.append(path)
	await press(panel.show_take)
	check_eq(shown, [saved[-1]], "in the folder")

	var before := model.to_text()
	var links := model.links().size()
	await press(panel.use_take)
	check(await until(func() -> bool: return not model.files.is_busy()), "copied")
	await frames()
	var id: String = view.selected_ids()[0]
	check_eq(model.node_type(id), "AudioFile", "a new node")
	check_eq(model.param(id, "file"), "assets/" + saved[-1].get_file(), "with the copy")
	check_eq(model.links().size(), links, "not linked")
	var area := Rect2(view.views[id].position_offset, view.views[id].size)
	for other: String in view.views:
		if other != id:
			var taken := Rect2(view.views[other].position_offset, view.views[other].size)
			check(not area.intersects(taken), "covers '%s'" % other)
	model.undo()
	check_eq(model.to_text(), before, "one step of the history")
	await frames()

	runner.is_silent = true
	await press(panel.button)
	await press(panel.button)
	check_eq(view.views["take"].error_text(), SoundNodes.NOTHING_HEARD, "silence")
	runner.is_silent = false
	runner.error = "The disk is full."
	await press(panel.button)
	check_eq(view.views["take"].error_text(), "The disk is full.", "cannot start")
	check_eq(panel.button.text, "Record", "not started")
	runner.error = ""
	await press(panel.button)
	check_eq(view.views["take"].error_text(), "", "the error goes away")
	runner.recording_failed.emit("take", "The disk is full.")
	await frames()
	check_eq(view.views["take"].error_text(), "The disk is full.", "stopped by an error")
	check_eq(saved.size(), 4, "what was written stays")
	await press(panel.button)
	model.set_muted(["take"], true)
	check_eq(saved.size(), 5, "a muted node saves and stops")
	model.undo()
	await frames()
	await press(panel.button)
	model.remove_nodes(["take"])
	check_eq(saved.size(), 6, "a deleted node too")
	check(runner.recording.is_empty(), "nothing goes on")
	model.undo()
	await frames()
	check(not panel_of("take").take.visible, "a new node has no recording")
	close_sounds()


func test_sound_node_into_a_link() -> void:
	for type: String in ["AudioPreview", "AudioRecorder", "AudioFile"]:
		await open([
			{"id": "mic", "type": "AudioMicrophone", "position": [0, 700]},
			{"id": "voice", "type": "AudioOutput", "position": [900, 700]},
			{"id": "new", "type": type, "position": [350, 1000]},
		], [link("mic.audio", "voice.audio")])
		view.zoom = 0.7
		view.scroll_offset = Vector2(-50, 420)
		await frames()
		var node: NodeView = view.views["new"]
		var from := node.get_global_transform() * Vector2(40, 12)
		var middle := (output_at("mic", "audio") + input_at("voice", "audio")) / 2.0
		await drag(from, middle)
		var is_in := link("mic.audio", "new.audio") in model.links()
		check_eq(is_in, type != "AudioFile", "%s in the link" % type)
		check_eq(link("mic.audio", "voice.audio") in model.links(), type == "AudioFile", "the old link of %s" % type)
		screen.free()
		screen = SubViewport.new()
		model.free()
		model = ProjectModel.new()
	screen.free()
	model.free()
