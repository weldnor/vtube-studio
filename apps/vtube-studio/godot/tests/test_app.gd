extends AppCase
## The whole application window against a fake tracker and a fake output.

const Files := preload("res://tests/test_project_files.gd")


func test_templates_are_valid_projects() -> void:
	await start()
	for template in ProjectLibrary.TEMPLATES:
		var path := ProjectLibrary.project_path(folder, template)
		check_eq(ProjectLibrary.create(path, template), "", "create")
		var loader := ProjectLoader.new()
		check(loader.load_file(path) != null, "%s: %s" % [template, loader.errors])
		check(ProjectLibrary.template_picture(template) != null, "picture")
	var titles := ProjectLibrary.TEMPLATES.map(ProjectLibrary.template_title)
	check_eq(titles, [
		"Background blur", "Virtual background", "2D avatar", "3D avatar", "New Year", "Camera only"
	], "titles")
	stop()


func test_create_from_template() -> void:
	await start()
	check(app.start.visible and not app.editor.visible, "the start screen")
	var path := await create("First", "new-year")
	check(app.editor.visible and not app.start.visible, "the editor")
	check_eq(app.editor.graph.views.size(), 5, "nodes of the template")
	check(app.session.enabled_outputs().is_empty(), "outputs are off")
	app.editor.model.remove_nodes(["scene"])
	app.editor.save()
	app.show_start()
	check_eq(Array(ProjectLibrary.recent(app.data_dir.path_join("recent.json"))), [path], "recent")
	await create("Second", "new-year")
	check_eq(app.editor.graph.views.size(), 5, "the template did not change")

	app.show_start()
	var before := FileAccess.get_file_as_string(path)
	await create("First")
	await answer("Cancel")
	check(app.start.visible, "still on the start screen")
	check_eq(FileAccess.get_file_as_string(path), before, "the file is untouched")
	await create("First")
	await answer("Replace")
	check_eq(app.editor.graph.views.size(), 2, "replaced")

	app.show_start()
	await create("a/b")
	check(app.start.visible and "characters" in app.start.get("_error").text, "bad name")
	stop()


func test_new_project_has_a_folder_of_its_own() -> void:
	await start()
	var path := folder.path_join("Stream/Stream.vtube")
	check_eq(await create("Stream"), path, "the path")
	check(FileAccess.file_exists(path), "the file")
	check_eq(DirAccess.get_directories_at(path.get_base_dir()).size(), 0, "nothing else is made")
	app.show_start()

	# A folder with other files.
	var other := folder.path_join("Busy/notes.txt")
	DirAccess.make_dir_recursive_absolute(other.get_base_dir())
	ProjectStore.write(other, "mine")
	path = await create("Busy")
	check(other.get_base_dir() in dialog().dialog_text, "the folder is named")
	await answer("Cancel")
	check(app.start.visible and not FileAccess.file_exists(path), "nothing is made")
	await create("Busy")
	await answer("Create here")
	check(app.editor.visible and FileAccess.file_exists(path), "created")
	check_eq(FileAccess.get_file_as_string(other), "mine", "the other file is untouched")
	app.show_start()

	# An empty folder needs no question.
	DirAccess.make_dir_recursive_absolute(folder.path_join("Empty"))
	await create("Empty")
	check(dialog() == null and app.editor.visible, "an empty folder")
	app.show_start()

	ProjectStore.write(folder.path_join("Taken"), "a file")
	await create("Taken")
	check("There is a file" in app.start.get("_error").text, "a file is in the way")

	# The folder has a name that fits, the file does not.
	path = await create("x".repeat(250))
	check(app.start.visible and "cannot write" in app.start.get("_error").text, "the reason: %s" % app.start.get("_error").text)
	check(not DirAccess.dir_exists_absolute(path.get_base_dir()), "the empty folder is removed")
	stop()


func test_the_form_shows_the_whole_path() -> void:
	await start()
	var form := app.start
	await frames()
	var width: float = (form.get_child(0) as Control).size.x
	var type := func(field: LineEdit, text: String) -> void:
		field.text = text
		field.text_changed.emit(text)
	type.call(form.name_field, " Stream ")
	form.show_folder("C:/Docs")
	check_eq(form.path_label.text, "Creates C:/Docs/Stream/Stream.vtube", "the path")
	type.call(form.folder_field, "C:/" + "very_long_folder_name/".repeat(9))
	await frames()
	check(form.path_label.text.ends_with("/Stream/Stream.vtube"), "typed")
	check(form.path_label.get_line_count() > 1, "on several lines")
	check_eq((form.get_child(0) as Control).size.x, width, "the form is not wider")
	type.call(form.name_field, " ")
	check_eq(form.path_label.text, "", "no name yet")
	stop()


## The same steps as in docs/editor.md.
func test_blur_and_scene_from_scratch() -> void:
	await start()
	await create("Scratch")
	var model := app.editor.model
	for type: String in ["PersonMask", "BackgroundBlur", "SceneRender"]:
		app.editor.graph.add_node(type, Vector2.ZERO)
	for link: Array in [
		["camera", "video", "person_mask", "video"],
		["camera", "video", "background_blur", "video"],
		["person_mask", "mask", "background_blur", "mask"],
		["background_blur", "video", "scene_render", "video"],
		["person_mask", "mask", "scene_render", "mask"],
		["scene_render", "video", "output", "video"],
	]:
		check_eq(model.connect_ports(link[0], link[1], link[2], link[3]), "", str(link))
	check_eq(model.links().size(), 6, "links from the template are replaced")
	check(model.project != null, "no errors: %s" % model.errors)
	app.editor.graph.views["scene_render"].edit_button.pressed.emit()
	await frames(5)
	var scene := app.editor.scene
	check(scene.visible and scene.edit.scene == "scene", "Edit opens the new scene")
	scene.edit.add("model", "builtin:models/christmas_tree.glb")
	scene.edit.add("model", "builtin:hats/santa_hat.glb")
	scene.edit.add("light")
	scene.edit.set_values({"color": "#ffb060", "energy": 2})
	scene.edit.add("camera")
	scene.edit.set_values({"name": "Close-up", "position": [15, 10, 40], "rotation": [0, 15, 0]})
	scene.inspector.show_camera.pressed.emit()
	await frames(5)
	check(model.project != null, "no errors: %s" % model.errors)
	check_eq(Array(model.project.analyses()), ["mask", "pose"], "analyses")
	check_eq(model.project.scenes["scene"]["camera"], "camera_2", "the second camera")
	stop()


