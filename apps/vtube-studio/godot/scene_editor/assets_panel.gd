class_name AssetsPanel
extends VBoxContainer
## The tab "Assets" under the scene: files of the project and built-in ones with their pictures. They
## are dragged from here into the scene. Does nothing while it is hidden.

const FILTERS: Dictionary = {
	"all": "All", "model": "Models", "avatar": "Avatars", "image": "Images", "script": "Scripts",
	"sound": "Sounds", "pose": "Poses", "unused": "Unused",
}
const PICTURE := Vector2(84, 64)
const KIND_TITLES: Dictionary = {"model": "model", "avatar": "character", "image": "image", "pose": "pose"}
const NOTHING_YET := "Nothing here yet. Import a file or drop it on the window."
const NOTHING_FOUND := "Nothing found."
const NOTHING_UNUSED := "The project uses all its files."
const MAX_USERS := 2
const MAX_NAME := 28  # letters


class Tile:
	extends Button
	## One file. A model with parts is one file too.
	var file := ""
	var kind := ""
	var picture := TextureRect.new()

	func _init(path: String, title: String) -> void:
		file = path
		kind = Assets.kind_of(path)
		toggle_mode = true
		theme_type_variation = "RowButton"
		custom_minimum_size = PICTURE + Vector2(8, 28)
		tooltip_text = title if path.begins_with(Assets.BUILTIN) else path
		var column := VBoxContainer.new()
		column.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 4)
		column.add_theme_constant_override("separation", 4)
		column.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(column)
		var back := PanelContainer.new()
		back.add_theme_stylebox_override("panel", AppTheme.box(AppTheme.CANVAS, 4, 0, 0))
		back.custom_minimum_size = PICTURE
		back.mouse_filter = Control.MOUSE_FILTER_IGNORE
		column.add_child(back)
		picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		picture.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
		back.add_child(picture)
		var swatch := TextureRect.new()
		swatch.texture = AppTheme.color_swatch(AppTheme.FILE_COLORS[kind])
		swatch.mouse_filter = Control.MOUSE_FILTER_IGNORE
		swatch.position = Vector2(8, 8)
		add_child(swatch)
		var name_label := AppTheme.label(title, 12)
		name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		name_label.clip_text = true
		column.add_child(name_label)

	func _get_drag_data(_at: Vector2) -> Variant:
		var preview := TextureRect.new()
		preview.texture = picture.texture
		preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		preview.size = PICTURE
		preview.modulate.a = 0.8
		set_drag_preview(preview)
		return {"asset": file}


## Files that are the same group in the list.
class Group:
	extends VBoxContainer
	var empty := AppTheme.label("", 13, 400, AppTheme.TEXT_DIM)
	var tiles := HFlowContainer.new()

	func _init(title: String) -> void:
		add_theme_constant_override("separation", 4)
		add_child(AppTheme.label(title, 12, 400, AppTheme.TEXT_DIM))
		empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		empty.visible = false
		add_child(empty)
		tiles.add_theme_constant_override("h_separation", 4)
		tiles.add_theme_constant_override("v_separation", 4)
		add_child(tiles)


var filters: Dictionary = {}  # key of FILTERS -> Button
var search := LineEdit.new()
var import_button := Button.new()
var project_group := Group.new(ParamControl.PROJECT)
var built_in_group := Group.new(ParamControl.BUILT_IN)
var show_button := Button.new()
var add_button := Button.new()
var tiles: Dictionary = {}  # file as in the project -> Tile
## The chosen file, or an empty text.
var selected := ""
## Files of the project that nothing refers to.
var unused: PackedStringArray = []

var _edit: SceneEdit
var _files: ProjectFiles
var _filter := "all"
var _own: PackedStringArray = []
var _built_in: PackedStringArray = []
var _sizes: Dictionary = {}  # own file -> bytes
var _texts: Dictionary = {}  # script -> code
var _by_scripts: Dictionary = {}  # own file -> scripts that name it
var _users: Dictionary = {}  # file -> titles
var _is_disk_old := true
var _is_usage_old := true
var _name := AppTheme.label("", 13, 600)
var _info := AppTheme.label("", 13, 400, AppTheme.TEXT_DIM)


