class_name SceneEdit
extends RefCounted
## What is open in the scene editor: one scene of the model and the selected object. All parts of
## the editor share it and change the project only through it.

## Another scene or object is open.
signal changed
## Before a change by the user: it may be a part of a drag.
signal edit_started
## A command was refused.
signal refused(reason: String)

const NEW_MODEL := {"position": [60.0, -80.0, -100.0]}
const NEW_LIGHT := {"position": [-60.0, 60.0, 60.0]}
## Mostly behind the person, some of them in front.
const NEW_PARTICLES := {"position": [0.0, 0.0, -45.0]}
const NEW_TEXT := {"position": [0.0, -38.0]}

## Kinds of files that become objects.
const OBJECT_FILES: Array[String] = ["model", "avatar", "image", "sound"]
const SCRIPTS_FOLDER := "scripts"
const NEW_SCRIPT := """-- self is %s.
local time = 0

-- Once, when the scene goes on air.
function start()
end

-- Before every frame. dt is the time since the previous one, in seconds.
function update(dt)
  time = time + dt
end
"""

var model: ProjectModel
## Empty when the project has no scenes.
var scene := ""
## The id of an object; empty when the scene itself is open.
var selected := ""
## Returns where the heads and hands are now, see `SceneMath.global`.
var get_tracked := func() -> Dictionary: return {}


func _init(new_model: ProjectModel) -> void:
	model = new_model


func open(id: String) -> void:
	scene = id
	selected = ""
	changed.emit()


func select(id: String) -> void:
	if id != selected:
		selected = id
		changed.emit()


## After a change of the project: what is open may be gone.
func refresh() -> void:
	var ids := model.scenes.ids()
	if scene not in ids:
		open(ids[0] if not ids.is_empty() else "")
	elif selected != "" and object().is_empty():
		select("")


## The selected object as it is in the file, or an empty dictionary. Do not change it.
func object() -> Dictionary:
	return model.scenes.object(scene, selected)


## Where the selected object is saved, without what links and scripts do with it.
func place_values() -> Dictionary:
	var result := {}
	for field: String in ["position", "rotation", "scale"]:
		result[field] = model.scenes.object_value(scene, selected, field)
	return result


func type() -> String:
	return str(object().get("type", ""))


func add_scene() -> void:
	edit_started.emit()
	open(model.scenes.add_scene())


func duplicate_scene() -> void:
	edit_started.emit()
	open(model.scenes.duplicate_scene(scene))


func remove_scene() -> void:
	edit_started.emit()
	_report(model.scenes.remove_scene(scene))


func set_scene_value(field: String, value: Variant) -> void:
	edit_started.emit()
	_report(model.scenes.set_value(scene, field, value))


func set_values(values: Dictionary) -> void:
	edit_started.emit()
	_report(model.scenes.set_object_values(scene, selected, values))


## The name of the selected object, or of the scene.
func owner_title() -> String:
	if scene == "":
		return "The project"
	return model.scenes.title(scene) if selected == "" else model.scenes.object_title(scene, selected)


## The script as it is in the file, or an empty text.
func script_value() -> String:
	return _script_of(scene, selected) if scene != "" else ""


## The path of the script that can be opened, or an empty text.
func script_path() -> String:
	return _resolve(script_value())


## How many scenes and objects have the same script.
func script_users() -> int:
	return _users_of(script_path()).size() if script_path() != "" else 0


## Where the dialog for a script begins.
func script_folder() -> String:
	var base := model.path.get_base_dir()
	var folder := base.path_join(SCRIPTS_FOLDER)
	return folder if DirAccess.dir_exists_absolute(folder) else base


