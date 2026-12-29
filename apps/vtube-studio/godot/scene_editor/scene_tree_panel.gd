class_name SceneTreePanel
extends PanelContainer
## The scenes of the project and the objects of the open one as a tree. Keeps no state of its own.

const EYE := '<path d="M1 7s3-4.5 7-4.5S15 7 15 7s-3 4.5-7 4.5S1 7 1 7z" fill="none" stroke="#%s" stroke-width="1.4"/><circle cx="8" cy="7" r="2" fill="#%s"/>'


## Buttons in the last column.
const EYE_BUTTON := 0
const SCRIPT_BUTTON := 1

## The icon of the script was clicked; an empty id is the scene itself.
signal script_requested(object: String)


## A line of the menu "Add object".
class Choice:
	extends RefCounted
	var title: String
	## Without it, the line is the title of a group.
	var run: Callable
	## Of the new object; empty for a command.
	var type: String
	var file: String  # as in the project

	func _init(new_title: String, new_run := Callable(), new_type := "", new_file := "") -> void:
		title = new_title
		run = new_run
		type = new_type
		file = new_file


class ObjectTree:
	extends Tree
	## Reparents objects with the mouse.
	var edit: SceneEdit

	func _get_drag_data(at: Vector2) -> Variant:
		var item := get_item_at_position(at)
		if item == null:
			return null
		set_drag_preview(AppTheme.label(item.get_text(0)))
		return {"scene_object": item.get_metadata(0)}

	func _can_drop_data(at: Vector2, data: Variant) -> bool:
		if not data is Dictionary:
			return false
		if data.has("asset"):
			drop_mode_flags = DROP_MODE_ON_ITEM
			return edit.can_take(owner_at(at), data["asset"])
		if not data.has("scene_object"):
			return false
		drop_mode_flags = DROP_MODE_ON_ITEM | DROP_MODE_INBETWEEN
		var id: String = data["scene_object"]
		var parent: String = target(at)[0]
		if parent in edit.model.scenes.branch(edit.scene, id):
			return false
		var scenes := edit.model.scenes
		var type := str(scenes.object(edit.scene, id).get("type", ""))
		return SceneRegistry.check_parent(
			type, str(scenes.object(edit.scene, parent).get("type", ""))
		) == ""

	func _drop_data(at: Vector2, data: Variant) -> void:
		if data.has("asset"):
			# The tree is filled again by the change, which must not happen inside of its own event.
			edit.give.call_deferred(owner_at(at), data["asset"])
			return
		var place := target(at)
		edit.move(data["scene_object"], place[0], place[1])

	## The object in this row; empty under the last one.
	func owner_at(at: Vector2) -> String:
		var item := get_item_at_position(at)
		return str(item.get_metadata(0)) if item != null else ""

	## The new parent and the object to stay before; empty is the scene and the end.
	func target(at: Vector2) -> Array[String]:
		var item := get_item_at_position(at)
		if item == null:
			return ["", ""]
		var section := get_drop_section_at_position(at)
		if section == 0:
			return [item.get_metadata(0), ""]
		if section == 2:  # under an open branch: the line is above its first child
			return [item.get_metadata(0), item.get_first_child().get_metadata(0)]
		var holder := item.get_parent()
		var parent := "" if holder == get_root() else str(holder.get_metadata(0))
		if section < 0:
			return [parent, item.get_metadata(0)]
		var next := item.get_next()
		return [parent, str(next.get_metadata(0)) if next != null else ""]


var scenes := OptionButton.new()
var new_scene := Button.new()
var settings := Button.new()
## The icon of the script of the scene.
var settings_script := Button.new()
var tree := ObjectTree.new()
var add_button := MenuButton.new()
var duplicate_button := Button.new()
var remove_button := Button.new()
var items: Dictionary = {}  # object id -> TreeItem

