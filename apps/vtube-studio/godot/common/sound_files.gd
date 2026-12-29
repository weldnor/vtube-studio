class_name SoundFiles
extends RefCounted
## Sounds of the open project that are read once. `read` works in any thread, everything else only in
## the main one.

const PAST_END := 16  # frames, see `_add_beginning`
const NOT_READABLE := "is damaged and cannot be opened"

static var _streams: Dictionary = {}  # path -> [version, stream]


## Reads the file in the calling thread and keeps nothing. Null: it is damaged.
static func read(path: String) -> AudioStream:
	var stream: AudioStream = null
	match path.get_extension().to_lower():
		"wav":
			stream = AudioStreamWAV.load_from_file(path)
		"ogg":
			stream = AudioStreamOggVorbis.load_from_file(path)
		"mp3":
			stream = AudioStreamMP3.load_from_file(path)
	# A file that was cut off after its header has no sound.
	return stream if stream != null and stream.get_length() > 0.0 else null


static func keep(path: String, stream: AudioStream) -> void:
	_streams[path] = [AssetCache.version_of(path), stream]


## Whether the sound is ready in the state that is on the disk now.
static func is_fresh(path: String) -> bool:
	return _streams.has(path) and _streams[path][0] == AssetCache.version_of(path)


## The sound, or null. The file is read now only if it is new or has changed. Broken files are not kept:
## the user may repair them.
static func stream(path: String) -> AudioStream:
	if is_fresh(path):
		return _streams[path][1]
	forget(path)
	var found := read(path)
	if found != null:
		keep(path, found)
	return found


## A copy whose loop is its own, see `set_loop`.
static func copy(stream: AudioStream, is_loop: bool) -> AudioStream:
	var result: AudioStream = stream.duplicate()
	if is_loop and result is AudioStreamWAV:
		_add_beginning(result)
	set_loop(result, stream.get_length(), is_loop)
	return result


## `length` is that of the original, in seconds.
static func set_loop(stream: AudioStream, length: float, is_loop: bool) -> void:
	if stream is AudioStreamWAV:
		var wav: AudioStreamWAV = stream
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD if is_loop else AudioStreamWAV.LOOP_DISABLED
		wav.loop_begin = 0
		var end := roundi(length * wav.mix_rate)
		if roundi(wav.get_length() * wav.mix_rate) == end:
			end = maxi(end - PAST_END, 1)  # the loop was turned on while it plays, see `_add_beginning`
		wav.loop_end = end
	else:
		stream.set("loop", is_loop)


## The mixer reads a few frames past the end of a loop. Here they are its beginning, so nobody hears
## where it is.
static func _add_beginning(wav: AudioStreamWAV) -> void:
	if wav.format in [AudioStreamWAV.FORMAT_8_BITS, AudioStreamWAV.FORMAT_16_BITS]:
		var bytes := (2 if wav.format == AudioStreamWAV.FORMAT_16_BITS else 1) * (2 if wav.stereo else 1)
		wav.data = wav.data + wav.data.slice(0, PAST_END * bytes)


static func forget(path: String) -> void:
	_streams.erase(path)


static func clear() -> void:
	_streams.clear()


static func size() -> int:
	return _streams.size()
