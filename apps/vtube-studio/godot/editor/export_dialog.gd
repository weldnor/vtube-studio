class_name ExportDialog
extends AcceptDialog
## Shows what goes into the archive of a project, then writes it. Frees itself.

signal exported(target: String)
## The user wants to repair what refers to a missing file.
signal owner_requested(usage: AssetUsage)

const WIDTH := 480.0
const LIST_HEIGHT := 190.0

var export_button := Button.new()
var cancel_button := Button.new()
var owner_button := Button.new()
var progress := ProgressBar.new()
var plan: ProjectExport

var _job: ProjectExport.Job
var _review := VBoxContainer.new()
var _writing := VBoxContainer.new()
var _stage := AppTheme.label("", 14)
var _amount := AppTheme.label("", 14, 400, AppTheme.TEXT_DIM)
var _error := NoticeCard.new()
var _target := ""


func _init(new_plan: ProjectExport) -> void:
	plan = new_plan
	title = "vtube-studio"
	min_size.x = int(WIDTH) + 40
	get_ok_button().visible = false
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 14)
	add_child(column)
	column.add_child(_text("Export %s" % plan.name, 17, 600))
	for part: VBoxContainer in [_review, _writing]:
		part.add_theme_constant_override("separation", 14)
		column.add_child(part)
	_error.visible = false
	column.add_child(_error)
	if plan.problems.is_empty():
		_fill_review()
	else:
		_fill_problems()
	_fill_writing()
	column.add_child(_create_buttons())
	visibility_changed.connect(_on_visibility_changed)
	column.minimum_size_changed.connect(_fit, CONNECT_DEFERRED)


## The archive is written while the window is open, or until it has stopped after "Cancel".
func is_writing() -> bool:
	return _job != null


## Asks before the archive with this name goes away. The dialog of the system has asked already unless
## the extension was missing.
func choose(target: String) -> void:
	if target.get_extension().to_lower() != "zip":
		target += ".zip"
		if FileAccess.file_exists(target):
			Dialogs.confirm(self, "Replace '%s'?" % target.get_file(), "Replace", write.bind(target))
			return
	write(target)


func write(target: String) -> void:
	_target = target
	_error.visible = false
	_job = plan.start(target)
	_show_state()


func _process(_delta: float) -> void:
	if _job == null:
		return
	if not _job.is_over():
		var megabyte := 1048576.0
		_amount.text = "%d of %d MB" % [ceili(_job.written / megabyte), ceili(_job.total / megabyte)]
		progress.value = float(_job.written) / maxi(_job.total, 1)
		return
	var job := _job
	_stop()
	if not visible or job.is_cancelled:
		hide()
		queue_free()
	elif job.error != "":
		_error.show_notice("The project was not exported", job.error)
		_error.visible = true
		_show_state()
	else:
		exported.emit(_target)
		hide()


func _notification(what: int) -> void:
	if what == NOTIFICATION_EXIT_TREE and _job != null:
		_job.is_cancelled = true  # the application goes away
		_stop()


func _stop() -> void:
	_job.join()
	_job = null


func _on_visibility_changed() -> void:
	if visible:
		return
	if _job != null:
		_job.is_cancelled = true  # `_process` frees the window when the thread has noticed it
	else:
		queue_free()


## Wrapped texts know their height only after the first layout.
func _fit() -> void:
	if visible:
		reset_size()
		move_to_center()


func _show_state() -> void:
	var is_ready := _job == null
	_review.visible = is_ready
	_writing.visible = not is_ready
	export_button.visible = is_ready and plan.problems.is_empty()
	cancel_button.disabled = false
	_stage.text = "Writing %s..." % _target.get_file()


func _on_cancel() -> void:
	if _job == null:
		hide()
		return
	_job.is_cancelled = true
	cancel_button.disabled = true
	_stage.text = "Stopping..."


func _choose_target() -> void:
	var dialog := Dialogs.save_file(self, "Export project", "%s.zip" % plan.name, "*.zip;ZIP archives")
	dialog.current_dir = plan.folder_for_archive()
	dialog.file_selected.connect(choose)
	dialog.popup_centered(Vector2i(800, 500))


