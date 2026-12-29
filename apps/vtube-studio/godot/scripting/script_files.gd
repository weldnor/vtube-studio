class_name ScriptFiles
extends RefCounted
## Texts of the script files. Notices when another program changes them.

signal changed(path: String)

const PERIOD_S := 1.0
## The time of a file is in whole seconds: a young file may change again within the same second.
const YOUNG_S := 3

var _files: Dictionary = {}  # path -> {"text", "time"}, the text is null when there is no file
var _next_look := 0.0


## The text of the file, or null when it cannot be read. From now on its changes are noticed.
func read(path: String) -> Variant:
	if not _files.has(path):
		_files[path] = _load(path)
	return _files[path]["text"]


## Returns an error text, or an empty string.
func write(path: String, text: String) -> String:
	var error := ProjectStore.write(path, text)
	if error == "":
		_files[path] = {"text": text, "time": FileAccess.get_modified_time(path)}
		changed.emit(path)
	return error


## Call it often, it looks at the files once in a while. `now` is in seconds.
func poll(now: float) -> void:
	if now < _next_look:
		return
	_next_look = now + PERIOD_S
	for path: String in _files.keys():
		var known: Dictionary = _files[path]
		var time := FileAccess.get_modified_time(path) if FileAccess.file_exists(path) else 0
		if time == known["time"] and Time.get_unix_time_from_system() - time > YOUNG_S:
			continue
		var found := _load(path)
		_files[path] = found
		if typeof(found["text"]) != typeof(known["text"]) or found["text"] != known["text"]:
			changed.emit(path)


func clear() -> void:
	_files.clear()


static func _load(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {"text": null, "time": 0}
	var time := FileAccess.get_modified_time(path)
	var file := FileAccess.open(path, FileAccess.READ)
	return {"text": file.get_as_text() if file != null else null, "time": time}
