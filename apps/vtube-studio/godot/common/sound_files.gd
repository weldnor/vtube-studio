class_name SoundFiles
extends RefCounted
## Sounds of the open project that are read once. `read` works in any thread, everything else only in
## the main one.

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


static func forget(path: String) -> void:
	_streams.erase(path)


static func clear() -> void:
	_streams.clear()


static func size() -> int:
	return _streams.size()
