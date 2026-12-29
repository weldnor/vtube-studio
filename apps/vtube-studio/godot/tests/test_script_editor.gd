extends AppCase
## The view "Script" and the field "Script" in the running application, with real keys.

var scene: SceneEditor
var code: ScriptView
var model: ProjectModel


## A project of the template "New Year" with the open "Scene" tab and the selected tree.
func begin() -> void:
	await start()
	await create("Party", "new-year")
	model = app.editor.model
	scene = app.editor.scene
	code = scene.code
	app.editor.show_tab(EditorScreen.Tab.SCENE)
	scene.edit.select("tree")
	await frames()


func script_file(name: String) -> String:
	return model.path.get_base_dir().path_join("scripts").path_join(name)


func read(name: String) -> String:
	return FileAccess.get_file_as_string(script_file(name))


func write(name: String, text: String) -> void:
	DirAccess.make_dir_recursive_absolute(script_file("").trim_suffix("/"))
	var file := FileAccess.open(script_file(name), FileAccess.WRITE)
	file.store_string(text)
	file.close()


## Gives the object, or the scene when it is empty, a script with this text.
func give(object: String, name: String, text: String) -> void:
	write(name, text)
	scene.edit.select(object)
	scene.edit.assign_script(script_file(name))
	await frames()


func value(object: String, field: String) -> Variant:
	return app.session.live.stage.runtimes["main"].objects[object].data[field]


func script_of(object: String) -> Variant:
	return model.scenes.object_value("main", object, "script")


func type(text: String) -> void:
	code.current().code.insert_text_at_caret(text)
	await frames()


## The tree has the button of the script at the object.
func has_icon(object: String) -> bool:
	return scene.panel.items[object].get_button_by_id(2, SceneTreePanel.SCRIPT_BUTTON) >= 0


func test_new_script_and_undo() -> void:
	await begin()
	var title := model.scenes.object_title("main", "tree").to_snake_case().replace(" ", "_")
	write(title + ".lua", "-- of somebody else")
	check(not has_icon("tree"), "no icon yet")
	scene.inspector.script_field.new_button.pressed.emit()
	await frames()
	check_eq(script_of("tree"), "scripts/%s_2.lua" % title, "a free name")
	check_eq(read(title + ".lua"), "-- of somebody else", "the other file")
	check("function update(dt)" in read(title + "_2.lua"), "the beginning of a script")
	check(code.visible and code.current().code.has_focus(), "the code is open")
	check(has_icon("tree"), "icon")
	await frames(20)
	check_eq(app.editor.live_show.scripts.entries.size(), 0, "it works")
	model.undo()
	await frames()
	check_eq(script_of("tree"), "", "no script")
	check(FileAccess.file_exists(script_file(title + "_2.lua")), "the file stays")
	check(code.empty.is_visible_in_tree() and not code.save_button.visible, "nothing to edit")
	check(not has_icon("tree"), "no icon")
	stop()


func test_the_field_of_the_scene() -> void:
	await begin()
	await give("", "party.lua", "function start() self.ambient = 3 end")
	check_eq(model.scenes.value("main", "script"), "scripts/party.lua", "relative")
	await until(func() -> bool:
		return app.session.live.stage.runtimes["main"].data["ambient"] == 3.0
	)
	check_eq(app.session.live.stage.runtimes["main"].data["ambient"], 3.0, "it works")
	check(scene.panel.settings_script.visible, "icon")
	var field := scene.inspector.script_field
	check_eq(field.list.get_item_text(field.list.selected), "scripts/party.lua", "chosen")
	field.list.item_selected.emit(0)
	await frames()
	check_eq(model.scenes.value("main", "script"), "", "None")
	check(FileAccess.file_exists(script_file("party.lua")), "the file stays")
	check(not scene.panel.settings_script.visible, "no icon")
	stop()