## The editor of scenes must not touch what is on the air.
func test_tabs_do_not_touch_the_air() -> void:
	await start()
	await create("Call", "new-year")
	var editor := app.editor
	editor.toggle_all_outputs()
	await opened()
	tracker.send_video(1, Color.RED)
	await until(func() -> bool: return app.session.live.runner != null)
	var live := app.session.live
	var runner := live.runner
	var passes := runner.passes.duplicate()
	var runtime: SceneRuntime = live.stage.runtimes["main"]
	var tree_model: Node = runtime.objects["tree"].content
	output.controls.clear()
	tracker.controls.clear()
	for i in 3:
		editor.scene_tab.pressed.emit()
		await frames(5)
		check(editor.scene.visible and not editor.graph.visible, "the scene editor")
		check(editor.scene.inspector.is_visible_in_tree(), "the inspector")
		check(not editor.outputs.is_visible_in_tree(), "instead of the outputs")
		check(not editor.mute_button.is_visible_in_tree(), "no buttons of the graph")
		check(editor.preview.is_visible_in_tree() and editor.preview.texture != null, "the preview")
		editor.pipeline_tab.pressed.emit()
		await frames(5)
		check(editor.graph.visible and editor.outputs.is_visible_in_tree(), "the graph")
		check(editor.scene.runtime == null, "the copy is gone")
	editor.scene_tab.pressed.emit()
	await frames(5)
	check(live.runner == runner and runner.passes == passes, "the same passes")
	check(live.stage.runtimes["main"] == runtime, "the same scene")
	check(runtime.objects["tree"].content == tree_model, "the same tree")
	check(output.of_type("close").is_empty() and output.of_type("open").is_empty(), "outputs go on")
	check(tracker.of_type("configure").is_empty(), "the camera too")

	# An edit is on the air at once.
	editor.scene.edit.select("tree")
	editor.scene.edit.set_values({"position": [10, 20, -100]})
	await frames(5)
	var at: Vector3 = runtime.objects["tree"].pivot.position
	check(at.is_equal_approx(Vector3(0.1, 0.2, -1.0)), "on the air: %s" % at)
	check(live.runner == runner, "without new passes")
	await key(KEY_Z, true)
	check_eq(editor.model.scenes.object_value("main", "tree", "position"), [90.0, -125.0, -139.0], "Ctrl+Z")

	# A slider of the inspector is one step, as in the graph.
	editor.scene.edit.select("tree")
	var text := editor.model.to_text()
	editor.graph.set("_is_pressed", true)
	for value: float in [1.5, 2.0, 2.5]:
		(editor.scene.inspector.fields["scale"].get_child(1) as SpinBox).value = value
	editor.graph.set("_is_pressed", false)
	editor.model.end_gesture()
	check_eq(editor.model.scenes.object_value("main", "tree", "scale"), 2.5, "dragged")
	editor.model.undo()
	check_eq(editor.model.to_text(), text, "one undo")
	stop()


## Keys of one tab do nothing in the other one, and there is one history.
func test_keys_belong_to_the_open_tab() -> void:
	await start()
	await create("Keys", "new-year")
	var editor := app.editor
	var model := editor.model
	editor.graph.select_only(["blur"])
	editor.open_scene("main")
	editor.scene.edit.select("tree")
	editor.scene.view_3d.grab_focus()
	await frames(5)
	await key(KEY_X)
	check(not model.node("blur").is_empty(), "the node stays")
	check(model.scenes.object("main", "tree").is_empty(), "the tree is removed")
	editor.show_tab(EditorScreen.Tab.PIPELINE)
	editor.graph.grab_focus()
	await key(KEY_X)
	check(model.node("blur").is_empty(), "now the node is")
	check_eq(model.scenes.objects("main").size(), 7, "and no object")
	await key(KEY_Z, true)
	check(not model.node("blur").is_empty(), "the last step first")
	check(model.scenes.object("main", "tree").is_empty(), "only this one")
	await key(KEY_Z, true)
	check(not model.scenes.object("main", "tree").is_empty(), "then the one before")
	stop()


func test_recent_projects() -> void:
	await start()
	var path := await create("Old")
	app.show_start()
	app.start.open_recent(path)
	await frames(5)
	check(app.editor.visible, "opened")
	check_eq(ProjectLibrary.summary(path)["text"], "Camera only", "summary")
	var scene := ProjectLibrary.project_path(folder, "Scene")
	ProjectLibrary.create(scene, "new-year")
	var about := ProjectLibrary.summary(scene)
	check_eq(about["text"], "Background blur, Scene", "summary of a scene")
	check_eq(about["picture"], ProjectLibrary.template_picture("new-year"), "its picture")
	var blur := ProjectLibrary.project_path(folder, "Blur")
	ProjectLibrary.create(blur, "background-blur")
	check_eq(
		ProjectLibrary.summary(blur)["picture"],
		ProjectLibrary.template_picture("background-blur"),
		"a scene with nothing but the person"
	)
	var virtual := ProjectLibrary.project_path(folder, "Virtual")
	ProjectLibrary.create(virtual, "virtual-background")
	about = ProjectLibrary.summary(virtual)
	check_eq(about["text"], "Blend", "summary of a virtual background")
	check_eq(about["picture"], ProjectLibrary.template_picture("virtual-background"), "its picture")
	app.show_start()
	DirAccess.remove_absolute(path)
	check_eq(ProjectLibrary.summary(path)["text"], "File not found", "summary of a missing file")
	app.start.open_recent(path)
	await frames(5)
	check(app.start.visible and path in dialog().dialog_text, "the missing file is named")
	await answer("Remove")
	check(ProjectLibrary.recent(app.data_dir.path_join("recent.json")).is_empty(), "removed")
	stop()


## Every button of the header is inside of the smallest window, also during a call.
func test_the_editor_fits_into_the_window() -> void:
	await start()
	await create("A project with a name of 32 lett", "new-year")
	var editor := app.editor
	editor.model.set_param("camera", "fov", 80)
	editor.start_button.pressed.emit()
	editor.record_button.pressed.emit()
	await opened()
	editor.scene.edit.select("tree")
	check(editor.unsaved.visible, "the dot of unsaved changes")
	check("Live: Virtual camera" in editor._status.text, "what is on the air: " + editor._status.text)
	for tab: EditorScreen.Tab in EditorScreen.Tab.values():
		editor.show_tab(tab)
		await frames(3)
		var width := editor.get_combined_minimum_size().x
		check(width <= 1280.0, "tab %d is %d wide" % [tab, width])
	editor.show_tab(EditorScreen.Tab.SCENE)
	editor.scene.show_live(false)
	editor.scene.bottom.open("Assets")
	await frames(3)
	for is_script: bool in [false, true]:
		if is_script:
			editor.scene.show_script()
		await frames(3)
		check(editor.get_combined_minimum_size().x <= 1280.0, "with the assets: %d" % editor.get_combined_minimum_size().x)
	editor.record_button.pressed.emit()
	check_eq(editor.record_button.text, "Record", "the header stops the recording")
	stop()


func test_short_errors() -> void:
	await start()
	await create("Call", "new-year")
	var editor := app.editor
	var camera := "Camera 0 was not found. Available cameras: none."
	tracker.send({"type": "error", "code": "camera_unavailable", "message": camera})
	tracker.send(
		{"type": "error", "code": "analysis_failed", "analysis": "mask", "message": "Cannot start: no library"}
	)
	check(await until(func() -> bool: return app.session.analysis_errors.has("mask")), "two errors")
	var card := editor.notice
	check_eq(card.text.text, "Camera 0 was not found.\nAnd 1 more.", "short")
	card.details_button.pressed.emit()
	check(camera in card.text.text and "The person mask doesn't work. Cannot start" in card.text.text, card.text.text)
	card.details_button.pressed.emit()
	check(not "library" in card.text.text, "short again")
	var node: NodeView = editor.graph.views["camera"]
	check_eq(node.get("_error").text, "Camera 0 was not found. …", "on the node")
	check("no library" in node.get("_error_box").tooltip_text, "all of it in the tooltip")
	editor.show_tab(EditorScreen.Tab.SCENE)
	check_eq(card.button.text, "Choose a camera", "what to do")
	card.button.pressed.emit()
	check(editor.graph.visible, "the graph is open")
	check_eq(editor.graph.selected_ids(), PackedStringArray(["camera"]), "the camera is chosen")
	stop()


