class_name ProjectFiles
extends RefCounted
## Files in the folder of the project: lists them, and brings files from elsewhere into it. A file is
## compared, copied and read in another thread, so that the picture goes on. The project itself is
## changed by those who asked, after the file is ready.

## Another content is in the file now. The path can be opened.
signal file_replaced(path: String)
## An import has started or ended, see `status`.
signal busy_changed
## The files of one request are ready, after its `done`. `has_changed`: the project was changed by it.
signal finished(items: Array[Item], has_changed: bool)
## `bring` could not do its work.
signal failed(text: String)

enum Answer { CANCEL, KEEP_BOTH, REPLACE, USE_EXISTING }

const ASSETS := "assets"
const SCRIPTS := "scripts"
const MAX_DEPTH := 4
const MAX_FILES := 500
const BLOCK := 1 << 22
const TEMPORARY := ".tmp"
## A new model is drawn in a small hidden viewport first, a few of its parts in every frame:
## otherwise its first frame on the air takes longer.
const WARM_FRAMES := 30
const WARM_REST := 3

## For tests: a copy waits after its first part while it is set, as on a slow disk.
static var is_held := false


## One file to import. The caller fills in the first two fields.
class Item:
	extends RefCounted
	## Any path that can be opened, or one from the project.
	var file := ""
	## From `Assets.FILE_KINDS`, or "picture" for an image that a node shows.
	var kind := ""
	## The path for the project. Empty when the import failed or was cancelled.
	var path := ""
	var error := ""
	var is_copied := false
	## The file with this name was changed.
	var is_replaced := false

	func _init(new_file := "", new_kind := "") -> void:
		file = new_file
		kind = new_kind

	func title() -> String:
		return file.get_file()


## Another file with the same name is in the project.
class Conflict:
	extends RefCounted
	var name := ""
	var folder := ""  # "assets" or "scripts"
	## The name for `KEEP_BOTH`.
	var free_name := ""
	## Why the file cannot be replaced, or an empty string.
	var why_not_replace := ""
	var has_existing := true
	## {"size", "time"} of both.
	var existing := {}
	var new := {}


class Request:
	extends RefCounted
	var items: Array[Item] = []
	var done: Callable
	var index := 0


## The work of the other thread for one item.
class Job:
	extends RefCounted
	var is_cancelled := false
	var is_copying := false
	var copied := 0
	var total := 0
	var error := ""
	# What to do.
	var source := ""
	var kind := ""
	var target := ""  # where the file will be
	var is_inside := false
	var is_replacing := false
	var is_copied_file := false
	# What was found.
	var parts: PackedStringArray = []
	var old_parts: PackedStringArray = []
	var is_same := false
	var conflict: Conflict
	var samples := {}  # how it is read -> AssetCache.Sample
	var sound: AudioStream
	var about: Array = []  # of a character
	var character: Node3D
	var task := -1

	## A task can be waited for only once.
	func join() -> void:
		if task >= 0:
			WorkerThreadPool.wait_for_task_completion(task)
		task = -1

	func is_over() -> bool:
		return task < 0 or WorkerThreadPool.is_task_completed(task)

	func temporary() -> String:
		return ProjectFiles._home_of(target, parts) + TEMPORARY


## Shows the question about a `Conflict`. The second argument takes an `Answer`.
var ask := func(_conflict: Conflict, answer: Callable) -> void: answer.call(Answer.CANCEL)
## Opens a folder, or the folder of a file.
var show_in_system := func(path: String) -> void: OS.shell_show_in_file_manager(path, true)

static var _parts_cache: Dictionary = {}  # path -> [version, result of `parts_of`]

## Pictures of the files, also of the built-in ones.
var thumbnails := Thumbnails.new()

