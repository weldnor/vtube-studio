class_name SettingsWindow
extends Window
## Settings of the application. Every change is written to the file at once, there is no OK.

const WIDTH := 700
const CONTROL_WIDTH := 240
const SCALE_TITLES: Array[String] = ["100%", "125%", "150%", "175%", "200%"]

var settings: AppSettings
## Key -> the control that edits it.
var controls: Dictionary = {}
## Key -> label with the last error of that setting.
var errors: Dictionary = {}
## Key -> label that tells the value of this run when the saved one starts after a restart.
var restart_notes: Dictionary = {}
var reset_button: Button
var done_button: Button
var version_label: Label

## The ports and MCP of this run: {"mcp", "tracker_port", "output_port", "mcp_port"}.
var _running: Dictionary
var _cameras: Array = []  # {"index", "name"} from the tracker


func _init(app_settings: AppSettings, running: Dictionary, app_version: String) -> void:
	settings = app_settings
	_running = running
	title = "Settings"
	theme = AppTheme.get_theme()
	transient = true
	exclusive = true
	wrap_controls = false
	min_size = Vector2i(WIDTH, 420)
	close_requested.connect(close)
	var background := PanelContainer.new()
	background.add_theme_stylebox_override("panel", AppTheme.box(AppTheme.PANEL, 0, 0, 0))
	background.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(background)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 0)
	background.add_child(column)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 18)
	var scroll := AppTheme.scroll(content, 20, 16)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(scroll)
	column.add_child(_create_footer(app_version))
	_create_rows(content)
	show_values()


## Cameras as the tracker lists them, for "Camera on this computer".
func show_cameras(cameras: Array) -> void:
	_cameras = cameras
	_fill_cameras()


## Shows the saved values, for example after a reset.
func show_values() -> void:
	for key: String in ["projects_folder", "captures_folder"]:
		(controls[key] as LineEdit).text = settings.get_value(key)
	for key: String in ["open_last_project", "start_outputs", "mcp"]:
		(controls[key] as CheckButton).set_pressed_no_signal(settings.get_value(key))
	var scale: float = settings.get_value("interface_scale")
	for i in AppSettings.SCALES.size():
		if is_equal_approx(AppSettings.SCALES[i], scale):
			(controls["interface_scale"] as OptionButton).select(i)
	_fill_cameras()
	_fill_microphones()
	(controls["virtual_camera"] as LineEdit).text = settings.get_value("virtual_camera")
	for key in AppSettings.PORT_KEYS:
		(controls[key] as LineEdit).text = str(settings.get_value(key))
	for key: String in AppSettings.DEFAULTS:
		_show_restart(key)


## Text that was typed but not confirmed with Enter is kept too.
func close() -> void:
	for key: String in ["projects_folder", "captures_folder", "virtual_camera"]:
		commit_text(key)
	for key in AppSettings.PORT_KEYS:
		commit_text(key)
	hide()


## Saves what a text field holds now.
func commit_text(key: String) -> void:
	var field: LineEdit = controls[key]
	var text := field.text.strip_edges()
	if key in AppSettings.PORT_KEYS:
		if text == str(settings.get_value(key)):
			_show_error(key, "")
			return
		if not text.is_valid_int():
			_show_error(key, "Type a number.")
			return
		commit(key, text.to_int())
	else:
		commit(key, text)


## Writes one setting and shows what came of it. A refused value stays in its field with the error.
func commit(key: String, value: Variant) -> void:
	var error := settings.set_value(key, value)
	_show_error(key, error)
	if error == "" and controls[key] is LineEdit:
		(controls[key] as LineEdit).text = str(settings.get_value(key))
	_show_restart(key)


func reset() -> void:
	Dialogs.confirm(
		self,
		"Reset all settings to their defaults?",
		"Reset",
		func() -> void:
			var error := settings.reset()
			if error != "":
				Dialogs.show_message(self, error)
			for key: String in errors:
				_show_error(key, "")
			show_values()
	)