func test_unsaved_changes() -> void:
	await start()
	var path := await create("Work")
	var saved := FileAccess.get_file_as_string(path)
	var done: Array = []
	var action := func() -> void: done.append(true)
	app.guard_changes(action)
	check_eq(done.size(), 1, "nothing to save, no question")
	app.editor.model.set_param("camera", "fov", 80)
	app.notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
	await answer("Cancel")
	check_eq(FileAccess.get_file_as_string(path), saved, "closing was cancelled")
	app.guard_changes(action)
	await answer("Don't save")
	check_eq(done.size(), 2, "without saving")
	check_eq(FileAccess.get_file_as_string(path), saved, "not saved")
	app.guard_changes(action)
	await answer("Save")
	check_eq(done.size(), 3, "after saving")
	check("80" in FileAccess.get_file_as_string(path), "saved")
	check(not app.editor.model.is_modified(), "no changes left")
	stop()


func test_preview_lives_without_outputs() -> void:
	await start()
	await create("Live")
	await until(func() -> bool: return not tracker.of_type("configure").is_empty())
	for color: Color in [Color.RED, Color.GREEN]:
		tracker.send_video(1, color)
		var shown := func() -> bool:
			var texture := app.editor.preview.texture
			return texture != null and texture.get_image().get_pixel(5, 5).is_equal_approx(color)
		check(await until(shown), "the preview shows %s" % color)
	check(output.of_type("open").is_empty(), "the virtual camera is closed")
	stop()


func test_start_all_and_device_error() -> void:
	await start()
	await create("Call")
	var editor := app.editor
	var status := func(text: String) -> bool:
		return editor.graph.views["output"].get("_status").text == text
	check_eq(editor.start_button.text, "Start all", "button")
	editor.start_button.pressed.emit()
	check_eq(editor.start_button.text, "Stop all", "button")
	await until(func() -> bool: return not output.of_type("open").is_empty())
	output.send({"type": "error", "output": "virtual_camera", "message": "Install OBS Studio"})
	var failed := func() -> bool: return editor.graph.views["output"].error_text() != ""
	check(await until(failed), "the error is on the node")
	check_eq(editor.graph.views["output"].error_text(), "Install OBS Studio", "instruction")
	check(editor.visible, "the project is open")
	var row: OutputsPanel.Row = editor.outputs.rows["virtual_camera"]
	check(row.card.visible, "the steps are next to the output")
	check_eq(row.card.text.text, "Install OBS Studio", "steps")
	output.controls.clear()
	row.card.button.pressed.emit()
	check(not row.card.visible, "checking again")
	check(await until(func() -> bool: return not output.of_type("open").is_empty()), "retried")
	output.send({"type": "ack", "of": "open", "output": "virtual_camera", "device": "Fake"})
	check(await until(func() -> bool: return row.state.text == "Live"), "live")
	check(row.switch.button_pressed and row.device.text == "Fake", "the device is shown")
	check(await until(status.bind("Virtual camera: Live\nBrowser source: Starting...")), "also on the node")
	row.switch.button_pressed = false
	check_eq(row.state.text, "Off", "off")
	check(status.call("Virtual camera: Off\nBrowser source: Starting..."), "also on the node")
	row.switch.button_pressed = true
	check_eq(Array(app.session.enabled_outputs()), ["browser_source", "virtual_camera"], "the switch works")
	editor.start_button.pressed.emit()
	check_eq(editor.graph.views["output"].error_text(), "", "stopped")

	editor.model.add_node("BackgroundBlur", Vector2.ZERO)
	check(editor.graph.views["background_blur"].error_text() != "", "an unused node with an error")
	check(not editor.notice.visible, "the picture is live")
	editor.start_button.pressed.emit()
	check_eq(Array(app.session.enabled_outputs()), ["virtual_camera", "browser_source"], "it does not block the outputs")
	editor.start_button.pressed.emit()

	editor.model.disconnect_input("output", "video")
	editor.start_button.pressed.emit()
	await frames(5)
	check("output" in dialog().dialog_text, "nodes with errors are named")
	check(app.session.enabled_outputs().is_empty(), "nothing is started")
	stop()


func test_install_the_driver() -> void:
	await start()
	await create("Call")
	var editor := app.editor
	var row: OutputsPanel.Row = editor.outputs.rows["virtual_camera"]
	editor.toggle_output("virtual_camera", true)
	await until(func() -> bool: return not output.of_type("open").is_empty())
	var failed := {"type": "error", "output": "virtual_camera", "message": "No driver"}
	output.send(failed)
	check(await until(func() -> bool: return row.card.visible), "the error")
	check(not row.install.visible, "nothing to install")
	output.send(failed.merged({"installable": "OBS Studio"}))
	check(await until(func() -> bool: return row.install.visible), "the application can help")
	check_eq(row.install.text, "Install OBS Studio", "what it installs")
	check(output.of_type("install_driver").is_empty(), "not without the user")
	row.install.pressed.emit()
	check(
		await until(func() -> bool: return not output.of_type("install_driver").is_empty()), "asked"
	)
	check(not row.install.visible and not row.card.button.visible, "busy")
	var driver := {"type": "driver", "output": "virtual_camera"}
	output.send(driver.merged({"state": "installing", "message": "Downloading: 5%"}))
	check(await until(func() -> bool: return row.card.text.text == "Downloading: 5%"), "progress")
	output.send(driver.merged({"state": "failed", "message": "Cancelled"}))
	check(await until(func() -> bool: return row.card.text.text == "Cancelled"), "failed")
	check(row.install.visible and row.card.button.visible, "may try again")
	row.install.pressed.emit()
	output.controls.clear()
	output.send(driver.merged({"state": "installed", "message": ""}))
	check(await until(func() -> bool: return not output.of_type("open").is_empty()), "opened again")
	check(not row.card.visible, "no error")
	stop()


func test_outputs_need_the_output_node() -> void:
	await start()
	await create("Call")
	var editor := app.editor
	var row: OutputsPanel.Row = editor.outputs.rows["virtual_camera"]
	editor.toggle_all_outputs()
	await opened()
	output.controls.clear()
	editor.model.remove_nodes(["output"])
	check(await until(func() -> bool: return not output.of_type("close").is_empty()), "closed")
	check_eq(row.state.text, "Off", "off")
	check(row.switch.disabled and editor.start_button.disabled, "nothing to turn on")
	check(editor.get("_hint").visible, "the hint instead of the picture")
	editor.model.undo()
	check(not row.switch.disabled and not editor.start_button.disabled, "the node is back")
	check(not editor.get("_hint").visible, "no hint")
	check(app.session.enabled_outputs().is_empty(), "but it is not on the air by itself")

	# Another error holds the last picture, the camera must close all the same.
	editor.model.add_node("BackgroundBlur", Vector2.ZERO)
	editor.toggle_all_outputs()
	editor.model.remove_nodes(["output"])
	check(app.session.enabled_outputs().is_empty(), "off in spite of an error")
	stop()


func test_command_line() -> void:
	await start()
	var good := ProjectLibrary.project_path(folder, "Good")
	ProjectLibrary.create(good, "camera-only")
	app._open_from_command_line(good)
	check_eq(Array(app.session.enabled_outputs()), ["virtual_camera", "browser_source"], "on the air at once")
	stop()


func test_performance_line() -> void:
	await start()
	await create("Slow")
	for i in 5:
		app.session.preview_stats.add_us(120_000)
	app.session.rendered = 30
	app.editor.show_stats(app.session.take_stats(1.0))
	check_eq(app.editor.performance.summary.text, "120 ms, 30.0 fps, above target", "slow")
	app.session.preview_stats.add_us(30_000)
	app.editor.show_stats(app.session.take_stats(1.0))
	check("on target" in app.editor.performance.summary.text, "fast")
	check(not app.editor.performance.stages.visible, "stages are hidden")
	app.editor.performance.button.pressed.emit()
	check(app.editor.performance.stages.visible, "stages")
	stop()


