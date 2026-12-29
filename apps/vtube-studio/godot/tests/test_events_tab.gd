extends AppCase
## The "Events" tab and the events of the running application, with real mouse and keyboard events.

const Files := preload("res://tests/test_project_files.gd")
const Voices := preload("res://tests/test_voice.gd")

var editor: EditorScreen
var tab: EventsEditor
var model: ProjectModel


## A project of the template "New Year" with the open tab. The beard is hidden at first.
func begin() -> void:
	await start()
	await create("Party", "new-year")
	editor = app.editor
	tab = editor.events
	model = editor.model
	model.scenes.set_object_value("main", "beard", "visible", false)
	await click(editor.events_tab)
	check(tab.is_visible_in_tree() and not editor.graph.visible, "the tab is open")


func click(control: Control) -> void:
	# A control may be under the edge of a scroll area.
	var parent := control.get_parent()
	while parent != null:
		if parent is ScrollContainer:
			(parent as ScrollContainer).ensure_control_visible(control)
		parent = parent.get_parent()
	await frames(2)
	for pressed: bool in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0 as MouseButtonMask
		event.position = control.get_global_rect().get_center()
		event.global_position = event.position
		event.pressed = pressed
		tree.root.push_input(event)
	await frames()


func combine(code: Key, pressed: bool, control := false, alt := false) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.ctrl_pressed = control
	event.alt_pressed = alt
	event.pressed = pressed
	tree.root.push_input(event)
	await frames()


## Chooses an item of a list by the value that it stands for.
func choose(key: String, value: Variant) -> void:
	var control: ParamControl = tab.controls[key]
	var list: OptionButton = control.find_children("*", "OptionButton", true, false)[0]
	var index: int = control.get("_list_values").find(value)
	check(index >= 0, "'%s' is in the list of %s" % [value, key])
	list.select(index)
	list.item_selected.emit(index)
	await frames(2)


func pick(menu: MenuButton, index: int) -> void:
	menu.get_popup().index_pressed.emit(index)
	await frames(2)


func has_beard() -> bool:
	var runtime: SceneRuntime = app.session.live.stage.runtimes["main"]
	return runtime.objects["beard"].data["visible"]


## An event that shows the beard. Returns its id.
func add_beard(mode := "once") -> String:
	var id := model.events.add_event()
	model.events.add_action(id, "object")
	model.events.set_action_value(id, 0, "object", "beard")
	model.events.set_value(id, "mode", mode)
	tab.select(id)
	await frames(2)
	return id


func send_expression(smile: float) -> void:
	var movements := PackedFloat32Array()
	movements.resize(Protocol.FACE_MOVEMENTS.size())
	for name: String in ["mouthSmileLeft", "mouthSmileRight"]:
		movements[Protocol.FACE_MOVEMENTS.find(name)] = smile * 0.8
	var values := movements.to_byte_array()
	values.append(1)
	var header := Protocol.pack_header(
		Protocol.PacketType.EXPRESSION, Protocol.PixelFormat.F32, 1, Protocol.now_us(), 0, 0,
		values.size()
	)
	tracker.stream.put_data(header + values)


func test_the_list() -> void:
	await begin()
	check(tab.rows.is_empty(), "no events")
	await click(tab.add_button)
	await click(tab.add_button)
	check_eq(tab.rows.keys(), ["event", "event_2"], "two new events")
	check_eq(tab.selected, "event_2", "the new one is chosen")
	await click(tab.rows["event"].button)
	check_eq(tab.selected, "event", "chosen with the mouse")
	await click(tab.rows["event"].enabled)
	check_eq(model.events.value("event", "enabled"), false, "turned off")
	await click(tab.controls["event/name"].get_child(1))
	await key(KEY_A, true)
	for code: Key in [KEY_X, KEY_X]:
		await key(code)
	await key(KEY_ENTER)
	check_eq(model.events.title("event"), "xx", "a letter is a text here, not a command")
	check_eq(tab.rows["event"].button.text, "xx", "the list shows it")
	await click(tab.rows["event"].button)
	await click(tab.duplicate_button)
	check_eq(tab.rows.size(), 3, "a copy")
	(tab.rows[tab.selected] as EventsEditor.Row).button.grab_focus()
	await key(KEY_X)
	check_eq(tab.rows.size(), 2, "deleted with the keyboard")
	await key(KEY_Z, true)
	check_eq(tab.rows.size(), 3, "Ctrl+Z")
	await click(tab.remove_button)
	check_eq(tab.rows.size(), 2, "deleted with the mouse")
	stop()