func test_a_script_from_elsewhere() -> void:
	await begin()
	var far := folder.path_join("far.lua")
	var file := FileAccess.open(far, FileAccess.WRITE)
	file.store_string("-- far\n")
	file.close()
	var before := model.to_text()
	scene.edit.assign_script(far)
	scene.edit.select("hat")  # the script is for what was selected
	check(await until(func() -> bool: return script_of("tree") == "scripts/far.lua"), "copied")
	check_eq(read("far.lua"), "-- far\n", "the content")
	check(FileAccess.file_exists(far), "the original stays")
	check_eq(script_of("hat"), "", "not for another object")
	model.undo()
	check_eq(model.to_text(), before, "one step")
	check(FileAccess.file_exists(script_file("far.lua")), "the file stays")

	# The list of the field.
	var shown: Array = []
	model.files.show_in_system = shown.append
	var field := scene.inspector.script_field
	var item := func(text: String) -> int:
		return range(field.list.item_count).filter(
			func(i: int) -> bool: return field.list.get_item_text(i) == text
		)[0]
	check(field.list.is_item_disabled(item.call(ScriptField.SHOW_IN_FOLDER)), "nothing to show")
	field.list.item_selected.emit(item.call("scripts/far.lua"))
	await frames()
	check_eq(script_of("hat"), "scripts/far.lua", "chosen in the list")
	field.list.item_selected.emit(item.call(ScriptField.SHOW_IN_FOLDER))
	check_eq(shown, [script_file("far.lua")], "its folder")
	check_eq(script_of("hat"), "scripts/far.lua", "it stays")

	# A project may have a path that leads out of its folder.
	model.scenes.set_object_value("main", "tree", "script", far)
	scene.edit.select("tree")
	await frames()
	var note: OutsideNote = scene.inspector.outside["script"]
	check_eq(note.path(), far, "warned")
	note.copy.pressed.emit()
	check(await until(func() -> bool: return script_of("tree") == "scripts/far.lua"), "copied")
	await frames()
	check(not note.is_visible_in_tree(), "no warning")
	stop()


func test_the_view_follows_the_selection() -> void:
	await begin()
	await give("tree", "tree.lua", "-- tree\n")
	await give("hat", "hat.lua", "-- hat\n")
	scene.script_button.pressed.emit()
	await frames()
	check_eq(code.current().code.text, "-- hat\n", "the selected object")
	check(not scene.view_3d.visible and not scene.view_2d.visible, "instead of the scene")
	await type("typed ")
	scene.edit.select("tree")
	await frames()
	check(code.is_visible_in_tree(), "the view stays")
	check_eq(code.current().code.text, "-- tree\n", "another object")
	scene.edit.select("hat")
	await frames()
	check_eq(code.current().code.text, "typed -- hat\n", "the typed text is not lost")
	check_eq(read("hat.lua"), "-- hat\n", "and not saved")
	scene.edit.select("camera")
	await frames()
	check(code.empty.is_visible_in_tree(), "no script")
	check(code.new_button.is_visible_in_tree() and code.choose_button.is_visible_in_tree(), "buttons")
	scene.mode_buttons[false].pressed.emit()
	check(scene.view_3d.visible and not code.visible, "back to 3D")
	stop()


## Colors of the line at the letters.
func colors(line: String, places: Array) -> Array:
	var edit: CodeEdit = app.editor.scene.code.call("_create_code")
	edit.text = line
	app.add_child(edit)
	var found := edit.syntax_highlighter.get_line_syntax_highlighting(edit.get_line_count() - 1)
	var result := places.map(
		func(place: int) -> Color:
			var color := AppTheme.TEXT
			for start: int in found:
				if start <= place:
					color = found[start].get("color", AppTheme.TEXT)
			return color
	)
	edit.free()
	return result


func test_colors() -> void:
	await start()
	var line := "local s = \"end -- no\" -- end"
	check_eq(
		colors(line, [0, 6, 11, 15, 19, 26]),
		[
			AppTheme.CODE_KEYWORD, AppTheme.TEXT, AppTheme.CODE_STRING, AppTheme.CODE_STRING,
			AppTheme.CODE_STRING, AppTheme.CODE_COMMENT,
		],
		line
	)
	check_eq(
		colors("self.x = 12 + node('end')", [0, 9, 14, 20]),
		[AppTheme.CODE_NAME, AppTheme.CODE_NUMBER, AppTheme.CODE_NAME, AppTheme.CODE_STRING], "names"
	)
	check_eq(colors("--[[ a\nlocal ]] end", [0, 9]), [AppTheme.CODE_COMMENT, AppTheme.CODE_KEYWORD], "long")
	check_eq(colors("s = [[ a\nlocal ]] end", [0, 9]), [AppTheme.CODE_STRING, AppTheme.CODE_KEYWORD], "text")
	stop()