func test_crash_with_unsaved_changes() -> void:
	await start()
	var path := await create("Edit")
	var saved := FileAccess.get_file_as_string(path)
	app.editor.model.set_param("camera", "fov", 91)
	app.write_recovery()  # the timer does it
	crash()
	await launch()
	check(app.start.visible, "a normal start")
	app.open(path)
	await frames(5)
	check_eq(FileAccess.get_file_as_string(path), saved, "the file is untouched")
	await answer("Restore")
	check_eq(app.editor.model.param("camera", "fov"), 91.0, "restored")
	check(app.editor.model.is_modified(), "but not saved")
	app.editor.save()
	app.write_recovery()
	app.show_start()
	app.open(path)
	await frames(5)
	check(dialog() == null, "nothing to restore any more")
	stop()


func test_crash_during_a_call() -> void:
	await start()
	var path := await create("Call")
	app.editor.model.set_param("camera", "fov", 91)
	app.editor.toggle_all_outputs()
	await opened()
	crash()
	output.controls.clear()
	await launch()
	check_eq(app.crashed_project(), path, "the open project is known")
	check(app.restore_after_crash(app.crashed_project()), "restored")
	await frames(5)
	check(dialog() == null, "no questions")
	check_eq(app.editor.model.param("camera", "fov"), 91.0, "with the last changes")
	check_eq(Array(app.session.enabled_outputs()), ["virtual_camera", "browser_source"], "the output is on")
	check(await until(func() -> bool: return not output.of_type("open").is_empty()), "opened")
	app.forget_run()
	check_eq(app.crashed_project(), "", "a normal end leaves nothing")
	stop()


func test_discarded_changes_are_not_offered_again() -> void:
	await start()
	var path := await create("Same")
	app.editor.model.set_param("camera", "fov", 91)
	app.write_recovery()
	app.open(path)
	await answer("Don't save")
	check(dialog() == null, "no question about the discarded changes")
	check(not app.editor.model.is_modified(), "the file is opened again")
	stop()


func test_changes_are_offered_during_a_call_too() -> void:
	await start()
	var path := await create("Edited")
	app.editor.model.set_param("camera", "fov", 91)
	app.write_recovery()
	crash()
	await launch()
	await create("Call")
	app.editor.toggle_all_outputs()
	await opened()
	app.open(path)
	await frames(5)
	await answer("Restore")
	check_eq(app.editor.model.param("camera", "fov"), 91.0, "restored")
	check_eq(Array(app.session.enabled_outputs()), ["virtual_camera", "browser_source"], "the output goes on")
	stop()


func test_discarding_keeps_the_running_outputs_recoverable() -> void:
	await start()
	var path := await create("Call")
	app.editor.model.set_param("camera", "fov", 91)
	app.write_recovery()
	crash()
	await launch()
	app.open(path)
	await frames(5)
	app.editor.toggle_all_outputs()
	await answer("Discard")
	var copy := ProjectStore.load_recovery(path, app.data_dir.path_join("recovery"))
	check_eq(copy.get("outputs"), {"virtual_camera": "virtual_camera", "browser_source": "browser_source"}, "the outputs are in the new copy")
	stop()


func test_other_project_during_a_call() -> void:
	await start()
	# Another project, where the Output node has another id.
	var second := ProjectLibrary.project_path(folder, "Second")
	ProjectLibrary.create(second, "background-blur")
	var text := FileAccess.get_file_as_string(second).replace('"output", "type"', '"cam_out", "type"')
	text = text.replace('["output", "video"]', '["cam_out", "video"]')
	text = text.replace('"id": "output"', '"id": "cam_out"')
	ProjectStore.write(second, text)
	var small := ProjectLibrary.project_path(folder, "Small")
	DirAccess.make_dir_recursive_absolute(small.get_base_dir())
	ProjectStore.write(small, text.replace('"width": 1280', '"width": 640'))

	await create("First")
	app.editor.toggle_all_outputs()
	await opened()
	output.controls.clear()
	app.open(second)
	await frames(5)
	check(dialog() == null, "the same format, no question")
	check_eq(Array(app.session.enabled_outputs()), ["virtual_camera", "browser_source"], "the output goes on")
	check_eq(app.session.output("virtual_camera").state, Session.OutputState.ON, "it was not off")
	await until(func() -> bool: return not output.of_type("open").is_empty())
	check(output.of_type("close").is_empty(), "the camera is not closed")
	check_eq(output.of_type("open")[0]["output"], "virtual_camera", "it is the same channel")

	# After a crash the camera must also stay open, although the node has another id.
	crash()
	output.controls.clear()
	await launch()
	check(app.restore_after_crash(app.crashed_project()), "restored")
	output.send({"type": "hello", "open": ["virtual_camera", "browser_source"]})
	await until(func() -> bool: return not output.of_type("open").is_empty())
	await frames(5)
	check(output.of_type("close").is_empty(), "the camera is not closed after a crash")
	check_eq(output.of_type("open")[0]["output"], "virtual_camera", "the channel is remembered")
	app.open(small)
	await frames(5)
	await answer("Cancel")
	check_eq(app.editor.model.path, second, "the project stays")
	app.open(small)
	await frames(5)
	check("640x720" in dialog().dialog_text, "the new format is named")
	await answer("Open project")
	check_eq(app.editor.model.path, small, "opened")
	stop()


func test_frame_panel() -> void:
	await start()
	await create("Call", "new-year")
	var editor := app.editor
	check(editor.frame_button.disabled, "nothing to frame")
	editor.graph.select_only(["mask", "blur"])
	editor.frame_button.pressed.emit()
	await frames(5)
	check(editor.frame.visible, "the panel of the new frame")
	editor.graph.frame_rename_requested.emit("frame")
	await frames(5)
	check(editor.frame.title_field.has_focus(), "renaming")
	editor.frame.title_field.text = "Background"
	editor.graph.select_only(["scene"])
	check(not editor.frame.visible, "another selection hides the panel")
	check_eq(editor.model.frame("frame")["title"], "Background", "the title is not lost")
	editor.graph.select_only([], ["frame"])
	editor.frame.colors["blue"].pressed.emit()
	check_eq(editor.model.frame("frame")["color"], "blue", "color")
	check_eq(editor.graph.frames["frame"].title, "Background", "on the canvas")
	editor.model.undo()
	editor.model.undo()
	editor.model.undo()
	check(not editor.frame.visible and editor.graph.frames.is_empty(), "undone")
	stop()


## Transparent places are black in the window and in the virtual camera.
func test_transparent_video_is_black_everywhere() -> void:
	await start()
	var path := ProjectLibrary.project_path(folder, "Logo")
	ProjectLibrary.create(path, "camera-only")
	var text := FileAccess.get_file_as_string(path)
	# A small frame fits into the socket of the fake output.
	text = text.replace('"width": 1280', '"width": 64').replace('"height": 720', '"height": 36')
	ProjectStore.write(path, text)
	app.open(path)
	await frames(5)
	var tall := Image.create_empty(300, 720, false, Image.FORMAT_RGBA8)
	tall.fill(Color.RED)
	tall.fill_rect(Rect2i(0, 0, 150, 720), Color.GREEN)
	var picture := path.get_base_dir().path_join("tall.png")
	tall.save_png(picture)
	var editor := app.editor
	var model := editor.model
	editor.graph.add_node("ImageSource", Vector2.ZERO)
	(editor.graph.views["image_source"] as NodeView).params["image"].value_edited.emit(picture)
	check(
		await until(func() -> bool: return model.param("image_source", "image") == "tall.png"), "chosen"
	)
	check_eq(model.param("image_source", "image"), "tall.png", "relative to the project")
	model.set_param("image_source", "fit", "contain")
	model.connect_ports("image_source", "video", "output", "video")
	editor.toggle_all_outputs()
	await opened()
	check(await until(func() -> bool: return not output.frames.is_empty()), "a frame")
	check_eq(output.frames[-1]["color"], Color.BLACK, "the corner in the virtual camera")
	for is_mirrored: bool in [true, false]:
		model.set_param("output", "mirror_preview", is_mirrored)
		for i in 10:
			await frames(5)
		await RenderingServer.frame_post_draw
		var window := tree.root.get_texture().get_image()
		var area := editor.preview.get_global_rect()
		var colors: Array[Color] = []
		for part: float in [0.1, 0.45, 0.55, 0.9]:
			colors.append(window.get_pixelv(Vector2i(area.position + area.size * Vector2(part, 0.5))))
		var left := Color.RED if is_mirrored else Color.GREEN
		var right := Color.GREEN if is_mirrored else Color.RED
		check_eq(colors, [Color.BLACK, left, right, Color.BLACK] as Array[Color], "mirror %s" % is_mirrored)
	stop()