## Everything in the lists can be chosen, and the project stays without mistakes.
func test_every_cause_and_action() -> void:
	await begin()
	await click(tab.add_button)
	for type: String in EventRegistry.TRIGGERS:
		await choose("trigger/type", type)
		check_eq(model.events.trigger("event").get("type"), type, "chosen")
		for field: String in EventRegistry.TRIGGERS[type]["fields"]:
			check(tab.controls.has("trigger/" + field), "%s has a control for %s" % [type, field])
		check_eq(model.errors, PackedStringArray(), type)
		for mode: String in EventRegistry.MODES:
			if mode != "hold" or EventRegistry.can_hold(type):
				await choose("event/mode", mode)
				check_eq(model.errors, PackedStringArray(), "%s, %s" % [type, mode])
				check_eq(tab.controls.has("event/time"), mode == "timed", "the time of %s" % mode)
	var types := EventRegistry.ACTIONS.keys()
	for i in types.size():
		# No model of the template has clips, and it has no sounds, so there is nothing to choose, and it
		# is said.
		await pick(tab.add_action, i)
		check_eq(model.events.actions("event")[-1]["type"], types[i], "added")
		if types[i] in ["animation", "sound", "scene_sound", "pose"]:
			check(not model.event_problems.is_empty(), "no clips and avatars, and no sound is chosen yet")
			model.undo()
		else:
			check_eq(model.errors, PackedStringArray(), types[i])
	await frames()
	var index := -1
	for i in model.events.actions("event").size():
		if model.events.actions("event")[i]["type"] == "node":
			index = i
	await choose("%d/node" % index, "blur")
	await pick(tab.add_param[index], 0)
	var key_of := "%d/values/radius" % index
	check(tab.controls.has(key_of), "a parameter: %s" % [tab.controls.keys()])
	tab.controls[key_of].value_edited.emit(33.0)
	check_eq(model.events.actions("event")[index]["values"], {"radius": 33.0}, "its value")
	check_eq(model.errors, PackedStringArray(), "correct")
	stop()


func test_choosing_a_key() -> void:
	await begin()
	var other := await add_beard()
	model.events.set_trigger_value(other, "key", "F7")
	await click(tab.add_button)
	var id := tab.selected
	var press := func(code: Key, control := false) -> void:
		await click(tab.controls["trigger/key"])
		check((tab.controls["trigger/key"] as KeyField).is_listening, "it waits for a key")
		await combine(code, true, control)
		await combine(code, false, control)
	await press.call(KEY_F2)
	check_eq(model.events.trigger(id)["key"], "F2", "the pressed key")
	check_eq((tab.controls["trigger/key"] as Button).text, "F2", "on the button")
	await press.call(KEY_ESCAPE)
	check_eq(model.events.trigger(id)["key"], "F2", "Esc cancels")
	await press.call(KEY_S, true)
	check("saves the project" in tab.message.text, "a busy one: %s" % tab.message.text)
	await press.call(KEY_F7)
	check("already starts" in tab.message.text, "of another event: %s" % tab.message.text)
	check(not has_beard(), "and that event did not start")
	check_eq(model.events.trigger(id)["key"], "F2", "nothing changed")
	await press.call(KEY_A)
	check_eq(model.events.trigger(id)["key"], "A", "a letter")
	await click(tab.controls["trigger/global"].get_child(1))
	check("Ctrl, Alt or Cmd" in tab.message.text, "not in any app: %s" % tab.message.text)
	check_eq(model.events.trigger(id)["global"], false, "refused")
	stop()


func test_keys_start_events() -> void:
	await begin()
	var id := await add_beard("hold")
	model.events.set_trigger_value(id, "key", "B")
	var before := model.to_text()
	await click(tab.controls["event/name"].get_child(1))
	await combine(KEY_B, true)
	await combine(KEY_B, false)
	check(not has_beard(), "not while the user types")
	check_eq(model.to_text(), before, "the text is not applied yet")
	await click(tab.rows[id].button)
	await combine(KEY_B, true)
	check(await until(has_beard), "the key works in the window")
	check_eq(editor.save(), "", "save")
	var saved := FileAccess.get_file_as_string(model.path)
	check_eq(JSON.parse_string(saved), JSON.parse_string(model.to_text()), "the saved project")
	check_eq(model.scenes.object_value("main", "beard", "visible"), false, "hidden in the project")
	await combine(KEY_B, false)
	check(await until(func() -> bool: return not has_beard()), "and only while it is held")
	stop()