var _model: ProjectModel
var _queue: Array[Request] = []
var _job: Job
var _leaving: Array[Job] = []  # cancelled, but the thread has not noticed it yet
var _is_asking := false
var _question := 0  # an answer to an older one is not used
var _is_examined := false
var _warmer: SubViewport
var _warm_parts: Array[Node] = []
var _warm_rest := 0
var _is_polling := false


func _init(model: ProjectModel) -> void:
	_model = model


func folder() -> String:
	return _model.path.get_base_dir()


## Paths of the files in "assets" as they are written in a project. Parts of a .gltf are not listed.
## Without `extensions`, all files that the application can use.
func list(extensions: Array[String] = []) -> PackedStringArray:
	var wanted := extensions if not extensions.is_empty() else (
		Assets.MODEL_EXTENSIONS + Assets.AVATAR_EXTENSIONS + Assets.IMAGE_EXTENSIONS
		+ Assets.LUT_EXTENSIONS + Assets.SOUND_EXTENSIONS + Assets.POSE_EXTENSIONS
	)
	var found: PackedStringArray = []
	var base := folder().path_join(ASSETS)
	if _model.path == "" or not DirAccess.dir_exists_absolute(base):
		return found
	_scan(base, ASSETS, 1, found)
	var parts := {}
	for path in found:
		if path.get_extension().to_lower() == "gltf":
			var home := path.get_base_dir()
			for part: String in _known_parts(folder().path_join(path)):
				parts[home.path_join(part)] = true
	var result: PackedStringArray = []
	for path in found:
		if path.get_extension().to_lower() in wanted and not parts.has(path):
			result.append(path)
	return result


## Writes a pose that was made here. `path` is as in the project, and a file that is there is replaced.
## Returns an error text, or an empty string.
func write_pose(path: String, content: PackedByteArray) -> String:
	var file := resolve(path)
	DirAccess.make_dir_recursive_absolute(file.get_base_dir())
	var error := ProjectStore.write_bytes(file, content)
	if error == "":
		AvatarMotion.forget(file)
		file_replaced.emit(file)
	return error


## Paths of the scripts in "scripts", as they are written in a project.
func list_scripts() -> PackedStringArray:
	var found: PackedStringArray = []
	var base := folder().path_join(SCRIPTS)
	if _model.path != "" and DirAccess.dir_exists_absolute(base):
		_scan(base, SCRIPTS, 1, found)
	return PackedStringArray(
		Array(found).filter(func(path: String) -> bool: return Assets.kind_of(path) == "script")
	)


## The files that the model at this path consists of besides itself, as they are written in a project.
func parts(value: String) -> PackedStringArray:
	var result: PackedStringArray = []
	if value.get_extension().to_lower() == "gltf" and not value.begins_with(Assets.BUILTIN):
		for part in _known_parts(resolve(value)):
			result.append(value.get_base_dir().path_join(part))
	return result


## In bytes, a model with all its parts.
func size_of(value: String) -> int:
	var size := maxi(_size_of(resolve(value)), 0)
	for part in parts(value):
		size += maxi(_size_of(resolve(part)), 0)
	return size


## The code of all scripts of the project: path -> text. `edited` has the code that is not saved yet, by
## the full path.
func script_texts(usages: Array[AssetUsage], edited: Dictionary = {}) -> Dictionary:
	var paths := Array(list_scripts())
	for usage in usages:
		if usage.kind == "script" and normal(usage.path) not in paths:
			paths.append(normal(usage.path))
	var result := {}
	for path: String in paths:
		var full := resolve(path)
		if edited.has(full):
			result[path] = edited[full]
		elif FileAccess.file_exists(full):
			result[path] = FileAccess.get_file_as_string(full)
	return result


## Which of the files the scripts name, see `AssetUsage.in_scripts`. A part counts for its model.
func named_in_scripts(paths: PackedStringArray, texts: Dictionary) -> Dictionary:
	var names := {}
	for path in paths:
		var all := PackedStringArray([path.get_file()])
		for part in parts(path):
			all.append(part.get_file())
		names[path] = all
	return AssetUsage.in_scripts(names, texts)