func test_templates_fit_into_the_window() -> void:
	await start()
	var last: Control
	for button: Node in app.start.find_children("*", "Button", true, false):
		if button.text == "Open project...":
			last = button
	var bottom := last.get_global_rect().end.y
	check(bottom <= app.size.y, "%s of %s" % [bottom, app.size.y])
	stop()


func settings_window() -> SettingsWindow:
	await frames(5)
	check(app.settings_window != null and app.settings_window.visible, "the settings are open")
	return app.settings_window


func test_version_is_shown() -> void:
	await start()
	var number: String = ProjectSettings.get_setting("application/config/version")
	check(RegEx.create_from_string("^\\d+\\.\\d+\\.\\d+$").search(number) != null, "number " + number)
	check_eq(app.start.version_label.text, number, "the start screen")
	app.app_version = number + "+abc1234"  # as with --app-version from the launcher
	app.show_settings()
	var window := await settings_window()
	check_eq(window.version_label.text, number + "+abc1234", "the settings")
	window.close()
	stop()


func test_settings_window() -> void:
	await start()
	app.start.settings_button.pressed.emit()
	var window := await settings_window()
	var file := app.data_dir.path_join("settings.json")
	check(not FileAccess.file_exists(file), "opening writes nothing")

	(window.controls["open_last_project"] as CheckButton).button_pressed = true
	check_eq(AppSettings.open(file).get_value("open_last_project"), true, "a switch is saved at once")

	var port: LineEdit = window.controls["tracker_port"]
	port.text = "80"
	port.text_submitted.emit(port.text)
	check(window.errors["tracker_port"].visible, "a bad port is refused")
	check_eq(AppSettings.open(file).get_value("tracker_port"), 7710, "and not saved")
	port.text = "7711"
	window.commit_text("tracker_port")
	check("output port" in window.errors["tracker_port"].text, "a port of another process")
	port.text = "7720"
	window.commit_text("tracker_port")
	check(not window.errors["tracker_port"].visible, "a good port")
	check_eq(AppSettings.open(file).get_value("tracker_port"), 7720, "saved")
	var running: int = app.running["tracker_port"]
	check(window.restart_notes["tracker_port"].visible, "after a restart")
	var note := "Now %d, changes after a restart" % running
	check_eq(window.restart_notes["tracker_port"].text, note, "the port of this run")

	var device: LineEdit = window.controls["virtual_camera"]
	device.text = " Unity Video Capture "
	window.close()
	await frames(5)
	check(app.settings_window == null, "closed")
	check_eq(app.session.virtual_camera, "Unity Video Capture", "the typed text is kept on close")

	var key := InputEventKey.new()
	key.keycode = KEY_COMMA
	key.ctrl_pressed = true
	key.pressed = true
	app._unhandled_key_input(key)
	window = await settings_window()
	check_eq((window.controls["virtual_camera"] as LineEdit).text, "Unity Video Capture", "shown again")
	window.reset_button.pressed.emit()
	await frames(5)
	await answer("Reset")
	check_eq(app.settings.get_value("tracker_port"), 7710, "reset")
	check_eq((window.controls["tracker_port"] as LineEdit).text, "7710", "the field shows the reset")
	check_eq(app.session.virtual_camera, "", "the reset is applied")
	window.close()
	stop()


func test_microphone_is_chosen_in_the_node() -> void:
	await start()
	await create("Voice", "camera-only")
	var model := app.editor.model
	var id := model.add_node("AudioMicrophone", Vector2(300, 0))
	await frames(3)
	var list: MicrophoneList = app.editor.graph.views[id].microphones
	check_eq(list.text, "System default", "the microphone of the system")
	for i in list.item_count:
		if list.get_item_metadata(i) == Microphone.OFF:
			list.select(i)
			list.item_selected.emit(i)
			break
	check_eq(app.settings.get_value("microphone"), Microphone.OFF, "saved in the settings")
	check_eq(app.editor.live_show.microphone.choice, Microphone.OFF, "at once")

	app.show_settings()
	var window := await settings_window()
	check_eq((window.controls["microphone"] as OptionButton).text, "Off", "the settings show it")
	window.commit("microphone", "Unplugged")
	check_eq(list.text, "Unplugged (not connected)", "the node follows the settings")
	window.close()
	list.get_popup().about_to_popup.emit()
	check_eq(list.text, "Unplugged (not connected)", "opening the list keeps the choice")

	model.undo()
	await frames(3)
	check_eq(app.settings.get_value("microphone"), "Unplugged", "not in the history of the project")
	model.redo()
	await frames(3)
	check_eq(app.editor.graph.views[id].microphones.text, "Unplugged (not connected)", "a new node")
	stop()


func test_settings_take_effect() -> void:
	await start()
	var path := await create("Call")
	app.show_start()
	app.show_settings()
	var window := await settings_window()

	# The tracker lists the cameras when the window opens.
	var asked := func() -> bool: return not tracker.of_type("list_cameras").is_empty()
	check(await until(asked), "asked")
	var listed := [{"index": 0, "name": "FaceTime HD"}, {"index": 1, "name": "Logitech C920"}]
	tracker.send({"type": "cameras", "cameras": listed})
	var cameras: OptionButton = window.controls["camera"]
	check(await until(func() -> bool: return cameras.item_count == 3), "the cameras are listed")
	cameras.select(2)
	cameras.item_selected.emit(2)
	check_eq(app.settings.get_value("camera"), "Logitech C920", "the camera is saved")

	var microphones: OptionButton = window.controls["microphone"]
	check_eq(microphones.text, "System default", "the microphone of the system")
	microphones.item_selected.emit(microphones.item_count - 1)
	check_eq(app.settings.get_value("microphone"), Microphone.OFF, "the microphone is forbidden")
	check_eq(app.editor.live_show.microphone.choice, Microphone.OFF, "at once")

	var folder_field: LineEdit = window.controls["projects_folder"]
	folder_field.text = folder
	window.commit_text("projects_folder")
	check_eq(app.start.folder_field.text, folder, "the start screen suggests the folder")

	(window.controls["start_outputs"] as CheckButton).button_pressed = true
	var scales: OptionButton = window.controls["interface_scale"]
	scales.item_selected.emit(2)
	check_eq(app.get_window().content_scale_factor, 1.5, "the interface is bigger at once")
	scales.item_selected.emit(0)
	check_eq(app.get_window().content_scale_factor, 1.0, "and back")
	window.close()

	tracker.controls.clear()
	app.open(path)
	await frames(5)
	check(app.editor.visible, "opened")
	var configured := func() -> bool: return not tracker.of_type("configure").is_empty()
	check(await until(configured), "configured")
	check_eq(tracker.of_type("configure")[-1]["camera"], "Logitech C920", "the camera of the settings")
	check(not app.editor.model.is_modified(), "the project is not changed")
	check("Logitech C920" in app.editor.graph.views["camera"].note_text(), "the Camera node tells it")
	check_eq(
		Array(app.session.enabled_outputs()), ["virtual_camera", "browser_source"], "the outputs start by themselves"
	)

	# The next start opens the last project.
	app.settings.set_value("open_last_project", true)
	crash()
	await launch()
	app.open_at_start({})
	await frames(5)
	check(app.editor.visible, "the last project is open")
	check_eq(app.editor.model.path, path.simplify_path(), "that one")
	app.show_start()
	DirAccess.remove_absolute(path)
	crash()
	await launch()
	app.open_at_start({})
	await frames(5)
	check(app.start.visible, "a missing project leaves the start screen")
	stop()


