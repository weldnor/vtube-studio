class_name StartScreen
extends HBoxContainer
## Creates a project from a template, opens a file or one of the recent projects.

signal project_chosen(path: String)
signal settings_requested

const FORM_WIDTH := 400
const CARD_WIDTH := 250

var name_field := LineEdit.new()
var folder_field := LineEdit.new()
var template := ProjectLibrary.TEMPLATES[0]
var settings_button: Button
var version_label: Label
## Where the new project will be.
var path_label := _label("", 13)

var _list_file: String
var _recent := HFlowContainer.new()
var _empty := AppTheme.label("Projects you open will appear here.", 14, 400, AppTheme.TEXT_DIM)
var _error := Label.new()
var _error_box := PanelContainer.new()


func _init(list_file: String, app_version: String) -> void:
	_list_file = list_file
	set_anchors_preset(Control.PRESET_FULL_RECT)
	add_theme_constant_override("separation", 0)
	add_child(_create_form())
	add_child(_create_recent(app_version))
	refresh()


func refresh() -> void:
	for child in _recent.get_children():
		_recent.remove_child(child)
		child.queue_free()
	var paths := ProjectLibrary.recent(_list_file)
	_empty.visible = paths.is_empty()
	for path in paths:
		_recent.add_child(_create_card(path))


## The folder from the settings; empty is the documents folder of the system.
func show_folder(folder: String) -> void:
	folder_field.text = folder if folder != "" else OS.get_system_dir(OS.SYSTEM_DIR_DOCUMENTS)
	_show_path()


func open_recent(path: String) -> void:
	if FileAccess.file_exists(path):
		project_chosen.emit(path)
		return
	Dialogs.confirm(
		self,
		"The project was not found:\n%s\n\nRemove it from the list?" % path,
		"Remove",
		func() -> void:
			ProjectLibrary.remove_recent(_list_file, path)
			refresh()
	)


func create_project() -> void:
	var folder := folder_field.text.strip_edges()
	_show_error(ProjectLibrary.check_new(folder, name_field.text))
	if _error.text != "":
		return
	var path := ProjectLibrary.project_path(folder, name_field.text)
	if FileAccess.file_exists(path):
		Dialogs.confirm(
			self,
			"This project already exists:\n%s\n\nReplace it with a new one?" % path,
			"Replace",
			_create.bind(path)
		)
	elif ProjectLibrary.has_files(path.get_base_dir()):
		Dialogs.confirm(
			self,
			"The folder already has other files:\n%s\n\nThey will stay as they are." % path.get_base_dir(),
			"Create here",
			_create.bind(path)
		)
	else:
		_create(path)


func _create(path: String) -> void:
	_show_error(ProjectLibrary.create(path, template))
	if _error.text == "":
		project_chosen.emit(path)


func _show_path() -> void:
	var folder := folder_field.text.strip_edges()
	var is_complete := folder != "" and name_field.text.strip_edges() != ""
	path_label.text = (
		"Creates " + ProjectLibrary.project_path(folder, name_field.text) if is_complete else ""
	)


func _show_error(text: String) -> void:
	_error.text = text
	_error_box.visible = text != ""


func _create_form() -> Control:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", AppTheme.box(AppTheme.BRAND, 0, 0, 0))
	panel.custom_minimum_size.x = FORM_WIDTH
	var form := VBoxContainer.new()
	form.add_theme_constant_override("separation", 5)
	panel.add_child(AppTheme.scroll(form, 36, 28))
	form.add_child(_label("vtube-studio", 40, 700))
	form.add_child(_space(4))
	form.add_child(_label("New project", 20, 600))
	form.add_child(_label("Name"))
	name_field.text = "My project"
	name_field.text_changed.connect(func(_text: String) -> void: _show_path())
	name_field.text_submitted.connect(func(_text: String) -> void: create_project())
	form.add_child(name_field)
	form.add_child(_label("Folder"))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	folder_field.text = OS.get_system_dir(OS.SYSTEM_DIR_DOCUMENTS)
	folder_field.text_changed.connect(func(_text: String) -> void: _show_path())
	folder_field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for field: LineEdit in [name_field, folder_field]:
		field.theme_type_variation = "LightField"
		field.custom_minimum_size.y = 42
	row.add_child(folder_field)
	var browse := _button("Browse...", "BrandButton")
	browse.pressed.connect(
		func() -> void:
			Dialogs.choose_folder(self, show_folder)
	)
	row.add_child(browse)
	form.add_child(row)
	path_label.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY  # a path has few places to break
	form.add_child(path_label)
	_show_path()
	form.add_child(_label("Template"))
	var group := ButtonGroup.new()
	for item in ProjectLibrary.TEMPLATES:
		form.add_child(_create_template(item, group))
	_error.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_error.add_theme_color_override("font_color", AppTheme.ERROR_TEXT)
	_error_box.add_theme_stylebox_override("panel", AppTheme.box(AppTheme.ERROR_FILL, 6, 12, 8))
	_error_box.add_child(_error)
	_error_box.visible = false
	form.add_child(_error_box)
	form.add_child(_space(2))
	var create := _button("Create project", "DarkButton")
	create.pressed.connect(create_project)
	form.add_child(create)
	var open := _button("Open project...", "BrandButton")
	open.pressed.connect(func() -> void: Dialogs.choose_project(self, project_chosen.emit))
	form.add_child(open)
	return panel