## The same text for every path to one file: relative to the project if it is in its folder.
func normal(value: String) -> String:
	return _to_project(value)


## Whether a path from the project leads out of its folder.
func is_outside(value: String) -> bool:
	if value == "" or value.begins_with(Assets.BUILTIN):
		return false
	return _model.to_project_path(resolve(value)).is_absolute_path()


func resolve(value: String) -> String:
	return Assets.resolve(value, folder())


## Shows "assets", or the folder of the project when there is none.
func show_folder() -> void:
	var assets := folder().path_join(ASSETS)
	show_in_system.call(assets if DirAccess.dir_exists_absolute(assets) else folder())


func show_file(value: String) -> void:
	show_in_system.call(resolve(value))


## Prepares one file and gives its path in the project to `done`. Nothing is called when it fails or the
## user cancels it. A file that is ready already comes at once.
func bring(file: String, kind: String, done: Callable) -> void:
	var item := Item.new(file, kind)
	bring_all(
		[item] as Array[Item],
		func(items: Array[Item]) -> void:
			if items[0].error != "":
				failed.emit(items[0].error)
			elif (items[0].path != "" or file == "") and done.is_valid():
				done.call(items[0].path)
	)


## Prepares the files one after another, then gives them all to `done`. Those without a path have failed or
## were cancelled. `done` is not called when the project is closed before.
func bring_all(items: Array[Item], done: Callable) -> void:
	if items.all(_is_ready):
		for item in items:
			item.path = _to_project(item.file)
		_tell(items, done)
		return
	var request := Request.new()
	request.items = items
	request.done = done
	_queue.append(request)
	if not _is_polling:
		_is_polling = true
		(Engine.get_main_loop() as SceneTree).process_frame.connect(_poll)
	busy_changed.emit()


func is_busy() -> bool:
	return not _queue.is_empty()


func is_asking() -> bool:
	return _is_asking


## What is going on: {"title", "detail", "progress"}, where the progress is from 0 to 1, or -1.
## Empty while nothing happens or the user is asked.
func status() -> Dictionary:
	if _queue.is_empty() or _is_asking:
		return {}
	var item := _queue[0].items[_queue[0].index]
	if _job != null and _job.is_copying and _job.total > 0:
		var megabyte := 1048576.0
		return {
			"title": "Copying %s..." % item.title(),
			"detail": "%d of %d MB" % [ceili(_job.copied / megabyte), ceili(_job.total / megabyte)],
			"progress": float(_job.copied) / _job.total,
		}
	return {
		"title": "Opening %s..." % item.title(), "detail": "The outputs keep running", "progress": -1.0
	}


## Stops the import that is going on, with all its files. The files that it has copied already stay.
func cancel() -> void:
	if _queue.is_empty():
		return
	_drop_job()
	_queue.pop_front()
	busy_changed.emit()


## Forgets everything about the project that was open.
func close() -> void:
	var was_busy := is_busy()
	_forget()
	if was_busy:
		busy_changed.emit()


func _forget() -> void:
	_drop_job()
	_queue.clear()
	thumbnails.clear()
	AssetCache.clear()
	SoundFiles.clear()


## Waits for the other thread. The application or the model goes away.
func shut_down() -> void:
	_forget()  # nobody is there to be told
	thumbnails.shut_down()
	for job in _leaving:
		# The other thread may wait until this one has done its work for the renderer.
		while not job.is_over():
			RenderingServer.force_sync()
			OS.delay_msec(1)
		_bury(job)
	_leaving.clear()
	_stop_polling()


func _stop_polling() -> void:
	if _is_polling:
		_is_polling = false
		(Engine.get_main_loop() as SceneTree).process_frame.disconnect(_poll)


