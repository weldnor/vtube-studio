class_name ScriptView
extends VBoxContainer
## The view "Script" of the "Scene" tab: the code of the selected object or of the scene, and the log
## of all scripts. What is typed gets on the air only when it is saved.

## There is something to save, or not any more.
signal unsaved_changed
## Go back to what is saved in the project and start the scripts again.
signal reset_requested

const LOG_HEIGHT := 150
const CONFLICT := "Another program has changed %s, and you have changes that are not saved."
const NOT_DECIDED := "%s was changed by another program. Choose “Reload” or “Keep mine” first."


class Doc:
	var path := ""
	var code: CodeEdit
	## What the file has, with simple ends of lines. Null when the file is gone.
	var saved: Variant = null
	var has_crlf := false
	## Another program has changed the file, and the user has not decided yet.
	var is_conflict := false

	func is_unsaved() -> bool:
		return saved == null or code.text != saved


## Parts of the toolbar that belong to this view.
var bar := HBoxContainer.new()
var save_button := Button.new()
var open_button := Button.new()
var conflict := PanelContainer.new()
var reload_button := Button.new()
var keep_button := Button.new()
var search := HBoxContainer.new()
var search_field := LineEdit.new()
var empty := VBoxContainer.new()
var new_button := Button.new()
var choose_button := Button.new()
var reset_button := Button.new()
var clear_button := Button.new()
var log_list := ItemList.new()
## Path -> Doc: every file that was open, so that nothing typed is lost.
var docs: Dictionary = {}

var _edit: SceneEdit
var _scripts: ScriptHost
var _area := MarginContainer.new()
var _name := AppTheme.label("", 14, 500)
var _users := AppTheme.label("", 13, 400, AppTheme.TEXT_DIM)
var _conflict_text := AppTheme.label("", 13)
var _found := AppTheme.label("", 13, 400, AppTheme.TEXT_DIM)
var _empty_text := AppTheme.label("", 14, 400, AppTheme.TEXT_DIM)
var _is_log_old := true
var _was_unsaved: PackedStringArray = []


func _init(edit: SceneEdit, scripts: ScriptHost) -> void:
	_edit = edit
	_scripts = scripts
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 0)
	_create_bar()
	_create_conflict()
	_create_search()
	_area.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(_area)
	_create_empty()
	_create_log()
	scripts.files.changed.connect(_on_file_changed)
	scripts.log_changed.connect(func() -> void: _is_log_old = true)
	scripts.state_changed.connect(_mark_errors)


## The file of the selected object or scene, or null.
func current() -> Doc:
	return docs.get(_edit.script_path())


## Shows the code of what is selected.
func refresh() -> void:
	var path := _edit.script_path()
	if path != "" and not docs.has(path):
		_open(path)
	var doc := current()
	for other: Doc in docs.values():
		other.code.visible = other == doc
	empty.visible = doc == null
	if path == "":
		_empty_text.text = "%s has no script yet." % _edit.owner_title()
	else:
		_empty_text.text = "The file %s was not found." % path.get_file()
	new_button.disabled = _edit.scene == ""
	choose_button.disabled = _edit.scene == ""
	if doc == null:
		search.visible = false
	_show_bar()


func save() -> String:
	return _save(current()) if current() != null else ""


## Returns the first error, or an empty string.
func save_all() -> String:
	var result := ""
	for path in unsaved():
		var error := _save(docs[path])
		if result == "":
			result = error
	return result


## Paths of the files with changes that are not saved.
func unsaved() -> PackedStringArray:
	return PackedStringArray(
		docs.keys().filter(func(path: String) -> bool: return docs[path].is_unsaved())
	)


## The code that is not saved yet as it would be in the files: path -> text.
func unsaved_texts() -> Dictionary:
	var result := {}
	for path in unsaved():
		var doc: Doc = docs[path]
		result[path] = doc.code.text.replace("\n", "\r\n") if doc.has_crlf else doc.code.text
	return result


## Another project is open.
func clear() -> void:
	for doc: Doc in docs.values():
		doc.code.queue_free()
	docs.clear()
	refresh()


func focus_code() -> void:
	if current() != null:
		current().code.grab_focus()


