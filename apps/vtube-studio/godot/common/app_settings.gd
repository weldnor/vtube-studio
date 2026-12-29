class_name AppSettings
extends RefCounted
## Settings of the application on this computer, not of a project. The launcher reads the ports
## and MCP from the same file (vtube_launcher/settings.py) before Godot starts.

signal changed(key: String)

const VERSION := 1
const MIN_PORT := 1024
const MAX_PORT := 65535
const PORT_KEYS: Array[String] = ["tracker_port", "output_port", "mcp_port"]
## Take effect the next time the application starts.
const RESTART_KEYS: Array[String] = ["mcp", "tracker_port", "output_port", "mcp_port"]
const SCALES: Array[float] = [1.0, 1.25, 1.5, 1.75, 2.0]
const DEFAULTS: Dictionary = {
	"projects_folder": "",
	# Empty for `default_captures_folder`.
	"captures_folder": "",
	# Whether a video gets the sound of the Voice output node.
	"record_sound": false,
	"open_last_project": false,
	"start_outputs": false,
	"interface_scale": 1.0,
	"camera": "",
	# A name, empty for the one of the system, or `Microphone.OFF`.
	"microphone": "",
	"virtual_camera": "",
	# Of the virtual microphone in ms, or `Session.AUTO_DELAY`.
	"audio_delay": -1.0,
	# Of the virtual camera in ms.
	"video_delay": 0.0,
	# Name of a camera -> `Tracking.neutral`.
	"neutral_poses": {},
	# The panel under the scene, see `BottomPanel.state`.
	"bottom_panel": {},
	"mcp": true,
	"tracker_port": 7710,
	"output_port": 7711,
	"mcp_port": 7713,
}
## Names of the ports in error texts.
const PORT_TITLES: Dictionary = {
	"tracker_port": "tracker port",
	"output_port": "output port",
	"mcp_port": "MCP port",
}

var path := ""
## Problems of the file, one line each; the values that had them are the defaults.
var warnings: PackedStringArray = []

var _values := DEFAULTS.duplicate()
var _other := {}  # keys of newer versions, written back unchanged


## A missing or damaged file gives the defaults; the file is written only by `set_value`.
static func open(file: String) -> AppSettings:
	var settings := AppSettings.new()
	settings.path = file
	if not FileAccess.file_exists(file):
		return settings
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(file))
	if not data is Dictionary:
		settings.warnings.append("'%s' is damaged, the defaults are used" % file)
		return settings
	for key: String in data:
		if key == "version":
			continue
		if not DEFAULTS.has(key):
			settings._other[key] = data[key]
			continue
		var value: Variant = data[key]
		var error := check(key, value)
		if error == "":
			settings._values[key] = _normalize(key, value)
		else:
			settings.warnings.append(error)
	var ports: Array = PORT_KEYS.map(func(key: String) -> int: return settings._values[key])
	if _has_repeats(ports):
		settings.warnings.append("the ports must differ, the default ports are used")
		for key in PORT_KEYS:
			settings._values[key] = DEFAULTS[key]
	return settings


## An error text for a value of this setting, or an empty string. Does not compare the ports.
static func check(key: String, value: Variant) -> String:
	if not DEFAULTS.has(key):
		return "unknown setting '%s'" % key
	var default: Variant = DEFAULTS[key]
	if key in PORT_KEYS:
		var is_whole := value is int or (value is float and is_equal_approx(value, roundf(value)))
		if not is_whole or int(value) < MIN_PORT or int(value) > MAX_PORT:
			return "setting '%s' must be a port from %d to %d" % [key, MIN_PORT, MAX_PORT]
	elif key == "interface_scale":
		if not ParamSpec.is_number(value) or not SCALES.any(
			func(scale: float) -> bool: return is_equal_approx(scale, float(value))
		):
			return "setting 'interface_scale' must be one of %s" % str(SCALES)
	elif key == "audio_delay":
		if not ParamSpec.is_number(value) or value != -1.0 and (value < 0.0 or value > 1000.0):
			return "setting 'audio_delay' must be from 0 to 1000, or -1 for the measured one"
	elif key == "video_delay":
		if not ParamSpec.is_number(value) or value < 0.0 or value > 1000.0:
			return "setting 'video_delay' must be from 0 to 1000"
	elif typeof(value) != typeof(default):
		return "setting '%s' must be %s" % [key, type_string(typeof(default))]
	elif key == "captures_folder" and value != "" and not (value as String).is_absolute_path():
		return "Type the full path of the folder."
	return ""


## Photos and videos are together, as other programs that record the screen keep them.
static func default_captures_folder() -> String:
	var folder := OS.get_system_dir(OS.SYSTEM_DIR_MOVIES)
	if folder == "":
		folder = OS.get_system_dir(OS.SYSTEM_DIR_DOCUMENTS)
	return folder.path_join("vtube-studio")


func get_value(key: String) -> Variant:
	return _values[key]


## Writes the file at once. Returns an error text, then nothing changes.
func set_value(key: String, value: Variant) -> String:
	var error := check(key, value)
	if key in PORT_KEYS and ParamSpec.is_number(value):
		error = port_error(key, int(value))  # tells the user more than `check`
	if error != "":
		return error
	value = _normalize(key, value)
	if value == _values[key]:
		return ""
	var previous: Variant = _values[key]
	_values[key] = value
	error = save()
	if error != "":
		_values[key] = previous
		return error
	changed.emit(key)
	return ""


## Why this port cannot be used, or an empty string.
func port_error(key: String, port: int) -> String:
	if port < MIN_PORT or port > MAX_PORT:
		return "Use a port from %d to %d." % [MIN_PORT, MAX_PORT]
	for other in PORT_KEYS:
		if other != key and _values[other] == port:
			return "This port is already the %s." % PORT_TITLES[other]
	return ""


## Every value back to its default, in one write.
func reset() -> String:
	var previous := _values
	_values = DEFAULTS.duplicate()
	var error := save()
	if error != "":
		_values = previous
		return error
	for key: String in DEFAULTS:
		if previous[key] != _values[key]:
			changed.emit(key)
	return ""


func save() -> String:
	if path == "":
		return ""
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var data := _other.duplicate()
	data.merge(_values, true)
	data["version"] = VERSION
	return ProjectStore.write(path, JSON.stringify(data, "  ", true))


## The value that the file had when this run started differs: shown as "after a restart".
func needs_restart(key: String, running: Variant) -> bool:
	return key in RESTART_KEYS and _values[key] != running


static func _normalize(key: String, value: Variant) -> Variant:
	if key in PORT_KEYS:
		return int(value)
	if key in ["interface_scale", "audio_delay", "video_delay"]:
		return float(value)
	if key in ["neutral_poses", "bottom_panel"]:
		return (value as Dictionary).duplicate(true)
	return value


static func _has_repeats(values: Array) -> bool:
	for i in values.size():
		if values.find(values[i]) != i:
			return true
	return false
