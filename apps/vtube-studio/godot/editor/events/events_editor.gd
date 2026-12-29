class_name EventsEditor
extends HSplitContainer
## The "Events" tab: the list of events, and the chosen one as a phrase: when, how long, what to do.
## Keeps nothing but the choice, everything else is in the project.

signal selection_changed
## A value is about to change, maybe with every move of the mouse.
signal edit_started

const EMPTY := (
	"An event changes the scene when something happens: you press a key, smile or a minute passes.\n"
	+ "What it does is temporary, the project stays as it is saved."
)
const TITLE_WIDTH := 130


class Row:
	extends HBoxContainer
	var enabled := CheckBox.new()
	var button := Button.new()
	var cause := AppTheme.label("", 13, 400, AppTheme.TEXT_DIM)


var selected := ""
var rows: Dictionary = {}  # event id -> Row
## "event/name", "trigger/type", "0/object", "0/values/radius" -> ParamControl or KeyField.
var controls: Dictionary = {}
## "0/values/image" -> OutsideNote, only for files.
var outside_notes: Dictionary = {}
var add_button := Button.new()
var duplicate_button := Button.new()
var remove_button := Button.new()
var add_action := MenuButton.new()
## Menus with the parameters that an action of the type "node" can change: number of it -> button.
var add_param: Dictionary = {}
var message := _note("", AppTheme.ERROR_LINE)

## Plays a sound to the user, see `_listen`.
var listener := AudioStreamPlayer.new()

var _model: ProjectModel
var _host: EventHost
var _list := VBoxContainer.new()
var _details := VBoxContainer.new()
var _empty := _note(EMPTY, AppTheme.TEXT_DIM)
var _problems: Dictionary = {}  # number of an action, or -1 -> Label
var _built: Array = []  # what `_details` were made from
var _cameras: Array = []


func _init(model: ProjectModel, host: EventHost) -> void:
	add_child(listener)
	visibility_changed.connect(listener.stop)
	_model = model
	_host = host
	add_theme_constant_override("separation", 4)
	add_child(_create_list())
	var area := PanelContainer.new()
	area.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	area.custom_minimum_size.x = 420
	area.add_theme_stylebox_override("panel", AppTheme.box(AppTheme.PANEL, 0, 0, 0))
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 12)
	content.add_child(_empty)
	content.add_child(message)
	_details.add_theme_constant_override("separation", 10)
	content.add_child(_details)
	area.add_child(AppTheme.scroll(content, 24, 20))
	add_child(area)
	var menu := add_action.get_popup()
	for type: String in EventRegistry.ACTIONS:
		menu.add_item(EventRegistry.ACTIONS[type]["title"])
	menu.index_pressed.connect(
		func(index: int) -> void:
			_tell(_model.events.add_action(selected, EventRegistry.ACTIONS.keys()[index]))
	)
	_model.changed.connect(refresh)
	_host.recent_changed.connect(_show_problems)
	visibility_changed.connect(refresh)


func _exit_tree() -> void:
	# It is in the details only while an event is chosen.
	if add_action.get_parent() == null:
		add_action.queue_free()


func set_cameras(cameras: Array) -> void:
	_cameras = cameras
	for control: Control in controls.values():
		if control is ParamControl:
			control.show_cameras(cameras)


func select(id: String) -> void:
	if id != selected:
		message.text = ""
	selected = id
	refresh()


func add_event() -> void:
	select(_model.events.add_event())
	(rows[selected] as Row).button.grab_focus()


func duplicate_selected() -> void:
	if selected != "":
		select(_model.events.duplicate_event(selected))


func remove_selected() -> void:
	if selected == "":
		return
	var ids := _model.events.ids()
	var index := ids.find(selected)
	ids.remove_at(index)
	var next := ids[mini(index, ids.size() - 1)] if not ids.is_empty() else ""
	var removed := selected
	select(next)
	_model.events.remove_event(removed)