func test_keys_in_the_code() -> void:
	await begin()
	await give("tree", "tree.lua", "function start() self.scale = 2 end")
	await until(func() -> bool: return value("tree", "scale") == 2.0)
	model.save()
	model.scenes.set_object_value("main", "hat", "scale", 1.5)
	scene.open_script()
	await frames()
	var saved := FileAccess.get_file_as_string(model.path)
	code.current().code.text = ""
	await type("function start() self.scale = 3 end")
	check(not code.save_button.disabled, "there is something to save")
	await frames(20)
	check_eq(value("tree", "scale"), 2.0, "not on air yet")
	await key(KEY_Z, true)
	check(code.current().code.text != "function start() self.scale = 3 end", "the text is undone")
	check_eq(model.scenes.object_value("main", "hat", "scale"), 1.5, "the scene is not")
	code.current().code.text = "function start() self.scale = 3 end"
	await key(KEY_S, true)
	check_eq(read("tree.lua"), "function start() self.scale = 3 end", "saved")
	check_eq(FileAccess.get_file_as_string(model.path), saved, "the project is not saved")
	check(code.save_button.disabled, "nothing to save")
	check(await until(func() -> bool: return value("tree", "scale") == 3.0), "on air")
	check(model.is_modified(), "the project has changes still")
	await key(KEY_X)
	check(not model.scenes.object("main", "tree").is_empty(), "a letter deletes nothing")
	stop()


func test_search() -> void:
	await begin()
	await give("tree", "tree.lua", "-- one\nlocal two = 1\nlocal one = 2\n")
	scene.open_script()
	await frames()
	await key(KEY_F, true)
	check(code.search.visible and code.search_field.has_focus(), "the field is open")
	code.search_field.text = "one"
	await key(KEY_ENTER)
	var edit := code.current().code
	check_eq([edit.get_selected_text(), edit.get_selection_from_line()], ["one", 0], "the first")
	await key(KEY_ENTER)
	check_eq(edit.get_selection_from_line(), 2, "the second")
	await key(KEY_ENTER)
	check_eq(edit.get_selection_from_line(), 0, "around the end")
	code.find_next(true)
	check_eq(edit.get_selection_from_line(), 2, "back")
	await key(KEY_ESCAPE)
	check(not code.search.visible and edit.has_focus(), "back in the code")
	stop()


func test_closing_with_changes() -> void:
	await begin()
	await give("tree", "tree.lua", "-- old")
	model.save()
	scene.open_script()
	await frames()
	await type("-- new")
	var done: Array = []
	app.guard_changes(func() -> void: done.append(true))
	await frames()
	check("'tree.lua'" in dialog().dialog_text, "the script is named: %s" % dialog().dialog_text)
	check(".vtube" not in dialog().dialog_text, "the project has no changes")
	await answer("Cancel")
	check(done.is_empty() and read("tree.lua") == "-- old", "nothing happened")
	model.scenes.set_object_value("main", "hat", "scale", 1.5)
	app.guard_changes(func() -> void: done.append(true))
	await frames()
	check("'Party.vtube', 'tree.lua'" in dialog().dialog_text, "both are named")
	await answer("Save")
	check_eq(done.size(), 1, "saved")
	check("-- new" in read("tree.lua"), "the script")
	check("1.5" in FileAccess.get_file_as_string(model.path), "the project")
	check(app.editor.unsaved_files().is_empty(), "nothing is left")
	stop()


