class_name SceneSounds
extends RefCounted
## The "sound" objects of the scenes that are on the air. It only knows what plays and since when, also
## while nobody hears it: `AudioGraphRunner.play_scenes` makes the sound. Times are in seconds.

const TYPE := "sound"
const SIGNAL := "finished"


## One start of an object.
class Voice:
	var scene := ""
	var object := ""
	var path := ""
	var stream: AudioStream  # a copy, the loop is its own
	var length := 0.0
	var place := 0.0
	## Part of the volume, for the fades.
	var gain := 1.0
	var volume_db := 0.0
	var is_loop := false
	var fade_out := 0.0
	## It fades out, and the object does not know it any more.
	var is_ending := false
	## The file has come to its end by itself.
	var is_over := false

	func loudness_db() -> float:
		return volume_db + linear_to_db(maxf(gain, 0.0001))


## [[scene, object], ...] that came to the end in the last `advance`.
var finished: Array = []

var _commands: Commands
var _sounds: Dictionary = {}  # scene id -> [[object id, autostart], ...]
var _voices: Dictionary = {}  # [scene, object] -> Voice
var _ending: Array[Voice] = []
var _on_air: PackedStringArray = []
var _read: Dictionary = {}  # paths that were read before they are needed
var _errors: PackedStringArray = []
var _is_asked := false


func _init(commands: Commands) -> void:
	_commands = commands


## Sounds that stay in the project go on.
func set_project(project: Project) -> void:
	var before := _sounds
	_sounds = {}
	var known := {}
	for scene: String in project.scenes:
		for object: Dictionary in project.scenes[scene]["objects"]:
			if object["type"] != TYPE:
				continue
			_sounds.get_or_add(scene, []).append([object["id"], object["autostart"]])
			known[[scene, object["id"]]] = true
			var path: String = object["file"]
			if path != "" and not _read.has(path):
				_read[path] = true
				SoundFiles.stream(path)  # reading it when the scene is shown would hold the picture
	for key: Array in _voices.keys():
		if not known.has(key):
			_end(key)
	for scene in _on_air:
		for item: Array in _sounds.get(scene, []):
			# Also a new object: the user has just added it or switched it on.
			if item[1] and item not in before.get(scene, []) and not _voices.has([scene, item[0]]):
				_begin([scene, item[0]])


## Another project is open, or none.
func clear() -> void:
	_sounds.clear()
	_read.clear()
	reset()


## Silence at once. All of them begin again with the next `follow`.
func reset() -> void:
	_voices.clear()
	_ending.clear()
	_on_air.clear()
	_errors.clear()
	finished.clear()
	_is_asked = false


## Starts the sounds of the scenes that have just come on the air, and ends those of the others.
func follow() -> void:
	var shown := _commands.shown_scenes()
	if shown == _on_air:
		return
	var before := _on_air
	_on_air = shown
	for key: Array in _voices.keys():
		if key[0] not in shown:
			_end(key)
	for scene in shown:
		if scene in before:
			continue
		for item: Array in _sounds.get(scene, []):
			if item[1]:
				_begin([scene, item[0]])


func advance(step: float) -> void:
	finished.clear()
	follow()
	for key: Array in _voices.keys():
		var voice: Voice = _voices[key]
		if _value(key, "file") != voice.path:
			_begin(key)
			continue
		_read_fields(voice)
		var fade_in: float = _value(key, "fade_in")
		voice.gain = minf(voice.gain + step / fade_in, 1.0) if fade_in > 0.0 else 1.0
		if _move(voice, step):
			_voices.erase(key)
			finished.append(key)
	for voice in _ending.duplicate():
		voice.gain -= step / voice.fade_out
		if voice.gain <= 0.0 or _move(voice, step):
			_ending.erase(voice)


## Also from the beginning when it plays already. Returns an error text, or an empty string.
func play(scene: String, object: String) -> String:
	if _commands.object_type(scene, object) != TYPE:
		return "there is no sound '%s' in scene '%s'" % [object, scene]
	follow()
	if scene not in _on_air:
		return "sound '%s' cannot play: scene '%s' is not on the air" % [object, scene]
	if _value([scene, object], "file") == "":
		return "sound '%s' has no file" % object
	var count := _errors.size()
	_begin([scene, object])
	if _errors.size() > count:
		var error := _errors[-1]
		_errors.resize(count)
		return error
	_is_asked = true
	return ""


func stop(scene: String, object: String) -> void:
	follow()  # a scene that has just been shown must not start it later
	_end([scene, object])


func is_playing(scene: String, object: String) -> bool:
	follow()
	return _voices.has([scene, object])


## Everything that has to be heard now.
func voices() -> Array[Voice]:
	var result := _ending.duplicate()
	result.append_array(_voices.values())
	return result


## Whether an event or a script has started a sound since the last call.
func take_asked() -> bool:
	var result := _is_asked
	_is_asked = false
	return result


## Files that could not start by themselves.
func take_errors() -> PackedStringArray:
	var result := _errors
	_errors = PackedStringArray()
	return result


func _begin(key: Array) -> void:
	_end(key)
	var path: String = _value(key, "file")
	if path == "":
		return
	var stream := SoundFiles.stream(path)
	if stream == null:
		_errors.append("sound '%s': file '%s' %s" % [key[1], path, SoundFiles.NOT_READABLE])
		return
	var voice := Voice.new()
	voice.scene = key[0]
	voice.object = key[1]
	voice.path = path
	voice.length = stream.get_length()
	voice.is_loop = _value(key, "loop")
	voice.stream = SoundFiles.copy(stream, voice.is_loop)
	_read_fields(voice)
	voice.gain = 0.0 if _value(key, "fade_in") > 0.0 else 1.0
	_voices[key] = voice


func _end(key: Array) -> void:
	var voice: Voice = _voices.get(key)
	if voice == null:
		return
	_voices.erase(key)
	if voice.fade_out > 0.0:
		voice.is_ending = true
		_ending.append(voice)


func _read_fields(voice: Voice) -> void:
	var key := [voice.scene, voice.object]
	voice.volume_db = _value(key, "volume")
	voice.fade_out = _value(key, "fade_out")
	var is_loop: bool = _value(key, "loop")
	if is_loop != voice.is_loop:
		voice.is_loop = is_loop
		SoundFiles.set_loop(voice.stream, voice.length, is_loop)


## Returns whether the file has come to its end.
static func _move(voice: Voice, step: float) -> bool:
	voice.place += step
	if voice.is_loop:
		voice.place = fmod(voice.place, voice.length)
	voice.is_over = voice.place >= voice.length
	return voice.is_over


## With the changes of scripts and events.
func _value(key: Array, field: String) -> Variant:
	return _commands.value(["object", key[0], key[1], field])