## Brings everything in line with the project.
func refresh() -> void:
	if not is_visible_in_tree():
		return
	var ids := _model.events.ids()
	if selected not in ids:
		selected = ids[0] if not ids.is_empty() else ""
	_show_rows(ids)
	_empty.visible = ids.is_empty()
	duplicate_button.disabled = selected == ""
	remove_button.disabled = selected == ""
	var fields := _describe()
	var structure: Array = [selected]
	for field: Dictionary in fields:
		structure.append([field["key"], field["spec"]])
	for action: Variant in _model.events.actions(selected):
		structure.append(_type_of(action))
		structure.append(action.get("node") if action is Dictionary else null)  # has the parameters
	if structure != _built:
		_build(fields, structure)
	else:
		for field: Dictionary in fields:
			controls[field["key"]].show_value(field["value"])
			if outside_notes.has(field["key"]):
				outside_notes[field["key"]].show_value(field["value"], _model.files)
	_show_problems()
	selection_changed.emit()


func _unhandled_key_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if not key.pressed or not is_visible_in_tree():
		return
	var focused := get_viewport().gui_get_focus_owner()
	if key.is_command_or_control_pressed() and key.keycode == KEY_Z:
		if focused is LineEdit and (focused as LineEdit).is_editing():
			return  # a field undoes its own text
		if key.shift_pressed:
			_model.redo()
		else:
			_model.undo()
		get_viewport().set_input_as_handled()
		return
	if focused is LineEdit or key.echo:
		return
	match key.get_keycode_with_modifiers():
		KEY_X, KEY_DELETE:
			remove_selected()
		KEY_MASK_SHIFT | KEY_D:
			duplicate_selected()
		_:
			return
	get_viewport().set_input_as_handled()


static func _type_of(action: Variant) -> String:
	return str(action.get("type")) if action is Dictionary else ""


## The controls of the chosen event: {"key", "spec", "value"}.
func _describe() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if selected == "":
		return result
	var events := _model.events
	var add := func(key: String, spec: Dictionary, value: Variant) -> void:
		result.append({"key": key, "spec": spec, "value": value})
	add.call("event/name", EventRegistry.FIELDS["name"], events.value(selected, "name"))

	var trigger := events.trigger(selected)
	var type := str(trigger.get("type"))
	var types := {}
	for each: String in EventRegistry.TRIGGERS:
		types[each] = EventRegistry.TRIGGERS[each]["title"]
	add.call("trigger/type", _choice("When", types, type), type)
	var fields: Dictionary = EventRegistry.TRIGGERS.get(type, {}).get("fields", {})
	for field: String in fields:
		var value: Variant = trigger.get(field, fields[field]["default"])
		add.call("trigger/" + field, _spec_for(fields[field], {}, field, value), value)
	var scene: Variant = events.value(selected, "scene")
	var scenes := {"": "Any scene"}
	scenes.merge(events.choices_of({}, "scene"))
	add.call("event/scene", _choice("While on air", scenes, scene), scene)

	var mode: Variant = events.value(selected, "mode")
	var modes := EventRegistry.MODES.duplicate()
	if not EventRegistry.can_hold(type):
		modes.erase("hold")
	add.call("event/mode", _choice("How", modes, mode), mode)
	if is_same(mode, "timed"):
		add.call("event/time", EventRegistry.FIELDS["time"], events.value(selected, "time"))

	var actions := events.actions(selected)
	for i in actions.size():
		if EventRegistry.ACTIONS.has(_type_of(actions[i])):
			_describe_action(i, actions[i], add)
	return result


func _describe_action(index: int, action: Dictionary, add: Callable) -> void:
	var fields: Dictionary = EventRegistry.ACTIONS[action["type"]]["fields"]
	for field: String in fields:
		if fields[field]["kind"] == "values":
			var specs := _params_of(action)
			var values: Variant = action.get("values")
			for param: String in specs:
				if values is Dictionary and values.has(param):
					add.call("%d/values/%s" % [index, param], specs[param], values[param])
			continue
		var value: Variant = action.get(field, fields[field]["default"])
		add.call("%d/%s" % [index, field], _spec_for(fields[field], action, field, value), value)


