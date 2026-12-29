class_name Microphone
extends RefCounted
## Listens to the microphone, but only while somebody needs the channels of the voice or the sound nodes
## work. The sound goes into `VoiceAnalyzer` before any effect. `AudioGraphRunner` plays the same
## microphone into its buses, but it asks here when to do it: Godot has one input for everybody, and
## whoever stops first closes it for the others.

## The microphone works, also after another one was chosen.
signal opened
## The microphone is about to be closed: stop playing it.
signal closing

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

	## Somebody else has closed the input.
	func resume() -> void:
		AudioServer.set_input_device_active(true)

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
## The sound nodes play the microphone, so it stays open when nobody needs the channels.
var is_held := false
## Knows the loudness and the noise of the room while the microphone is on, otherwise null.
var analyzer: VoiceAnalyzer
## How much sound came since the microphone was opened, in seconds.
var heard_s := 0.0

var _has_news := false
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
	if not is_wanted and not is_held:
		stop()
		return {}
	listen(now)
	if not is_wanted or not _has_news or analyzer == null:
		return {}
	_has_news = false
	return analyzer.values()


## Hears what came since the last call. `AudioGraphRunner` does it more often than `poll`.
func listen(now: float) -> void:
	if choice == OFF:
		error = IS_OFF
		return
	if not is_on and not _start(now):
		return
	var frames := device.read()
	heard_s += frames.size() / device.rate()
	# A forbidden or muted microphone gives nothing, or only zeros.
	if frames.count(Vector2.ZERO) < frames.size():
		_heard_at = now
		error = ""
	elif now - _heard_at >= SILENCE_S:
		error = SILENT
		if frames.is_empty():
			_close()
			_retry_at = now + RETRY_S
			return
	if analyzer.feed(frames, device.rate()):
		_has_news = true


## Whoever played the microphone has stopped, which closed it for everybody.
func resume() -> void:
	if is_on:
		device.resume()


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
	analyzer = VoiceAnalyzer.new()
	_has_news = false
	_heard_at = now
	heard_s = 0.0
	opened.emit()
	return true


func _close() -> void:
	if is_on:
		closing.emit()
		device.stop()
	is_on = false
	analyzer = null