func test_format_of_the_output() -> void:
	await start()
	await create("Call")
	var editor := app.editor
	var format := editor.format
	check_eq(format.size_list.text, "1280×720", "the size of the project")
	check_eq(format.rate_list.text, "30 fps", "the rate of the project")
	var hd := FormatPanel.SIZES.find(Vector2i(1920, 1080))
	format.size_list.item_selected.emit(hd)
	check_eq(editor.model.project.size, Vector2i(1920, 1080), "without outputs nobody asks")
	check_eq(format.size_list.text, "1920×1080", "the list")
	editor.model.undo()
	check_eq(format.size_list.text, "1280×720", "one step of the history")

	editor.toggle_all_outputs()
	await opened()
	output.controls.clear()
	format.rate_list.item_selected.emit(FormatPanel.RATES.find(60))
	check_eq(int(editor.model.project.fps), 30, "nothing changes before the answer")
	check_eq(format.rate_list.text, "30 fps", "neither does the list")
	await answer("Change")
	check_eq(int(editor.model.project.fps), 60, "changed")
	check(await until(func() -> bool: return not output.of_type("open").is_empty()), "opened again")
	check_eq(output.of_type("open")[-1]["fps"], 60.0, "with the new rate")
	stop()


func test_photo_and_video() -> void:
	await start()
	await create("Call")
	var editor := app.editor
	var panel := editor.captures
	app.settings.set_value("captures_folder", folder)
	check_eq(app.session.captures_folder, folder, "the folder of the settings")
	check(app.settings.set_value("captures_folder", "videos") != "", "a relative folder is refused")

	panel.record_button.pressed.emit()
	check_eq(panel.record_button.text, "Stop 00:00", "button")
	check_eq(editor.start_button.text, "Start all", "the outputs are still off")
	await until(func() -> bool: return not output.of_type("open").is_empty())
	var video := folder.path_join("Call.mp4")
	output.send({"type": "ack", "of": "open", "output": "recording", "device": video})
	check(await until(func() -> bool: return panel.status.text == "Call.mp4"), "the file is shown")
	app.session.output(Session.RECORDING).started_ms -= 3_725_000
	await frames(2)
	check_eq(editor.record_button.text, "REC 1:02:05", "the time is in the header")

	# A crash of the window: the file goes on.
	app.write_recovery()
	crash()
	await launch()
	check_eq(app.crashed_project(), ProjectLibrary.project_path(folder, "Call").simplify_path(), "crashed")
	output.controls.clear()
	check(app.restore_after_crash(app.crashed_project()), "restored")
	check(app.session.is_recording(), "the recording goes on")
	editor = app.editor
	panel = editor.captures

	output.send({"type": "error", "output": "recording", "message": "No space left on device"})
	check(await until(func() -> bool: return panel.card.visible), "the error")
	check_eq(panel.card.text.text, "No space left on device", "its text")
	check_eq(panel.record_button.text, "Record", "ready to record again")
	check_eq(editor._status.text, "The video is not recorded", "in the header")
	panel.record_button.pressed.emit()
	check(not panel.card.visible and app.session.is_recording(), "again")

	editor.model.remove_nodes(["output"])
	check(not app.session.is_recording(), "stopped")
	check(panel.record_button.disabled and panel.photo_button.disabled, "nothing to capture")
	stop()


## A picture outside of the project.
func picture(path: String, color := Color.RED) -> String:
	var full := folder.path_join(path)
	DirAccess.make_dir_recursive_absolute(full.get_base_dir())
	var image := Image.create_empty(8, 8, false, Image.FORMAT_RGBA8)
	image.fill(color)
	image.save_png(full)
	return full


func drop(paths: Array) -> void:
	tree.root.files_dropped.emit(PackedStringArray(paths))
	await frames(3)


func imported() -> void:
	var files := app.editor.model.files
	check(await until(func() -> bool: return not files.is_busy()), "the import ends")
	await frames(3)


func objects() -> Array:
	return Array(app.editor.model.scenes.objects(app.editor.scene.edit.scene))


func test_drop_files() -> void:
	await start()
	var path := await create("Drop", "new-year")
	var editor := app.editor
	var card := editor.import_card
	var logo := picture("My files/λογο 1.png")
	var tree_file := folder.path_join("My files/tree.glb")
	DirAccess.copy_absolute("res://assets/models/christmas_tree.glb", tree_file)
	var before := editor.model.to_text()
	await drop([logo])
	check("Scene" in card.text(), "another tab: %s" % card.text())
	check(not card.undo.visible and editor.model.to_text() == before, "nothing is added")

	editor.show_tab(EditorScreen.Tab.SCENE)
	var count := objects().size()
	var song := Files.tone(folder.path_join("My files/song.wav"))
	await drop([logo, song, tree_file])
	await imported()
	check_eq(objects().size(), count + 3, "three objects")
	var text := editor.model.to_text()
	check("\"assets/λογο 1.png\"" in text and "\"assets/tree.glb\"" in text, "relative paths")
	check("Added λογο 1.png, song.wav and tree.glb. Copied to assets/." in card.text(), card.text())
	check_eq(objects().filter(func(item: Dictionary) -> bool: return item["type"] == "sound").size(), 1, "a sound")
	check(card.undo.is_visible_in_tree(), "Undo in the message")
	card.undo.pressed.emit()
	await frames(3)
	check_eq(editor.model.to_text(), before, "one step of the history")
	check(not card.visible, "the message is gone")
	check(FileAccess.file_exists(path.get_base_dir().path_join("assets/tree.glb")), "the copy stays")

	await drop([logo])
	await imported()
	check(card.visible and not "Copied" in card.text(), "it is there already: %s" % card.text())
	editor.scene.edit.add("light")
	await frames(3)
	check(not card.visible, "a new edit hides the message")
	await drop([folder.path_join("notes.txt")])
	check(card.visible and not card.undo.visible, "only an unsupported file")

	for id in editor.model.node_ids():
		if editor.model.node_type(id) == "SceneRender":
			editor.model.remove_nodes([id])
	for id in editor.model.scenes.ids():
		editor.model.scenes.remove_scene(id)
	await frames(3)
	check_eq(editor.scene.edit.scene, "", "no scene")
	before = editor.model.to_text()
	await drop([logo])
	check("scene first" in card.text() and editor.model.to_text() == before, "no scene: %s" % card.text())
	stop()


func sound_ids() -> Array:
	return Array(app.editor.model.node_ids()).filter(
		func(id: String) -> bool: return app.editor.model.node_type(id) == "AudioFile"
	)