## Ids of the project are chosen from a list, the rest has controls of its own.
func _spec_for(spec: Dictionary, action: Dictionary, field: String, value: Variant) -> Dictionary:
	if spec["kind"] in ["scene", "object", "camera", "clip", "node"]:
		return _choice(field.capitalize(), _model.events.choices_of(action, field), value)
	return spec


## A value that does not fit any more is in the list too, so that the user sees what is wrong.
static func _choice(title: String, options: Dictionary, value: Variant) -> Dictionary:
	if not options.has(value):
		options = options.duplicate()
		options[value] = "%s (not found)" % value if str(value) != "" else "Nothing to choose"
	return {"kind": "choice", "title": title, "options": options, "default": ""}


## Parameters of the node that the action changes. The eyedropper works only on the nodes.
func _params_of(action: Dictionary) -> Dictionary:
	var type := _model.node_type(str(action.get("node")))
	var result := {}
	if NodeRegistry.TYPES.has(type):
		for param: String in NodeRegistry.TYPES[type]["params"]:
			result[param] = NodeRegistry.TYPES[type]["params"][param].duplicate()
			result[param].erase("pick")
	return result


func _build(fields: Array[Dictionary], structure: Array) -> void:
	# Before the old controls are gone: a field that loses the focus reports its last text.
	for control: Control in controls.values():
		if control is ParamControl:
			control.finish_typing()
	var focused := _focused_key()
	_built = structure
	controls = {}
	outside_notes = {}
	add_param = {}
	_problems = {}
	if add_action.get_parent() != null:
		add_action.get_parent().remove_child(add_action)
	for child in _details.get_children():
		_details.remove_child(child)
		child.queue_free()
	if selected == "":
		return
	var parts := {}  # the first word of a key -> container
	parts["event"] = _details
	_add_problem(-1, _details)
	parts["trigger"] = _details
	var actions := VBoxContainer.new()
	actions.add_theme_constant_override("separation", 10)
	var list := _model.events.actions(selected)
	for i in list.size():
		parts[str(i)] = _create_action(i, list[i], list.size())
		actions.add_child(parts[str(i)].get_parent())
	for field: Dictionary in fields:
		var key: String = field["key"]
		if key in ["trigger/type", "event/mode"]:
			_details.add_child(HSeparator.new())
		_add_control(field, parts[key.get_slice("/", 0)])
	_details.add_child(HSeparator.new())
	_details.add_child(AppTheme.label("Do", 17, 600))
	_details.add_child(actions)
	add_action.text = "Add action"
	add_action.flat = false
	add_action.focus_mode = Control.FOCUS_ALL
	add_action.theme_type_variation = "Button"
	add_action.custom_minimum_size.y = 36
	add_action.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_details.add_child(add_action)
	if controls.has(focused):
		var next: Control = controls[focused].find_next_valid_focus()
		if controls[focused] is KeyField:
			next = controls[focused]
		if next != null:
			next.grab_focus()


## The scene that a node "Scene" shows after the action that changes its parameters.
func _scene_of_action(index: int) -> String:
	var action: Dictionary = _model.events.actions(selected)[index]
	var values: Variant = action.get("values")
	if values is Dictionary and values.has("scene"):
		return str(values["scene"])
	return str(_model.param(str(action.get("node")), "scene"))


## The key of the control that has the focus, or an empty text.
func _focused_key() -> String:
	var focused := get_viewport().gui_get_focus_owner()
	for key: String in controls:
		if focused != null and (controls[key] == focused or controls[key].is_ancestor_of(focused)):
			return key
	return ""


