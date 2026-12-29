class_name AssetCache
extends RefCounted
## Files of the open project that are read once: every place that shows a file gets a cheap copy with
## the same meshes and textures. `read` works in any thread, everything else only in the main one.

## How a file is read: a model, a picture of a scene, a picture of a node, a color table.
const MODEL := "model"
const IMAGE := "image"
const PICTURE := "picture"
const LUT := "lut"
const NOT_READABLE := "is damaged and cannot be opened"


## A file that has been read.
class Sample:
	extends RefCounted
	## Why the file cannot be used, without its path.
	var error := ""
	var node: Node3D
	var clips: PackedStringArray = []
	var texture: Texture2D
	var table: CubeLut
	## Size and time of the file.
	var version: Array = []

	func _notification(what: int) -> void:
		if what == NOTIFICATION_PREDELETE and node != null:
			node.free()


static var _samples: Dictionary = {}  # [path, how it is read] -> Sample


## Reads the file in the calling thread and keeps nothing.
static func read(path: String, how: String) -> Sample:
	var sample := Sample.new()
	sample.version = version_of(path)
	match how:
		MODEL:
			sample.node = Assets.read_model(path)
			if sample.node != null:
				var players := sample.node.find_children("*", "AnimationPlayer", true, false)
				sample.clips = Assets.clips_of(players[0] if not players.is_empty() else null)
		IMAGE:
			sample.texture = Assets.load_image(path)
		PICTURE:
			sample.texture = Assets.load_premultiplied(path)
		LUT:
			sample.table = CubeLut.load_file(path)
			if sample.table.texture == null:
				sample.error = "is not a color table: " + sample.table.error
			return sample
	if sample.node == null and sample.texture == null:
		sample.error = NOT_READABLE
	return sample


static func keep(path: String, how: String, sample: Sample) -> void:
	_samples[[path, how]] = sample


## Whether the file is ready in the state that is on the disk now.
static func is_fresh(path: String, how: String) -> bool:
	return _samples.has([path, how]) and _samples[[path, how]].version == version_of(path)


## A copy of the model, or null. The file is read now if nobody has done it before.
static func model(path: String) -> Node3D:
	var sample := _get_or_read(path, MODEL)
	return sample.node.duplicate() as Node3D if sample.node != null else null


## Names of the animations of a model.
static func clips(path: String) -> PackedStringArray:
	return _get_or_read(path, MODEL).clips


## A picture of a scene, or null.
static func image(path: String) -> Texture2D:
	return _get_or_read(path, IMAGE).texture


## A picture of a node or null, only of the current file: nodes notice when it changes.
static func picture(path: String) -> Texture2D:
	if not is_fresh(path, PICTURE):
		_read_again(path, PICTURE)
	return _get_or_read(path, PICTURE).texture


static func table(path: String) -> CubeLut:
	if not is_fresh(path, LUT):
		_read_again(path, LUT)
	return _get_or_read(path, LUT).table


static func forget(path: String) -> void:
	for key: Array in _samples.keys():
		if key[0] == path:
			_samples.erase(key)


static func clear() -> void:
	_samples.clear()


static func size() -> int:
	return _samples.size()


static func version_of(path: String) -> Array:
	var file := FileAccess.open(path, FileAccess.READ)
	return [file.get_length(), FileAccess.get_modified_time(path)] if file != null else []


static func _read_again(path: String, how: String) -> void:
	_samples.erase([path, how])


## Broken files are not kept: the user may repair them.
static func _get_or_read(path: String, how: String) -> Sample:
	if _samples.has([path, how]):
		return _samples[[path, how]]
	var sample := read(path, how)
	if sample.error == "":
		keep(path, how, sample)
	return sample
