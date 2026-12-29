class_name Dialogs
extends RefCounted
## Small modal windows that free themselves.

const FILE_TITLES: Dictionary = {
	"model": ["Choose a 3D model", "3D models"],
	"avatar": ["Choose a character", "VRM characters"],
	"image": ["Choose an image", "Images"],
	"lut": ["Choose a color table", "Color tables"],
	"script": ["Choose a script", "Lua scripts"],
	"sound": ["Choose a sound", "Sounds"],
	"pose": ["Choose a pose or an animation", "VRM animations"],
	"any": ["Import a file", "All supported files"],
}


static func show_message(parent: Node, text: String) -> AcceptDialog:
	return _open(parent, AcceptDialog.new(), "vtube-studio", text)


## Calls `on_ok` only when the user agrees.
static func confirm(parent: Node, text: String, ok: String, on_ok: Callable) -> ConfirmationDialog:
	var dialog := ConfirmationDialog.new()
	dialog.ok_button_text = ok
	dialog.confirmed.connect(on_ok)
	return _open(parent, dialog, "vtube-studio", text)


## Two answers and "Cancel", which does nothing.
static func choose(
	parent: Node, text: String, first: String, on_first: Callable, second: String, on_second: Callable
) -> ConfirmationDialog:
	var dialog := confirm(parent, text, first, on_first)
	dialog.add_button(second, true, "second")
	dialog.custom_action.connect(
		func(_action: StringName) -> void:
			dialog.hide()
			on_second.call()
	)
	return dialog


static func choose_project(parent: Node, on_file: Callable) -> void:
	var dialog := _file_dialog(parent, FileDialog.FILE_MODE_OPEN_FILE, "Open project")
	dialog.filters = ["*.%s;vtube-studio projects" % ProjectLibrary.EXTENSION]
	dialog.file_selected.connect(on_file)
	dialog.popup_centered(Vector2i(800, 500))


static func choose_folder(parent: Node, on_folder: Callable) -> void:
	var dialog := _file_dialog(parent, FileDialog.FILE_MODE_OPEN_DIR, "Choose a folder")
	dialog.dir_selected.connect(on_folder)
	dialog.popup_centered(Vector2i(800, 500))


## `kind` is from `Assets.FILE_KINDS`, empty for everything that can be in a scene, or "any".
static func choose_file(parent: Node, kind: String, on_file: Callable) -> void:
	var titles: Array = FILE_TITLES.get(kind, ["Import a file", "Models, characters and images"])
	var extensions: Array[String] = Assets.extensions_of(kind)
	if kind == "":
		extensions = Assets.MODEL_EXTENSIONS + Assets.AVATAR_EXTENSIONS + Assets.IMAGE_EXTENSIONS
	if kind == "any":
		for each in Assets.FILE_KINDS:
			extensions.append_array(Assets.extensions_of(each))
	var dialog := _file_dialog(parent, FileDialog.FILE_MODE_OPEN_FILE, titles[0])
	dialog.filters = ["*.%s;%s" % [",*.".join(extensions), titles[1]]]
	dialog.file_selected.connect(on_file)
	dialog.popup_centered(Vector2i(800, 500))


## The caller connects `file_selected` and shows it. The dialog itself asks before replacing a file.
static func save_file(parent: Node, title: String, name: String, filter: String) -> FileDialog:
	var dialog := _file_dialog(parent, FileDialog.FILE_MODE_SAVE_FILE, title)
	dialog.filters = [filter]
	dialog.current_file = name
	return dialog


## Opens in the folder.
static func choose_script(parent: Node, folder: String, on_file: Callable) -> void:
	var dialog := _file_dialog(parent, FileDialog.FILE_MODE_OPEN_FILE, "Choose a script")
	dialog.filters = ["*.lua;Lua scripts"]
	dialog.current_dir = folder
	dialog.file_selected.connect(on_file)
	dialog.popup_centered(Vector2i(800, 500))