func test_test_reset_and_recent() -> void:
	await begin()
	var id := await add_beard()
	model.events.set_value(id, "name", "Beard")
	var before := model.to_text()
	await click(editor.events_side.test_button)
	check(await until(has_beard), "on air")
	check_eq(model.to_text(), before, "not in the project")
	check("Beard: Started" in editor.events_side.recent.text, editor.events_side.recent.text)
	await click(editor.events_side.reset_button)
	check(await until(func() -> bool: return not has_beard()), "Reset")

	model.events.set_action_value(id, 0, "object", "nobody")
	await frames()
	check(editor.events_side.test_button.disabled, "nothing to test")
	check(editor.notice.visible and "nobody" in editor.notice.text.text, "the mistake is shown")
	check(app.session.live.shown != null and not app.session.live.is_held, "the picture goes on")
	stop()


func test_deleting_an_object_is_told() -> void:
	await begin()
	await add_beard()
	editor.open_scene("main")
	editor.scene.edit.select("beard")
	editor.scene.edit.remove_selected()
	await frames()
	check(editor.cleaned.is_visible_in_tree(), "it is said")
	check("1 action" in editor.cleaned.text, editor.cleaned.text)
	model.undo()
	await frames()
	check(not editor.cleaned.visible, "back again")
	check_eq(model.events.actions("event").size(), 1, "the action too")
	stop()


func test_expressions_are_computed_on_demand() -> void:
	await begin()
	var analyses := func() -> Array: return tracker.of_type("configure")[-1]["analyses"]
	check("expression" not in analyses.call(), "nobody needs them")
	var id := await add_beard("hold")
	await choose("trigger/type", "smile")
	check(await until(func() -> bool: return "expression" in analyses.call()), "asked for")
	for i in 12:
		send_expression(0.9)
		await pause(40)
	check(await until(has_beard), "a smile")
	check(editor.events_side.meter.is_visible_in_tree(), "the live bar")
	send_expression(0.7)
	check(
		await until(func() -> bool: return absf(editor.events_side.meter.value - 0.7) < 0.01), "it moves"
	)
	check(await until(func() -> bool: return not has_beard()), "no packets, no smile")
	model.events.set_value(id, "enabled", false)
	check(await until(func() -> bool: return "expression" not in analyses.call()), "not any more")
	stop()


func pause(ms: int) -> void:
	var end := Time.get_ticks_msec() + ms
	await until(func() -> bool: return Time.get_ticks_msec() >= end)


## The process of the hotkeys is a fake one. Everything it can do wrong leaves the picture alone.
func test_global_keys() -> void:
	await begin()
	var process := Peer.new()
	var request := folder.path_join("hotkeys-request")
	var link := editor.live_show
	link.use_hotkeys(process.server.get_local_port(), request)
	var id := await add_beard("toggle")
	model.events.set_trigger_value(id, "key", "Ctrl+Alt+1")
	check(not FileAccess.file_exists(request), "nobody listens without need")
	await click(tab.controls["trigger/global"].get_child(1))
	check(FileAccess.file_exists(request), "the launcher is asked for the process")
	var listen := func(condition: Callable) -> bool:
		return await until(
			func() -> bool:
				process.poll()
				return condition.call()
		)
	check(await listen.call(func() -> bool: return process.stream != null), "connected")
	process.send({"type": "hello", "role": "hotkeys"})
	check(await listen.call(func() -> bool: return not process.controls.is_empty()), "configured")
	check_eq(process.controls[-1]["keys"], ["Ctrl+Alt+1"], "only the wanted keys")

	process.send({"type": "error", "message": "macOS does not allow it."})
	var card := editor.events_side.hotkeys_card
	check(await listen.call(func() -> bool: return card.visible), "the refusal is shown")
	check("macOS does not allow it." in card.text.text, card.text.text)
	await combine(KEY_1, true, true, true)
	await combine(KEY_1, false, true, true)
	check(await until(has_beard), "the key still works in the window")

	process.send({"type": "ack", "of": "configure"})
	check(await listen.call(func() -> bool: return link.hotkeys.is_on), "allowed")
	check(not card.visible, "no error any more")
	process.send({"type": "key", "key": "Ctrl+Alt+1", "pressed": true})
	process.send({"type": "key", "key": "Ctrl+Alt+1", "pressed": false})
	check(await until(func() -> bool: return not has_beard()), "from another app")

	var runner := app.session.live.runner
	process.stream.disconnect_from_host()
	check(await until(func() -> bool: return card.visible), "the crash is shown")
	check("stopped" in card.text.text, card.text.text)
	check(app.session.live.runner == runner and not app.session.live.is_held, "the picture goes on")
	model.events.set_trigger_value(id, "global", false)
	await frames()
	check(not card.visible and not FileAccess.file_exists(request), "not needed any more")
	stop()


