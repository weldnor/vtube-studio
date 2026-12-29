class_name SceneInspector
extends VBoxContainer
## The fields of the selected object, or of the scene itself. Made from `SceneRegistry`.

const SUBTITLES: Dictionary = {
	"model": "3D model",
	"avatar": "3D character. It follows your head, face and hands, the place of the object is under its feet.",
	"light": "Light. It changes the models, the video keeps its own colors.",
	"camera": "Camera of the scene. It does not depend on the real one.",
	"webcam": "Webcam, cut out of the video.",
	"head": "Head. Tracking sets its position, objects inside follow it.",
	"hand": "Hand. Tracking sets its position, objects inside follow the palm, also of an Avatar.",
	"particles": "Particles. Copies of an image fall through the area: snow, confetti, leaves.",
	"image": "Image over the frame",
	"text": "Text over the frame",
	"timer": "Timer. It has no picture: it sends the signal “timeout” to the scripts that are "
		+ "connected to it.",
	"sound": "Sound. It plays while the scene is on the air, into the “Sounds” node of the pipeline.",
}
const BACKGROUND_NOTE := (
	"Fills the frame behind all objects, from any camera. The video includes you: if you move "
	+ "“You”, a second copy shows behind it. Choose a color to avoid that. "
	+ "Transparent is black until a Blend node puts the scene over another picture: connect the "
	+ "scene to its input “overlay”."
)
const NO_CAMERA_NOTE := (
	"The character stands still: it needs a Camera node in the pipeline to follow you."
)
const VIDEO_NOTE := (
	"The background of this scene is the video, so you are seen next to the character. Choose a "
	+ "color in the settings of the scene to hide yourself."
)
const NO_SOUNDS_NOTE := (
	"Nobody hears it yet: add a “Sounds” node on Pipeline and link it to “Voice output”."
)
const AMBIENT_NOTE := "Lights the models. The video keeps its own colors."
const CAMERA_TIME_NOTE := (
	"How long the picture moves when another camera is chosen, here, by an event or by a script. "
	+ "0 switches at once."
)

## The user wants to see the code of the script.
signal script_edit_requested
signal script_new_requested
signal script_choose_requested
## The user wants to make a pose for the avatar.
signal pose_edit_requested

## Field -> ParamControl.
var fields: Dictionary = {}
## Field -> LinkField, only those that can follow the face or a hand.
var links: Dictionary = {}
var script_field: ScriptField
## Field -> OutsideNote, for every field with a file.
var outside: Dictionary = {}
var show_camera := Button.new()
var fit_camera := Button.new()
var edit_pose := Button.new()
var pose_panel: PosePanel
var duplicate_scene := Button.new()
var remove_scene := Button.new()
## Returns the clips of the selected model.
var get_clips := func() -> PackedStringArray: return []
## Returns the SceneAvatar of the selected object, or null.
var get_avatar := func() -> SceneAvatar: return null
## About the character of the selected object.
var avatar_note := _note("")
var avatar_warning := _note("")

var _edit: SceneEdit
var _pose: PoseEdit
var _tracking: Tracking
var _title := AppTheme.label("", 17, 600)
var _swatch := TextureRect.new()
var _subtitle := _note("")
var _problems := _note("")
var _notes := VBoxContainer.new()
var _content := VBoxContainer.new()
var _shown: Array = []  # what the controls belong to: scene, object, type, type of the parent


