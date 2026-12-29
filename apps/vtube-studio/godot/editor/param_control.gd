class_name ParamControl
extends HBoxContainer
## The editor of one value, made from its description, see `ParamSpec`: a parameter of a node or
## a field of a scene.

signal value_edited(value: Variant)
## Every value until `picking_ended` is one choice: the user moves around in a color picker.
signal picking_started
signal picking_ended
## The user wants to take the color from a picture, see `Eyedropper`.
signal pick_requested

## Wider ranges are useless on a slider.
const MAX_SLIDER_RANGE := 200.0
const PROJECT := "Project"
const BUILT_IN := "Built-in"
const IMPORT_FILE := "Import file..."
const SHOW_IN_FOLDER := "Show in folder"
const NO_CLIP := "None"
const ACTIVE_CAMERA := "Active camera"
const NEW_BACKGROUND := "#1f3a46"

var _spec: Dictionary
var _value: Variant
var _slider: NumberField  # a number with a short range
var _ranges: Array[SpinBox] = []  # other numbers
var _list: OptionButton
var _list_values: Array = []  # the value of every list item, null for others
var _actions: Dictionary = {}  # index of a list item -> what it does
var _files: ProjectFiles
var _check: CheckBox
var _text: LineEdit
var _color: ColorPickerButton
var _cameras: Array = []
var _scenes: Array = []
var _scene_cameras: Array = []
var _clips: PackedStringArray = []
var _expressions: Dictionary = {}  # name -> title, the own expressions of the character
var _knows_expressions := false


## `value` is as in the project file.
func setup(key: String, spec: Dictionary, value: Variant) -> void:
	_spec = spec
	var title := "FOV" if key == "fov" else key.capitalize().to_lower()
	title = spec.get("title", title.left(1).to_upper() + title.substr(1))
	if spec["kind"] in ["float", "int"] and spec["max"] - spec["min"] <= MAX_SLIDER_RANGE:
		_slider = NumberField.new()
		_slider.setup(title)
		_set_range(_slider)
		_slider.value_changed.connect(func(number: float) -> void: value_edited.emit(number))
		add_child(_slider)
		show_value(value)
		return
	var label := AppTheme.label(title, 13)
	label.custom_minimum_size.x = 60
	add_child(label)
	match spec["kind"]:
		"bool":
			label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			_check = CheckBox.new()
			_check.toggled.connect(func(on: bool) -> void: value_edited.emit(on))
			add_child(_check)
		"float", "int":
			_add_number()
		"vector3", "vector2":
			add_theme_constant_override("separation", 3)
			for i in _size():
				_add_number()
				_ranges[i].tooltip_text = "XYZ"[i]
				_ranges[i].get_line_edit().add_theme_color_override("font_color", AppTheme.AXIS_COLORS[i])
		"text":
			_text = LineEdit.new()
			_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			_text.text_submitted.connect(func(_new: String) -> void: _apply_text())
			_text.focus_exited.connect(_apply_text)
			add_child(_text)
		"color":
			_add_color()
		"model", "avatar", "image", "lut", "sound", "pose", "device", "choice", "expression", "scene", "scene_camera", "animation", "background":
			_list = OptionButton.new()
			_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			_list.custom_minimum_size.x = 110
			_list.add_theme_font_size_override("font_size", 13)
			_list.fit_to_longest_item = false
			_list.clip_text = true
			_list.item_selected.connect(_on_item_selected)
			if is_file():
				_list.get_popup().about_to_popup.connect(func() -> void: _fill_files(true))
				_list.set_drag_forwarding(Callable(), _can_drop_data, _drop_data)
			add_child(_list)
			if spec["kind"] == "background":
				_add_color()
	show_value(value)