func _init(edit: SceneEdit) -> void:
	_edit = edit
	_files = edit.model.files
	add_theme_constant_override("separation", 0)
	add_child(_create_line())
	var groups := VBoxContainer.new()
	groups.add_theme_constant_override("separation", 6)
	groups.add_child(project_group)
	groups.add_child(built_in_group)
	var back := PanelContainer.new()
	back.add_theme_stylebox_override("panel", AppTheme.box(AppTheme.PANEL_DARK, 0, 0, 0))
	back.size_flags_vertical = Control.SIZE_EXPAND_FILL
	back.add_child(AppTheme.scroll(groups, 10, 8))
	add_child(back)
	add_child(_create_details())
	_built_in = (
		ModelLibrary.built_in() + ModelLibrary.built_in_avatars() + ModelLibrary.built_in_images()
		+ ModelLibrary.built_in_poses()
	)
	_files.finished.connect(
		func(_items: Array[ProjectFiles.Item], _has_changed: bool) -> void: _is_disk_old = true
	)
	_files.file_replaced.connect(func(_path: String) -> void: _is_disk_old = true)
	_files.thumbnails.made.connect(_on_thumbnail_made)
	edit.model.changed.connect(func() -> void: _is_usage_old = true)
	edit.model.opened.connect(_on_opened)
	edit.changed.connect(_show_details)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_WINDOW_FOCUS_IN or what == NOTIFICATION_VISIBILITY_CHANGED:
		_is_disk_old = true  # the user may come from the file manager


## Not at once: during a drag the project changes in every frame.
func _process(_delta: float) -> void:
	if not is_visible_in_tree() or _edit.model.path == "":
		return
	if (_is_disk_old or _is_usage_old) and not _edit.model.is_gesture():
		refresh()


## Reads the folder if it may have changed, and shows everything again.
func refresh() -> void:
	var usages := AssetUsage.of(_edit.model.state())
	if _is_disk_old:
		_own = _files.list() + _files.list_scripts()
		_sizes.clear()
		for path in _own:
			_sizes[path] = _files.size_of(path)
		_texts = _files.script_texts(usages)
		_by_scripts = _files.named_in_scripts(_own, _texts)
	_is_disk_old = false
	_is_usage_old = false
	_users.clear()
	for usage in usages:
		_add_user(_files.normal(usage.path), usage.owner_title(_edit.model))
	for path: String in _by_scripts:
		for script: String in _by_scripts[path]:
			_add_user(path, script.get_file())
	unused = PackedStringArray(
		Array(_own).filter(func(path: String) -> bool: return not _users.has(path))
	)
	if selected != "" and selected not in _own and selected not in _built_in:
		selected = ""
	_show_tiles()


func show_filter(filter: String) -> void:
	_filter = filter
	for key: String in filters:
		(filters[key] as Button).set_pressed_no_signal(key == filter)
	_show_tiles()


func select(file: String) -> void:
	selected = file
	for path: String in tiles:
		(tiles[path] as Tile).set_pressed_no_signal(path == file)
	_show_details()


## What the panel says about the chosen file.
func details() -> String:
	return "%s %s" % [_name.text, _info.text]


## The files that are shown now, in their order.
func shown() -> PackedStringArray:
	var result: PackedStringArray = []
	for group: Group in [project_group, built_in_group]:
		for tile: Tile in group.tiles.get_children():
			if tile.visible:
				result.append(tile.file)
	return result


## Copies the file into the project, the scene stays as it is.
func import_file(file: String) -> void:
	_files.bring(
		file, Assets.kind_of(file),
		func(path: String) -> void:
			_is_disk_old = true
			search.clear()
			show_filter("all")
			refresh()
			select(path)
	)


func _add_user(path: String, title: String) -> void:
	if not _users.has(path):
		_users[path] = PackedStringArray()
	if title not in _users[path]:
		_users[path].append(title)