func _init(edit: SceneEdit, tracking: Tracking, pose: PoseEdit) -> void:
	_edit = edit
	_pose = pose
	_tracking = tracking
	add_theme_constant_override("separation", 10)
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 8)
	_swatch.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	line.add_child(_swatch)
	_title.clip_text = true
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.add_child(_title)
	add_child(line)
	add_child(_subtitle)
	_problems.add_theme_color_override("font_color", AppTheme.ERROR_LINE)
	add_child(_problems)
	avatar_warning.add_theme_color_override("font_color", AppTheme.OBJECT_COLORS["light"])
	add_child(avatar_warning)
	add_child(avatar_note)
	_notes.add_theme_constant_override("separation", 10)
	add_child(_notes)
	_content.add_theme_constant_override("separation", 10)
	add_child(_content)
	pose_panel = PosePanel.new(pose)
	pose_panel.get_avatar = func() -> SceneAvatar: return get_avatar.call()
	add_child(pose_panel)
	pose.changed.connect(_show_pose)

	show_camera.pressed.connect(func() -> void: _edit.set_scene_value("camera", _edit.selected))
	edit_pose.text = "Edit pose..."
	edit_pose.custom_minimum_size.y = 36
	edit_pose.tooltip_text = "Turn the bones of the character in the 3D view and save it as a pose"
	edit_pose.pressed.connect(pose_edit_requested.emit)
	fit_camera.text = "Fit to webcam"
	fit_camera.tooltip_text = "Move the camera to where the webcam fills the frame"
	fit_camera.pressed.connect(func() -> void: _edit.fit_to_webcam())
	duplicate_scene.text = "Duplicate scene"
	duplicate_scene.pressed.connect(func() -> void: _edit.duplicate_scene())
	remove_scene.text = "Delete scene"
	remove_scene.pressed.connect(func() -> void: _edit.remove_scene())
	for pair: Array in [[show_camera, fit_camera], [duplicate_scene, remove_scene]]:
		var buttons := HBoxContainer.new()
		for button: Button in pair:
			button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			button.custom_minimum_size.y = 36
			buttons.add_child(button)
		add_child(buttons)


func refresh() -> void:
	var scenes := _edit.model.scenes
	var type := _edit.type()
	var parent := str(scenes.object(_edit.scene, _edit.selected).get("parent", ""))
	var parent_type := str(scenes.object(_edit.scene, parent).get("type", ""))
	if _shown != [_edit.scene, _edit.selected, type, parent_type]:
		_build(type, parent_type)
	var is_scene := _edit.selected == ""
	visible = _edit.scene != ""
	_title.text = (
		"Scene settings" if is_scene else scenes.object_title(_edit.scene, _edit.selected)
	)
	_swatch.visible = not is_scene
	var color: Color = AppTheme.OBJECT_COLORS.get(type, AppTheme.TEXT_DIM)
	if _swatch.get_meta("color", Color.BLACK) != color:
		_swatch.set_meta("color", color)
		_swatch.texture = AppTheme.color_swatch(color)
	_subtitle.text = SUBTITLES.get(type, "Unknown type of object. You can only delete it.")
	_show_pose()
	var lines: PackedStringArray = []
	for problem in _edit.model.scene_problems:
		if problem.scene == _edit.scene and problem.object == _edit.selected:
			lines.append(problem.text.left(1).to_upper() + problem.text.substr(1))
	_problems.text = "\n".join(lines)
	_problems.visible = not lines.is_empty()
	show_avatar()

	show_camera.get_parent().visible = type == "camera"
	var is_shown: bool = str(scenes.value(_edit.scene, "camera")) == _edit.selected
	show_camera.disabled = is_shown
	show_camera.text = "Shown now" if is_shown else "Show this camera"
	remove_scene.get_parent().visible = is_scene
	var is_on_air := is_scene and not scenes.shown_by(_edit.scene).is_empty()
	remove_scene.disabled = is_on_air
	remove_scene.tooltip_text = "The pipeline shows this scene" if is_on_air else ""
	if script_field != null:
		script_field.show_value(_edit.script_value(), _edit.script_files())
	for field: String in fields:
		var control: ParamControl = fields[field]
		control.show_value(
			scenes.value(_edit.scene, field) if is_scene
			else scenes.object_value(_edit.scene, _edit.selected, field)
		)
		if field == "animation":
			control.show_clips(get_clips.call())
	for field: String in outside:
		(outside[field] as OutsideNote).show_value(_file_of(_shown[0], _shown[1], field), _edit.model.files)
	_notes.visible = outside.values().any(func(note: OutsideNote) -> bool: return note.visible)
	if not links.is_empty():
		var all: Variant = scenes.object_value(_edit.scene, _edit.selected, "links")
		for link: LinkField in links.values():
			link.show_links(all if all is Array else [], _has_camera())