## Scripts in the project folder, as they are written in the project.
func script_files() -> PackedStringArray:
	var base := model.path.get_base_dir()
	var result: PackedStringArray = []
	if not DirAccess.dir_exists_absolute(base):
		return result
	for file in DirAccess.get_files_at(base):
		if file.get_extension().to_lower() == "lua":
			result.append(file)
	if DirAccess.dir_exists_absolute(base.path_join(SCRIPTS_FOLDER)):
		result.append_array(_scripts_in(base, SCRIPTS_FOLDER))
	return result


## Gives the script to the selected object or scene. A file from elsewhere is copied into the project.
## An empty text takes the script away, the file stays.
func assign_script(file: String) -> void:
	var to_scene := scene
	var to_object := selected
	if file == "":
		edit_started.emit()
		_assign(to_scene, to_object, "")
		return
	model.files.bring(
		file, "script",
		func(path: String) -> void:
			edit_started.emit()
			_assign(to_scene, to_object, path)
	)


func _assign(to_scene: String, to_object: String, path: String) -> void:
	if not has(to_scene, to_object):
		return
	if to_object == "":
		_report(model.scenes.set_value(to_scene, "script", path))
	else:
		_report(model.scenes.set_object_values(to_scene, to_object, {"script": path}))


## Whether the scene, and the object unless it is empty, are still in the project.
func has(scene_id: String, object_id: String) -> bool:
	return scene_id in model.scenes.ids() and (
		object_id == "" or not model.scenes.object(scene_id, object_id).is_empty()
	)


## Makes a file with a free name for the selected object or scene. Returns whether it is there.
func create_script_file() -> bool:
	if scene == "":
		return false
	var folder := model.path.get_base_dir().path_join(SCRIPTS_FOLDER)
	DirAccess.make_dir_recursive_absolute(folder)
	var base := owner_title().to_snake_case().validate_filename().replace(" ", "_").strip_edges()
	if base.trim_prefix(".") == "":
		base = "script"
	var file := folder.path_join(base + ".lua")
	var number := 2
	while FileAccess.file_exists(file) or DirAccess.dir_exists_absolute(file):
		file = folder.path_join("%s_%d.lua" % [base, number])
		number += 1
	var what := "the scene" if selected == "" else "the object with the id \"%s\"" % selected
	var error := ProjectStore.write(file, NEW_SCRIPT % what)
	if error != "":
		refused.emit(error)
		return false
	assign_script(file)
	return true


## Selects something that has the script; the given owner if it still does. Returns false when nobody
## has it any more.
func select_script(path: String, wanted_scene: String, wanted_object: String) -> bool:
	if script_path() == path and (wanted_scene == "" or [scene, selected] == [wanted_scene, wanted_object]):
		return true
	var users := _users_of(path)
	if users.is_empty():
		return false
	var user: Array = users[0]
	if [wanted_scene, wanted_object] in users:
		user = [wanted_scene, wanted_object]
	if scene != user[0]:
		open(user[0])
	select(user[1])
	return true


## Why a new object of the type cannot be added, or an empty string.
func why_not_add(object_type: String) -> String:
	if scene == "":
		return "Create a scene first."
	if object_type == "head" and _head_owner() == "":
		return "Add a Webcam or an Avatar first."
	if object_type == "hand" and _head_owner() == "":
		return "Add a Webcam or an Avatar first."
	return ""


## Adds an object in a sensible place and selects it. A model, a character and an image need a `file`, a sound may have one:
## one from elsewhere is copied into the project first, which takes some time. `place` may have the "parent"
## and the "position" in it.
func add(object_type: String, file: String = "", place: Dictionary = {}) -> void:
	if why_not_add(object_type) != "":
		return
	if file == "":
		edit_started.emit()
		_show_added(scene, _place(scene, object_type, "", place))
		return
	var to_scene := scene
	model.files.bring(
		file, object_type,
		func(path: String) -> void:
			edit_started.emit()
			_show_added(to_scene, _place(to_scene, object_type, path, place))
	)