func _add_control(field: Dictionary, part: Container) -> void:
	var key: String = field["key"]
	var line := HBoxContainer.new()
	part.add_child(line)
	var event := selected
	if field["spec"]["kind"] == "key":
		var title := AppTheme.label("Key", 13)
		title.custom_minimum_size.x = TITLE_WIDTH
		line.add_child(title)
		var button := KeyField.new()
		button.show_value(field["value"])
		button.key_chosen.connect(func(value: String) -> void: _on_edited(event, key, value))
		line.add_child(button)
		controls[key] = button
		return
	var control := ParamControl.new()
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	control.setup(key.get_slice("/", key.get_slice_count("/") - 1), field["spec"], field["value"])
	control.show_cameras(_cameras)
	control.show_scenes(
		Array(_model.scenes.ids()).map(
			func(id: String) -> Dictionary: return {"id": id, "title": _model.scenes.title(id)}
		)
	)
	if field["spec"]["kind"] == "scene_camera":
		control.show_scene_cameras(_model.scenes.cameras(_scene_of_action(key.to_int())))
	if control.get_child(0) is Label:
		(control.get_child(0) as Control).custom_minimum_size.x = TITLE_WIDTH
	control.value_edited.connect(func(value: Variant) -> void: _on_edited(event, key, value))
	control.picking_started.connect(_model.begin_gesture)
	control.picking_ended.connect(_model.end_gesture)
	line.add_child(control)
	controls[key] = control
	if control.is_file():
		control.use_files(_model.files)
		_add_outside_note(event, key, field["value"], part)
	if key.contains("/values/"):
		var index := key.get_slice("/", 0).to_int()
		var param := key.get_slice("/", 2)
		_add_small(
			line, "×", "Leave this parameter as it is",
			func() -> void: _tell(_model.events.set_action_param(event, index, param, null))
		)


func _add_outside_note(event: String, key: String, value: Variant, part: Container) -> void:
	var note := OutsideNote.new()
	note.copy_requested.connect(func() -> void: _on_edited(event, key, note.path()))
	note.show_requested.connect(func() -> void: _model.files.show_file(note.path()))
	part.add_child(note)
	note.show_value(value, _model.files)
	outside_notes[key] = note


func _create_action(index: int, action: Variant, count: int) -> VBoxContainer:
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", AppTheme.box(AppTheme.NODE, 6, 14, 10))
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 8)
	card.add_child(column)
	var line := HBoxContainer.new()
	column.add_child(line)
	var type := _type_of(action)
	var title := AppTheme.label(
		EventRegistry.ACTIONS[type]["title"] if EventRegistry.ACTIONS.has(type) else "Unknown action",
		14, 600
	)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.add_child(title)
	var event := selected
	var events := _model.events
	if type == "node":
		_add_param_menu(line, index, action)
	elif type == "sound":
		_add_small(
			line, "Listen", "Play the sound only to you, or stop it",
			func() -> void: _listen(event, index)
		)
	var up := _add_small(
		line, "↑", "Do it earlier", func() -> void: events.move_action(event, index, index - 1)
	)
	up.disabled = index == 0
	var down := _add_small(
		line, "↓", "Do it later", func() -> void: events.move_action(event, index, index + 1)
	)
	down.disabled = index == count - 1
	_add_small(line, "×", "Delete the action", func() -> void: events.remove_action(event, index))
	_add_problem(index, column)
	return column


func _add_param_menu(line: Container, index: int, action: Dictionary) -> void:
	var specs := _params_of(action)
	var button := MenuButton.new()
	button.text = "Add parameter"
	button.flat = false
	button.focus_mode = Control.FOCUS_ALL
	button.theme_type_variation = "Button"
	line.add_child(button)
	add_param[index] = button
	var event := selected
	var node := str(action.get("node"))
	var names: Array = specs.keys()
	var menu := button.get_popup()
	for param: String in names:
		menu.add_item(specs[param].get("title", param.capitalize()))
	menu.about_to_popup.connect(
		func() -> void:
			var values: Variant = _model.events.actions(event)[index].get("values")
			for i in names.size():
				menu.set_item_disabled(i, values is Dictionary and values.has(names[i]))
	)
	menu.index_pressed.connect(
		func(i: int) -> void:
			var value: Variant = _model.param(node, names[i])
			_tell(_model.events.set_action_param(event, index, names[i], value))
	)