## What the character can do. It is known only after the file is loaded.
func show_avatar() -> void:
	var is_avatar := _edit.type() == "avatar"
	var avatar: SceneAvatar = get_avatar.call() if is_avatar else null
	var warnings: PackedStringArray = []
	if is_avatar and not _has_camera():
		warnings.append(NO_CAMERA_NOTE)
	if is_avatar and _edit.model.scenes.value(_edit.scene, "background") == "video":
		warnings.append(VIDEO_NOTE)
	if is_avatar and _tracking.voice_error != "":
		if _edit.model.scenes.object_value(_edit.scene, _edit.selected, "mouth") != "camera":
			warnings.append(_tracking.voice_error)
	if _edit.type() == "sound" and not _has_node("AudioSounds"):
		warnings.append(NO_SOUNDS_NOTE)
	avatar_warning.text = "\n".join(warnings)
	avatar_warning.visible = not warnings.is_empty()
	var lines: PackedStringArray = []
	if avatar != null and avatar.is_loading():
		lines.append("Loading the character...")
	elif avatar != null and avatar.model != null:
		var missing := avatar.missing()
		if not missing.is_empty():
			lines.append("This character does not have: %s." % ", ".join(missing))
		lines.append("%d triangles, %d materials." % [avatar.triangles, avatar.materials])
	avatar_note.text = "\n".join(lines)
	avatar_note.visible = not lines.is_empty()
	edit_pose.disabled = avatar == null or avatar.model == null
	if fields.has("expression"):
		(fields["expression"] as ParamControl).show_expressions(
			avatar.expressions() if avatar != null else null
		)


## While a pose is being made, only it is here.
func _show_pose() -> void:
	_content.visible = not _pose.is_open
	_subtitle.visible = _edit.selected != "" and not _pose.is_open


func _has_camera() -> bool:
	return _has_node("CameraSource")


func _has_node(type: String) -> bool:
	return Array(_edit.model.node_ids()).any(
		func(id: String) -> bool: return _edit.model.node_type(id) == type
	)


func _build(type: String, parent_type: String) -> void:
	# Before the old controls are gone: a field that loses the focus reports its last text.
	for control: ParamControl in fields.values():
		control.finish_typing()
	_shown = [_edit.scene, _edit.selected, type, parent_type]
	fields.clear()
	links.clear()
	script_field = null
	outside.clear()
	if edit_pose.get_parent() != null:
		edit_pose.get_parent().remove_child(edit_pose)
	for part: Container in [_notes, _content]:
		for child in part.get_children():
			part.remove_child(child)
			child.queue_free()
	if _edit.scene == "":
		return
	if _edit.selected == "":
		_add("name", SceneRegistry.SCENE_FIELDS["name"])
		_add_script()
		_add("background", SceneRegistry.SCENE_FIELDS["background"])
		_content.add_child(_note(BACKGROUND_NOTE))
		_add("ambient", SceneRegistry.SCENE_FIELDS["ambient"])
		_content.add_child(_note(AMBIENT_NOTE))
		_add("camera_time", SceneRegistry.SCENE_FIELDS["camera_time"])
		_content.add_child(_note(CAMERA_TIME_NOTE))
		return
	var specs := SceneRegistry.fields(type)
	for field: String in specs:
		if field == "script":
			_add_script()
		elif field == "hide_after" and parent_type == "avatar":
			pass  # the head and the hands of a character are always there
		elif field not in ["parent", "links"]:  # changed in the tree and next to the fields
			_add(field, specs[field])
			if field == "pose":
				_content.add_child(edit_pose)


func _add_script() -> void:
	script_field = ScriptField.new()
	script_field.value_edited.connect(func(value: String) -> void: _edit.assign_script(value))
	script_field.new_requested.connect(script_new_requested.emit)
	script_field.choose_requested.connect(script_choose_requested.emit)
	script_field.edit_requested.connect(script_edit_requested.emit)
	script_field.show_requested.connect(
		func() -> void: _edit.model.files.show_file(_edit.script_value())
	)
	_add_outside("script", "script")
	_content.add_child(script_field)