## Shows a value that was changed elsewhere, without reporting it back.
func show_value(value: Variant) -> void:
	_value = value
	match _spec["kind"]:
		"bool":
			_check.set_pressed_no_signal(value is bool and value)
		"float", "int":
			var number: float = value if ParamSpec.is_number(value) else 0.0
			if _slider != null:
				_slider.show_value(number)
			else:
				_ranges[0].set_value_no_signal(number)
		"vector3", "vector2":
			for i in _size():
				var fits: bool = value is Array and value.size() == _size()
				var item: Variant = value[i] if fits else 0.0
				_ranges[i].set_value_no_signal(item if ParamSpec.is_number(item) else 0.0)
		"text":
			if not _text.is_editing():
				_text.text = str(value)
		"color":
			_show_color()
		"background":
			_fill_background()
		"model", "avatar", "image", "lut", "sound", "pose":
			_fill_files(false)
		"scene":
			_fill_scenes()
		"scene_camera":
			_fill_scene_cameras()
		"animation":
			_fill_clips()
		"device":
			_fill_cameras()
		"choice":
			_fill_choice()
		"expression":
			_fill_expressions()


## Whether the value is a path. The control reports the file as the user has chosen it, see
## `ProjectFiles.bring`, and shows the old one until `show_value`.
func is_file() -> bool:
	return _spec["kind"] in Assets.FILE_KINDS


## Where the list takes the files of the project from.
func use_files(files: ProjectFiles) -> void:
	_files = files
	files.thumbnails.made.connect(_on_thumbnail_made)


## A file of the right kind from the panel "Assets".
func _can_drop_data(_at: Vector2, data: Variant) -> bool:
	return (
		is_file() and data is Dictionary and data.has("asset")
		and Assets.kind_of(data["asset"]) == _spec["kind"]
	)


func _drop_data(_at: Vector2, data: Variant) -> void:
	if data["asset"] != _value:
		value_edited.emit.call_deferred(data["asset"])


## Cameras as the tracker lists them: {"index", "name"}.
func show_cameras(cameras: Array) -> void:
	_cameras = cameras
	if _spec["kind"] == "device":
		_fill_cameras()


## Scenes of the project: {"id", "title"}.
func show_scenes(scenes: Array) -> void:
	_scenes = scenes
	if _spec["kind"] == "scene":
		_fill_scenes()


## Cameras of the scene that the node shows: {"id", "title"}.
func show_scene_cameras(cameras: Array) -> void:
	_scene_cameras = cameras
	if _spec["kind"] == "scene_camera":
		_fill_scene_cameras()


## Clips of the model that has this field.
func show_clips(clips: PackedStringArray) -> void:
	_clips = clips
	if _spec["kind"] == "animation":
		_fill_clips()


## The own expressions of the character that has this field, name -> title. Null: its file is not
## loaded, so any name may be right.
func show_expressions(expressions: Variant) -> void:
	_knows_expressions = expressions is Dictionary
	_expressions = expressions if expressions is Dictionary else {}
	if _spec["kind"] == "expression":
		_fill_expressions()


## Text that is typed but not reported yet.
func finish_typing() -> void:
	if _text != null and _text.is_editing():
		_apply_text()


func _size() -> int:
	return 2 if _spec["kind"] == "vector2" else 3


func _set_range(control: Range) -> void:
	var low: float = _spec["min"]
	var high: float = _spec["max"]
	var step := 1.0 if _spec["kind"] == "int" else (0.01 if high - low <= 2.0 else 0.1)
	if _spec["kind"] == "float" and low > 0.0 and low < step:
		step = 0.01
	# Values are rounded to steps counted from the minimum, so it must be a round number.
	control.min_value = floorf(low / step) * step
	control.max_value = high
	control.step = step


func _add_number() -> void:
	var spin := SpinBox.new()
	_set_range(spin)
	spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spin.value_changed.connect(_on_number_changed.bind(spin))
	var field := spin.get_line_edit()
	field.add_theme_font_size_override("font_size", 13)
	field.add_theme_constant_override("minimum_character_width", 3)
	field.add_theme_stylebox_override("normal", AppTheme.box(AppTheme.CANVAS, 4, 5, 3))
	_ranges.append(spin)
	add_child(spin)


func _on_number_changed(value: float, source: SpinBox) -> void:
	value = String.num(value, step_decimals(source.step)).to_float()  # 45, not 45.0000000001
	if _spec["kind"] in ["vector3", "vector2"]:
		# Only this component: the others may be more precise than the control shows.
		var vector: Array = [0.0, 0.0, 0.0].slice(0, _size())
		if _value is Array and _value.size() == _size():
			vector = _value.duplicate()
		vector[_ranges.find(source)] = value
		value_edited.emit(vector)
	else:
		value_edited.emit(value)