## Puts the cursor on the line and selects it. The code must be shown already.
func go_to(line: int) -> void:
	var doc := current()
	if doc == null or line <= 0:
		return
	var index := mini(line, doc.code.get_line_count()) - 1
	doc.code.unfold_line(index)
	doc.code.select(index, 0, index, doc.code.get_line(index).length())
	doc.code.center_viewport_to_caret()
	doc.code.grab_focus()


func start_search() -> void:
	if current() == null:
		return
	search.visible = true
	var selected := current().code.get_selected_text()
	if selected != "" and "\n" not in selected:
		search_field.text = selected
	search_field.grab_focus()
	search_field.select_all()
	_show_found()


func stop_search() -> void:
	search.visible = false
	for doc: Doc in docs.values():
		doc.code.set_search_text("")
		doc.code.queue_redraw()
	focus_code()


## Selects the next place with the text, or the previous one, around the ends of the file.
func find_next(is_back := false) -> void:
	var doc := current()
	if doc == null or search_field.text == "":
		return
	var code := doc.code
	var line := code.get_caret_line()
	var column := code.get_caret_column()
	var flags := 0
	if is_back:
		flags = TextEdit.SEARCH_BACKWARDS
		if code.has_selection():
			line = code.get_selection_from_line()
			column = code.get_selection_from_column()
		column -= 1
		if column < 0:
			line = posmod(line - 1, code.get_line_count())
			column = code.get_line(line).length()
	var place := code.search(search_field.text, flags, line, column)
	if place.x >= 0:
		code.select(place.y, place.x, place.y, place.x + search_field.text.length())
		code.center_viewport_to_caret()
	_show_found()


func reload() -> void:
	var doc := current()
	if doc != null:
		_take(doc, _scripts.files.read(doc.path))
		_show_bar()


## The text of the user stays, and the next saving puts it over the other one.
func keep_mine() -> void:
	var doc := current()
	if doc != null:
		doc.is_conflict = false
		_remember(doc, _scripts.files.read(doc.path))
		_show_bar()


func _process(_delta: float) -> void:
	if _is_log_old and is_visible_in_tree():
		_is_log_old = false
		_show_log()


func _save(doc: Doc) -> String:
	var error := ""
	if doc.is_conflict:
		error = NOT_DECIDED % doc.path.get_file()
	else:
		var text := doc.code.text
		error = _scripts.files.write(doc.path, text.replace("\n", "\r\n") if doc.has_crlf else text)
	if error != "":
		_edit.refused.emit(error)
	_show_bar()
	return error


func _open(path: String) -> void:
	var text: Variant = _scripts.files.read(path)
	if text == null:
		return
	var doc := Doc.new()
	doc.path = path
	doc.code = _create_code()
	_area.add_child(doc.code)
	docs[path] = doc
	_take(doc, text)
	doc.code.text_changed.connect(_show_bar)
	_mark_errors()


## The text of the file goes into the editor.
func _take(doc: Doc, text: Variant) -> void:
	doc.is_conflict = false
	_remember(doc, text)
	if text == null or doc.code.text == doc.saved:
		return
	var line := doc.code.get_caret_line()
	var column := doc.code.get_caret_column()
	doc.code.text = doc.saved
	doc.code.clear_undo_history()
	doc.code.set_caret_line(mini(line, doc.code.get_line_count() - 1))
	doc.code.set_caret_column(column)
	_mark_errors()


func _remember(doc: Doc, text: Variant) -> void:
	doc.saved = text
	if text != null:
		doc.has_crlf = "\r\n" in text
		doc.saved = (text as String).replace("\r\n", "\n")


func _on_file_changed(path: String) -> void:
	var doc: Doc = docs.get(path)
	if doc == null:
		if path == _edit.script_path():
			refresh()  # the file was not there before
		return
	var text: Variant = _scripts.files.read(path)
	if text != null and (text as String).replace("\r\n", "\n") == doc.code.text:
		doc.is_conflict = false
		_remember(doc, text)
	elif text == null:
		_remember(doc, null)  # what was typed stays, saving makes the file again
	elif doc.is_unsaved():
		doc.is_conflict = true
	else:
		_take(doc, text)
	_show_bar()


