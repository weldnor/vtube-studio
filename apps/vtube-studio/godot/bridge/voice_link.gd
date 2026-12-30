class_name VoiceLink
extends ProcessLink
## Connection to the process that changes the voice for the "Voice changer" node.

## An answer to `try_phrase`; `error` is empty when the new voice is in the file `result`.
signal converted(result: String, error: String)

const NAME := "the voice changer"
const NOT_STARTED := DID_NOT_START % NAME

const NO_SAMPLE := "no_sample"
const BAD_SAMPLE := "bad_sample"
const LEARNING := "learning"
## The voice goes through unchanged: nobody expects another one here. In the other states nobody hears the
## real voice by accident.
const PASSING: Array[String] = [OFF, CONSENT, DOWNLOADING, NO_SAMPLE, BAD_SAMPLE, FAILED]

var _strength := 1.0


func _init() -> void:
	super("voice", NAME)


func passes() -> bool:
	return state in PASSING


## `sample` is the full path of a recording, or empty. `strength` is from 0, the voice of the user, to 1.
func use(model: String, sample: String, strength := 1.0) -> void:
	if strength != _strength:
		_strength = strength
		if _is_ready:
			_send_value()
	_want({"type": "configure", "model": model, "sample": sample})


## The file may have another voice now.
func reload() -> void:
	if _is_ready and not _wanted.is_empty():
		_client.send_control(_wanted)


## Converts the file alone, past the stream. The answer is `converted`.
func try_phrase(file: String, result: String) -> void:
	if _is_ready:
		_client.send_control({"type": "try", "file": file, "result": result})
	else:
		converted.emit(result, "The voice changer is not ready.")


func _send_value() -> void:
	_client.send_control({"type": "strength", "value": _strength})


func _on_message(message: Dictionary) -> void:
	if message.get("type") == "converted":
		converted.emit(str(message.get("result")), str(message.get("error")))


func _on_lost() -> void:
	converted.emit("", "The process of the voice changer has stopped.")