func _add_color() -> void:
	_color = ColorPickerButton.new()
	_color.custom_minimum_size = Vector2(56, 28)
	_color.edit_alpha = false
	if _spec["kind"] == "color":
		_color.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_color.color_changed.connect(
		func(color: Color) -> void: value_edited.emit("#" + color.to_html(false))
	)
	_color.pressed.connect(picking_started.emit)
	_color.popup_closed.connect(picking_ended.emit)
	add_child(_color)
	if _spec.get("pick", false):
		var pick := Button.new()
		pick.text = "Pick"
		pick.tooltip_text = "Click a preview to take its color. Esc cancels."
		pick.add_theme_font_size_override("font_size", 13)
		pick.pressed.connect(pick_requested.emit)
		add_child(pick)


func _show_color() -> void:
	if ParamSpec.is_color(_value) and "#" + _color.color.to_html(false) != _value:
		_color.color = Color(_value as String)


func _apply_text() -> void:
	if _text.text != _value:
		value_edited.emit(_text.text)


func _fill_background() -> void:
	_list.clear()
	_list_values.clear()
	_add_item("Video", "video")
	_add_item("Transparent", "transparent")
	_add_item("Color", _value if ParamSpec.is_color(_value) else NEW_BACKGROUND)
	_list.select(_list_values.find(_value))
	_color.visible = ParamSpec.is_color(_value)
	_show_color()


func _fill_scenes() -> void:
	_list.clear()
	_list_values.clear()
	for scene: Dictionary in _scenes:
		_add_item(scene["title"], scene["id"])
	if _value not in _list_values:
		_add_item("%s (not found)" % _value if _value != "" else "Choose a scene", _value)
	_list.select(_list_values.find(_value))


func _fill_scene_cameras() -> void:
	_list.clear()
	_list_values.clear()
	_add_item(ACTIVE_CAMERA, "")
	for camera: Dictionary in _scene_cameras:
		_add_item(camera["title"], camera["id"])
	if _value not in _list_values:
		_add_item("%s (not found)" % _value, _value)
	_list.select(_list_values.find(_value))
	_list.tooltip_text = "The active camera is the one that the scene, its events and scripts choose"


func _fill_clips() -> void:
	_list.clear()
	_list_values.clear()
	_add_item(NO_CLIP, "")
	for clip in _clips:
		_add_item(clip, clip)
	if _value not in _list_values:
		_add_item("%s (not found)" % _value, _value)
	_list.select(_list_values.find(_value))
	_list.disabled = _list_values.size() == 1
	_list.tooltip_text = "This model has no animations" if _list.disabled else ""


## The files of the project are read from the disk only for an open list.
func _fill_files(is_open: bool) -> void:
	_list.clear()
	_list_values.clear()
	_actions.clear()
	var kind: String = _spec["kind"]
	var own: PackedStringArray = []
	if is_open and _files != null:
		own = _files.list(Assets.extensions_of(kind))
	var built_in: PackedStringArray = []
	match kind:
		"model":
			built_in = ModelLibrary.built_in()
		"avatar":
			built_in = ModelLibrary.built_in_avatars()
		"image":
			built_in = ModelLibrary.built_in_images()
		"pose":
			built_in = ModelLibrary.built_in_poses()
	if _spec.get("optional", false):
		_add_item(NO_CLIP, "")
	if _value == "" and kind in ["lut", "sound"]:
		_add_item("Choose a .cube file" if kind == "lut" else "Choose a sound file", "")
	elif _value != "" and _value not in own and _value not in built_in:
		_add_item(str(_value).get_file(), _value)
	_add_group(PROJECT, own, ModelLibrary.titles(own))
	_add_group(BUILT_IN, built_in, Array(built_in).map(ModelLibrary.title))
	_list.select(_list_values.find(_value))
	_list.tooltip_text = str(_value)
	_add_separator("")
	_add_action(IMPORT_FILE, _choose_file)
	_add_action(SHOW_IN_FOLDER, func() -> void: _files.show_file(_value))
	var has_folder: bool = (
		_files != null and _value is String and _value != "" and not _value.begins_with(Assets.BUILTIN)
	)
	_list.set_item_disabled(_list.item_count - 1, not has_folder)
	if is_open and _files != null and kind not in ["lut", "sound", "pose"]:
		_show_thumbnails()


