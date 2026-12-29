class_name Microphone
extends RefCounted
## Listens to the microphone, but only while somebody needs the channels of the voice. The sound goes
## into `VoiceAnalyzer` and nowhere else.

## The value of the setting that forbids the microphone; empty is the one of the system.
const OFF := "off"
## The name that Godot gives to the microphone of the system.
const SYSTEM := "Default"
const RETRY_S := 5.0
const SILENCE_S := 3.0
const IS_OFF := "The microphone is off in the settings of vtube-studio."
const CANNOT_OPEN := (
	"The microphone cannot be opened. Check that it is connected and that the system lets "
	+ "vtube-studio use it."
)
const SILENT := (
	"No sound comes from the microphone. Check that it is not muted and that the system lets "
	+ "vtube-studio use it."
)


## The sound of the system. Tests have their own.
class Device:
	func start(name: String) -> bool:
		AudioServer.input_device = name if name in AudioServer.get_input_device_list() else SYSTEM
		return AudioServer.set_input_device_active(true) == OK

	func stop() -> void:
		AudioServer.set_input_device_active(false)

	func rate() -> float:
		return AudioServer.get_input_mix_rate()

	func read() -> PackedVector2Array:
		var count := AudioServer.get_input_frames_available()
		return AudioServer.get_input_frames(count) if count > 0 else PackedVector2Array()


var device := Device.new()
## A name, `OFF`, or empty. A microphone that is not connected is replaced by the one of the system.
var choice := "":
	set(value):
		if value != choice:
			stop()
			choice = value
## Why there is no voice, for the user.
var error := ""
var is_on := false

var _analyzer: VoiceAnalyzer
var _heard_at := 0.0
var _retry_at := -INF


static func names() -> PackedStringArray:
	var result := AudioServer.get_input_device_list()
	var at := result.find(SYSTEM)
	if at >= 0:
		result.remove_at(at)
	return result


## New values of the channels, or nothing.
func poll(now: float, is_wanted: bool) -> Dictionary:
	if not is_wanted:
		stop()
		return {}
	if choice == OFF:
		error = IS_OFF
		return {}
	if not is_on and not _start(now):
		return {}
	var frames := device.read()
	# A forbidden or muted microphone gives nothing, or only zeros.
	if frames.count(Vector2.ZERO) < frames.size():
		_heard_at = now
		error = ""
	elif now - _heard_at >= SILENCE_S:
		error = SILENT
		if frames.is_empty():
			_close()
			_retry_at = now + RETRY_S
			return {}
	return _analyzer.values() if _analyzer.feed(frames, device.rate()) else {}


func stop() -> void:
	_close()
	error = ""
	_retry_at = -INF


func _start(now: float) -> bool:
	if now < _retry_at:
		return false
	if not device.start(choice if choice != "" else SYSTEM):
		device.stop()
		error = CANNOT_OPEN
		_retry_at = now + RETRY_S
		return false
	is_on = true
	_analyzer = VoiceAnalyzer.new()
	_heard_at = now
	return true


func _close() -> void:
	if is_on:
		device.stop()
	is_on = false
	_analyzer = null