func test_drop_sounds() -> void:
	await start()
	var path := await create("Sounds", "new-year")
	var editor := app.editor
	var model := editor.model
	var card := editor.import_card
	var bell := Files.tone(folder.path_join("My files/bell.wav"), 0.2)
	var gong := Files.tone(folder.path_join("My files/gong.wav"), 0.3, 0.3)
	var logo := picture("My files/logo.png")
	var before := model.to_text()
	var at: Array[Vector2] = [Vector2(200, 150)]  # a point of the graph
	editor.pointer = func() -> Vector2: return at[0]
	await drop([bell, logo, gong])
	await imported()
	var ids := sound_ids()
	check_eq(ids.size(), 2, "a node for each sound")
	if ids.size() == 2:
		check_eq(model.param(ids[0], "file"), "assets/bell.wav", "the first file")
		check_eq(model.param(ids[1], "file"), "assets/gong.wav", "the second file")
		var place := model.node_position(ids[0])
		check(place.distance_to(editor.graph.to_graph(at[0])) < 2.0, "at the pointer: %s" % place)
		var views := editor.graph.views
		check(
			not Rect2(views[ids[0]].position_offset, views[ids[0]].size).intersects(
				Rect2(views[ids[1]].position_offset, views[ids[1]].size)
			), "one below the other"
		)
	check("Added bell.wav and gong.wav. Copied to assets/." in card.text(), card.text())
	check("logo.png" in card.text() and "Scene" in card.text(), "the other file: %s" % card.text())
	model.undo()
	check_eq(model.to_text(), before, "one step of the history")
	model.redo()
	await frames(3)

	at[0] = (
		(editor.graph.views[ids[0]].position_offset + Vector2(20, 60)) * editor.graph.zoom
		- editor.graph.scroll_offset
	)
	before = model.to_text()
	await drop([gong])
	await imported()
	check_eq(sound_ids(), ids, "no new node")
	check_eq(model.param(ids[0], "file"), "assets/gong.wav", "the file is replaced")
	model.undo()
	check_eq(model.to_text(), before, "one step too")

	at[0] = Vector2(-500, -500)
	await drop([bell])
	await imported()
	check_eq(sound_ids().size(), 3, "a wrong pointer")
	var middle := editor.graph.to_graph(editor.graph.size / 2.0)
	check(model.node_position(sound_ids()[-1]).distance_to(middle) < 2.0, "in the middle")
	stop()


## The real buttons with the real sound. The source is a file, so no microphone opens.
func test_sound_nodes_play_listen_and_record() -> void:
	await start()
	await create("Sounds", "camera-only")
	var editor := app.editor
	var model := editor.model
	var sound := editor.live_show.sound
	editor.pointer = func() -> Vector2: return Vector2(200, 150)
	var tones: PackedStringArray = [Files.tone(folder.path_join("My files/tone 1.wav"), 0.5)]
	for name: String in ["beep.mp3", "beep.ogg"]:
		var path := folder.path_join("My files/" + name)
		var file := FileAccess.open(path, FileAccess.WRITE)
		file.store_buffer(FileAccess.get_file_as_bytes("res://tests/sounds/" + name))
		file.close()
		tones.append(path)
	for path in tones:
		await drop([path])
		await imported()
		var id: String = sound_ids()[-1]
		model.set_param(id, "loop", true)
		var look := model.add_node("AudioPreview", Vector2(300, 0))
		var take := model.add_node("AudioRecorder", Vector2(600, 0))
		model.connect_ports(id, "audio", look, "audio")
		model.connect_ports(look, "audio", take, "audio")
		await frames(3)
		check_eq(Array(model.errors), [], "correct")
		var views := editor.graph.views
		var name := path.get_file()
		views[look].sound_panel.button.pressed.emit()
		views[id].sound_panel.button.pressed.emit()
		check(await until(func() -> bool: return sound.levels().get(look, -INF) > -40.0), "%s sounds" % name)
		check_eq(views[look].sound_panel.button.text, "Stop listening", "it is on")
		views[look].sound_panel.button.pressed.emit()
		check_eq(sound.listening, [] as Array[String], "it is off")
		views[take].sound_panel.button.pressed.emit()
		check(await until(func() -> bool: return sound.recorded_s(take) > 0.3), "%s is recorded" % name)
		views[take].sound_panel.button.pressed.emit()
		views[id].sound_panel.button.pressed.emit()
		await frames(3)
		check_eq(views[take].error_text(), "", "no error")
		var count := sound_ids().size()
		views[take].sound_panel.use_take.pressed.emit()
		await imported()
		check_eq(sound_ids().size(), count + 1, "the take is a node")
		var stream := SoundFiles.read(model.files.resolve(model.param(sound_ids()[-1], "file")))
		check(stream != null and stream.get_length() > 0.2, "with sound")
		check(not sound.is_running(), "all is off")
	check(not editor.live_show.microphone.is_on, "no microphone")

	# A node without an input is an error, so the new nodes do not get to the runner.
	model.add_node("AudioPreview", Vector2(900, 0))
	var late := model.add_node("AudioPreview", Vector2(900, 300))
	model.connect_ports(sound_ids()[0], "audio", late, "audio")
	await frames(3)
	editor.graph.views[late].sound_panel.button.pressed.emit()
	check_eq(editor.graph.views[late].error_text(), SoundNodes.NOT_YET, "why it is silent")
	stop()


func test_file_with_a_taken_name() -> void:
	await start()
	var path := await create("Same", "new-year")
	var assets := path.get_base_dir().path_join("assets")
	var editor := app.editor
	editor.show_tab(EditorScreen.Tab.SCENE)
	await drop([picture("a/logo.png")])
	await imported()
	var other := picture("b/logo.png", Color.BLUE)
	var third := picture("b/third.png")
	var count := objects().size()
	var is_asked := func() -> bool: return dialog() != null

	# Closed: only this file is left out.
	await drop([other, third])
	check(await until(is_asked), "asked")
	var question := dialog()
	question.hide()
	question.canceled.emit()
	await imported()
	check_eq(objects().size(), count + 1, "the other file is added")
	check_eq(DirAccess.get_files_at(assets), PackedStringArray(["logo.png", "third.png"]), "files")

	for button: String in ["Keep both, as logo 2.png", "Use the one in the project", "Replace"]:
		var old := FileAccess.get_sha256(assets.path_join("logo.png"))
		await drop([other])
		check(await until(is_asked), "asked")
		await answer(button)
		await imported()
		count += 1
		check_eq(objects().size(), count + 1, button)
		var is_kept := FileAccess.get_sha256(assets.path_join("logo.png")) == old
		check_eq(is_kept, button != "Replace", "the old file after '%s'" % button)
	check_eq(DirAccess.get_files_at(assets).size(), 3, "no temporary files")
	var file := assets.path_join("logo.png")
	for runtime: SceneRuntime in [editor.scene.runtime, app.session.live.stage.runtimes[editor.scene.edit.scene]]:
		var colors: Array = []
		for object: SceneObject in runtime.objects.values():
			if object.type == "image" and object.data["image"] == file:
				colors.append((object.content as Sprite2D).texture.get_image().get_pixel(1, 1))
		check(colors.size() >= 2, "objects with the replaced file")
		check(colors.all(func(color: Color) -> bool: return color == Color.BLUE), "new: %s" % [colors])
	stop()


