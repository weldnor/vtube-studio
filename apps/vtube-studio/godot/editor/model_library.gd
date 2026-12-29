class_name ModelLibrary
extends RefCounted
## Built-in 3D models, characters and images. Hats have a folder of their own: a new one goes to the head.

const HATS := Assets.BUILTIN + "hats/"
const FOLDERS: Array[String] = ["hats", "models"]
const AVATARS := "avatars"
const POSES := "poses"
const IMAGE_FOLDERS: Array[String] = ["particles", "backgrounds", "avatar"]


## Paths as they are in a project.
static func built_in() -> PackedStringArray:
	return _list(FOLDERS, Assets.MODEL_EXTENSIONS)


## Godot does not import characters, so they are plain files.
static func built_in_avatars() -> PackedStringArray:
	return _list_plain(AVATARS, Assets.AVATAR_EXTENSIONS)


static func built_in_poses() -> PackedStringArray:
	return _list_plain(POSES, Assets.POSE_EXTENSIONS)


static func built_in_images() -> PackedStringArray:
	return _list(IMAGE_FOLDERS, Assets.IMAGE_EXTENSIONS)


## "Santa Hat" for a built-in file, the file name for others.
static func title(path: String) -> String:
	var is_built_in := (
		path in built_in() or path in built_in_images() or path in built_in_avatars()
		or path in built_in_poses()
	)
	return path.get_file().get_basename().capitalize() if is_built_in else path.get_file()


## Short names of project files: the name of the file, or its path below "assets" when the name is
## there twice.
static func titles(paths: PackedStringArray) -> Array:
	var names := Array(paths).map(func(path: String) -> String: return path.get_file())
	var result: Array = []
	for i in paths.size():
		var is_unique := names.count(names[i]) == 1
		result.append(names[i] if is_unique else paths[i].trim_prefix(ProjectFiles.ASSETS + "/"))
	return result


static func _list_plain(folder: String, extensions: Array[String]) -> PackedStringArray:
	var result: PackedStringArray = []
	for file in DirAccess.get_files_at(Assets.BUILTIN_DIR + folder):
		if file.get_extension() in extensions:
			result.append(Assets.BUILTIN + folder.path_join(file))
	return result


static func _list(folders: Array[String], extensions: Array[String]) -> PackedStringArray:
	var result: PackedStringArray = []
	for folder in folders:
		for file in ResourceLoader.list_directory(Assets.BUILTIN_DIR + folder):
			if file.get_extension() in extensions:
				result.append(Assets.BUILTIN + folder.path_join(file))
	return result