## Whether the file can be used at once: nothing to copy and nothing to read.
func _is_ready(item: Item) -> bool:
	if item.file == "" or item.file.begins_with(Assets.BUILTIN):
		return true
	var full := resolve(item.file)
	if _model.to_project_path(full).is_absolute_path() or not FileAccess.file_exists(full):
		return false
	if item.kind in ["script", "pose"]:
		return true
	if item.kind == "sound":
		return SoundFiles.is_fresh(full)
	var ways := _ways_to_read(item.kind)
	return not ways.is_empty() and ways.all(
		func(how: String) -> bool: return AssetCache.is_fresh(full, how)
	)


func _to_project(file: String) -> String:
	if file == "" or file.begins_with(Assets.BUILTIN):
		return file
	return _model.to_project_path(resolve(file))


## A character is read by `AvatarLoader`, a sound by `SoundFiles`, a script by the scripts.
static func _ways_to_read(kind: String) -> Array[String]:
	match kind:
		"model":
			return [AssetCache.MODEL]
		"image":
			return [AssetCache.IMAGE]
		"picture":
			return [AssetCache.PICTURE]
		"lut":
			return [AssetCache.LUT]
	return []


# The steps of one item: examine, maybe ask, copy and read, warm up, put into the place.


func _poll() -> void:
	for job: Job in _leaving.duplicate():
		if job.is_over():
			_leaving.erase(job)
			_bury(job)
	if not _leaving.is_empty():
		return  # its temporary files may have the same names
	if _queue.is_empty():
		_stop_polling()
		return
	if _is_asking:
		return
	if _warmer != null:
		_go_on_warming()
		return
	if _job == null:
		_start_item()
		return
	if not _job.is_over():
		return
	if _job.error != "":
		var error := _job.error
		_drop_job()
		_end_item(error)
	elif not _is_examined:
		_is_examined = true
		_decide()
	elif _model.is_gesture():
		return  # the change must not become a part of a drag
	elif _job.samples.has(AssetCache.MODEL) and _warm_rest == 0:
		_start_warming(_job.samples[AssetCache.MODEL])
	else:
		_finish()


func _start_item() -> void:
	var item := _queue[0].items[_queue[0].index]
	if item.file == "" or item.file.begins_with(Assets.BUILTIN):
		item.path = item.file
		_end_item("")
		return
	AvatarLoader.prepare()
	_job = Job.new()
	_job.source = resolve(item.file)
	_job.kind = item.kind
	_job.is_inside = not _model.to_project_path(_job.source).is_absolute_path()
	_is_examined = false
	_warm_rest = 0
	_job.task = WorkerThreadPool.add_task(_examine.bind(_job, folder()), false, "Look at a file")


func _decide() -> void:
	if _job.conflict == null:
		_start_work()
		return
	_is_asking = true
	_question += 1
	busy_changed.emit()
	ask.call(_job.conflict, _on_answered.bind(_question))


func _on_answered(answer: Answer, question: int) -> void:
	if not _is_asking or question != _question:
		return  # the project was closed meanwhile
	_is_asking = false
	busy_changed.emit()
	match answer:
		Answer.KEEP_BOTH:
			_job.target = _free_target(_job.target, _job.parts)
		Answer.REPLACE:
			_job.is_replacing = true
		Answer.USE_EXISTING:
			_job.is_same = true
		_:
			_drop_job()
			_end_item("")
			return
	_start_work()


func _start_work() -> void:
	_job.join()
	_job.is_copied_file = not _job.is_inside and not _job.is_same
	_job.task = WorkerThreadPool.add_task(_copy_and_read.bind(_job), false, "Import a file")