func _create_template(item: String, group: ButtonGroup) -> Button:
	var button := Button.new()
	button.toggle_mode = true
	button.button_group = group
	button.button_pressed = item == template
	button.text = ProjectLibrary.template_title(item)
	button.icon = ProjectLibrary.template_picture(item)
	button.add_theme_constant_override("icon_max_width", 62)
	button.add_theme_constant_override("h_separation", 14)
	button.add_theme_font_override("font", AppTheme.font(600))
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	var off := AppTheme.box(AppTheme.BRAND_DARK, 6, 10, 4)
	var on := AppTheme.box(Color.WHITE, 6, 10, 4)
	button.add_theme_stylebox_override("normal", off)
	button.add_theme_stylebox_override("hover", AppTheme.box(AppTheme.BRAND_DARK.darkened(0.15), 6, 10, 4))
	button.add_theme_stylebox_override("pressed", on)
	button.add_theme_stylebox_override("hover_pressed", on)
	for state: String in ["font_color", "font_hover_color", "font_focus_color"]:
		button.add_theme_color_override(state, Color.WHITE)
	for state: String in ["font_pressed_color", "font_hover_pressed_color"]:
		button.add_theme_color_override(state, AppTheme.WINDOW)
	button.pressed.connect(func() -> void: template = item)
	return button


func _create_recent(app_version: String) -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 20)
	var heading := HBoxContainer.new()
	var title := _label("Recent projects", 26, 600)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading.add_child(title)
	heading.add_theme_constant_override("separation", 16)
	version_label = AppTheme.label(app_version, 13, 400, AppTheme.TEXT_DIM)
	heading.add_child(version_label)
	settings_button = Button.new()
	settings_button.text = "Settings"
	settings_button.tooltip_text = "Settings of the application, Ctrl+,"
	settings_button.custom_minimum_size.y = 40
	settings_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	settings_button.pressed.connect(settings_requested.emit)
	heading.add_child(settings_button)
	box.add_child(heading)
	box.add_child(_empty)
	_recent.add_theme_constant_override("h_separation", 24)
	_recent.add_theme_constant_override("v_separation", 24)
	var line_up := MarginContainer.new()
	line_up.add_theme_constant_override("margin_left", -6)  # the cards have a margin of their own
	line_up.add_child(_recent)
	box.add_child(line_up)
	var scroll := AppTheme.scroll(box, 36, 28)
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return scroll


func _create_card(path: String) -> Button:
	var about := ProjectLibrary.summary(path)
	var card := Button.new()
	card.theme_type_variation = "TextButton"
	card.tooltip_text = path
	card.pressed.connect(open_recent.bind(path))
	var column := VBoxContainer.new()
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_theme_constant_override("separation", 2)
	column.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 6)
	var frame := Panel.new()
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.custom_minimum_size = Vector2(CARD_WIDTH, CARD_WIDTH * 9.0 / 16.0)
	frame.add_theme_stylebox_override("panel", AppTheme.box(AppTheme.PANEL, 8))
	frame.clip_children = CanvasItem.CLIP_CHILDREN_AND_DRAW  # rounds the picture
	var picture := TextureRect.new()
	picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	picture.texture = about["picture"]
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	picture.set_anchors_preset(Control.PRESET_FULL_RECT)
	frame.add_child(picture)
	column.add_child(frame)
	column.add_child(_space(4))
	for line: Label in [
		AppTheme.label(path.get_file().get_basename(), 17, 600),
		AppTheme.label(about["text"], 13, 400, AppTheme.TEXT_DIM),
	]:
		line.clip_text = true
		line.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		column.add_child(line)
	card.add_child(column)
	card.custom_minimum_size = Vector2(CARD_WIDTH + 12, CARD_WIDTH * 9.0 / 16.0 + 62)
	return card


static func _button(text: String, variation: String) -> Button:
	var button := Button.new()
	button.text = text
	button.theme_type_variation = variation
	button.custom_minimum_size.y = 44
	return button


static func _label(text: String, size: int = 14, weight: int = 400) -> Label:
	return AppTheme.label(text, size, weight, Color.WHITE)


static func _space(height: int) -> Control:
	var space := Control.new()
	space.custom_minimum_size.y = height
	space.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return space