## Adds an object for a file of any supported format.
func add_file(file: String, place: Dictionary = {}) -> void:
	var kind := Assets.kind_of(file)
	if kind in OBJECT_FILES:
		add(kind, file, place)
	else:
		refused.emit("Cannot add '%s' to a scene." % file.get_file())


## Whether the file can become an object inside of `parent`, or the script of it. An empty parent is the
## scene.
func can_take(parent: String, file: String) -> bool:
	var parent_type := str(model.scenes.object(scene, parent).get("type", ""))
	var kind := Assets.kind_of(file)
	if scene == "" or parent != "" and not SceneRegistry.TYPES.has(parent_type):
		return false
	if kind == "script":
		return parent == "" or SceneRegistry.fields(parent_type).has("script")
	return kind in OBJECT_FILES and SceneRegistry.check_parent(kind, parent_type) == ""


## Puts the file into `parent`, see `can_take`.
func give(parent: String, file: String) -> void:
	if Assets.kind_of(file) == "script":
		select(parent)
		assign_script(file)
	else:
		add_file(file, {"parent": parent} if parent != "" else {})


## Where a new model or character stands without a place of its own, in centimetres.
func usual_position(file: String) -> Vector3:
	if Assets.kind_of(file) == "avatar":
		var height := AvatarLoader.head_height(model.files.resolve(file))
		return Vector3(0.0, -height * 100.0, 0.0)
	return SceneMath.to_vector(NEW_MODEL["position"])


## Brings the files into the project and adds all of them in one step. A script goes to what is selected
## now. Then calls `done` with an `Array[ProjectFiles.Item]`: those without a path did not come.
func add_files(files: PackedStringArray, done: Callable) -> void:
	var to_scene := scene
	var to_object := selected
	var items: Array[ProjectFiles.Item] = []
	for file in files:
		items.append(ProjectFiles.Item.new(file, Assets.kind_of(file)))
	model.files.bring_all(
		items,
		func(ready: Array[ProjectFiles.Item]) -> void:
			var added := ""
			edit_started.emit()
			model.begin_gesture()
			for item in ready:
				if item.path == "":
					continue
				if item.kind == "script":
					_assign(to_scene, to_object, item.path)
				else:
					var id := _place(to_scene, item.kind, item.path)
					added = id if id != "" else added
			model.end_gesture()
			_show_added(to_scene, added)
			done.call(ready)
	)


## Another scene may be open by now.
func _show_added(to_scene: String, id: String) -> void:
	if id != "" and scene == to_scene:
		select(id)


## `path` is as in the project. Returns the id of the new object, or an empty string.
func _place(to_scene: String, object_type: String, path: String, place: Dictionary = {}) -> String:
	if not has(to_scene, ""):
		return ""
	var values := {}
	var wanted := ""
	match object_type:
		"model":
			values = _new_model(to_scene, path)
		"light":
			values = NEW_LIGHT.duplicate()
		"camera":
			# The same view as now, ready to be moved.
			var shown := model.scenes.object(to_scene, str(model.scenes.value(to_scene, "camera")))
			for field: String in ["position", "rotation", "fov"]:
				if shown.has(field):
					values[field] = shown[field]
		"avatar":
			# The feet are at its place, and the face must be where the camera looks.
			var height := AvatarLoader.head_height(model.files.resolve(path))
			values = {"avatar": path, "position": [0.0, -snappedf(height * 100.0, 0.1), 0.0]}
		"head", "hand":
			values = {"parent": _head_owner()}
		"image":
			values = {"image": path}
		"sound":
			values = {"file": path} if path != "" else {}
			place = place.duplicate()
			place.erase("position")  # it has none
		"particles":
			values = NEW_PARTICLES.duplicate()
		"text":
			values = NEW_TEXT.duplicate()
	if path != "":
		values["name"] = ModelLibrary.title(path).get_basename()
		wanted = str(values["name"]).to_snake_case().validate_node_name().replace(" ", "_")
	if place.has("parent") and object_type == "model":
		values.erase("position")  # it was for the scene
	elif place.has("position"):
		values.erase("parent")
	values.merge(place, true)
	return model.scenes.add_object(to_scene, object_type, values, wanted)