## Asks what to do with a file whose name is taken. `on_answer` gets a `ProjectFiles.Answer`, also when
## the dialog is closed.
static func file_conflict(
	parent: Node, conflict: ProjectFiles.Conflict, on_answer: Callable
) -> AcceptDialog:
	var dialog := AcceptDialog.new()
	dialog.canceled.connect(on_answer.bind(ProjectFiles.Answer.CANCEL))
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 12)
	var title := "%s/ already has %s" % [conflict.folder, conflict.name]
	var cards := HBoxContainer.new()
	cards.add_theme_constant_override("separation", 12)
	if conflict.has_existing:
		cards.add_child(_file_card("In the project", conflict.existing))
	cards.add_child(_file_card("New file", conflict.new))
	var note := conflict.why_not_replace
	if note == "":
		note = (
			"Replacing changes the file everywhere it is used in the project. Undo does not bring the "
			+ "old file back."
		)
	var note_label := AppTheme.label(note, 13, 400, AppTheme.TEXT_DIM)
	for label: Label in [AppTheme.label(title, 17, 600), note_label]:
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.custom_minimum_size.x = 400
		column.add_child(label)
	column.add_child(cards)
	column.move_child(cards, 1)
	var answers: Array = [
		["Keep both, as %s" % conflict.free_name, ProjectFiles.Answer.KEEP_BOTH, false],
		["Replace", ProjectFiles.Answer.REPLACE, conflict.why_not_replace != ""],
		["Use the one in the project", ProjectFiles.Answer.USE_EXISTING, not conflict.has_existing],
	]
	for each: Array in answers:
		var button := Button.new()
		button.text = each[0]
		button.disabled = each[2]
		button.custom_minimum_size.y = 40
		button.pressed.connect(
			func() -> void:
				dialog.hide()
				on_answer.call(each[1])
		)
		column.add_child(button)
	(column.get_child(3) as Button).theme_type_variation = "PrimaryButton"
	dialog.add_child(column)
	_open(parent, dialog, "vtube-studio", "")
	dialog.get_ok_button().visible = false
	(column.get_child(3) as Button).grab_focus()
	return dialog


static func _file_card(title: String, file: Dictionary) -> PanelContainer:
	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.add_theme_stylebox_override("panel", AppTheme.box(AppTheme.NODE, 6, 12, 10))
	var column := VBoxContainer.new()
	column.add_child(AppTheme.label(title, 13, 600))
	var zone: int = Time.get_time_zone_from_system()["bias"] * 60
	var date := Time.get_datetime_dict_from_unix_time(int(file["time"]) + zone)
	const MONTHS: Array[String] = [
		"Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"
	]
	var day := "%s %d" % [MONTHS[date["month"] - 1], date["day"]]
	if date["year"] != Time.get_datetime_dict_from_system()["year"]:
		day += ", %d" % date["year"]
	var info := "%s, %s" % [String.humanize_size(file["size"]), day]
	column.add_child(AppTheme.label(info, 13, 400, AppTheme.TEXT_DIM))
	card.add_child(column)
	return card


static func _file_dialog(parent: Node, mode: FileDialog.FileMode, title: String) -> FileDialog:
	var dialog := FileDialog.new()
	dialog.file_mode = mode
	dialog.access = FileDialog.ACCESS_FILESYSTEM
	dialog.use_native_dialog = true
	dialog.title = title
	_free_when_hidden(dialog)
	parent.add_child(dialog)
	return dialog


static func _open(parent: Node, dialog: AcceptDialog, title: String, text: String) -> AcceptDialog:
	dialog.title = title
	dialog.dialog_text = text
	dialog.dialog_autowrap = true
	dialog.min_size.x = 440
	dialog.get_ok_button().theme_type_variation = "PrimaryButton"
	_free_when_hidden(dialog)
	parent.add_child(dialog)
	dialog.popup_centered()
	return dialog


static func _free_when_hidden(dialog: Window) -> void:
	dialog.visibility_changed.connect(
		func() -> void:
			if not dialog.visible:
				dialog.queue_free()
	)