## `event` is given, because a field may report its text when another event is chosen already.
func _on_edited(event: String, key: String, value: Variant) -> void:
	edit_started.emit()
	var events := _model.events
	var parts := key.split("/")
	var error := ""
	match parts[0]:
		"event":
			error = events.set_value(event, parts[1], value)
		"trigger" when parts[1] == "type":
			error = events.set_trigger_type(event, value)
		"trigger":
			error = events.set_trigger_value(event, parts[1], value)
		_:
			var index := parts[0].to_int()
			if index >= events.actions(event).size():
				return  # the last word of a deleted action
			if parts.size() == 2:
				var action: Dictionary = events.actions(event)[index]
				var spec: Dictionary = EventRegistry.ACTIONS[action["type"]]["fields"][parts[1]]
				if spec["kind"] in Assets.FILE_KINDS:
					_bring_file(event, index, "", parts[1], spec["kind"], value)
					return
				error = events.set_action_value(event, index, parts[1], value)
			else:
				var specs := _params_of(events.actions(event)[index])
				if specs.has(parts[2]) and specs[parts[2]]["kind"] in Assets.FILE_KINDS:
					_bring_file(event, index, parts[2], "", specs[parts[2]]["kind"], value)
					return
				error = events.set_action_param(event, index, parts[2], value)
	_tell(error)


## Changes the action when the file is ready, if it still has this parameter of a node, or this field of
## its own, then.
func _bring_file(
	event: String, index: int, param: String, field: String, kind: String, value: Variant
) -> void:
	var before: Dictionary = _model.events.actions(event)[index]
	var node: Variant = before.get("node")
	var type := _model.node_type(str(node))
	_model.files.bring(
		value,
		"picture" if kind == "image" else kind,
		func(path: String) -> void:
			var actions := _model.events.actions(event)
			var place := index
			var is_there: bool = index < actions.size() and actions[index] == before
			if not is_there and actions.has(before):
				place = actions.find(before)  # it was moved
			var action: Variant = actions[place] if place < actions.size() else null
			if _type_of(action) != _type_of(before) or not is_same(action.get("node"), node):
				return
			if field != "":
				_tell(_model.events.set_action_value(event, place, field, path))
				return
			var values: Variant = action.get("values")
			if _model.node_type(str(node)) == type and values is Dictionary and values.has(param):
				_tell(_model.events.set_action_param(event, place, param, path))
	)


## Shows why a change was refused, and what the project has instead.
func _tell(error: String) -> void:
	message.text = error.left(1).to_upper() + error.substr(1)
	message.visible = error != ""
	refresh()


func _show_problems() -> void:
	message.visible = message.text != ""
	var texts := {}  # event id -> {number of an action -> lines}
	for problem in _model.event_problems:
		var lines: PackedStringArray = texts.get_or_add(problem.event, {}).get(problem.action, PackedStringArray())
		lines.append(problem.text.left(1).to_upper() + problem.text.substr(1))
		texts[problem.event][problem.action] = lines
	for id: String in rows:
		var is_broken := texts.has(id) or _host.stopped_text(id) != ""
		var color := AppTheme.ERROR_LINE if is_broken else AppTheme.TEXT_DIM
		(rows[id] as Row).cause.add_theme_color_override("font_color", color)
	for action: int in _problems:
		var lines: PackedStringArray = texts.get(selected, {}).get(action, PackedStringArray())
		if action == -1 and _host.stopped_text(selected) != "":
			lines.append(_host.stopped_text(selected) + ". “Reset” turns it on again.")
		_problems[action].text = "\n".join(lines)
		_problems[action].visible = not lines.is_empty()


func _add_problem(action: int, part: Container) -> void:
	var label := _note("", AppTheme.ERROR_LINE)
	label.visible = false
	_problems[action] = label
	part.add_child(label)


