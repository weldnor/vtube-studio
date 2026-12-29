class_name PerformancePanel
extends VBoxContainer
## Latency and FPS in one line; the button shows the time of every stage.

const TARGET_MS := 100.0
const STAGE_TITLES: Dictionary = {
	"capture->tracker": "Camera, tracker",
	"tracker->godot": "Send to Godot",
	"render": "Effects",
	"godot->output": "Send to camera",
}


class Stage:
	var bar := ProgressBar.new()
	var time := AppTheme.label("", 13)


var summary := AppTheme.label("", 14, 600)
var button := Button.new()
var stages := GridContainer.new()

var _rows: Dictionary = {}  # name of a stage -> Stage


func _init() -> void:
	add_theme_constant_override("separation", 10)
	var line := HBoxContainer.new()
	summary.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	summary.clip_text = true
	line.add_child(summary)
	button.custom_minimum_size.y = 40
	button.pressed.connect(func() -> void: _show_stages(not stages.visible))
	line.add_child(button)
	add_child(line)
	stages.columns = 3
	stages.add_theme_constant_override("h_separation", 10)
	stages.add_theme_constant_override("v_separation", 8)
	stages.tooltip_text = "Mean time, a full bar is %.0f ms" % TARGET_MS
	add_child(stages)
	for name: String in STAGE_TITLES:
		_add_stage(name)
	_show_stages(false)


## `stats` come from `Session.take_stats`.
func show_stats(stats: Dictionary) -> void:
	var total: Dictionary = stats["total"]
	var parts: PackedStringArray = ["%.1f fps" % stats["fps"]]
	var is_slow := false
	if total.has("mean") and total["mean"] > 0.0:
		is_slow = total["mean"] > TARGET_MS
		parts.insert(0, "%.0f ms" % total["mean"])
		parts.append("above target" if is_slow else "on target")
	summary.text = ", ".join(parts)
	summary.add_theme_color_override("font_color", AppTheme.LIVE_TEXT if is_slow else AppTheme.TEXT)
	for name: String in _rows:
		var stage: Stage = _rows[name]
		var values: Dictionary = stats["stages"].get(name, {})
		var is_known: bool = values.has("mean")
		stage.bar.value = values["mean"] if is_known else 0.0
		stage.time.text = "%.0f ms" % values["mean"] if is_known else "-"
		stage.time.tooltip_text = "Mean / 95th percentile: %s" % LatencyStats.text(values)


func _show_stages(shown: bool) -> void:
	stages.visible = shown
	button.text = "Hide stages" if shown else "Show stages"


func _add_stage(name: String) -> void:
	var stage := Stage.new()
	var title := AppTheme.label(STAGE_TITLES[name], 13)
	title.custom_minimum_size.x = 120
	stages.add_child(title)
	stage.bar.max_value = TARGET_MS
	stage.bar.step = 0.1
	stage.bar.show_percentage = false
	stage.bar.custom_minimum_size.y = 8
	stage.bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stage.bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	stage.bar.mouse_filter = Control.MOUSE_FILTER_PASS
	stages.add_child(stage.bar)
	stage.time.custom_minimum_size.x = 48
	stage.time.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	stage.time.mouse_filter = Control.MOUSE_FILTER_STOP
	stages.add_child(stage.time)
	_rows[name] = stage
