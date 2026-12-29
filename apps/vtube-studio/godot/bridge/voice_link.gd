class_name VoiceLink
extends RefCounted
## Connection to the process that changes the voice, see the package vtube-voice. The launcher runs it only
## while the file `request` exists, that is while a "Voice changer" node needs it.

## `state`, `about` or both.
signal changed
## An answer to `try_phrase`; `error` is empty when the new voice is in the file `result`.
signal converted(result: String, error: String)

const START_TIMEOUT_MS := 15_000
## The launcher sees that the request was gone.
const RETRY_MS := 400
const MAX_AUDIO_BLOCKS := 1000  # a lost block would shift the voice for good
const NO_LAUNCHER := "vtube-studio was started without its launcher."
const NOT_STARTED := "The process of the voice changer did not start."

const OFF := "off"
const STARTING := "starting"
const CONSENT := "consent"
const DOWNLOADING := "downloading"
const NO_SAMPLE := "no_sample"
const BAD_SAMPLE := "bad_sample"
const LOADING := "loading"
const LEARNING := "learning"
const WORKING := "working"
const FAILED := "failed"
## The voice goes through unchanged: nobody expects another one here. In the other states nobody hears the
## real voice by accident.
const PASSING: Array[String] = [OFF, CONSENT, DOWNLOADING, NO_SAMPLE, BAD_SAMPLE, FAILED]

var state := OFF
## The last message about the state: "model", "title", "message", "bytes", "done", "speech_s", "is_short".
var about := {}
## Frames of 48 kHz that went to the process and did not come back yet.
var waiting := 0

var _client: BridgeClient
var _request: String
var _wanted := {}  # what the process is told, empty when it is not needed
var _is_ready := false
var _is_started := false
var _wanted_since_ms := 0
var _request_at_ms := 0  # 0 is never
var _sequence := 0


## Without it the voice is never changed. Call it before `use`.
func connect_to(port: int, request: String) -> void:
	_request = request
	_client = BridgeClient.new("voice", port)
	_client.max_audio_blocks = MAX_AUDIO_BLOCKS
	_set_requested(false)  # a file from before a crash


func passes() -> bool:
	return state in PASSING


## `sample` is the full path of a recording, or empty.
func use(model: String, sample: String) -> void:
	var wanted := {"type": "configure", "model": model, "sample": sample}
	if wanted == _wanted:
		return
	var was_needed := not _wanted.is_empty()
	_wanted = wanted
	if _client == null:
		_set_state(FAILED, {"message": NO_LAUNCHER})
		return
	if not was_needed:
		_begin()  # also when the process still ends after the last time
	if _is_ready:
		_client.send_control(_wanted)


func use_nothing() -> void:
	if _wanted.is_empty():
		return
	_wanted = {}
	_request_at_ms = 0
	if _client != null:
		_set_requested(false)
	_set_state(OFF, {})


## The file may have another voice now.
func reload() -> void:
	if _is_ready and not _wanted.is_empty():
		_client.send_control(_wanted)


func agree() -> void:
	if _is_ready:
		_client.send_control({"type": "download", "model": about.get("model", "")})


func retry() -> void:
	if _wanted.is_empty() or _client == null:
		return
	if _is_ready:
		_client.send_control({"type": "retry"})
		return
	# The launcher may have given up.
	_set_requested(false)
	_request_at_ms = Time.get_ticks_msec() + RETRY_MS
	_wanted_since_ms = Time.get_ticks_msec()
	_set_state(STARTING, {})


## Converts the file alone, past the stream. The answer is `converted`.
func try_phrase(file: String, result: String) -> void:
	if _is_ready:
		_client.send_control({"type": "try", "file": file, "result": result})
	else:
		converted.emit(result, "The voice changer is not ready.")


func send_sound(frames: PackedVector2Array) -> void:
	if not _is_ready or _wanted.is_empty() or frames.is_empty():
		return
	_client.send_audio(_sequence, Protocol.now_us(), frames)
	_sequence += 1
	waiting += frames.size()


func take_sound() -> PackedVector2Array:
	if not _is_started:
		return PackedVector2Array()
	var frames := _client.take_audio()
	waiting = maxi(waiting - frames.size(), 0)
	return frames


func stop() -> void:
	if _client != null:
		_client.stop()
		_set_requested(false)


func poll() -> void:
	if not _is_started:
		return
	if _request_at_ms > 0 and Time.get_ticks_msec() >= _request_at_ms:
		_request_at_ms = 0
		_set_requested(true)
	for message in _client.take_controls():
		match message.get("type"):
			"hello":
				_is_ready = true
				waiting = 0
				_client.take_audio()
				if not _wanted.is_empty():
					_client.send_control(_wanted)
			"state":
				if not _wanted.is_empty():
					_set_state(str(message.get("state")), message)
			"converted":
				converted.emit(str(message.get("result")), str(message.get("error")))
			"error":
				if not _wanted.is_empty():
					_set_state(FAILED, message)
			"disconnected":
				_is_ready = false
				waiting = 0
				converted.emit("", "The process of the voice changer has stopped.")
				if not _wanted.is_empty():
					# The launcher starts it again. Until then nobody hears the real voice.
					_wanted_since_ms = Time.get_ticks_msec()
					_set_state(STARTING, {})
	if state == STARTING and not _is_ready:
		if Time.get_ticks_msec() - _wanted_since_ms > START_TIMEOUT_MS:
			_set_state(FAILED, {"message": NOT_STARTED})


func _begin() -> void:
	_wanted_since_ms = Time.get_ticks_msec()
	_set_state(STARTING, {})
	_set_requested(true)
	if not _is_started:
		_is_started = true
		_client.start()


func _set_requested(is_requested: bool) -> void:
	if is_requested:
		var file := FileAccess.open(_request, FileAccess.WRITE)
		if file == null:
			_set_state(FAILED, {"message": "Cannot write '%s'." % _request})
	elif FileAccess.file_exists(_request):
		DirAccess.remove_absolute(_request)


func _set_state(new_state: String, new_about: Dictionary) -> void:
	if new_state == state and new_about == about:
		return
	if new_state == FAILED and state != FAILED:
		printerr("voice changer: ", new_about.get("message", ""))
	state = new_state
	about = new_about
	changed.emit()
