class_name SoundWriter
extends RefCounted
## Writes sound to a WAV file, 48 kHz, 16 bit, stereo, in its own thread: neither the frames of the
## picture nor the mixer wait for the disk. The sizes in the header are kept up to date, so the file can
## be played even when the application crashes.

const RATE := 48000
const HEADER := 44
const FRAME := 4  # bytes
const SIZES_EVERY := RATE * FRAME  # a second
## The sizes in a WAV file have 32 bits, that is a bit more than 6 hours.
const MOST_BYTES := 0xFFFFFFFF - HEADER - RATE * FRAME
## A disk that is late by so much does not come back in time, and the memory is not endless.
const MOST_WAITING_S := 60.0
const TOO_LONG := "The recording is too long for a WAV file, it ends after 6 hours."
const TOO_SLOW := "The disk is too slow for the recording."

var path: String
## Sound that was given to the file.
var seconds := 0.0

var _thread := Thread.new()
var _semaphore := Semaphore.new()
var _mutex := Mutex.new()
# Guarded by the mutex.
var _waiting: Array = []  # [frames, rate]
var _waiting_s := 0.0
var _is_ending := false
var _error := ""
# Used only by the thread, and after its end.
var _file: FileAccess
var _bytes := 0
var _is_silent := true


## Returns an error text, or an empty string. A file with something in it is not replaced.
func start(new_path: String) -> String:
	path = new_path
	if FileAccess.file_exists(path) and FileAccess.get_file_as_bytes(path).size() > 0:
		return "The file '%s' exists already." % path
	var error := DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	if error == OK:
		_file = FileAccess.open(path, FileAccess.WRITE)
		error = FileAccess.get_open_error()
	if _file == null:
		return "Cannot create the file '%s': %s." % [path, error_string(error)]
	_file.store_buffer(header(0))
	_thread.start(_run)
	return ""


func add(frames: PackedVector2Array, rate: float) -> void:
	if frames.is_empty():
		return
	var length := frames.size() / rate
	_mutex.lock()
	if _error == "" and _waiting_s > MOST_WAITING_S:
		_error = TOO_SLOW
	var is_taken := _error == ""
	if is_taken:
		_waiting.append([frames, rate])
		_waiting_s += length
	_mutex.unlock()
	if is_taken:
		seconds += length
		_semaphore.post()


## Why the recording cannot go on. What was written before is a good file.
func error() -> String:
	_mutex.lock()
	var result := _error
	_mutex.unlock()
	return result


## Finishes the file. Returns its path, or an empty text when there was no sound; then there is no file.
func finish() -> String:
	if not _thread.is_started():
		return ""
	_mutex.lock()
	_is_ending = true
	_mutex.unlock()
	_semaphore.post()
	_thread.wait_to_finish()
	_write_sizes()
	_file.close()
	if _is_silent:
		DirAccess.remove_absolute(path)
		return ""
	return path


static func header(bytes: int) -> PackedByteArray:
	var data := PackedByteArray()
	data.append_array("RIFF".to_ascii_buffer())
	data.resize(HEADER)
	data.encode_u32(4, HEADER - 8 + bytes)
	var names := "WAVEfmt ".to_ascii_buffer()
	for i in names.size():
		data[8 + i] = names[i]
	data.encode_u32(16, 16)
	data.encode_u16(20, 1)  # PCM
	data.encode_u16(22, 2)
	data.encode_u32(24, RATE)
	data.encode_u32(28, RATE * FRAME)
	data.encode_u16(32, FRAME)
	data.encode_u16(34, 16)
	names = "data".to_ascii_buffer()
	for i in names.size():
		data[36 + i] = names[i]
	data.encode_u32(40, bytes)
	return data


func _run() -> void:
	var resampler := Resampler.new()
	var sized := 0
	while true:
		_semaphore.wait()
		_mutex.lock()
		var parts := _waiting
		_waiting = []
		_waiting_s = 0.0
		var is_ending := _is_ending
		var is_broken := _error != ""
		_mutex.unlock()
		for part: Array in parts:
			if not is_broken:
				is_broken = not _write(resampler.convert(part[0], part[1]))
		if _bytes - sized >= SIZES_EVERY and not is_broken:
			sized = _bytes
			_write_sizes()
			_file.flush()
		if is_ending:
			return


func _write(frames: PackedVector2Array) -> bool:
	var data := PackedByteArray()
	data.resize(frames.size() * FRAME)
	var at := 0
	for frame in frames:
		if frame != Vector2.ZERO:
			_is_silent = false
		data.encode_s16(at, int(clampf(frame.x, -1.0, 1.0) * 32767.0))
		data.encode_s16(at + 2, int(clampf(frame.y, -1.0, 1.0) * 32767.0))
		at += FRAME
	if _bytes + data.size() > MOST_BYTES:
		_fail(TOO_LONG)
		return false
	if not _file.store_buffer(data):
		_fail("Cannot write the file '%s': %s." % [path, error_string(_file.get_error())])
		return false
	_bytes += data.size()
	return true


func _write_sizes() -> void:
	_file.seek(0)
	_file.store_buffer(header(_bytes))
	_file.seek(HEADER + _bytes)


func _fail(text: String) -> void:
	_mutex.lock()
	if _error == "":
		_error = text
	_mutex.unlock()
