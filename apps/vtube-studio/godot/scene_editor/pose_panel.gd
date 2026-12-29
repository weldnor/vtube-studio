class_name PosePanel
extends VBoxContainer
## The pose that the user is making, instead of the fields of the avatar, see `PoseEdit`.

const HINT := (
	"Click a joint in the 3D view and turn it with the circles. The fingers appear when a hand is "
	+ "chosen. The pose is not on air until it is saved."
)
const ANGLE := {
	"kind": "vector3", "default": [0.0, 0.0, 0.0], "min": -PoseEdit.MAX_ANGLE, "max": PoseEdit.MAX_ANGLE,
	"title": "Turn",
}
const SHIFT := {
	"kind": "vector3", "default": [0.0, 0.0, 0.0], "min": -1000.0, "max": 1000.0, "title": "Shift",
}

var list := OptionButton.new()
var turn := ParamControl.new()
var shift := ParamControl.new()
var reset_bone := Button.new()
var copy_side := Button.new()
var reset_all := Button.new()
var undo := Button.new()
var file_name := LineEdit.new()
var save := Button.new()
var cancel := Button.new()
var error := AppTheme.label("", 13, 400, AppTheme.ERROR_LINE)
## Returns the SceneAvatar of the selected object, or null.
var get_avatar := func() -> SceneAvatar: return null

var _pose: PoseEdit
var _bones: PackedStringArray = []


func _init(pose: PoseEdit) -> void:
	_pose = pose
	add_theme_constant_override("separation", 10)
	var hint := AppTheme.label(HINT, 13, 400, AppTheme.TEXT_DIM)
	for label: Label in [hint, error]:
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.custom_minimum_size.x = 200
	add_child(hint)
	list.fit_to_longest_item = false
	list.item_selected.connect(_on_chosen)
	add_child(list)
	turn.setup("rotation", ANGLE, ANGLE["default"])
	turn.value_edited.connect(func(value: Array) -> void: _pose.set_values({"rotation": value}))
	add_child(turn)
	shift.setup("position", SHIFT, SHIFT["default"])
	shift.value_edited.connect(func(value: Array) -> void: _pose.set_values({"position": value}))
	add_child(shift)
	_add_button(reset_bone, "Reset bone", "Back to where it is without a pose", _pose.reset_bone)
	_add_button(copy_side, "Copy to other side", "The other arm or leg does the same", _pose.copy_to_other_side)
	_add_button(undo, "Undo", "Ctrl+Z", _pose.undo)
	_add_button(reset_all, "Reset all", "All bones without a pose", _pose.reset_all)
	_add_line([reset_bone, copy_side])
	_add_line([undo, reset_all])
	add_child(HSeparator.new())
	file_name.placeholder_text = "Name of the pose"
	file_name.text_submitted.connect(func(_text: String) -> void: _save())
	add_child(file_name)
	add_child(error)
	_add_button(save, "Save pose", "Save into the project and give it to the avatar", _save)
	save.theme_type_variation = "PrimaryButton"
	_add_button(cancel, "Cancel", "Forget the changes", _pose.cancel)
	_add_line([save, cancel])
	_pose.changed.connect(refresh)
	refresh()


func refresh() -> void:
	if visible != _pose.is_open:
		visible = _pose.is_open
		error.text = ""
		file_name.text = _pose.usual_name() if visible else ""
	error.visible = error.text != ""
	if not visible:
		return
	if _bones != _pose.bones():
		_bones = _pose.bones()
		list.clear()
		list.add_item("Choose a bone")
		for bone in _bones:
			list.add_item(bone.capitalize())
	list.select(_bones.find(_pose.bone) + 1)
	turn.visible = _pose.bone != ""
	turn.show_value(_pose.values()["rotation"])
	shift.visible = _pose.bone == PoseEdit.HIPS
	shift.show_value(_pose.values()["position"])
	reset_bone.disabled = _pose.bone == ""
	copy_side.disabled = _pose.other_side(_pose.bone) == ""
	undo.disabled = not _pose.can_undo()


func _on_chosen(index: int) -> void:
	_pose.select(_bones[index - 1] if index > 0 else "")


func _save() -> void:
	error.text = _pose.save(file_name.text, get_avatar.call())
	error.visible = error.text != ""


static func _add_button(button: Button, text: String, tooltip: String, action: Callable) -> void:
	button.text = text
	button.tooltip_text = tooltip
	button.pressed.connect(action)


func _add_line(buttons: Array) -> void:
	var line := HBoxContainer.new()
	for button: Button in buttons:
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.custom_minimum_size.y = 36
		line.add_child(button)
	add_child(line)
