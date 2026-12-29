class_name Assets
extends RefCounted
## Files that a project refers to: relative to the project file, or built into the application.

## Built-in assets have names of their own, so that projects do not know the folders of Godot.
const BUILTIN := "builtin:"
const BUILTIN_DIR := "res://assets/"
const MODEL_EXTENSIONS: Array[String] = ["glb", "gltf"]
const AVATAR_EXTENSIONS: Array[String] = ["vrm"]
## Poses and animations of characters, see `AvatarMotion`.
const POSE_EXTENSIONS: Array[String] = ["vrma"]
const IMAGE_EXTENSIONS: Array[String] = ["png", "jpg", "jpeg", "webp"]
const LUT_EXTENSIONS: Array[String] = ["cube"]
const SCRIPT_EXTENSIONS: Array[String] = ["lua"]
const SOUND_EXTENSIONS: Array[String] = ["wav", "ogg", "mp3"]
## Kinds of parameters that hold a path to a file, see `ParamSpec`.
const FILE_KINDS: Array[String] = ["model", "avatar", "image", "lut", "script", "sound", "pose"]


## Extensions of the files for a kind of `FILE_KINDS`, or for "picture", an image of a node.
static func extensions_of(kind: String) -> Array[String]:
	match kind:
		"model":
			return MODEL_EXTENSIONS
		"avatar":
			return AVATAR_EXTENSIONS
		"image", "picture":
			return IMAGE_EXTENSIONS
		"lut":
			return LUT_EXTENSIONS
		"script":
			return SCRIPT_EXTENSIONS
		"sound":
			return SOUND_EXTENSIONS
		"pose":
			return POSE_EXTENSIONS
	return []


## The kind of a file by its name, or an empty string.
static func kind_of(file: String) -> String:
	for kind in FILE_KINDS:
		if file.get_extension().to_lower() in extensions_of(kind):
			return kind
	return ""


static func is_supported(file: String) -> bool:
	return kind_of(file) != ""


## Turns a path from a project into one that can be opened.
static func resolve(path: String, base_dir: String) -> String:
	if path.begins_with(BUILTIN):
		return BUILTIN_DIR + path.trim_prefix(BUILTIN)
	return path if path.is_absolute_path() else base_dir.path_join(path).simplify_path()


static func exists(path: String) -> bool:
	return FileAccess.file_exists(path) or ResourceLoader.exists(path)


## Built-in models are imported by Godot, files of the user are read once, see `AssetCache`.
static func load_model(path: String) -> Node3D:
	if path.begins_with(BUILTIN_DIR):
		var scene := load(path) as PackedScene
		return scene.instantiate() as Node3D if scene != null else null
	return AssetCache.model(path)


## Reads a model file of the user, it carries no scripts. Works in any thread.
static func read_model(path: String) -> Node3D:
	var document := GLTFDocument.new()
	var state := GLTFState.new()
	if document.append_from_file(path, state) != OK:
		return null
	return document.generate_scene(state) as Node3D


static func clips_of(player: AnimationPlayer) -> PackedStringArray:
	var names := player.get_animation_list() if player != null else PackedStringArray()
	return PackedStringArray(Array(names).filter(func(name: String) -> bool: return name != "RESET"))


## Names of the animations of a model file. Loads the whole model.
static func clips(path: String) -> PackedStringArray:
	if not path.begins_with(BUILTIN_DIR):
		return AssetCache.clips(path)
	var model := load_model(path)
	if model == null:
		return []
	var players := model.find_children("*", "AnimationPlayer", true, false)
	var result := clips_of(players[0] as AnimationPlayer if not players.is_empty() else null)
	model.free()
	return result


static func load_image(path: String) -> Texture2D:
	var image := _read_image(path)
	return _with_mipmaps(image) if image != null else null


## Colors are multiplied by alpha before scaling, so that nothing hidden shows at soft edges.
static func load_premultiplied(path: String) -> Texture2D:
	var image := _read_image(path)
	if image == null:
		return null
	image.convert(Image.FORMAT_RGBA8)
	image.premultiply_alpha()
	return _with_mipmaps(image)


static func _read_image(path: String) -> Image:
	if path.begins_with(BUILTIN_DIR):
		var texture := load(path) as Texture2D
		return texture.get_image() if texture != null else null
	var image := Image.load_from_file(path)
	return null if image == null or image.is_empty() else image


static func _with_mipmaps(image: Image) -> Texture2D:
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)