func _show_bar() -> void:
	var doc := current()
	_name.text = _edit.script_path().get_file()
	_name.tooltip_text = _edit.script_path()
	var is_unsaved := doc != null and doc.is_unsaved()
	if is_unsaved:
		_name.text += ", not saved"
	var count := _edit.script_users()
	_users.text = "Used by %d" % count
	_users.visible = count > 1
	save_button.disabled = not is_unsaved
	save_button.visible = doc != null
	open_button.visible = doc != null
	conflict.visible = doc != null and doc.is_conflict
	_conflict_text.text = CONFLICT % (doc.path.get_file() if doc != null else "")
	var list := unsaved()
	if list != _was_unsaved:
		_was_unsaved = list
		unsaved_changed.emit()


func _show_found() -> void:
	var doc := current()
	if doc == null:
		return
	var code := doc.code
	var wanted := search_field.text
	code.set_search_text(wanted)
	code.queue_redraw()
	var number := 0
	var count := 0
	for i in code.get_line_count() if wanted != "" else 0:
		var line := code.get_line(i)
		var column := line.findn(wanted)
		while column >= 0:
			count += 1
			if code.has_selection() and code.get_selection_from_line() == i:
				if code.get_selection_from_column() == column:
					number = count
			column = line.findn(wanted, column + wanted.length())
	_found.text = "%d of %d" % [number, count] if number > 0 else "%d found" % count
	if wanted == "":
		_found.text = ""


func _mark_errors() -> void:
	for doc: Doc in docs.values():
		var error := _scripts.error_of(doc.path)
		for i in doc.code.get_line_count():
			var is_wrong := error != null and error.line == i + 1
			doc.code.set_line_background_color(
				i, AppTheme.CODE_ERROR if is_wrong else Color.TRANSPARENT
			)


func _show_log() -> void:
	log_list.clear()
	for entry in _scripts.entries:
		var text := entry.text.replace("\n", " ")
		var index := log_list.add_item("%s   %s   %s" % [entry.time, entry.place(), text])
		log_list.set_item_metadata(index, entry)
		log_list.set_item_tooltip(index, entry.text)
		if entry.is_error:
			log_list.set_item_custom_fg_color(index, AppTheme.ERROR_LINE)
	if log_list.item_count > 0:
		log_list.ensure_current_is_visible.call_deferred()
		log_list.get_v_scroll_bar().set_deferred("value", log_list.get_v_scroll_bar().max_value + 1e4)


func _on_entry(index: int, _at: Vector2, _button: int) -> void:
	var entry: ScriptHost.Entry = log_list.get_item_metadata(index)
	if _edit.select_script(entry.path, entry.scene, entry.object):
		refresh()
		go_to(entry.line)


func _on_code_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo or not key.is_command_or_control_pressed():
		return
	if key.shift_pressed or key.alt_pressed:
		return
	match key.keycode:
		KEY_S:
			save()
		KEY_F:
			start_search()
		_:
			return
	accept_event()
	get_viewport().set_input_as_handled()


func _on_search_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed:
		return
	if key.keycode == KEY_ESCAPE:
		stop_search()
	elif key.keycode in [KEY_ENTER, KEY_KP_ENTER]:
		find_next(key.shift_pressed)
	else:
		return
	get_viewport().set_input_as_handled()


func _create_code() -> CodeEdit:
	var code := CodeEdit.new()
	code.syntax_highlighter = LuaHighlighter.new()
	code.gutters_draw_line_numbers = true
	code.gutters_zero_pad_line_numbers = false
	code.indent_automatic = true
	code.indent_size = 2
	code.indent_use_spaces = true
	code.auto_brace_completion_enabled = true
	code.auto_brace_completion_highlight_matching = true
	code.highlight_current_line = true
	code.scroll_smooth = true
	code.caret_blink = true
	code.add_theme_font_override("font", AppTheme.code_font())
	code.add_theme_font_size_override("font_size", 14)
	code.add_theme_constant_override("line_spacing", 5)
	for state: String in ["normal", "focus", "read_only"]:
		code.add_theme_stylebox_override(state, AppTheme.box(AppTheme.CANVAS, 0, 8, 8))
	code.add_theme_color_override("background_color", AppTheme.CANVAS)
	code.add_theme_color_override("font_color", AppTheme.TEXT)
	code.add_theme_color_override("line_number_color", AppTheme.TRACK)
	code.add_theme_color_override("current_line_color", Color(1, 1, 1, 0.04))
	code.add_theme_color_override("selection_color", AppTheme.FILL)
	code.add_theme_color_override("search_result_color", Color(AppTheme.CODE_NUMBER, 0.3))
	code.gui_input.connect(_on_code_input)
	return code