func _show_rows(ids: PackedStringArray) -> void:
	if PackedStringArray(rows.keys()) != ids:
		var had_focus := false
		for row: Row in rows.values():
			had_focus = had_focus or row.button.has_focus()
			_list.remove_child(row)
			row.queue_free()
		rows = {}
		for id in ids:
			rows[id] = _create_row(id)
			_list.add_child(rows[id])
		if had_focus and rows.has(selected):
			(rows[selected] as Row).button.grab_focus()
	for id in ids:
		var row: Row = rows[id]
		row.enabled.set_pressed_no_signal(is_same(_model.events.value(id, "enabled"), true))
		row.button.text = _model.events.title(id)
		row.button.set_pressed_no_signal(id == selected)
		row.cause.text = cause(_model.events.trigger(id))


## In a few words, the key itself for a key.
static func cause(trigger: Dictionary) -> String:
	var type := str(trigger.get("type"))
	if type == "key" and str(trigger.get("key", "")) != "":
		return trigger["key"]
	if type == "gesture" and EventRegistry.GESTURES.has(trigger.get("gesture")):
		return EventRegistry.GESTURES[trigger["gesture"]]
	return EventRegistry.TRIGGERS[type]["title"] if EventRegistry.TRIGGERS.has(type) else "?"


func _create_row(id: String) -> Row:
	var row := Row.new()
	row.enabled.tooltip_text = "Turn the event on or off"
	row.enabled.toggled.connect(
		func(on: bool) -> void: _tell(_model.events.set_value(id, "enabled", on))
	)
	row.add_child(row.enabled)
	row.button.theme_type_variation = "RowButton"
	row.button.toggle_mode = true
	row.button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	row.button.clip_text = true
	row.button.custom_minimum_size.y = 34
	row.button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.button.pressed.connect(func() -> void: select(id))
	row.add_child(row.button)
	row.cause.clip_text = true
	row.cause.custom_minimum_size.x = 90
	row.cause.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(row.cause)
	return row


func _create_list() -> Control:
	var panel := PanelContainer.new()
	panel.custom_minimum_size.x = 290
	panel.add_theme_stylebox_override("panel", AppTheme.box(AppTheme.PANEL, 0, 12, 12))
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 8)
	panel.add_child(column)
	column.add_child(AppTheme.label("Events", 14, 600))
	_list.add_theme_constant_override("separation", 4)
	var scroll := AppTheme.scroll(_list, 0, 0)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(scroll)
	var actions := HBoxContainer.new()
	column.add_child(actions)
	for item: Array in [
		[add_button, "Add event", "", add_event],
		[duplicate_button, "Copy", "Duplicate the event, Shift+D", duplicate_selected],
		[remove_button, "Delete", "Delete the event, X", remove_selected],
	]:
		var button: Button = item[0]
		button.text = item[1]
		button.tooltip_text = item[2]
		button.pressed.connect(item[3])
		actions.add_child(button)
	add_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return panel


## Straight to the speakers: the virtual microphone gets the sound only from the event itself.
func _listen(event: String, index: int) -> void:
	if listener.playing:
		listener.stop()
		return
	var actions := _model.events.actions(event)
	if index >= actions.size() or _type_of(actions[index]) != "sound":
		return
	var path := str(actions[index].get("file", ""))
	var volume: Variant = actions[index].get("volume", 0.0)
	if path == "":
		_tell("Choose a sound file first.")
		return
	listener.stream = SoundFiles.stream(Assets.resolve(path, _model.path.get_base_dir()))
	if listener.stream == null:
		_tell("'%s' %s." % [path, SoundFiles.NOT_READABLE])
		return
	listener.volume_db = volume if ParamSpec.is_number(volume) else 0.0
	listener.play()


static func _add_small(line: Container, text: String, tooltip: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.tooltip_text = tooltip
	button.theme_type_variation = "RowButton"
	button.custom_minimum_size.x = 28
	button.pressed.connect(action)
	line.add_child(button)
	return button


static func _note(text: String, color: Color) -> Label:
	var label := AppTheme.label(text, 13, 400, color)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.custom_minimum_size.x = 200
	return label