func _finish() -> void:
	_job.join()
	var job := _job
	var item := _queue[0].items[_queue[0].index]
	if job.is_copied_file:
		var error := _put_in_place(job)
		if error != "":
			_job = null
			_bury(job)
			_end_item("Cannot copy '%s': %s." % [item.title(), error])
			return
		item.is_copied = true
		item.is_replaced = job.is_replacing
	if job.is_replacing:
		AssetCache.forget(job.target)
		EventChecker.forget(job.target)
		SoundFiles.forget(job.target)
		AvatarMotion.forget(job.target)
		thumbnails.forget(job.target)
	for how: String in job.samples:
		if job.is_copied_file:
			job.samples[how].version = AssetCache.version_of(job.target)
		AssetCache.keep(job.target, how, job.samples[how])
	if job.sound != null:
		SoundFiles.keep(job.target, job.sound)
	if not job.about.is_empty():
		AvatarLoader.forget(job.target)
		AvatarLoader.remember(job.target, job.about)
	item.path = _model.to_project_path(job.target)
	_job = null
	_free_character(job)
	if job.is_replacing:
		var home := job.target.get_base_dir()
		for part in job.parts + job.old_parts:
			AssetCache.forget(home.path_join(part))
			file_replaced.emit(home.path_join(part))
		file_replaced.emit(job.target)
		_model.check_files()
	_end_item("")


func _end_item(error: String) -> void:
	var request := _queue[0]
	request.items[request.index].error = error
	request.index += 1
	if request.index < request.items.size():
		return
	_queue.pop_front()
	busy_changed.emit()
	_tell(request.items, request.done)


func _tell(items: Array[Item], done: Callable) -> void:
	var before := _model.history_version()
	if done.is_valid():
		done.call(items)
	finished.emit(items, _model.history_version() != before)


func _drop_job() -> void:
	_is_asking = false
	_question += 1
	_stop_warming()
	if _job != null:
		_job.is_cancelled = true
		_leaving.append(_job)
		_job = null


## The thread is done with the job.
func _bury(job: Job) -> void:
	job.join()
	_free_character(job)
	if job.is_copied_file:
		_remove(job.temporary())
		_remove_if_empty(_home_of(job.target, job.parts).get_base_dir())


static func _free_character(job: Job) -> void:
	if job.character != null:
		job.character.free()
		job.character = null


# Shaders of a new model.


func _start_warming(sample: AssetCache.Sample) -> void:
	_warmer = SubViewport.new()
	_warmer.size = Vector2i(64, 64)
	_warmer.own_world_3d = true
	_warmer.msaa_3d = Viewport.MSAA_4X  # as in the passes that show scenes
	_warmer.transparent_bg = true
	_warmer.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var camera := Camera3D.new()
	camera.far = 1000.0
	_warmer.add_child(camera)
	for light: Light3D in [DirectionalLight3D.new(), OmniLight3D.new()]:
		_warmer.add_child(light)
	var copy := sample.node.duplicate() as Node3D
	copy.position.z = -5.0
	_warmer.add_child(copy)
	_warm_parts = copy.find_children("*", "GeometryInstance3D", true, false)
	for part: GeometryInstance3D in _warm_parts:
		part.visible = false
		part.extra_cull_margin = 16384.0  # it is drawn wherever it is
	_warm_rest = WARM_REST
	(Engine.get_main_loop() as SceneTree).root.add_child(_warmer)


func _go_on_warming() -> void:
	if _warm_parts.is_empty():
		_warm_rest -= 1
		if _warm_rest <= 0:
			_stop_warming()
			_warm_rest = -1  # done for this item
		return
	var parts := _warmer.find_children("*", "GeometryInstance3D", true, false).size()
	for i in ceili(float(parts) / WARM_FRAMES):
		if not _warm_parts.is_empty():
			(_warm_parts.pop_back() as GeometryInstance3D).visible = true


func _stop_warming() -> void:
	_warm_parts.clear()
	if _warmer != null:
		_warmer.queue_free()
		_warmer = null


# In the other thread.