func _create_rows(content: VBoxContainer) -> void:
	content.add_child(AppTheme.label("Saved as you change them.", 13, 400, AppTheme.TEXT_DIM))

	var general := _add_group(content, "General")
	_add_row(
		general, "projects_folder", "Folder for new projects",
		"The start screen suggests it when you create a project.",
		_folder_field("projects_folder", OS.get_system_dir(OS.SYSTEM_DIR_DOCUMENTS))
	)
	_add_row(
		general, "open_last_project", "Open the last project at start",
		"Skip the start screen and open the project you worked on last.",
		_switch("open_last_project")
	)
	_add_row(
		general, "start_outputs", "Start outputs when a project opens",
		"The outputs turn on by themselves, as with \"Start all\".",
		_switch("start_outputs")
	)
	var scales := _option("interface_scale")
	for text in SCALE_TITLES:
		scales.add_item(text)
	scales.item_selected.connect(
		func(index: int) -> void: commit("interface_scale", AppSettings.SCALES[index])
	)
	_add_row(
		general, "interface_scale", "Interface size",
		"Bigger text and buttons on high-resolution screens.", scales
	)

	var captures := _add_group(content, "Photo and video")
	_add_row(
		captures, "captures_folder", "Folder for photos and videos",
		"Leave it empty for the folder \"vtube-studio\" in your videos.",
		_folder_field("captures_folder", AppSettings.default_captures_folder())
	)

	var camera := _add_group(content, "Camera")
	var cameras := _option("camera")
	cameras.item_selected.connect(
		func(index: int) -> void: commit("camera", str(cameras.get_item_metadata(index)))
	)
	_add_row(
		camera, "camera", "Camera on this computer",
		"Used instead of the camera saved in the project, "
		+ "so that a project from another computer works here too.",
		cameras
	)

	var microphone := _add_group(content, "Microphone")
	var microphones := _option("microphone")
	microphones.item_selected.connect(
		func(index: int) -> void: commit("microphone", str(microphones.get_item_metadata(index)))
	)
	_add_row(
		microphone, "microphone", "Microphone on this computer",
		"Moves the mouth of a character. It opens only when the project needs your voice, "
		+ "the sound is not recorded or sent.",
		microphones
	)

	var virtual_camera := _add_group(content, "Virtual camera")
	var device := _text_field("virtual_camera", CONTROL_WIDTH)
	device.placeholder_text = "Automatic"
	_add_row(
		virtual_camera, "virtual_camera", "Device",
		"Which virtual camera gets the picture. Leave it empty for the first one found, "
		+ "or type a name or path such as Unity Video Capture or /dev/video10.",
		device
	)

	var connections := _add_group(content, "Connections", "Applies after a restart")
	_add_row(
		connections, "mcp", "Let AI assistants edit the project",
		"The MCP server (vtube-mcp) changes the open project through the MCP port. "
		+ "Start vtube-mcp with --port when you change it.",
		_switch("mcp")
	)
	_add_row(connections, "mcp_port", "MCP port", "", _text_field("mcp_port", 110))
	_add_row(
		connections, "tracker_port", "Tracker port",
		"Camera and tracking come to the editor on it.", _text_field("tracker_port", 110)
	)
	_add_row(
		connections, "output_port", "Output port",
		"The editor sends finished frames to the outputs on it.",
		_text_field("output_port", 110)
	)
	var note := AppTheme.label(
		"These take effect the next time you start vtube-studio. "
		+ "Options of the vtube command, such as --mcp-port, win over them.",
		13, 400, AppTheme.TEXT_DIM
	)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var margins := MarginContainer.new()
	for side: String in ["left", "right", "bottom"]:
		margins.add_theme_constant_override("margin_" + side, 18)
	margins.add_child(note)
	connections.add_child(margins)


func _create_footer(app_version: String) -> Control:
	var footer := PanelContainer.new()
	var style := AppTheme.box(AppTheme.PANEL, 0, 20, 14)
	style.border_color = AppTheme.LINE
	style.border_width_top = 1
	footer.add_theme_stylebox_override("panel", style)
	var line := HBoxContainer.new()
	footer.add_child(line)
	reset_button = Button.new()
	reset_button.text = "Reset to defaults"
	reset_button.custom_minimum_size.y = 40
	reset_button.pressed.connect(reset)
	line.add_child(reset_button)
	version_label = AppTheme.label(app_version, 13, 400, AppTheme.TEXT_DIM)
	version_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	version_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.add_child(version_label)
	done_button = Button.new()
	done_button.text = "Done"
	done_button.theme_type_variation = "PrimaryButton"
	done_button.custom_minimum_size = Vector2(110, 40)
	done_button.pressed.connect(close)
	line.add_child(done_button)
	return footer


## A heading and a dark panel; returns the box for the rows.
func _add_group(content: VBoxContainer, heading: String, note: String = "") -> VBoxContainer:
	var group := VBoxContainer.new()
	group.add_theme_constant_override("separation", 8)
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 10)
	line.add_child(AppTheme.label(heading.to_upper(), 13, 600, AppTheme.TEXT_DIM))
	if note != "":
		line.add_child(AppTheme.label(note, 12, 400, AppTheme.LIVE_TEXT))
	group.add_child(line)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", AppTheme.box(AppTheme.PANEL_DARK, 8, 0, 0))
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 0)
	panel.add_child(rows)
	group.add_child(panel)
	content.add_child(group)
	return rows


