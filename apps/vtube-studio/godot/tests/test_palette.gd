extends "res://tests/test_events_tab.gd"
## The command palette of the running application, with real keyboard and mouse events.

var palette: CommandPalette


func begin_palette() -> void:
	await start()
	await create("Palette", "new-year")
	editor = app.editor
	tab = editor.events
	model = editor.model
	palette = editor.palette


## Presses the keys in the window that has the focus.
func press(code: Key, control := false, shift := false) -> void:
	var window: Window = palette if palette.visible else tree.root
	for pressed: bool in [true, false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.physical_keycode = code
		event.ctrl_pressed = control
		event.shift_pressed = shift
		event.pressed = pressed
		window.push_input(event)
	await frames(3)


func type(text: String) -> void:
	palette.search.text = text
	palette.search.text_changed.emit(text)
	await frames(1)


func titles() -> Array:
	return palette.shown().map(func(action: EditorAction) -> String: return action.title)


## Opens the palette with commands, finds one and starts it.
func run_command(text: String) -> void:
	await press(KEY_P, true, true)
	await type(">" + text)
	check(not titles().is_empty(), "'%s' is found" % text)
	await press(KEY_ENTER)
	check(not palette.visible, "closed after '%s'" % text)


func test_search() -> void:
	var actions: Array[EditorAction] = []
	for title: String in ["Add node: Background blur", "Blur", "Turn on: Virtual camera", "Camera", "Hat"]:
		actions.append(EditorAction.new(title, func() -> void: pass))
	actions[4].described("Object in New Year")
	for case: Array in [
		["blur", ["Blur", "Add node: Background blur"]],
		["CAMERA", ["Camera", "Turn on: Virtual camera"]],
		["node blur", ["Add node: Background blur"]],
		["year", ["Hat"]],
		["cmr", ["Turn on: Virtual camera", "Camera"]],
		["xyz", []],
		["", ["Add node: Background blur", "Blur", "Turn on: Virtual camera", "Camera", "Hat"]],
	]:
		var found := CommandPalette.find(actions, case[0]).map(
			func(action: EditorAction) -> String: return action.title
		)
		check_eq(found, case[1], case[0])


func test_going_to_places() -> void:
	await begin_palette()
	model.scenes.set_object_value("main", "tree", "script", "scripts/tree.lua")
	DirAccess.make_dir_recursive_absolute(model.files.folder().path_join("scripts"))
	ProjectStore.write(model.files.folder().path_join("scripts/tree.lua"), "x = 1\n")
	var event := model.events.add_event()
	model.events.set_value(event, "name", "Party time")
	await press(KEY_P, true)
	check(palette.visible and palette.search.has_focus(), "Ctrl+P opens it")
	check_eq(palette.search.text, "", "without commands")
	await type("beard")
	await press(KEY_ENTER)
	check(not palette.visible and editor.scene.visible, "the tab of the object")
	check_eq(editor.scene.edit.selected, "beard", "the object")
	await press(KEY_P, true)
	await type("background blur")
	await press(KEY_ENTER)
	check(editor.graph.visible, "the tab of the node")
	check_eq(editor.graph.selected_ids(), PackedStringArray(["blur"]), "the node")
	var view: NodeView = editor.graph.views["blur"]
	var middle := (view.position_offset + view.size / 2.0) * editor.graph.zoom - editor.graph.scroll_offset
	check(middle.distance_to(editor.graph.size / 2.0) < 3.0, "in the middle: %s" % middle)
	await press(KEY_P, true)
	await type("party time")
	await press(KEY_ENTER)
	check(tab.visible and tab.selected == event, "the event")
	await press(KEY_P, true)
	await type("tree.lua")
	await press(KEY_ENTER)
	check(editor.scene.code.visible and editor.scene.edit.selected == "tree", "the script")
	check(editor.scene.code.current().code.has_focus(), "the cursor is in the code")
	await press(KEY_P, true)
	check(palette.visible, "the key works in the code too")
	await press(KEY_ESCAPE)
	check(not palette.visible, "Esc closes")
	stop()


func test_keyboard_and_mouse_in_the_list() -> void:
	await begin_palette()
	await press(KEY_P, true, true)
	check_eq(palette.search.text, ">", "Ctrl+Shift+P opens the commands")
	await type(">add node")
	var all := titles()
	check(all.size() > 5, "many: %s" % [all])
	await press(KEY_UP)
	check_eq(palette.list.get_selected().get_text(0), all[-1], "up goes around")
	await press(KEY_DOWN)
	await press(KEY_DOWN)
	check_eq(palette.list.get_selected().get_text(0), all[1], "down")
	await type("nothing like this")
	check(palette.nothing.visible and not palette.list.visible, "the message")
	await press(KEY_ENTER)
	check(palette.visible, "Enter does nothing")
	await type(">add node: brightness")
	var before := model.node_ids().size()
	var rect := palette.list.get_item_area_rect(palette.list.get_selected(), 0)
	for pressed: bool in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		event.position = palette.list.global_position + rect.get_center()
		event.global_position = event.position
		palette.push_input(event)
	await frames(3)
	check(not palette.visible, "a click chooses")
	check_eq(model.node_ids().size(), before + 1, "the node is added")
	stop()


func test_commands_fit_the_moment() -> void:
	await begin_palette()
	await press(KEY_P, true, true)
	var all := titles()
	for title: String in ["Undo", "Delete the selected nodes", "Delete the object", "Stop all outputs", "Add node: Output"]:
		check(title not in all, "no '%s'" % title)
	for title: String in ["Start all outputs", "Add object: Light", "Add node: Background blur"]:
		check(title in all, "'%s' is there" % title)
	await press(KEY_ESCAPE)
	await run_command("add object: light")
	check(editor.scene.visible, "the tab is open")
	check_eq(model.scenes.object("main", "light").get("type"), "light", "added")
	await run_command("delete the object")
	check(model.scenes.object("main", "light").is_empty(), "deleted")
	await run_command("undo")
	check(not model.scenes.object("main", "light").is_empty(), "it is back")
	await run_command("start all outputs")
	check(not app.session.enabled_outputs().is_empty(), "started")
	await run_command("stop all outputs")
	check(app.session.enabled_outputs().is_empty(), "stopped")
	stop()


func test_commands_on_air() -> void:
	await begin_palette()
	var id := await add_beard()
	model.events.set_value(id, "name", "Show the beard")
	model.scenes.set_object_value("main", "beard", "visible", false)
	await frames(3)
	check(not has_beard(), "hidden at first")
	await run_command("run event: show the beard")
	check(await until(has_beard), "the event has worked")
	await run_command("reset what")
	check(await until(func() -> bool: return not has_beard()), "taken back")
	var second := model.scenes.add_scene()
	model.scenes.set_value(second, "name", "Break")
	await frames(3)
	await run_command("show scene: break")
	check(
		await until(
			func() -> bool: return second in editor.live_show.commands.shown_scenes()
		), "another scene is shown"
	)
	check_eq(model.param(editor.live_show.commands.scene_node(), "scene"), "main", "the project stays")
	await press(KEY_P, true, true)
	for action in palette.shown():
		if action.title.begins_with("Run event") or action.title.begins_with("Show scene:"):
			check(action.is_live, "'%s' is marked" % action.title)
	check("Show scene: New Year" in titles(), "the first scene can be shown again")
	stop()


func test_poses_and_sounds_on_air() -> void:
	await begin_palette()
	model.scenes.add_object("main", "avatar", {"avatar": "builtin:avatars/godette.vrm"})
	check_eq(model.errors, PackedStringArray(), "no mistakes")
	var avatar: SceneAvatar = editor._session.live.stage.runtimes["main"].objects["avatar"].content
	check(await until(func() -> bool: return not avatar.is_loading(), 30000), "loaded")
	await press(KEY_P, true, true)
	await type(">play pose wave")
	check_eq(titles(), ["Play pose: Wave"], "a pose of the avatar")
	await press(KEY_ENTER)
	await frames(5)
	check(editor.live_show.events.recent.is_empty(), "no error: %s" % [editor.live_show.events.recent])
	stop()


## A key of an event works as before when the palette wants it too.
func test_keys_of_events_go_first() -> void:
	await begin_palette()
	var id := await add_beard()
	model.events.set_trigger_value(id, "key", "Ctrl+P")
	model.scenes.set_object_value("main", "beard", "visible", false)
	await frames(3)
	await press(KEY_P, true)
	check(await until(has_beard), "the event")
	check(not palette.visible, "no palette")
	stop()


func test_menu_of_the_project() -> void:
	await begin_palette()
	editor.project_menu.get_popup().index_pressed.emit(3)
	await frames(3)
	check(palette.visible and palette.search.text == ">", "the commands")
	stop()
