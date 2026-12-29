extends "res://tests/test_events_tab.gd"
## The log and its tab in the running application.


func texts() -> Array:
	return editor.app_log.entries.map(func(entry: AppLog.Entry) -> String: return entry.text)


func test_entries() -> void:
	var app_log := AppLog.new()
	for text: String in ["one", "two", "one", "one"]:
		app_log.add(AppLog.Level.ERROR, "Camera", text)
	check_eq(app_log.entries.size(), 2, "repeated ones are counted")
	check_eq([app_log.entries[1].text, app_log.entries[1].count], ["one", 3], "the last is at the end")
	check_eq(app_log.error_count, 4, "all errors")
	app_log.add(AppLog.Level.INFO, "Camera", "one")
	check_eq(app_log.entries.size(), 3, "another level is another entry")
	for text: String in ["a", "b", "a", "b", "b"]:
		app_log.add(AppLog.Level.INFO, "Script", text, Callable(), 1)
	check_eq(app_log.entries.size(), 7, "in order, only the same in a row is counted")
	check(" ×2" in str(app_log.entries[-1]), str(app_log.entries[-1]))
	for i in AppLog.MAX_ENTRIES + 5:
		app_log.add(AppLog.Level.INFO, "App", str(i))
	check_eq(app_log.entries.size(), AppLog.MAX_ENTRIES, "no more than that")
	app_log.clear()
	check(app_log.entries.is_empty() and app_log.error_count == 0, "clear")


func test_what_is_written() -> void:
	await begin()
	var id := await add_beard()
	check("Opened Party.vtube" in texts(), "the project: %s" % [texts()])
	editor.live_show.events.test(id)
	await until(func() -> bool: return texts().any(func(text: String) -> bool: return "Started" in text))
	var failed := {"type": "error", "code": "camera_unavailable", "message": "Busy"}
	tracker.send(failed)
	check(await until(func() -> bool: return "Busy" in texts()), "the camera")
	tracker.send({"type": "ack", "of": "configure"})
	check(await until(func() -> bool: return "The camera works" in texts()), "works again")
	editor.start_button.pressed.emit()
	await opened()
	check("Virtual camera is on: Fake" in texts(), "an output: %s" % [texts()])
	output.send({"type": "error", "output": "virtual_camera", "message": "Unplugged"})
	check(
		await until(func() -> bool: return "Virtual camera doesn't work. Unplugged" in texts()), "it failed"
	)
	stop()


func test_the_tab() -> void:
	await begin()
	var bottom := editor.bottom
	check(not bottom.buttons["Assets"].visible, "no assets for events")
	tracker.send({"type": "error", "code": "camera_unavailable", "message": "Busy"})
	check(await until(func() -> bool: return bottom.buttons["Log"].text == "Log (1)"), "a new error")
	check(not bottom.is_open("Log"), "it does not open by itself")
	await click(bottom.buttons["Log"])
	await frames(5)
	check_eq(bottom.buttons["Log"].text, "Log", "seen")
	var panel := editor.log_panel
	panel.filters[AppLog.Level.ERROR].pressed.emit()
	check_eq(panel.list.item_count, 1, "only errors")
	check("Busy" in panel.list.get_item_text(0), panel.list.get_item_text(0))
	panel.search.text = "nothing like this"
	panel.search.text_changed.emit(panel.search.text)
	check(not panel.list.visible and panel.get("_nothing").visible, "nothing fits")
	panel.search.text = ""
	panel.refresh()
	panel.list.item_clicked.emit(0, Vector2.ZERO, MOUSE_BUTTON_LEFT)
	await frames(3)
	check(editor.graph.visible, "the graph")
	check_eq(editor.graph.selected_ids(), PackedStringArray(["camera"]), "the camera")
	check(bottom.is_open("Log"), "open on every tab")
	editor.show_tab(EditorScreen.Tab.SCENE)
	bottom.buttons["Assets"].pressed.emit()
	check(bottom.is_open("Assets"), "the assets of the scene")
	editor.show_tab(EditorScreen.Tab.PIPELINE)
	check(not bottom.is_open("Assets") and not bottom.get("_content").visible, "not for the graph")
	bottom.arrow.pressed.emit()
	check(bottom.is_open("Log"), "the arrow opens what there is")
	panel.clear_button.pressed.emit()
	await frames(2)
	check(editor.app_log.entries.is_empty(), "clear")
	stop()