func _add_row(
	rows: VBoxContainer, key: String, heading: String, description: String, control: Control
) -> void:
	if rows.get_child_count() > 0:
		var border := ColorRect.new()
		border.color = AppTheme.CANVAS_DOT
		border.custom_minimum_size.y = 1
		rows.add_child(border)
	var margins := MarginContainer.new()
	for side: String in ["left", "right"]:
		margins.add_theme_constant_override("margin_" + side, 18)
	for side: String in ["top", "bottom"]:
		margins.add_theme_constant_override("margin_" + side, 12)
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 24)
	margins.add_child(line)
	var texts := VBoxContainer.new()
	texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	texts.alignment = BoxContainer.ALIGNMENT_CENTER
	texts.add_theme_constant_override("separation", 3)
	texts.add_child(AppTheme.label(heading, 14, 500))
	if description != "":
		var about := AppTheme.label(description, 13, 400, AppTheme.TEXT_DIM)
		about.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		texts.add_child(about)
	var error := AppTheme.label("", 13, 400, AppTheme.ERROR_LINE)
	error.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	error.visible = false
	texts.add_child(error)
	errors[key] = error
	var restart := AppTheme.label("", 13, 400, AppTheme.LIVE_TEXT)
	restart.visible = false
	texts.add_child(restart)
	restart_notes[key] = restart
	line.add_child(texts)
	control.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line.add_child(control)
	rows.add_child(margins)


func _switch(key: String) -> CheckButton:
	var button := CheckButton.new()
	button.tooltip_text = "On or off"
	button.toggled.connect(func(on: bool) -> void: commit(key, on))
	controls[key] = button
	return button


func _option(key: String) -> OptionButton:
	var button := OptionButton.new()
	button.custom_minimum_size = Vector2(CONTROL_WIDTH, 34)
	button.clip_text = true
	controls[key] = button
	return button


func _text_field(key: String, width: int) -> LineEdit:
	var field := LineEdit.new()
	field.custom_minimum_size = Vector2(width, 36)
	field.text_submitted.connect(func(_text: String) -> void: commit_text(key))
	field.focus_exited.connect(func() -> void: commit_text(key))
	controls[key] = field
	return field


## A text field and a button that chooses a folder for it.
func _folder_field(key: String, placeholder: String) -> Control:
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 8)
	var field := _text_field(key, 220)
	field.placeholder_text = placeholder
	line.add_child(field)
	var browse := Button.new()
	browse.text = "Browse..."
	browse.pressed.connect(
		func() -> void:
			Dialogs.choose_folder(
				self,
				func(path: String) -> void:
					field.text = path
					commit(key, path)
			)
	)
	line.add_child(browse)
	return line


## "As in the project", the cameras of the tracker, and the saved one if it is not connected.
func _fill_cameras() -> void:
	var button: OptionButton = controls["camera"]
	var saved: String = settings.get_value("camera")
	button.clear()
	button.add_item("As in the project")
	button.set_item_metadata(0, "")
	var found := saved == ""
	for camera: Dictionary in _cameras:
		var camera_name := str(camera.get("name", ""))
		if camera_name == "":
			continue
		button.add_item(camera_name)
		button.set_item_metadata(button.item_count - 1, camera_name)
		found = found or camera_name == saved
	if not found:
		button.add_item("%s (not connected)" % saved)
		button.set_item_metadata(button.item_count - 1, saved)
	for i in button.item_count:
		if button.get_item_metadata(i) == saved:
			button.select(i)


func _fill_microphones() -> void:
	var button: OptionButton = controls["microphone"]
	var saved: String = settings.get_value("microphone")
	var items: Array = [["System default", ""]]
	for name in Microphone.names():
		items.append([name, name])
	items.append(["Off", Microphone.OFF])
	if not items.any(func(item: Array) -> bool: return item[1] == saved):
		items.append(["%s (not connected)" % saved, saved])
	button.clear()
	for item: Array in items:
		button.add_item(item[0])
		button.set_item_metadata(button.item_count - 1, item[1])
		if item[1] == saved:
			button.select(button.item_count - 1)


func _show_error(key: String, text: String) -> void:
	var label: Label = errors[key]
	label.text = text
	label.visible = text != ""


func _show_restart(key: String) -> void:
	if not restart_notes.has(key):
		return
	var label: Label = restart_notes[key]
	var running: Variant = _running.get(key)
	label.visible = running != null and settings.needs_restart(key, running)
	if not label.visible:
		return
	if key == "mcp":
		label.text = "Now %s, changes after a restart" % ("on" if running else "off")
	else:
		label.text = "Now %d, changes after a restart" % running