static func _examine(job: Job, base: String) -> void:
	var name := job.source.get_file()
	if not FileAccess.file_exists(job.source):
		job.error = "Cannot open '%s': there is no such file." % name
		return
	var extensions: Array[String] = Assets.extensions_of(job.kind)
	if job.source.get_extension().to_lower() not in extensions:
		job.error = "Cannot use '%s' here, only: .%s." % [name, ", .".join(extensions)]
		return
	if job.is_inside:
		job.target = job.source
		return
	if job.source.get_extension().to_lower() == "gltf":
		var found := parts_of(job.source)
		if found["error"] != "":
			job.error = "Cannot copy '%s': %s" % [name, found["error"]]
			return
		job.parts = found["parts"]
	var folder := base.path_join(SCRIPTS if job.kind == "script" else ASSETS)
	job.target = folder.path_join(name)
	if not job.parts.is_empty():
		job.target = folder.path_join(name.get_basename()).path_join(name)
	var home := _home_of(job.target, job.parts)
	if job.parts.is_empty():
		if not FileAccess.file_exists(home) and not DirAccess.dir_exists_absolute(home):
			return
	elif not FileAccess.file_exists(home) and _files_in(home).is_empty():
		return
	var conflict := Conflict.new()
	conflict.name = home.get_file()
	conflict.folder = folder.get_file()
	conflict.has_existing = FileAccess.file_exists(job.target)
	conflict.new = _describe(job.source, job.parts)
	if conflict.has_existing:
		job.old_parts = _known_parts_now(job.target) if not job.parts.is_empty() else PackedStringArray()
		conflict.existing = _describe(job.target, job.old_parts)
		if _are_same(job, job.source, job.parts, job.target, job.old_parts):
			job.is_same = true
			return
		if not job.parts.is_empty():
			var own := Array(job.old_parts) + [name]
			for file in _files_in(home):
				if file not in own:
					conflict.why_not_replace = (
						"“%s/%s” has other files, so it cannot be replaced." % [conflict.folder, conflict.name]
					)
	else:
		conflict.why_not_replace = (
			"“%s/%s” does not belong to this model, so it cannot be replaced." % [conflict.folder, conflict.name]
		)
	conflict.free_name = _home_of(_free_target(job.target, job.parts), job.parts).get_file()
	job.conflict = conflict


static func _copy_and_read(job: Job) -> void:
	var name := job.source.get_file()
	if job.is_copied_file:
		var error := _copy(job)
		if error != "":
			job.error = "Cannot copy '%s': %s." % [name, error]
			return
	job.is_copying = false
	if job.is_cancelled:
		return
	# The copy has another name for now, and its content is the same.
	var file := job.source if job.is_copied_file else job.target
	var ways := _ways_to_read(job.kind)
	if job.is_replacing and job.kind in ["image", "picture"]:
		ways = [AssetCache.IMAGE, AssetCache.PICTURE]  # both may be on the air
	for how in ways:
		if job.is_cancelled:
			return
		var sample := AssetCache.read(file, how)
		job.samples[how] = sample
		if sample.error != "":
			job.error = "Cannot open '%s': the file %s." % [name, sample.error]
			return
	if job.kind == "sound":
		job.sound = SoundFiles.read(file)
		if job.sound == null:
			job.error = "Cannot open '%s': the file %s." % [name, SoundFiles.NOT_READABLE]
	if job.kind == "pose":
		var error := AvatarMotion.read_error(file)
		if error != "":
			job.error = "Cannot open '%s': the file %s." % [name, error]
	if job.kind == "avatar":
		job.about = AvatarLoader.read_about(file)
		var error: String = job.about[1]["error"]
		if error == "" and job.is_replacing:
			job.character = AvatarLoader.load_file(file, true)
			error = AvatarLoader.DAMAGED if job.character == null else ""
		if error != "":
			job.error = "Cannot open '%s': the file %s." % [name, error]