func test_another_program_changes_the_file() -> void:
	await begin()
	await give("tree", "tree.lua", "-- 1")
	scene.open_script()
	await frames()
	write("tree.lua", "-- 2\r\n-- two\r\n")
	check(await until(func() -> bool: return "-- 2" in code.current().code.text), "taken at once")
	check(not code.conflict.visible and not code.current().is_unsaved(), "without a question")
	await type("x")
	code.save()
	check_eq(read("tree.lua").count("\r\n"), 2, "ends of lines stay")

	await type("mine ")
	write("tree.lua", "-- 3")
	check(await until(func() -> bool: return code.conflict.is_visible_in_tree()), "a question")
	check("mine" in code.current().code.text, "nothing is replaced")
	check(code.save() != "" and read("tree.lua") == "-- 3", "saving waits for the answer")
	code.keep_button.pressed.emit()
	check(not code.conflict.visible and "mine" in code.current().code.text, "Keep mine")
	check_eq(code.save(), "", "saved")
	check("mine" in read("tree.lua"), "over the other text")

	await type("more ")
	write("tree.lua", "-- 4")
	await until(func() -> bool: return code.conflict.is_visible_in_tree())
	code.reload_button.pressed.emit()
	check_eq(code.current().code.text, "-- 4", "Reload")
	check(not code.conflict.visible and not code.current().is_unsaved(), "no question any more")
	stop()


func test_the_log() -> void:
	await begin()
	await give("tree", "tree.lua", "-- fine")
	await give("", "party.lua", "print('hello')\nfunction start()\n  node('blur').raduis = 1\nend\n")
	scene.edit.select("tree")
	scene.show_script()
	var editor := app.editor
	var is_script := func(entry: AppLog.Entry) -> bool: return entry.source == "Script"
	var log := func() -> Array: return editor.app_log.entries.filter(is_script)
	await until(func() -> bool: return log.call().size() == 2)
	check_eq(editor.bottom.buttons["Log"].text, "Log (1)", "a new error")
	editor.bottom.buttons["Log"].pressed.emit()
	await until(func() -> bool: return editor.log_panel.list.item_count >= 2)
	await frames()
	check_eq(editor.bottom.buttons["Log"].text, "Log", "seen")
	editor.log_panel.search.text = "party.lua"
	editor.log_panel.refresh()
	check_eq(editor.log_panel.list.item_count, 2, "print and a mistake")
	check("party.lua:1" in editor.log_panel.list.get_item_text(0), "place of print")
	check("party.lua:3" in editor.log_panel.list.get_item_text(1), "place of the mistake")
	check_eq(
		scene.panel.settings_script.icon, scene.panel.get("_stopped_icon"), "the icon is red"
	)
	editor.log_panel.list.item_clicked.emit(1, Vector2.ZERO, MOUSE_BUTTON_LEFT)
	await frames()
	check_eq(scene.edit.selected, "", "the owner is selected")
	var edit := code.current().code
	check(edit.text.begins_with("print"), "its code is open")
	check_eq([edit.get_caret_line(), edit.has_selection()], [2, true], "the line is selected")
	check_eq(edit.get_line_background_color(2), AppTheme.CODE_ERROR, "and marked")
	check_eq(edit.get_line_background_color(1).a, 0.0, "only this line")
	code.reset_button.pressed.emit()
	await until(func() -> bool: return code.get('_scripts').entries.size() == 4)
	check_eq(log.call().size(), 4, "started again")
	edit.text = "print('good')"
	code.save()
	await until(func() -> bool: return code.get('_scripts').entries.size() == 5)
	check_eq(edit.get_line_background_color(0).a, 0.0, "no mark")
	check_eq(scene.panel.settings_script.icon, scene.panel.get("_script_icon"), "the usual icon")
	editor.log_panel.clear_button.pressed.emit()
	await frames()
	check_eq(editor.log_panel.list.item_count, 0, "clear")
	stop()


func test_keys_and_another_project() -> void:
	await begin()
	await give("tree", "tree.lua", "function on_key(key) print(key) end")
	await until(func() -> bool: return not app.editor.live_show.scripts.get("_runners").is_empty())
	tree.root.gui_release_focus()
	await key(KEY_K)
	var host := app.editor.live_show.scripts
	await until(func() -> bool: return not host.entries.is_empty())
	check_eq(host.entries.map(func(it: ScriptHost.Entry) -> String: return it.text), ["K"], "a key")
	scene.open_script()
	await frames()
	await key(KEY_K)
	await frames(20)
	check_eq(host.entries.size(), 1, "typing is not a key")
	app.show_start()
	check(host.entries.is_empty() and host.get("_runners").is_empty(), "scripts end with the project")
	await create("Other")
	check(code.docs.is_empty(), "the texts of the old project are gone")
	stop()