var _edit: SceneEdit
var _empty := AppTheme.label("The project has no scenes yet.", 14, 400, AppTheme.TEXT_DIM)
var _actions: Array[Callable] = []  # of the menu items
var _menu_files: Dictionary = {}  # index of a menu item -> file that can be opened
var _is_filling := false
var _shown_icon := AppTheme.icon(16, 14, EYE % ["b9b9be", "b9b9be"])
var _hidden_icon := AppTheme.icon(16, 14, EYE % ["55555c", "55555c"] + '<path d="M2 13L14 1" stroke="#b9b9be" stroke-width="1.4"/>')
var _swatches: Dictionary = {}
var _scripts: ScriptHost
var _script_icon := AppTheme.script_icon(AppTheme.TEXT_DIM)
var _stopped_icon := AppTheme.script_icon(AppTheme.ERROR_LINE)


func _init(edit: SceneEdit, scripts: ScriptHost) -> void:
	_edit = edit
	_scripts = scripts
	tree.edit = edit
	custom_minimum_size.x = 260
	add_theme_stylebox_override("panel", AppTheme.box(AppTheme.PANEL, 0, 12, 12))
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 8)
	add_child(column)

	var line := HBoxContainer.new()
	line.add_child(AppTheme.label("Scene", 14, 600))
	scenes.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scenes.clip_text = true
	scenes.fit_to_longest_item = false
	scenes.custom_minimum_size.y = 32
	scenes.item_selected.connect(
		func(index: int) -> void: _edit.open(_edit.model.scenes.ids()[index])
	)
	line.add_child(scenes)
	new_scene.text = "+"
	new_scene.tooltip_text = "New scene"
	new_scene.pressed.connect(func() -> void: _edit.add_scene())
	line.add_child(new_scene)
	column.add_child(line)

	settings.text = "Scene settings"
	settings.toggle_mode = true
	settings.alignment = HORIZONTAL_ALIGNMENT_LEFT
	settings.theme_type_variation = "RowButton"
	settings.pressed.connect(
		func() -> void:
			_edit.select("")
			refresh()  # a pressed button stays pressed
	)
	settings.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	settings_script.theme_type_variation = "RowButton"
	settings_script.pressed.connect(func() -> void: script_requested.emit(""))
	var settings_line := HBoxContainer.new()
	settings_line.add_child(settings)
	settings_line.add_child(settings_script)
	column.add_child(settings_line)
	column.add_child(_empty)

	tree.columns = 3
	tree.hide_root = true
	tree.allow_search = false  # letters are shortcuts
	tree.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tree.set_column_expand(1, false)
	tree.set_column_custom_minimum_width(1, 52)
	tree.set_column_expand(2, false)
	tree.set_column_custom_minimum_width(2, 48)
	tree.item_selected.connect(_on_selected)
	tree.nothing_selected.connect(func() -> void: _edit.select.call_deferred(""))
	tree.item_activated.connect(start_renaming)
	tree.item_edited.connect(_on_renamed)
	tree.button_clicked.connect(_on_button)
	column.add_child(tree)

	var actions := HBoxContainer.new()
	add_button.text = "Add object"
	add_button.flat = false
	add_button.focus_mode = Control.FOCUS_ALL
	add_button.theme_type_variation = "Button"
	add_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_button.about_to_popup.connect(_fill_menu)
	add_button.get_popup().index_pressed.connect(func(index: int) -> void: _actions[index].call())
	_edit.model.files.thumbnails.made.connect(_on_thumbnail_made)
	actions.add_child(add_button)
	duplicate_button.text = "Copy"
	duplicate_button.tooltip_text = "Duplicate with everything inside, Shift+D"
	duplicate_button.pressed.connect(func() -> void: _edit.duplicate_selected())
	actions.add_child(duplicate_button)
	remove_button.text = "Delete"
	remove_button.tooltip_text = "Delete with everything inside, X"
	remove_button.pressed.connect(func() -> void: _edit.remove_selected())
	actions.add_child(remove_button)
	column.add_child(actions)
	for type: String in AppTheme.OBJECT_COLORS:
		_swatches[type] = AppTheme.color_swatch(AppTheme.OBJECT_COLORS[type])