func duplicate_selected() -> void:
	if selected != "":
		edit_started.emit()
		select(model.scenes.duplicate_object(scene, selected))


func remove_selected() -> void:
	if selected != "":
		edit_started.emit()
		_report(model.scenes.remove_object(scene, selected))


func move(id: String, parent: String, before: String) -> void:
	edit_started.emit()
	_report(model.scenes.move_object(scene, id, parent, before, get_tracked.call()))


## Moves the selected camera to where the first webcam fills the frame.
func fit_to_webcam() -> void:
	var webcam := _webcam()
	if webcam == "":
		refused.emit("Add a Webcam first.")
		return
	var objects := {}
	for item: Dictionary in model.checked_scenes[scene]["objects"]:
		objects[item["id"]] = item
	var plane := SceneMath.global(objects, webcam)
	var distance := SceneRegistry.fit_distance(
		objects[webcam]["height"] * plane.basis.get_scale().y, objects[selected]["fov"]
	)
	var facing := plane.basis.orthonormalized()
	var place := Transform3D(facing, plane.origin + facing.z * distance)
	var parent: String = objects[selected]["parent"]
	var local := SceneMath.global(objects, parent, get_tracked.call()).affine_inverse() * place
	var values := SceneMath.to_fields(local, false)
	values.erase("scale")
	set_values(values)


func _script_of(scene_id: String, object_id: String) -> String:
	var value: Variant = (
		model.scenes.value(scene_id, "script") if object_id == ""
		else model.scenes.object(scene_id, object_id).get("script", "")
	)
	return value if value is String else ""


func _resolve(value: String) -> String:
	return Assets.resolve(value, model.path.get_base_dir()) if value != "" else ""


## [[scene, object], ...], a scene itself has an empty object.
func _users_of(path: String) -> Array:
	var result: Array = []
	for id in model.scenes.ids():
		var objects := [""]
		for item: Dictionary in model.scenes.objects(id):
			objects.append(item["id"])
		for object_id: String in objects:
			if _resolve(_script_of(id, object_id)) == path:
				result.append([id, object_id])
	return result


static func _scripts_in(base: String, folder: String, depth := 0) -> PackedStringArray:
	var result: PackedStringArray = []
	for file in DirAccess.get_files_at(base.path_join(folder)):
		if file.get_extension().to_lower() == "lua":
			result.append(folder.path_join(file))
	if depth < 3:
		for child in DirAccess.get_directories_at(base.path_join(folder)):
			result.append_array(_scripts_in(base, folder.path_join(child), depth + 1))
	return result


func _report(error: String) -> void:
	if error != "":
		refused.emit(error)


## Who gets a new head: what is selected, or the first one that can have it.
func _head_owner() -> String:
	if type() in ["webcam", "avatar"]:
		return selected
	for item: Dictionary in model.scenes.objects(scene):
		if item.get("type") in ["webcam", "avatar"]:
			return item["id"]
	return ""


func _webcam() -> String:
	if type() == "webcam":
		return selected
	for item: Dictionary in model.scenes.objects(scene):
		if item.get("type") == "webcam":
			return item["id"]
	return ""


## A hat goes to the head, everything else stands behind the person. The first animation plays.
func _new_model(to_scene: String, path: String) -> Dictionary:
	var values := NEW_MODEL.duplicate()
	if path.begins_with(ModelLibrary.HATS):
		for item: Dictionary in model.scenes.objects(to_scene):
			if item.get("type") == "head":
				values = {"parent": item["id"]}
				break
	values["model"] = path
	var clips := Assets.clips(model.files.resolve(path))
	if not clips.is_empty():
		values["animation"] = clips[0]
	return values