func _on_opened() -> void:
	selected = ""
	_is_disk_old = true
	for path: String in tiles.keys():
		if not path.begins_with(Assets.BUILTIN):
			_drop_tile(path)


func _drop_tile(path: String) -> void:
	var tile: Tile = tiles[path]
	tiles.erase(path)
	tile.get_parent().remove_child(tile)
	tile.queue_free()


func _fits(path: String, title: String) -> bool:
	if _filter == "unused":
		if path not in unused:
			return false
	elif _filter != "all" and Assets.kind_of(path) != _filter:
		return false
	var wanted := search.text.strip_edges().to_lower()
	return wanted == "" or wanted in title.to_lower()


## Tiles stay as long as their files do: the focus and the place in the list are not lost.
func _show_tiles() -> void:
	for path: String in tiles.keys():
		if path not in _own and path not in _built_in:
			_drop_tile(path)
	var own_titles := ModelLibrary.titles(_own)
	var built_in_titles := Array(_built_in).map(
		func(path: String) -> String: return path.get_file().get_basename().capitalize()
	)
	var own_count := _fill(project_group, _own, own_titles)
	var built_in_count := _fill(built_in_group, _built_in, built_in_titles)
	built_in_group.visible = built_in_count > 0
	var is_filtered := _filter != "all" or search.text.strip_edges() != ""
	var text := ""
	if own_count == 0 and _own.is_empty():
		text = NOTHING_YET
	elif own_count == 0 and _filter == "unused" and unused.is_empty():
		text = NOTHING_UNUSED
	elif own_count == 0 and built_in_count == 0:
		text = NOTHING_FOUND
	project_group.empty.text = text
	project_group.empty.visible = text != ""
	project_group.visible = own_count > 0 or text != "" and (built_in_count == 0 or not is_filtered)
	select(selected)


## Returns how many are shown.
func _fill(group: Group, paths: PackedStringArray, titles: Array) -> int:
	var count := 0
	for i in paths.size():
		var path := paths[i]
		if not tiles.has(path):
			var tile := Tile.new(path, titles[i])
			tile.pressed.connect(func() -> void: select(path))
			tiles[path] = tile
			group.tiles.add_child(tile)
		var shown_tile: Tile = tiles[path]
		group.tiles.move_child(shown_tile, i)
		shown_tile.visible = _fits(path, path.get_file() if group == project_group else titles[i])
		if shown_tile.visible:
			count += 1
			_show_picture(shown_tile)
	return count


func _show_picture(tile: Tile) -> void:
	var found: Texture2D = null
	if tile.kind in ["model", "avatar", "image"]:
		found = _files.thumbnails.picture(_files.resolve(tile.file))
	if found == null and tile.kind == "script":
		found = AppTheme.script_icon(AppTheme.FILE_COLORS["script"])
	tile.picture.texture = found if found != null else Thumbnails.icon(tile.kind)


func _on_thumbnail_made(file: String) -> void:
	if not is_visible_in_tree():
		return
	for tile: Tile in tiles.values():
		if tile.visible and _files.resolve(tile.file) == file:
			_show_picture(tile)


func _show_details() -> void:
	var is_own := selected != "" and not selected.begins_with(Assets.BUILTIN)
	var kind := Assets.kind_of(selected)
	show_button.visible = is_own
	add_button.visible = selected != ""
	if selected == "":
		_name.text = ""
		_info.text = "Drag a file into the scene, or choose it."
		_info.tooltip_text = ""
		return
	_name.text = selected.get_file()
	if _name.text.length() > MAX_NAME:
		_name.text = _name.text.left(MAX_NAME - 1) + "…"
	var parts: PackedStringArray = []
	if is_own:
		parts.append(String.humanize_size(_sizes.get(selected, 0)))
		if selected.get_slice_count("/") > 2:
			parts.append(selected.get_base_dir())
	else:
		_name.text = _name.text.get_basename().capitalize()
		parts.append("Built-in " + KIND_TITLES[kind])
	var users: PackedStringArray = _users.get(selected, PackedStringArray())
	var all := ", ".join(users)
	var few := all
	if users.size() > MAX_USERS + 1:
		few = "%s and %d more" % [", ".join(users.slice(0, MAX_USERS)), users.size() - MAX_USERS]
	var info := ", ".join(parts)
	_info.text = "%s. %s" % [info, "Used by: " + few if not users.is_empty() else "Not used"]
	_info.tooltip_text = "%s\n%s" % [selected, "Used by: " + all] if not users.is_empty() else selected
	_show_action(kind)