func refresh() -> void:
	var model := _edit.model.scenes
	var ids := model.ids()
	scenes.clear()
	for id in ids:
		scenes.add_item(model.title(id))
	scenes.select(ids.find(_edit.scene))
	scenes.disabled = ids.is_empty()
	var has_scene := _edit.scene != ""
	_empty.visible = not has_scene
	for control: Control in [settings, tree, add_button.get_parent()]:
		control.visible = has_scene
	settings.set_pressed_no_signal(_edit.selected == "")
	settings_script.visible = has_scene and str(model.value(_edit.scene, "script")) != ""
	settings_script.icon = _icon_of("")
	settings_script.tooltip_text = _script_tooltip("")
	duplicate_button.disabled = _edit.selected == ""
	remove_button.disabled = _edit.selected == ""
	_fill_tree()


func start_renaming() -> void:
	if _edit.selected == "":
		return
	tree.grab_focus()
	tree.set_selected(items[_edit.selected], 0)
	tree.edit_selected(true)


func _fill_tree() -> void:
	if tree.get_edited() != null and tree.has_focus() and _is_renaming():
		return
	_is_filling = true
	var collapsed := {}
	for id: String in items:
		if items[id].collapsed:
			collapsed[id] = true
	tree.clear()
	items.clear()
	tree.create_item()
	var model := _edit.model.scenes
	var objects := model.objects(_edit.scene)
	var wrong := {}
	for problem in _edit.model.scene_problems:
		if problem.scene == _edit.scene:
			wrong[problem.object] = "%s\n%s" % [wrong.get(problem.object, ""), problem.text]
	_add_children("", tree.get_root(), objects)
	# Objects without a proper parent must be visible too, or nobody could repair them.
	for data: Dictionary in objects:
		if not items.has(data["id"]):
			_add_item(data, tree.get_root())
	for id: String in items:
		var item: TreeItem = items[id]
		item.collapsed = collapsed.has(id)
		var visible_value: Variant = model.object_value(_edit.scene, id, "visible")
		var is_logic := SceneRegistry.is_logic(str(model.object(_edit.scene, id).get("type")))
		var is_shown: bool = is_logic or is_same(visible_value, true)
		item.set_text(0, model.object_title(_edit.scene, id))
		item.set_tooltip_text(0, (wrong.get(id, "") as String).strip_edges() if wrong.has(id) else id)
		if wrong.has(id):
			item.set_custom_color(0, AppTheme.ERROR_LINE)
		elif not is_shown:
			item.set_custom_color(0, AppTheme.TEXT_OFF)
		if id == str(model.value(_edit.scene, "camera")):
			item.set_text(1, "Shown")
			item.set_custom_color(1, AppTheme.TEXT_DIM)
			item.set_custom_font_size(1, 12)
		if str(model.object_value(_edit.scene, id, "script")) not in ["", "<null>"]:
			item.add_button(2, _icon_of(id), SCRIPT_BUTTON, false, _script_tooltip(id))
		if not is_logic:
			item.add_button(2, _shown_icon if is_shown else _hidden_icon, EYE_BUTTON, false,
				"Hide" if is_shown else "Show")
	if items.has(_edit.selected):
		items[_edit.selected].select(0)
		tree.scroll_to_item(items[_edit.selected])
	_is_filling = false


func _icon_of(object: String) -> Texture2D:
	return _stopped_icon if _scripts.is_stopped(_edit.scene, object) else _script_icon


func _script_tooltip(object: String) -> String:
	if _scripts.is_stopped(_edit.scene, object):
		return "The script was stopped by a mistake. Open the code"
	return "Open the script"


func _is_renaming() -> bool:
	var focused := get_viewport().gui_get_focus_owner() if is_inside_tree() else null
	return focused is LineEdit and tree.is_ancestor_of(focused)


func _add_children(parent: String, holder: TreeItem, objects: Array) -> void:
	for data: Dictionary in objects:
		if str(data.get("parent", "")) == parent and not items.has(data["id"]):
			_add_children(data["id"], _add_item(data, holder), objects)


func _add_item(data: Dictionary, holder: TreeItem) -> TreeItem:
	var item := tree.create_item(holder)
	item.set_metadata(0, data["id"])
	item.set_icon(0, _swatches.get(data.get("type"), _swatches["camera"]))
	for column: int in [1, 2]:
		item.set_selectable(column, false)
	items[data["id"]] = item
	return item


## Later: the tree is filled again then, which must not happen inside of its own signal.
func _on_selected() -> void:
	if not _is_filling:
		_edit.select.call_deferred(tree.get_selected().get_metadata(0))


