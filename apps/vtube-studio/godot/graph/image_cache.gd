class_name ImageCache
extends RefCounted
## Loaded pictures of a project: a new graph must not read big photos from the disk again.

var _textures: Dictionary = {}  # path -> Texture2D
var _times: Dictionary = {}  # path -> when the loaded file was changed


## Colors are multiplied by alpha, as everywhere in `video`. Returns null for a broken file.
func load_image(path: String) -> Texture2D:
	var time := FileAccess.get_modified_time(path)
	if not _textures.has(path) or _times[path] != time:
		var texture := _read(path)
		if texture == null:
			return null
		_textures[path] = texture
		_times[path] = time
	return _textures[path]


## The file was replaced: reads it again. The old picture stays when the new one is broken.
func forget(path: String) -> void:
	if not _textures.has(path):
		return
	var texture := _read(path)
	if texture != null:
		_textures[path] = texture
	_times[path] = FileAccess.get_modified_time(path)


static func _read(path: String) -> Texture2D:
	if path.begins_with(Assets.BUILTIN_DIR):
		return Assets.load_premultiplied(path)
	return AssetCache.picture(path)


## Forgets the pictures that the project does not have any more.
func keep(paths: Array) -> void:
	for path: String in _textures.keys():
		if path not in paths:
			_textures.erase(path)
			_times.erase(path)