func _add(field: String, spec: Dictionary) -> void:
	var control := ParamControl.new()
	control.setup(field, spec, spec["default"])
	var scene := _edit.scene
	var object := _edit.selected
	control.value_edited.connect(
		func(value: Variant) -> void: _on_edited(scene, object, field, value, spec["kind"])
	)
	control.picking_started.connect(func() -> void: _edit.model.begin_gesture())
	control.picking_ended.connect(func() -> void: _edit.model.end_gesture())
	fields[field] = control
	if control.is_file():
		control.use_files(_edit.model.files)
		_add_outside(field, spec["kind"])
	var link: LinkField = null
	if object != "" and not ObjectLinks.axes(_edit.type(), field).is_empty():
		link = LinkField.new()
		link.setup(_edit.type(), field, _tracking)
		link.link_edited.connect(
			func(axis: String, value: Dictionary) -> void:
				_on_linked(scene, object, field, axis, value)
		)
		links[field] = link
	var line: Control = control  # the button is at its end
	if spec["kind"] in ["vector3", "vector2"] or spec.has("title") and spec["kind"] == "float":
		# The title is too long to be on the same line.
		var title := control.get_child(0) as Label
		if title != null:
			line = HBoxContainer.new()
			var text := AppTheme.label(title.text, 13)
			text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			line.add_child(text)
			_content.add_child(line)
			title.visible = false
	elif control.get_child(0) is Label:
		(control.get_child(0) as Control).custom_minimum_size.x = 96
	_content.add_child(control)
	if link != null:
		line.add_child(link.button)
		_content.add_child(link)


## `object` is given, because a field may report its text when another object is selected already.
func _on_edited(scene: String, object: String, field: String, value: Variant, kind: String) -> void:
	if kind in Assets.FILE_KINDS and value != "":
		_edit.model.files.bring(
			value, kind, func(path: String) -> void: _change(scene, object, {field: path})
		)
		return
	_change(scene, object, {field: value})


func _change(scene: String, object: String, values: Dictionary) -> void:
	if not _edit.has(scene, object):
		return  # it was deleted while the file was being copied
	_edit.edit_started.emit()
	var scenes := _edit.model.scenes
	if object == "":
		for field: String in values:
			scenes.set_value(scene, field, values[field])
	else:
		scenes.set_object_values(scene, object, values)
	if _shown.slice(0, 2) == [_edit.scene, _edit.selected]:
		refresh()  # also when it was refused: the controls must show what the project has


func _add_outside(field: String, kind: String) -> void:
	var note := OutsideNote.new(200.0)
	var scene := _edit.scene
	var object := _edit.selected
	note.copy_requested.connect(func() -> void: _copy_to_project(scene, object, field, kind))
	note.show_requested.connect(
		func() -> void: _edit.model.files.show_file(_file_of(scene, object, field))
	)
	outside[field] = note
	_notes.add_child(note)


func _file_of(scene: String, object: String, field: String) -> String:
	var scenes := _edit.model.scenes
	var value: Variant = (
		scenes.value(scene, field) if object == "" else scenes.object_value(scene, object, field)
	)
	return value if value is String else ""


func _copy_to_project(scene: String, object: String, field: String, kind: String) -> void:
	var old := _file_of(scene, object, field)
	_edit.model.files.bring(
		old, kind,
		func(path: String) -> void:
			if not _edit.has(scene, object) or _file_of(scene, object, field) != old:
				return  # the user has chosen another file meanwhile
			var values := {field: path}
			if field == "model":  # the same model has the same animations
				values["animation"] = _edit.model.scenes.object_value(scene, object, "animation")
			_change(scene, object, values)
	)


func _on_linked(
	scene: String, object: String, field: String, axis: String, link: Dictionary
) -> void:
	_edit.edit_started.emit()
	var scenes := _edit.model.scenes
	var all: Variant = scenes.object_value(scene, object, "links")
	var next := ObjectLinks.with(all if all is Array else [], field, axis, link)
	var error := scenes.set_object_value(scene, object, "links", next)
	refresh()
	if error != "":
		_edit.refused.emit(error.left(1).to_upper() + error.substr(1) + ".")


static func _note(text: String) -> Label:
	var label := AppTheme.label(text, 13, 400, AppTheme.TEXT_DIM)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.custom_minimum_size.x = 200
	return label


## The button is kept when the fields are built again.
func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and is_instance_valid(edit_pose) and edit_pose.get_parent() == null:
		edit_pose.free()