func _show_action(kind: String) -> void:
	add_button.text = "Add to scene"
	add_button.disabled = false
	add_button.tooltip_text = ""
	if kind == "script":
		add_button.text = "Assign to %s" % _edit.owner_title()
		add_button.disabled = _edit.scene == "" or not _edit.can_take(_edit.selected, selected)
	elif kind == "sound":
		add_button.disabled = true
		add_button.tooltip_text = (
			"Choose it in a Sound file node on Pipeline or in an action “Play a sound” on Events"
		)
	elif kind == "pose":
		add_button.disabled = true
		add_button.tooltip_text = (
			"Choose it in the “Pose or animation” field of an avatar or in an action “Move an avatar” on Events"
		)
	elif kind == "lut":
		add_button.disabled = true
		add_button.tooltip_text = "Choose it in a LUT node on Pipeline"
	else:
		add_button.tooltip_text = _edit.why_not_add(kind)
		add_button.disabled = add_button.tooltip_text != ""


func _on_add() -> void:
	if Assets.kind_of(selected) == "script":
		_edit.assign_script(selected)
	else:
		_edit.add_file(selected)


func _create_line() -> Control:
	var bar := PanelContainer.new()
	bar.add_theme_stylebox_override("panel", AppTheme.box(AppTheme.PANEL, 0, 10, 6))
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 4)
	bar.add_child(line)
	for key: String in FILTERS:
		var button := Button.new()
		button.text = FILTERS[key]
		button.toggle_mode = true
		button.theme_type_variation = "ModeButton"
		_make_small(button)
		button.pressed.connect(func() -> void: show_filter(key))
		filters[key] = button
		line.add_child(button)
	filters["unused"].tooltip_text = "Files of the project that nothing uses"
	filters["all"].set_pressed_no_signal(true)
	var space := Control.new()
	space.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.add_child(space)
	search.placeholder_text = "Search"
	search.clear_button_enabled = true
	search.custom_minimum_size.x = 100
	search.add_theme_font_size_override("font_size", 13)
	search.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	search.text_changed.connect(func(_text: String) -> void: _show_tiles())
	line.add_child(search)
	import_button.text = "Import..."
	import_button.tooltip_text = "Copy a file into the project"
	_make_small(import_button)
	import_button.pressed.connect(func() -> void: Dialogs.choose_file(self, "any", import_file))
	line.add_child(import_button)
	return bar


func _create_details() -> Control:
	var bar := PanelContainer.new()
	bar.add_theme_stylebox_override("panel", AppTheme.box(AppTheme.PANEL, 0, 12, 5))
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 10)
	line.custom_minimum_size.y = 32
	bar.add_child(line)
	line.add_child(_name)
	_info.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_info.clip_text = true
	_info.mouse_filter = Control.MOUSE_FILTER_PASS  # for the tooltip
	_info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.add_child(_info)
	show_button.text = ParamControl.SHOW_IN_FOLDER
	show_button.pressed.connect(func() -> void: _files.show_file(selected))
	line.add_child(show_button)
	add_button.theme_type_variation = "PrimaryButton"
	add_button.pressed.connect(_on_add)
	line.add_child(add_button)
	for button: Button in [show_button, add_button]:
		button.add_theme_font_size_override("font_size", 13)
	show_button.visible = false
	add_button.visible = false
	return bar


static func _make_small(button: Button) -> void:
	button.add_theme_font_size_override("font_size", 13)
	button.custom_minimum_size.y = 28