func _fill_review() -> void:
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", AppTheme.box(AppTheme.CANVAS, 6, 14, 12))
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 6)
	card.add_child(column)
	var list := VBoxContainer.new()
	list.add_theme_constant_override("separation", 6)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var count := 0
	for entry in plan.entries:
		if entry.model != "":
			continue
		count += 1
		var bytes := entry.size
		var parts := 0
		for other in plan.entries:
			if other.model == entry.path:
				bytes += other.size
				parts += 1
		var text := entry.path
		if parts > 0:
			text += " and %d more file%s" % [parts, "s" if parts > 1 else ""]
		if entry.from != "":
			text += ", from %s" % entry.from
		list.add_child(_line(text, String.humanize_size(bytes)))
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.add_child(list)
	list.minimum_size_changed.connect(
		func() -> void:
			scroll.custom_minimum_size.y = minf(list.get_combined_minimum_size().y, LIST_HEIGHT)
	)
	scroll.custom_minimum_size.y = minf(count * 26.0, LIST_HEIGHT)
	column.add_child(scroll)
	column.add_child(HSeparator.new())
	column.add_child(
		_line("%d item%s" % [count, "s" if count > 1 else ""], String.humanize_size(plan.size()), 600)
	)
	_review.add_child(card)
	if not plan.left_out.is_empty():
		_add_note(_review, "Not included, nothing uses it", _some(plan.left_out))
	if not plan.warnings.is_empty():
		var lines: PackedStringArray = []
		for warning in plan.warnings:
			lines.append("%s, line %d: %s" % [warning.script_name, warning.line, warning.path])
		var yellow := PanelContainer.new()
		yellow.add_theme_stylebox_override("panel", AppTheme.box(Color("4a3a1c"), 6, 14, 10))
		var notes := VBoxContainer.new()
		yellow.add_child(notes)
		var color := Color("ffe2a8")
		notes.add_child(_text("Scripts have paths of this computer", 14, 600, color))
		notes.add_child(_text(_some(lines), 13, 400, color))
		notes.add_child(_text("These files will not be found on another one.", 13, 400, color))
		_review.add_child(yellow)
	if not plan.samples.is_empty():
		_add_note(
			_review,
			"Recording%s of a voice" % ("" if plan.samples.size() == 1 else "s"),
			"%s\nWhoever gets the project gets the recording and can speak with this voice." % _some(plan.samples)
		)
	if plan.has_models:
		var rights := "Their licenses may not allow it."
		if not plan.rights.is_empty():
			rights += "\n" + _some(plan.rights)
		_add_note(_review, "Check that you may share these models", rights)


func _fill_problems() -> void:
	var lines: PackedStringArray = []
	for problem in plan.problems:
		lines.append(str(problem))
	var count := lines.size()
	var card := NoticeCard.new()
	card.show_notice(
		"%d file%s not found" % [count, " was" if count == 1 else "s were"]
		if plan.problems.all(func(problem: ProjectExport.Problem) -> bool: return problem.reason == "")
		else "%d file%s cannot be exported" % [count, "" if count == 1 else "s"],
		_some(lines)
	)
	card.text.custom_minimum_size.x = WIDTH - 40
	_review.add_child(card)
	_review.add_child(
		_text("Put the file back or choose another one, then export again.", 14, 400, AppTheme.TEXT_DIM)
	)


func _fill_writing() -> void:
	var line := HBoxContainer.new()
	_stage.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stage.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	line.add_child(_stage)
	line.add_child(_amount)
	_writing.add_child(line)
	progress.show_percentage = false
	progress.max_value = 1.0
	progress.step = 0.0
	progress.custom_minimum_size.y = 6
	_writing.add_child(progress)
	_writing.visible = false


func _create_buttons() -> Control:
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 8)
	line.alignment = BoxContainer.ALIGNMENT_END
	var has_problems := not plan.problems.is_empty()
	cancel_button.text = "Close" if has_problems else "Cancel"
	cancel_button.pressed.connect(_on_cancel)
	export_button.text = "Export..."
	export_button.theme_type_variation = "PrimaryButton"
	export_button.visible = not has_problems
	export_button.pressed.connect(_choose_target)
	owner_button.visible = has_problems
	owner_button.theme_type_variation = "PrimaryButton"
	if has_problems:
		var usage := plan.problems[0].usage
		owner_button.text = "Show %s" % usage.owner_title(plan._model)
		owner_button.pressed.connect(
			func() -> void:
				owner_requested.emit(usage)
				hide()
		)
	for button: Button in [cancel_button, export_button, owner_button]:
		button.custom_minimum_size.y = 36
		line.add_child(button)
	return line


static func _add_note(column: Container, heading: String, content: String) -> void:
	var note := VBoxContainer.new()
	note.add_theme_constant_override("separation", 2)
	note.add_child(_text(heading, 14, 600))
	note.add_child(_text(content, 13, 400, AppTheme.TEXT_DIM))
	column.add_child(note)


## The window must fit on the screen.
static func _some(lines: PackedStringArray) -> String:
	const MOST := 6
	if lines.size() <= MOST:
		return "\n".join(lines)
	return "%s\nand %d more" % ["\n".join(lines.slice(0, MOST - 1)), lines.size() - MOST + 1]


static func _line(text: String, amount: String, weight := 400) -> Control:
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 12)
	var label := _text(text, 14, weight)
	label.custom_minimum_size.x = 0
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.add_child(label)
	var size_label := AppTheme.label(amount, 14, 400, AppTheme.TEXT_DIM)
	size_label.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	line.add_child(size_label)
	return line


static func _text(text: String, size: int, weight := 400, color := AppTheme.TEXT) -> Label:
	var label := AppTheme.label(text, size, weight, color)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.custom_minimum_size.x = WIDTH
	return label