## Copies the file and its parts next to the place where they will be.
static func _copy(job: Job) -> String:
	job.is_copying = true
	var temporary := job.temporary()
	var files := {job.source: temporary}
	if not job.parts.is_empty():
		_remove(temporary)  # left by a crash
		files = {job.source: temporary.path_join(job.source.get_file())}
		for part in job.parts:
			files[job.source.get_base_dir().path_join(part)] = temporary.path_join(part)
	for file: String in files:
		job.total += FileAccess.open(file, FileAccess.READ).get_length()
	for file: String in files:
		var error := DirAccess.make_dir_recursive_absolute(files[file].get_base_dir())
		if error != OK:
			return error_string(error)
		var text := _copy_file(job, file, files[file])
		if text != "" or job.is_cancelled:
			return text
	return ""


static func _copy_file(job: Job, from: String, to: String) -> String:
	var source := FileAccess.open(from, FileAccess.READ)
	if source == null:
		return error_string(FileAccess.get_open_error())
	var target := FileAccess.open(to, FileAccess.WRITE)
	if target == null:
		return error_string(FileAccess.get_open_error())
	var left := source.get_length()
	while left > 0 and not job.is_cancelled:
		var block := source.get_buffer(mini(left, BLOCK))
		if block.is_empty():
			return error_string(ERR_FILE_CANT_READ)
		target.store_buffer(block)
		if target.get_error() != OK:
			return error_string(target.get_error())
		left -= block.size()
		job.copied += block.size()
		while is_held and not job.is_cancelled:
			OS.delay_msec(1)
	target.flush()
	var error := target.get_error()
	return error_string(error) if error != OK else ""


static func _are_same(
	job: Job, a: String, a_parts: PackedStringArray, b: String, b_parts: PackedStringArray
) -> bool:
	var first := Array(a_parts)
	var second := Array(b_parts)
	first.sort()
	second.sort()
	if first != second:
		return false
	var pairs := [[a, b]]
	for part: String in first:
		pairs.append([a.get_base_dir().path_join(part), b.get_base_dir().path_join(part)])
	for pair: Array in pairs:
		if not FileAccess.file_exists(pair[1]) or _size_of(pair[0]) != _size_of(pair[1]):
			return false
	for pair: Array in pairs:
		if _hash_of(job, pair[0]) != _hash_of(job, pair[1]):
			return false
	return true


static func _hash_of(job: Job, path: String) -> PackedByteArray:
	var file := FileAccess.open(path, FileAccess.READ)
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	while file != null and file.get_position() < file.get_length() and not job.is_cancelled:
		context.update(file.get_buffer(BLOCK))
	return context.finish()


# Names and folders.


## The file, or the folder of a model with parts: what has a name of its own in the project.
static func _home_of(target: String, parts: PackedStringArray) -> String:
	return target if parts.is_empty() else target.get_base_dir()


## "gift.glb" -> "gift 2.glb", and "chair/chair.gltf" -> "chair 2/chair.gltf".
static func _free_target(target: String, parts: PackedStringArray) -> String:
	var home := _home_of(target, parts)
	var is_file := parts.is_empty()
	var name := home.get_file().get_basename() if is_file else home.get_file()
	var words := name.rsplit(" ", true, 1)
	if words.size() == 2 and words[1].is_valid_int():
		name = words[0]
	var number := 2
	while true:
		var free := home.get_base_dir().path_join("%s %d" % [name, number])
		if is_file:
			free += "." + home.get_extension()
		if not FileAccess.file_exists(free) and not DirAccess.dir_exists_absolute(free):
			return free if is_file else free.path_join(target.get_file())
		number += 1
	return ""


## Moves the finished copy to its place. The old content comes back when it does not work.
static func _put_in_place(job: Job) -> String:
	var home := _home_of(job.target, job.parts)
	var backup := home + ".old" + TEMPORARY
	var has_old := FileAccess.file_exists(home) or DirAccess.dir_exists_absolute(home)
	if has_old:
		_remove(backup)
		var error := DirAccess.rename_absolute(home, backup)
		if error != OK:
			return error_string(error)
	var error := DirAccess.rename_absolute(job.temporary(), home)
	if error != OK:
		if has_old:
			DirAccess.rename_absolute(backup, home)
		return error_string(error)
	if has_old:
		_remove(backup)
	return ""