func _create_bar() -> void:
	bar.add_theme_constant_override("separation", 6)
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_name.clip_text = true
	_name.mouse_filter = Control.MOUSE_FILTER_PASS
	_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(_name)
	_users.mouse_filter = Control.MOUSE_FILTER_PASS
	_users.tooltip_text = "All of them get the changes of this file"
	bar.add_child(_users)
	open_button.text = "Open externally"
	open_button.tooltip_text = "Open the file in the program that the system uses for it"
	open_button.pressed.connect(func() -> void: OS.shell_open(current().path))
	bar.add_child(open_button)
	save_button.text = "Save script"
	save_button.tooltip_text = "Save this file and start it on air, Ctrl+S in the code"
	save_button.pressed.connect(func() -> void: save())
	bar.add_child(save_button)


func _create_conflict() -> void:
	conflict.add_theme_stylebox_override("panel", AppTheme.box(AppTheme.BRAND_DARK, 0, 12, 6))
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 8)
	_conflict_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_conflict_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.add_child(_conflict_text)
	reload_button.text = "Reload"
	reload_button.tooltip_text = "Take the file, my changes are lost"
	reload_button.pressed.connect(reload)
	line.add_child(reload_button)
	keep_button.text = "Keep mine"
	keep_button.tooltip_text = "Go on with my text, saving replaces the file"
	keep_button.pressed.connect(keep_mine)
	line.add_child(keep_button)
	conflict.add_child(line)
	add_child(conflict)
	conflict.visible = false


func _create_search() -> void:
	search.add_theme_constant_override("separation", 6)
	search_field.placeholder_text = "Find"
	search_field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	search_field.text_changed.connect(func(_text: String) -> void: _show_found())
	search_field.gui_input.connect(_on_search_input)
	search.add_child(search_field)
	search.add_child(_found)
	for item: Array in [
		["Previous", "Shift+Enter", func() -> void: find_next(true)],
		["Next", "Enter", func() -> void: find_next()],
		["Close", "Esc", stop_search],
	]:
		var button := Button.new()
		button.text = item[0]
		button.tooltip_text = item[1]
		button.pressed.connect(item[2])
		search.add_child(button)
	search.visible = false
	add_child(search)


func _create_empty() -> void:
	empty.alignment = BoxContainer.ALIGNMENT_CENTER
	empty.add_theme_constant_override("separation", 12)
	_empty_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	empty.add_child(_empty_text)
	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	new_button.text = "New script"
	new_button.pressed.connect(func() -> void: create())
	buttons.add_child(new_button)
	choose_button.text = "Choose file"
	choose_button.pressed.connect(choose_file)
	buttons.add_child(choose_button)
	empty.add_child(buttons)
	_area.add_child(empty)


func _create_log() -> void:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", AppTheme.box(AppTheme.PANEL_DARK, 0, 12, 7))
	var column := VBoxContainer.new()
	var line := HBoxContainer.new()
	var title := AppTheme.label("Script log", 13, 600)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.add_child(title)
	reset_button.text = "Reset"
	reset_button.tooltip_text = "Take back everything that events and scripts have changed, and start the scripts again"
	reset_button.pressed.connect(reset_requested.emit)
	line.add_child(reset_button)
	clear_button.text = "Clear"
	clear_button.tooltip_text = "Empty the log"
	clear_button.pressed.connect(_scripts.clear_log)
	line.add_child(clear_button)
	column.add_child(line)
	log_list.custom_minimum_size.y = LOG_HEIGHT
	log_list.allow_search = false  # letters are shortcuts
	log_list.add_theme_font_override("font", AppTheme.code_font())
	log_list.add_theme_font_size_override("font_size", 13)
	log_list.add_theme_constant_override("v_separation", 2)
	log_list.item_clicked.connect(_on_entry)
	column.add_child(log_list)
	panel.add_child(column)
	add_child(panel)


## Makes a file for what is selected and opens it.
func create() -> void:
	if _edit.create_script_file():
		refresh()
		focus_code.call_deferred()


func choose_file() -> void:
	Dialogs.choose_script(
		self, _edit.script_folder(), func(file: String) -> void: _edit.assign_script(file)
	)