func test_the_example() -> void:
	await start()
	var path := folder.path_join("example.vtube")
	var source := ProjectSettings.globalize_path("res://").path_join("../projects/new-year.vtube")
	DirAccess.copy_absolute(source.simplify_path(), path)
	app.open(path)
	await frames(5)
	check_eq(app.editor.model.errors, PackedStringArray(), "no mistakes")
	var project := app.session.project
	check_eq(
		project.events.map(func(event: Dictionary) -> String: return event["trigger"]["type"]),
		["key", "smile", "timer"], "the causes"
	)
	var live := app.editor.live_show
	for event: Dictionary in project.events:
		live.events.test(event["id"])
		await frames(10)
		check_eq(live.events.recent[0]["text"], "Started", event["id"])
		for action: Dictionary in event["actions"]:
			var runtime: SceneRuntime = app.session.live.stage.runtimes[action["scene"]]
			check(runtime.objects[action["object"]].data["visible"], "%s is shown" % action["object"])
		live.reset()
		await frames(10)
	stop()


func save_image(path: String, color := Color.RED) -> String:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var image := Image.create_empty(8, 8, false, Image.FORMAT_RGBA8)
	image.fill(color)
	image.save_png(path)
	return path


func imported() -> void:
	check(await until(func() -> bool: return not model.files.is_busy()), "the import ends")
	await frames()


func test_a_file_of_an_action() -> void:
	await begin()
	var node := model.add_node("ImageSource", Vector2.ZERO)
	var id := model.events.add_event()
	model.events.add_action(id, "node")
	model.events.set_action_value(id, 0, "node", node)
	var old := ModelLibrary.built_in_images()[0]
	check_eq(model.events.set_action_param(id, 0, "image", old), "", "a parameter")
	tab.select(id)
	await frames(2)
	var key := "0/values/image"
	var value := func() -> Variant: return model.events.actions(id)[0]["values"].get("image")
	var logo := save_image(folder.path_join("outside/logo.png"))
	tab.controls[key].value_edited.emit(logo)
	check_eq(value.call(), old, "not before it is ready")
	await imported()
	check_eq(value.call(), "assets/logo.png", "a relative path")
	check(not tab.outside_notes[key].visible, "no warning")
	model.undo()
	check_eq(value.call(), old, "one step back")

	# The parameter is removed before the file is ready.
	tab.controls[key].value_edited.emit(save_image(folder.path_join("outside/late.png")))
	model.events.set_action_param(id, 0, "image", null)
	await imported()
	check_eq(value.call(), null, "it stays removed")
	model.undo()

	model.events.set_action_param(id, 0, "image", logo)
	model.set_param(node, "image", logo)
	await frames(2)
	var note: OutsideNote = tab.outside_notes[key]
	check(note.is_visible_in_tree() and note.path() == logo, "the warning")
	check_eq(model.errors, PackedStringArray(), "it is not an error")
	check(model.event_problems.is_empty(), "nor a problem of the event")
	editor.toggle_all_outputs()
	await opened()
	var outputs := Array(app.session.enabled_outputs())
	check(
		not outputs.is_empty() and outputs.all(
			func(name: String) -> bool: return app.session.output(name).state == Session.OutputState.ON
		), "the outputs start"
	)
	var shown: Array = []
	model.files.show_in_system = shown.append
	note.show_file.pressed.emit()
	check_eq(shown, [logo], "Show in folder")
	note.copy.pressed.emit()
	await imported()
	check_eq(value.call(), "assets/logo.png", "copied")
	check(not tab.outside_notes[key].visible, "the warning is gone")
	model.undo()
	await frames(2)
	check_eq(value.call(), logo, "Ctrl+Z returns the path")
	check(tab.outside_notes[key].is_visible_in_tree(), "and the warning")

	# Another project is opened while the file is copied.
	tab.controls[key].value_edited.emit(save_image(folder.path_join("outside/third.png")))
	check(model.files.is_busy(), "copying")
	model.load_text(JSON.stringify(model.copy_state()), folder.path_join("Party/other.vtube"))
	await frames(30)
	check_eq(value.call(), logo, "the new project is as it was")
	check(not FileAccess.file_exists(folder.path_join("Party/assets/third.png")), "nothing is copied")
	stop()