static func _remove(path: String) -> void:
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)
	if not DirAccess.dir_exists_absolute(path):
		return
	for file in DirAccess.get_files_at(path):
		DirAccess.remove_absolute(path.path_join(file))
	for child in DirAccess.get_directories_at(path):
		_remove(path.path_join(child))
	DirAccess.remove_absolute(path)


static func _remove_if_empty(path: String) -> void:
	if not DirAccess.dir_exists_absolute(path):
		return
	if DirAccess.get_files_at(path).is_empty() and DirAccess.get_directories_at(path).is_empty():
		DirAccess.remove_absolute(path)


## All files below the folder, relative to it.
static func _files_in(path: String, prefix := "") -> PackedStringArray:
	var result: PackedStringArray = []
	if not DirAccess.dir_exists_absolute(path):
		return result
	for file in DirAccess.get_files_at(path):
		result.append(prefix + file)
	for child in DirAccess.get_directories_at(path):
		result.append_array(_files_in(path.path_join(child), prefix + child + "/"))
	return result


static func _scan(path: String, name: String, depth: int, found: PackedStringArray) -> void:
	var here := DirAccess.open(path)
	if here == null:
		return
	var files := here.get_files()
	files.sort()
	for file in files:
		if found.size() >= MAX_FILES:
			return
		if not file.begins_with(".") and Assets.is_supported(file) and not here.is_link(file):
			found.append(name.path_join(file))
	if depth >= MAX_DEPTH:
		return
	var children := here.get_directories()
	children.sort()
	for child in children:
		if child.begins_with(".") or child.ends_with(TEMPORARY) or here.is_link(child):
			continue
		_scan(path.path_join(child), name.path_join(child), depth + 1, found)


static func _size_of(path: String) -> int:
	var file := FileAccess.open(path, FileAccess.READ)
	return file.get_length() if file != null else -1


static func _describe(file: String, parts: PackedStringArray) -> Dictionary:
	var size := _size_of(file)
	for part in parts:
		size += maxi(_size_of(file.get_base_dir().path_join(part)), 0)
	return {"size": size, "time": FileAccess.get_modified_time(file)}


# Parts of a .gltf.


## The files that a .gltf needs besides itself, relative to its folder: {"parts", "error"}.
static func parts_of(path: String) -> Dictionary:
	var result := {"parts": PackedStringArray(), "error": ""}
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(path)) != OK or not json.data is Dictionary:
		result["error"] = "the file is damaged."
		return result
	for key: String in ["buffers", "images"]:
		var list: Variant = json.data.get(key)
		for entry: Variant in list if list is Array else []:
			var uri: Variant = entry.get("uri") if entry is Dictionary else null
			if not uri is String or uri == "" or uri.begins_with("data:"):
				continue
			var part: String = uri.uri_decode().replace("\\", "/")
			if ".." in part.split("/") or part.is_absolute_path() or ":" in part:
				result["error"] = (
					"it uses '%s', which is not in its folder. Save the model as .glb instead." % uri
				)
				return result
			part = part.simplify_path()
			if not FileAccess.file_exists(path.get_base_dir().path_join(part)):
				result["error"] = "it uses '%s', which was not found. Save the model as .glb instead." % uri
				return result
			if part not in result["parts"]:
				result["parts"].append(part)
	return result


## The same from memory while the file does not change. Only in the main thread.
static func _known_parts(path: String) -> PackedStringArray:
	var version := AssetCache.version_of(path)
	if not _parts_cache.has(path) or _parts_cache[path][0] != version:
		_parts_cache[path] = [version, _known_parts_now(path)]
	return _parts_cache[path][1]


## Those that are there.
static func _known_parts_now(path: String) -> PackedStringArray:
	return parts_of(path)["parts"]
