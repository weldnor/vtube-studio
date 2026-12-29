class_name ProjectLibrary
extends RefCounted
## Templates for new projects and the list of recent ones.

const TEMPLATE_DIR := "res://templates"
## In the order of the start screen.
const TEMPLATES: Array[String] = [
	"background-blur", "virtual-background", "avatar-2d", "avatar-3d", "new-year", "camera-only"
]
const EXTENSION := "vtube"
const MAX_RECENT := 10


static func template_title(template: String) -> String:
	return ProjectLoader.new().parse(_template_text(template)).get("name", template)


static func template_picture(template: String) -> Texture2D:
	return load(TEMPLATE_DIR.path_join(template + ".png"))


## What a project does, for the list of recent ones: {"text", "picture"}, where the picture is of
## the template with the same effects, or null when the file cannot be read.
static func summary(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {"text": "File not found", "picture": null}
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not data is Dictionary or not data.get("nodes") is Array:
		return {"text": "Cannot read the file", "picture": null}
	var types: Array = []
	var effects: PackedStringArray = []
	for node: Variant in data["nodes"]:
		if not node is Dictionary or node.get("muted") is bool and node["muted"]:
			continue
		var type := str(node.get("type", ""))
		if type in types:
			continue
		types.append(type)
		if NodeRegistry.pass_port(type) == "video" and not NodeRegistry.has_view(type):
			effects.append(NodeRegistry.title(type))
	var template := "camera-only"
	if "SceneRender" in types and _has_things(data.get("scenes")):
		template = "new-year"
	elif "Blend" in types and "ImageSource" in types:
		template = "virtual-background"
	elif "BackgroundBlur" in types:
		template = "background-blur"
	return {
		"text": ", ".join(effects) if not effects.is_empty() else "Camera only",
		"picture": template_picture(template),
	}


## Whether a scene has something besides the video, the person and their head.
static func _has_things(scenes: Variant) -> bool:
	if scenes is Array:
		for scene: Variant in scenes:
			var objects: Variant = scene.get("objects") if scene is Dictionary else null
			for object: Variant in objects if objects is Array else []:
				if object is Dictionary and object.get("type") not in ["camera", "webcam", "head", "hand"]:
					return true
	return false


## Every project has a folder of its own, for its files and scripts.
static func project_path(folder: String, name: String) -> String:
	name = name.strip_edges()
	return folder.path_join(name).path_join("%s.%s" % [name, EXTENSION])


## Why a project cannot have this name and folder, or an empty string.
static func check_new(folder: String, name: String) -> String:
	if name.strip_edges() == "":
		return "Enter a name."
	if not name.strip_edges().is_valid_filename():
		return "The name must not contain any of these characters: : / \\ ? * \" | % < >"
	if not DirAccess.dir_exists_absolute(folder):
		return "The folder does not exist."
	var own := project_path(folder, name).get_base_dir()
	if FileAccess.file_exists(own):
		return "There is a file with this name already: %s" % own
	return ""


## Whether the folder has anything in it, also hidden files.
static func has_files(folder: String) -> bool:
	var dir := DirAccess.open(folder)
	if dir == null:
		return false
	dir.include_hidden = true
	return not dir.get_files().is_empty() or not dir.get_directories().is_empty()


## Writes a copy of the template, also over an existing file: ask the user before. Makes the folder of
## the project; after an error a folder that was made here is removed.
## Returns an error text, or an empty string.
static func create(path: String, template: String) -> String:
	var data := ProjectLoader.new().parse(_template_text(template))
	data["name"] = path.get_file().get_basename()
	var folder := path.get_base_dir()
	var is_new := not DirAccess.dir_exists_absolute(folder)
	if is_new:
		var made := DirAccess.make_dir_recursive_absolute(folder)
		if made != OK:
			return "cannot make the folder '%s': %s" % [folder, error_string(made)]
	var error := ProjectStore.write(path, ProjectStore.to_text(data))
	if error == "":
		ProjectStore.clear_recovery(path)  # it belongs to the replaced project
	elif is_new:
		DirAccess.remove_absolute(folder)  # only an empty one can be removed
	return error


static func _template_text(template: String) -> String:
	return FileAccess.get_file_as_string(TEMPLATE_DIR.path_join("%s.%s" % [template, EXTENSION]))


## The newest first; missing files are listed too.
static func recent(list_file: String) -> PackedStringArray:
	if not FileAccess.file_exists(list_file):
		return []
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(list_file))
	if not data is Array:
		return []
	return PackedStringArray(data.filter(func(item: Variant) -> bool: return item is String))


static func add_recent(list_file: String, path: String) -> void:
	var list := Array(recent(list_file))
	list.erase(path)
	list.push_front(path)
	ProjectStore.write(list_file, JSON.stringify(list.slice(0, MAX_RECENT)))


static func remove_recent(list_file: String, path: String) -> void:
	var list := Array(recent(list_file))
	list.erase(path)
	ProjectStore.write(list_file, JSON.stringify(list))