func test_a_sound() -> void:
	await begin()
	var id := model.events.add_event()
	model.events.add_action(id, "sound")
	tab.select(id)
	await frames(2)
	check(editor.events_side.test_button.disabled, "no file yet")
	var list: OptionButton = tab.controls["0/file"].find_children("*", "OptionButton", true, false)[0]
	check_eq(list.text, "Choose a sound file", "the list of files")
	var value := func() -> Variant: return model.events.actions(id)[0]["file"]
	tab.controls["0/file"].value_edited.emit(Files.tone(folder.path_join("outside/bell.wav"), 5.0))
	check_eq(value.call(), "", "not before it is ready")
	await imported()
	check_eq(value.call(), "assets/bell.wav", "it is copied")
	check(not tab.outside_notes["0/file"].visible, "no warning")
	tab.controls["0/volume"].value_edited.emit(-9.0)
	check_eq(model.errors, PackedStringArray(), "correct")

	var heard: Array = []
	editor.live_show.commands.sound_out = func(_stream: AudioStream, volume: float) -> bool:
		heard.append(volume)
		return true
	await click(editor.events_side.test_button)
	check(await until(func() -> bool: return heard == [-9.0]), "Test plays it: %s" % [heard])
	var listen: Button = tab.find_children("*", "Button", true, false).filter(
		func(button: Button) -> bool: return button.text == "Listen"
	)[0]
	await click(listen)
	check(tab.listener.playing and tab.listener.bus == &"Master", "Listen plays it to the user")
	check_eq(heard, [-9.0], "and to nobody else")
	await click(listen)
	check(not tab.listener.playing, "the second press stops it")
	editor.live_show.commands.sound_out = Callable()
	await click(editor.events_side.test_button)
	var told := func() -> bool: return "no sound is heard" in editor.events_side.recent.text
	check(await until(told), "why it is silent: %s" % editor.events_side.recent.text)

	# The action goes away before the file is ready.
	tab.controls["0/file"].value_edited.emit(Files.tone(folder.path_join("outside/late.wav")))
	model.events.remove_action(id, 0)
	await imported()
	check_eq(model.events.actions(id), [], "it stays removed")
	stop()


func test_the_meter_shows_the_voice() -> void:
	await begin()
	var device := Voices.FakeDevice.new()
	editor.live_show.microphone.device = device
	var id := await add_beard("hold")
	await choose("trigger/type", "voice")
	check(await until(func() -> bool: return "Default" in device.log), "the microphone opens")
	var meter := editor.events_side.meter
	check(meter.is_visible_in_tree(), "the live bar")
	var voices := Voices.new()
	var sound := voices.noise(0.5, 0.0005)
	sound.append_array(voices.sing("aa", 1.0))
	var top := 0.0
	var is_shown := false
	for begin_at in range(0, sound.size(), 1600):
		device.frames = sound.slice(begin_at, begin_at + 1600)
		await pause(33)
		top = maxf(top, meter.value)
		is_shown = is_shown or has_beard()
	check(top > 0.5, "the voice moves the bar: %s" % top)
	check(is_shown, "the event starts")
	device.frames = PackedVector2Array()
	model.events.set_value(id, "enabled", false)
	check(await until(func() -> bool: return device.log[-1] == "stop"), "closed for a disabled event")
	stop()
