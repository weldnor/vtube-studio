class_name HotkeysLink
extends RefCounted
## Connection to the process that hears the keys of the whole system. The launcher runs it only
## while the file `request` exists, so nobody listens to the keyboard without need.

signal key_changed(key: String, is_pressed: bool)
## `error` or `is_on` changed.
signal state_changed

const START_TIMEOUT_MS := 15_000
const NO_LAUNCHER := "vtube-studio was started without its launcher."
const STOPPED := "The process of the global hotkeys has stopped."

## The keys work in any application.
var is_on := false
## Why they do not, or an empty text.
var error := ""

var _client: BridgeClient
var _request: String
var _keys: PackedStringArray = []
var _is_ready := false
var _is_started := false
var _wanted_since_ms := 0


## Without a port the keys work only in the window.
func _init(port := 0, request := "") -> void:
	_request = request
	_client = BridgeClient.new("hotkeys", port) if port > 0 and request != "" else null
	if _client != null:
		_set_wanted(false)  # a file from before a crash


func set_keys(keys: PackedStringArray) -> void:
	if keys == _keys:
		return
	var was_empty := _keys.is_empty()
	_keys = keys
	if _client == null:
		_set_state(false, NO_LAUNCHER if not keys.is_empty() else "")
		return
	if keys.is_empty():
		if _is_ready:
			_send_keys()
		_set_wanted(false)
		_set_state(false, "")
		return
	if was_empty:
		_wanted_since_ms = Time.get_ticks_msec()
		_set_wanted(true)
		if not _is_started:
			_is_started = true
			_client.start()
	if _is_ready:
		_send_keys()


func stop() -> void:
	if _client != null:
		_client.stop()
		_set_wanted(false)


func poll() -> void:
	if not _is_started:
		return
	for message in _client.take_controls():
		match message.get("type"):
			"hello":
				_is_ready = true
				_send_keys()
			"ack":
				_set_state(not _keys.is_empty(), "")
			"error":
				if not _keys.is_empty():
					_set_state(false, str(message.get("message", "unknown error")))
			"key":
				var key := str(message.get("key"))
				if key in _keys:
					key_changed.emit(key, is_same(message.get("pressed"), true))
			"disconnected":
				_is_ready = false
				_wanted_since_ms = Time.get_ticks_msec()
				if not _keys.is_empty():
					_set_state(false, STOPPED)
	if not _is_ready and not _keys.is_empty() and error == "":
		if Time.get_ticks_msec() - _wanted_since_ms > START_TIMEOUT_MS:
			_set_state(false, "The process of the global hotkeys did not start.")


func _send_keys() -> void:
	_client.send_control({"type": "configure", "keys": Array(_keys)})


func _set_wanted(is_wanted: bool) -> void:
	if is_wanted:
		var file := FileAccess.open(_request, FileAccess.WRITE)
		if file == null:
			_set_state(false, "cannot write '%s'" % _request)
	elif FileAccess.file_exists(_request):
		DirAccess.remove_absolute(_request)


func _set_state(new_is_on: bool, new_error: String) -> void:
	if new_is_on == is_on and new_error == error:
		return
	is_on = new_is_on
	if new_error != "":
		printerr("hotkeys: ", new_error)
	error = new_error
	state_changed.emit()