## Only in the open list: the closed one stays as low as other fields.
func _show_thumbnails() -> void:
	var popup := _list.get_popup()
	for i in _list_values.size():
		if _list_values[i] is String and _list_values[i] != "":
			popup.set_item_icon(i, _files.thumbnails.menu_icon(_files.resolve(_list_values[i])))
			popup.set_item_icon_max_width(i, Thumbnails.MENU_SIZE.x)


func _on_thumbnail_made(file: String) -> void:
	if _list == null or not _list.get_popup().visible:
		return
	for i in _list_values.size():
		if _list_values[i] is String and _list_values[i] != "" and _files.resolve(_list_values[i]) == file:
			_list.get_popup().set_item_icon(i, _files.thumbnails.menu_icon(file))


func _add_group(title: String, paths: PackedStringArray, titles: Array) -> void:
	if not paths.is_empty():
		_add_separator(title)
	for i in paths.size():
		_add_item(titles[i], paths[i])


func _add_separator(title: String) -> void:
	_list.add_separator(title)
	_list_values.append(null)


func _add_action(title: String, action: Callable) -> void:
	_actions[_list_values.size()] = action
	_add_item(title, null)


func _choose_file() -> void:
	Dialogs.choose_file(self, _spec["kind"], func(path: String) -> void: value_edited.emit(path))


func _fill_choice() -> void:
	_list.clear()
	_list_values.clear()
	for option: String in _spec["options"]:
		_add_item(_spec["options"][option], option)
	if _value not in _list_values:
		_add_item(str(_value), _value)
	_list.select(_list_values.find(_value))


func _fill_expressions() -> void:
	_list.clear()
	_list_values.clear()
	for option: String in _spec["options"]:
		_add_item(_spec["options"][option], option)
	if not _expressions.is_empty():
		_list.add_separator("Own expressions")
		_list_values.append(null)
	for name: String in _expressions:
		if name not in _list_values:
			_add_item(_expressions[name], name)
	if _value not in _list_values:
		var unknown := str(_value)
		_add_item("%s (not found)" % unknown if _knows_expressions else unknown, _value)
	_list.select(_list_values.find(_value))


func _fill_cameras() -> void:
	_list.clear()
	_list_values.clear()
	var names := _cameras.map(func(camera: Dictionary) -> String: return camera["name"])
	var selected := -1
	for camera: Dictionary in _cameras:
		var name: String = camera["name"]
		# A name survives plugging in other cameras, but two equal cameras need the index.
		var is_unique := names.count(name) == 1
		_add_item(name if is_unique else "%s (%d)" % [name, camera["index"]],
			name if is_unique else camera["index"])
		if _is_camera(camera) and selected < 0:
			selected = _list_values.size() - 1
	if selected < 0:
		var text := "Camera %d" % _value if ParamSpec.is_number(_value) else str(_value)
		_add_item(text if _cameras.is_empty() else text + " (not found)", _value)
		selected = _list_values.size() - 1
	_list.select(selected)


## The same rules as `find_camera` of the tracker.
func _is_camera(camera: Dictionary) -> bool:
	if ParamSpec.is_number(_value):
		return camera["index"] == _value
	return _value is String and _value != "" and _value.to_lower() in camera["name"].to_lower()


func _add_item(text: String, value: Variant) -> void:
	_list.add_item(text)
	_list_values.append(value)


func _on_item_selected(index: int) -> void:
	if _list.is_item_separator(index):
		return
	var action: Variant = _actions.get(index)
	var value: Variant = _list_values[index]
	if is_file():
		show_value(_value)  # the new file may need time, or be refused
	if action != null:
		action.call()
	elif not is_file() or value != _value:
		value_edited.emit(value)
