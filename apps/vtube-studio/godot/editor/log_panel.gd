class_name LogPanel
extends VBoxContainer
## The tab "Log" of the bottom panel: the entries of `AppLog` with filters. A click on an entry opens its
## place in the project.

const ALL := ""
const REFRESH_MS := 200  # scripts may write in every frame
const FILTERS: Dictionary = {
	AppLog.Level.INFO: "All", AppLog.Level.WARNING: "Problems", AppLog.Level.ERROR: "Errors",
}
const COLORS: Dictionary = {
	AppLog.Level.INFO: AppTheme.TEXT,
	AppLog.Level.WARNING: AppTheme.METER_LOUD,
	AppLog.Level.ERROR: AppTheme.ERROR_LINE,
}

var filters: Dictionary = {}  # AppLog.Level -> Button, the lowest level that is shown
var sources := OptionButton.new()
var search := LineEdit.new()
var copy_button := Button.new()
var clear_button := Button.new()
var list := ItemList.new()

var _log: AppLog
var _level := AppLog.Level.INFO
var _is_old := true
var _next_ms := 0
var _nothing := AppTheme.label("", 13, 400, AppTheme.TEXT_DIM)


func _init(app_log: AppLog) -> void:
	_log = app_log
	add_theme_constant_override("separation", 0)
	add_child(_create_line())
	var back := PanelContainer.new()
	back.add_theme_stylebox_override("panel", AppTheme.box(AppTheme.PANEL_DARK, 0, 12, 6))
	back.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_nothing.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	back.add_child(_nothing)
	list.allow_search = false  # letters are shortcuts
	list.add_theme_font_override("font", AppTheme.code_font())
	list.add_theme_font_size_override("font_size", 13)
	list.add_theme_constant_override("v_separation", 2)
	list.item_clicked.connect(_on_clicked)
	back.add_child(list)
	add_child(back)
	_log.changed.connect(func() -> void: _is_old = true)
	show_level(AppLog.Level.INFO)


## Entries that fit the filters, the oldest first.
func shown() -> Array[AppLog.Entry]:
	var source: String = sources.get_item_metadata(sources.selected) if sources.selected > 0 else ALL
	var wanted := search.text.strip_edges().to_lower()
	return _log.entries.filter(
		func(entry: AppLog.Entry) -> bool:
			return (
				entry.level >= _level and (source == ALL or entry.source == source)
				and (wanted == "" or wanted in entry.text.to_lower())
			)
	)


func show_level(level: AppLog.Level) -> void:
	_level = level
	for key: AppLog.Level in filters:
		filters[key].set_pressed_no_signal(key == level)
	refresh()


func refresh() -> void:
	_is_old = false
	_next_ms = Time.get_ticks_msec() + REFRESH_MS
	_fill_sources()
	var bar := list.get_v_scroll_bar()
	var is_at_end := list.item_count == 0 or bar.value >= bar.max_value - bar.page - 4.0
	var place := bar.value
	list.clear()
	for entry in shown():
		var text := entry.text.replace("\n", " ") + ("  ×%d" % entry.count if entry.count > 1 else "")
		var index := list.add_item("%s  %-7s  %s" % [entry.time, entry.source, text])
		list.set_item_metadata(index, entry)
		var hint := "\n\nClick to open its place" if entry.target.is_valid() else ""
		list.set_item_tooltip(index, entry.text + hint)
		list.set_item_custom_fg_color(index, COLORS[entry.level])
	bar.set_deferred("value", bar.max_value + 1e6 if is_at_end else place)
	list.visible = list.item_count > 0
	_nothing.visible = not list.visible
	_nothing.text = "Nothing has happened yet." if _log.entries.is_empty() else "Nothing fits the filters."


func _process(_delta: float) -> void:
	if _is_old and is_visible_in_tree() and Time.get_ticks_msec() >= _next_ms:
		refresh()


## The sources that have written something, the chosen one stays.
func _fill_sources() -> void:
	var names: Array[String] = []
	for entry in _log.entries:
		if entry.source not in names:
			names.append(entry.source)
	names.sort()
	var chosen: String = sources.get_item_metadata(sources.selected) if sources.selected > 0 else ALL
	if chosen != ALL and chosen not in names:
		names.append(chosen)
	var known: Array[String] = []
	for i in range(1, sources.item_count):
		known.append(sources.get_item_metadata(i))
	if known == names and sources.item_count > 0:
		return
	sources.clear()
	sources.add_item("All sources")
	for name in names:
		sources.add_item(name)
		sources.set_item_metadata(-1, name)
	sources.select(names.find(chosen) + 1)


func _on_clicked(index: int, _at: Vector2, button: int) -> void:
	var entry: AppLog.Entry = list.get_item_metadata(index)
	if button == MOUSE_BUTTON_LEFT and entry.target.is_valid():
		entry.target.call_deferred()  # it may hide the list


func _create_line() -> Control:
	var bar := PanelContainer.new()
	bar.add_theme_stylebox_override("panel", AppTheme.box(AppTheme.PANEL, 0, 10, 6))
	var line := HFlowContainer.new()
	line.add_theme_constant_override("h_separation", 4)
	line.add_theme_constant_override("v_separation", 4)
	bar.add_child(line)
	for level: AppLog.Level in FILTERS:
		var button := _add_button(line, Button.new(), FILTERS[level], show_level.bind(level))
		button.toggle_mode = true
		button.theme_type_variation = "ModeButton"
		filters[level] = button
	filters[AppLog.Level.WARNING].tooltip_text = "Errors and warnings"
	sources.item_selected.connect(func(_index: int) -> void: refresh())
	sources.add_theme_font_size_override("font_size", 13)
	line.add_child(sources)
	search.placeholder_text = "Search"
	search.clear_button_enabled = true
	search.custom_minimum_size.x = 120
	search.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	search.add_theme_font_size_override("font_size", 13)
	search.text_changed.connect(func(_text: String) -> void: refresh())
	line.add_child(search)
	_add_button(line, copy_button, "Copy", _copy)
	copy_button.tooltip_text = "Copy the entries that are shown"
	_add_button(line, clear_button, "Clear", _clear)
	return bar


func _clear() -> void:
	_log.clear()
	refresh()


func _copy() -> void:
	var lines := shown().map(func(entry: AppLog.Entry) -> String: return str(entry))
	DisplayServer.clipboard_set("\n".join(PackedStringArray(lines)))


static func _add_button(line: Container, button: Button, text: String, action: Callable) -> Button:
	button.text = text
	button.add_theme_font_size_override("font_size", 13)
	button.pressed.connect(action)
	line.add_child(button)
	return button