## The tree is filled again by the change, which must not happen inside of its own signal.
func _on_renamed() -> void:
	var item := tree.get_edited()
	var id: String = item.get_metadata(0)
	var name := item.get_text(0).strip_edges()
	(func() -> void:
		if _edit.model.scenes.object_title(_edit.scene, id) != name:
			_edit.select(id)
			_edit.set_values({"name": name})
		_fill_tree()
	).call_deferred()


func _on_button(item: TreeItem, _column: int, button: int, _mouse: int) -> void:
	var id: String = item.get_metadata(0)
	if button == SCRIPT_BUTTON:
		script_requested.emit.call_deferred(id)
		return
	var is_shown: bool = is_same(_edit.model.scenes.object_value(_edit.scene, id, "visible"), true)
	(func() -> void:
		_edit.edit_started.emit()
		_edit.model.scenes.set_object_value(_edit.scene, id, "visible", not is_shown)
	).call_deferred()


func _fill_menu() -> void:
	var menu := add_button.get_popup()
	menu.clear()
	_actions.clear()
	_menu_files.clear()
	for choice in add_choices():
		if not choice.run.is_valid():
			menu.add_separator(choice.title)
			_actions.append(Callable())
		elif choice.type == "":
			menu.add_item(choice.title)
			_actions.append(choice.run)
		else:
			_add_to_menu(choice.title, choice.type, choice.run, choice.file)


## What the menu "Add object" has. The files of the project are read from the disk every time.
func add_choices() -> Array[Choice]:
	var result: Array[Choice] = []
	var files := _edit.model.files
	result.append(Choice.new(ParamControl.PROJECT))
	var own := files.list(Assets.MODEL_EXTENSIONS + Assets.AVATAR_EXTENSIONS + Assets.IMAGE_EXTENSIONS
		+ Assets.SOUND_EXTENSIONS)
	var titles := ModelLibrary.titles(own)
	for i in own.size():
		var path := own[i]
		result.append(Choice.new(titles[i], _edit.add_file.bind(path), Assets.kind_of(path), path))
	result.append(Choice.new(
		ParamControl.IMPORT_FILE,
		func() -> void: Dialogs.choose_file(self, "", func(file: String) -> void: _edit.add_file(file))
	))
	result.append(Choice.new(ParamControl.SHOW_IN_FOLDER, files.show_folder))
	result.append(Choice.new(ParamControl.BUILT_IN))
	for path in ModelLibrary.built_in():
		result.append(Choice.new(ModelLibrary.title(path), _edit.add.bind("model", path), "model", path))
	for path in ModelLibrary.built_in_avatars():
		result.append(Choice.new(ModelLibrary.title(path), _edit.add.bind("avatar", path), "avatar", path))
	result.append(Choice.new("Scene"))
	for type: String in ["light", "camera", "webcam", "head", "hand", "particles", "sound"]:
		result.append(Choice.new(SceneRegistry.title(type), _edit.add.bind(type), type))
	result.append(Choice.new("Over the frame"))
	result.append(Choice.new("Text", _edit.add.bind("text"), "text"))
	result.append(Choice.new("For scripts"))
	result.append(Choice.new("Timer", _edit.add.bind("timer"), "timer"))
	return result


## `file` is as in the project, for an item with a picture.
func _add_to_menu(text: String, type: String, action: Callable, file: String = "") -> void:
	var menu := add_button.get_popup()
	if file == "":
		menu.add_icon_item(_swatches[type], text)
	else:
		var full := _edit.model.files.resolve(file)
		_menu_files[menu.item_count] = full
		menu.add_icon_item(_edit.model.files.thumbnails.menu_icon(full), text)
		menu.set_item_icon_max_width(-1, Thumbnails.MENU_SIZE.x)
	_actions.append(action)
	var reason := _edit.why_not_add(type)
	if reason != "":
		menu.set_item_disabled(-1, true)
		menu.set_item_tooltip(-1, reason)


func _on_thumbnail_made(file: String) -> void:
	var menu := add_button.get_popup()
	for index: int in _menu_files:
		if menu.visible and _menu_files[index] == file:
			menu.set_item_icon(index, _edit.model.files.thumbnails.menu_icon(file))