func test_cancel_an_import() -> void:
	await start()
	await create("Cancel", "new-year")
	var editor := app.editor
	editor.show_tab(EditorScreen.Tab.SCENE)
	var hero := folder.path_join("hero.vrm")
	var file := FileAccess.open(hero, FileAccess.WRITE)
	var block := PackedByteArray()
	block.resize(1 << 22)
	for i in 2:
		file.store_buffer(block)
	file.close()
	var before := editor.model.to_text()
	ProjectFiles.is_held = true  # the disk may be faster than a frame
	await drop([hero])
	var card := editor.import_card
	check(await until(func() -> bool: return "Copying hero.vrm" in card.text()), "progress is shown")
	check(card.cancel.is_visible_in_tree(), "Cancel")
	card.cancel.pressed.emit()
	ProjectFiles.is_held = false
	await frames(3)
	check(not card.visible, "the card is gone")
	check_eq(editor.model.to_text(), before, "nothing is added")
	var assets := editor.model.path.get_base_dir().path_join("assets")
	check(await until(func() -> bool: return not DirAccess.dir_exists_absolute(assets)), "nothing is left")

	# The question about a file goes away with the project.
	await drop([picture("a/logo.png")])
	await imported()
	await drop([picture("b/logo.png", Color.BLUE)])
	check(await until(func() -> bool: return dialog() != null), "asked")
	app.show_start()
	await frames(3)
	check(dialog() == null, "no question on the start screen")
	check_eq(AssetCache.size(), 0, "the files of a closed project are forgotten")
	stop()


func unzip(path: String) -> Dictionary:
	var reader := ZIPReader.new()
	check_eq(reader.open(path), OK, "the archive opens")
	var result := {}
	for name in reader.get_files():
		if not name.ends_with("/"):
			result[name] = reader.read_file(name).get_string_from_utf8()
	reader.close()
	return result


func labels(node: Node) -> String:
	var texts: PackedStringArray = []
	for label: Label in node.find_children("*", "Label", true, false):
		if label.is_visible_in_tree():
			texts.append(label.text)
	return "\n".join(texts)


func test_project_menu() -> void:
	await start()
	await create("A project with a name of 32 lett")
	var bar := app.editor.project_menu.get_parent() as HBoxContainer
	var popup := app.editor.project_menu.get_popup()
	check_eq(popup.get_item_text(0), "Export project...", "export")
	var shown: Array = []
	app.editor.model.files.show_in_system = shown.append
	popup.index_pressed.emit(1)
	check_eq(shown, [app.editor.model.path], "show in folder")
	# Before the menu, the name was a text and the gaps were 8 pixels.
	for tab: EditorScreen.Tab in EditorScreen.Tab.values():
		app.editor.show_tab(tab)
		var old := AppTheme.label(app.editor.project_menu.text, 14, 500)
		var visible := bar.get_children().filter(func(child: Control) -> bool: return child.visible).size()
		var width := bar.get_combined_minimum_size().x
		var before := (
			width - app.editor.project_menu.get_combined_minimum_size().x + old.get_combined_minimum_size().x
			+ (visible - 1) * (8 - EditorScreen.HEADER_GAP)
		)
		check(width <= before, "the header is not wider: %s, %s" % [width, before])
		old.free()
	await stop()


func test_export() -> void:
	await start()
	var path := await create("Stream", "new-year")
	var project := path.get_base_dir()
	app.editor.open_scene(app.editor.model.scenes.ids()[0])
	picture("away/logo.png")
	await drop([folder.path_join("away/logo.png")])
	await imported()
	picture("Stream/assets/spare.png")
	check_eq(app.editor.save(), "", "saved")
	app.editor.scene.edit.select("")
	check(app.editor.scene.edit.create_script_file(), "a script")
	await frames(5)
	app.editor.scene.code.current().code.text = "local a = 1\nlocal b = \"C:/Users/me/flag.png\""
	var on_disk := FileAccess.get_file_as_string(path)
	var dialog := app.editor.export_project()
	await frames(5)
	var text := labels(dialog)
	check("assets/logo.png" in text and "Stream.vtube" in text and "3 items" in text, "the list: " + text)
	check("Not included" in text and "assets/spare.png" in text, "what is left out")
	check(".lua, line 2: C:/Users/me/flag.png" in text, "the path in the script")
	check(dialog.export_button.visible and not dialog.owner_button.visible, "it can be exported")
	dialog.write(folder.path_join("Stream.zip"))
	check(await until(func() -> bool: return not is_instance_valid(dialog)), "the window closes")
	check_eq(app.editor.import_card.text(), "Exported Stream.zip.", "the message")
	var files := unzip(folder.path_join("Stream.zip"))
	check_eq(files.size(), 3, "files: %s" % [files.keys()])
	check("local b" in str(files), "the code that is not saved")
	check("scripts/" in files["Stream/Stream.vtube"], "the project that is not saved")
	check_eq(FileAccess.get_file_as_string(path), on_disk, "the file on the disk is the same")
	check(app.editor.unsaved_files().size() == 2, "still not saved: %s" % [app.editor.unsaved_files()])

	# The name without an extension leads to a file that is there.
	dialog = app.editor.export_project()
	dialog.choose(folder.path_join("Stream"))
	await frames(3)
	check(not dialog.is_writing(), "a question first")
	await answer("Replace")
	check(await until(func() -> bool: return not is_instance_valid(dialog)), "written again")
	dialog = app.editor.export_project()
	dialog.write(folder.path_join("nowhere/a.zip"))
	check(await until(func() -> bool: return not dialog.is_writing()), "fails")
	check("a.zip" in labels(dialog) and dialog.export_button.visible, "why, and another try: " + labels(dialog))
	dialog.cancel_button.pressed.emit()
	await frames(3)
	check(not is_instance_valid(dialog), "closed")
	await stop()


func test_export_with_a_missing_file() -> void:
	await start()
	var path := await create("Stream", "new-year")
	app.editor.open_scene(app.editor.model.scenes.ids()[0])
	await drop([picture("away/logo.png")])
	await imported()
	var logo := app.editor.scene.edit.selected
	app.editor.scene.edit.select("")
	app.editor.show_tab(EditorScreen.Tab.PIPELINE)
	DirAccess.remove_absolute(path.get_base_dir().path_join("assets/logo.png"))
	var dialog := app.editor.export_project()
	await frames(3)
	check("1 file was not found" in labels(dialog) and "assets/logo.png" in labels(dialog), labels(dialog))
	check(not dialog.export_button.visible, "no export")
	dialog.owner_button.pressed.emit()
	await frames(5)
	check(app.editor.scene.visible and app.editor.scene.edit.selected == logo, "the object is shown")
	check(not is_instance_valid(dialog), "closed")
	await stop()


func test_bottom_panel_is_remembered() -> void:
	await start()
	await create("a")
	app.editor.show_tab(EditorScreen.Tab.SCENE)
	await frames(3)
	var bottom := app.editor.scene.bottom
	check(not bottom.is_open("Assets"), "closed at first")
	bottom.buttons["Assets"].pressed.emit()
	await frames(5)
	check(app.editor.scene.panel.size.x >= 260 and bottom.is_open("Assets"), "open")
	app.free()
	tracker.stream = null
	output.stream = null
	await launch()
	check(not app.editor.bottom.is_open("Assets"), "not next to the graph")
	app.editor.show_tab(EditorScreen.Tab.SCENE)
	check(app.editor.scene.bottom.is_open("Assets"), "after a restart")
	app.editor.scene.bottom.buttons["Assets"].pressed.emit()
	check_eq(app.settings.get_value("bottom_panel")["is_open"], false, "closed again")
	await stop()


func test_models_are_not_drawn_during_a_call() -> void:
	await start()
	await create("a")
	var thumbnails := app.editor.model.files.thumbnails
	check(not thumbnails.holds_models, "at first")
	app.editor.toggle_all_outputs()
	await opened()
	check(thumbnails.holds_models, "during a call")
	app.editor.toggle_all_outputs()
	await frames(3)
	check(not thumbnails.holds_models, "after it")
	await stop()
