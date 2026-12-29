class_name ProjectExport
extends RefCounted
## An archive with everything that a project needs on another computer. The project itself is not
## changed: files from elsewhere get their new paths only in the copy that goes into the archive.

const BLOCK := 1 << 20
const TEMPORARY := ".tmp"
## Packing them again only takes time.
const PACKED: Array[String] = ["png", "jpg", "jpeg", "webp", "ogg", "mp3"]


## One file of the archive.
class Entry:
	extends RefCounted
	## Inside of the folder of the project.
	var path := ""
	## What is copied, or `text` when it is empty.
	var source := ""
	var text := ""
	var size := 0
	## The name of the folder that a file from elsewhere is in now.
	var from := ""
	## The model that this file is a part of.
	var model := ""


## Why the project cannot be exported.
class Problem:
	extends RefCounted
	## "Gift in Living room"
	var owner := ""
	var file := ""
	var reason := ""
	var usage: AssetUsage

	func _to_string() -> String:
		return "%s: %s%s" % [owner, file, " (%s)" % reason if reason != "" else ""]


## A path of this computer in the code of a script.
class Warning:
	extends RefCounted
	var script_name := ""
	var line := 0
	var path := ""


## The work of the other thread.
class Job:
	extends RefCounted
	var target := ""
	var folder := ""
	var entries: Array[Entry] = []
	var is_cancelled := false
	var written := 0
	var total := 0
	var error := ""
	var task := -1

	func is_over() -> bool:
		return task < 0 or WorkerThreadPool.is_task_completed(task)

	## A task can be waited for only once.
	func join() -> void:
		if task >= 0:
			WorkerThreadPool.wait_for_task_completion(task)
		task = -1


## The name of the project, of its folder in the archive and of the archive.
var name := ""
var entries: Array[Entry] = []
var problems: Array[Problem] = []
## Files of "assets" that nothing uses.
var left_out: PackedStringArray = []
var warnings: Array[Warning] = []
## Lines about models: who made them and what is allowed.
var rights: PackedStringArray = []
var has_models := false
## Files of the archive that a voice changer takes a voice from.
var samples: PackedStringArray = []

var _model: ProjectModel
var _files: ProjectFiles
var _paths: Dictionary = {}  # path in the archive, in small letters -> true
var _moved: Dictionary = {}  # full path of a file from elsewhere -> path in the archive


## Looks at the project as it is now. `edited` has the code that is not saved yet, by the full path.
func _init(model: ProjectModel, edited: Dictionary = {}) -> void:
	_model = model
	_files = model.files
	name = model.path.get_file().get_basename()
	var state := model.copy_state()
	var usages := AssetUsage.of(state)
	var texts := _files.script_texts(usages, edited)
	var project := Entry.new()
	project.path = model.path.get_file()
	entries.append(project)
	_paths[project.path.to_lower()] = true
	# Those of the project keep their names, so they come first.
	for usage in usages:
		if not _files.is_outside(usage.path):
			_add_used(usage, state, texts)
	for path: String in texts:
		if not path.is_absolute_path():
			_add_script(path, texts)
	var own := _files.list()
	var named := _files.named_in_scripts(own, texts)
	for path in own:
		if _paths.has(path.to_lower()):
			continue
		if named.has(path):
			_add_file(path, _files.resolve(path), "")
		else:
			left_out.append(path)
	for usage in usages:
		if _files.is_outside(usage.path):
			_add_used(usage, state, texts)
	_find_samples(state)
	project.text = ProjectStore.to_text(state)
	project.size = project.text.to_utf8_buffer().size()
	for path: String in texts:
		_look_for_paths(path, texts[path])


## Next to the folder of the project, not in it.
func folder_for_archive() -> String:
	return _model.path.get_base_dir().get_base_dir()


## In bytes, before packing.
func size() -> int:
	return entries.reduce(func(sum: int, entry: Entry) -> int: return sum + entry.size, 0)


## Starts to write the archive in another thread. An old one stays until the new one is complete.
func start(target: String) -> Job:
	var job := Job.new()
	job.target = target
	job.folder = name
	job.entries = entries
	job.total = size()
	job.task = WorkerThreadPool.add_task(_write.bind(job), false, "Export a project")
	return job


func _add_used(usage: AssetUsage, state: Dictionary, texts: Dictionary) -> void:
	var full := _files.resolve(usage.path)
	var path := _files.normal(usage.path)
	if usage.path.begins_with(Assets.BUILTIN):
		if not Assets.exists(full):
			_add_problem(usage, usage.path, "")
		return
	if usage.kind == "script" and texts.has(path):
		if path.is_absolute_path():
			path = _new_path(full, false)
			_add_entry(path, "", texts[_files.normal(usage.path)], full)
		else:
			_add_script(path, texts)
	elif not FileAccess.file_exists(full):
		_add_problem(usage, usage.path, "")
		return
	else:
		var error := ""
		if full.get_extension().to_lower() == "gltf":
			error = ProjectFiles.parts_of(full)["error"]
		if error != "":
			_add_problem(usage, usage.path, error.trim_suffix("."))
			return
		var is_outside := path.is_absolute_path()
		if is_outside:
			path = _new_path(full, not ProjectFiles._known_parts(full).is_empty())
		_add_file(path, full, full.get_base_dir().get_file() if is_outside else "")
	if usage.path != path:
		usage.set_in(state, path)


## `state` has the paths of the archive already.
func _find_samples(state: Dictionary) -> void:
	for link in _model.links():
		if not NodeRegistry.is_constant_input(_model.node_type(link["to"][0]), link["to"][1]):
			continue
		for node: Variant in state["nodes"]:
			if node is Dictionary and node.get("id") == link["from"][0]:
				var params: Variant = node.get("params", {})
				var path := str(params.get("file", "")) if params is Dictionary else ""
				path = _files.normal(path) if path != "" else ""
				if path != "" and _paths.has(path.to_lower()) and path not in samples:
					samples.append(path)


## A free place in "assets". A model with parts gets a folder of its own.
func _new_path(full: String, has_parts: bool) -> String:
	if _moved.has(full):
		return _moved[full]
	var file := full.get_file()
	var stem := file.get_basename()
	var number := 1
	while true:
		var free := stem if number == 1 else "%s %d" % [stem, number]
		var home := ProjectFiles.ASSETS.path_join(free if has_parts else free + "." + file.get_extension())
		if not _is_taken(home):
			_moved[full] = home.path_join(file) if has_parts else home
			return _moved[full]
		number += 1
	return ""


## Also when it is the folder of another file.
func _is_taken(home: String) -> bool:
	var small := home.to_lower()
	return _paths.keys().any(
		func(path: String) -> bool: return path == small or path.begins_with(small + "/")
	)


func _add_file(path: String, full: String, from: String) -> void:
	if _paths.has(path.to_lower()):
		return
	var kind := Assets.kind_of(path)
	has_models = has_models or kind in ["model", "avatar"]
	if kind == "avatar":
		_add_rights(path, full)
	var entry := _add_entry(path, full, "", full)
	entry.from = from
	if path.get_extension().to_lower() == "gltf":
		for part in ProjectFiles._known_parts(full):
			var home := path.get_base_dir()
			if not _paths.has(home.path_join(part).to_lower()):
				var added := _add_entry(home.path_join(part), full.get_base_dir().path_join(part), "", "")
				added.model = path


func _add_script(path: String, texts: Dictionary) -> void:
	if not _paths.has(path.to_lower()):
		_add_entry(path, "", texts[path], "")


## `original` is only for the name of the folder that a script from elsewhere is in.
func _add_entry(path: String, source: String, text: String, original: String) -> Entry:
	var known := entries.filter(func(entry: Entry) -> bool: return entry.path == path)
	if not known.is_empty():
		return known[0]
	var entry := Entry.new()
	entry.path = path
	entry.source = source
	entry.text = text
	entry.size = maxi(ProjectFiles._size_of(source), 0) if source != "" else text.to_utf8_buffer().size()
	if source == "" and original != "":
		entry.from = original.get_base_dir().get_file()
	entries.append(entry)
	_paths[path.to_lower()] = true
	return entry


func _add_problem(usage: AssetUsage, file: String, reason: String) -> void:
	var problem := Problem.new()
	problem.owner = usage.full_title(_model)
	problem.file = file
	problem.reason = reason
	problem.usage = usage
	problems.append(problem)


func _add_rights(path: String, full: String) -> void:
	var about := AvatarLoader.read_rights(full)
	var parts: PackedStringArray = []
	if about["author"] != "":
		parts.append("by " + about["author"])
	if about["license"] != "":
		parts.append(about["license"])
	if not parts.is_empty():
		rights.append("%s: %s" % [path.get_file(), ", ".join(parts)])


## Full paths of files in quotes. The code goes into the archive as it is.
func _look_for_paths(script: String, code: String) -> void:
	var extensions: PackedStringArray = []
	for kind in Assets.FILE_KINDS:
		extensions.append_array(PackedStringArray(Assets.extensions_of(kind)))
	var pattern := RegEx.create_from_string(
		"(?i)([\"'])((?:[a-z]:[/\\\\]|/|~/)[^\"'\\n]*\\.(?:%s))\\1" % "|".join(extensions)
	)
	var lines := code.split("\n")
	for i in lines.size():
		for found in pattern.search_all(lines[i]):
			var warning := Warning.new()
			warning.script_name = script.get_file()
			warning.line = i + 1
			warning.path = found.get_string(2)
			warnings.append(warning)


# In the other thread.


static func _write(job: Job) -> void:
	var temporary := job.target + TEMPORARY
	var error := _pack(job, temporary)
	if error == "" and not job.is_cancelled:
		var code := DirAccess.rename_absolute(temporary, job.target)
		if code != OK:
			error = error_string(code)
			if not FileAccess.file_exists(job.target):
				# The new archive may be the only copy now.
				job.error = "Cannot rename '%s': %s. The archive is complete, rename it yourself." % [
					temporary.get_file(), error
				]
				return
	if FileAccess.file_exists(temporary):
		DirAccess.remove_absolute(temporary)
	if error != "" and not job.is_cancelled:
		job.error = "Cannot write '%s': %s." % [job.target.get_file(), error]


static func _pack(job: Job, temporary: String) -> String:
	var packer := ZIPPacker.new()
	var error := packer.open(temporary)
	if error != OK:
		return error_string(error)
	var text := ""
	for entry in job.entries:
		if text == "" and not job.is_cancelled:
			text = _pack_file(job, packer, entry)
	error = packer.close()
	if text != "" or job.is_cancelled:
		return text
	if error != OK:
		return error_string(error)
	# A full disk may show itself only here.
	var reader := ZIPReader.new()
	var count := 0
	if reader.open(temporary) == OK:
		for file in reader.get_files():
			count += 0 if file.ends_with("/") else 1  # folders are listed too
	if count != job.entries.size():
		return "the archive is not complete, check the free space on the disk"
	reader.close()
	return ""


static func _pack_file(job: Job, packer: ZIPPacker, entry: Entry) -> String:
	var source: FileAccess = null
	var time := int(Time.get_unix_time_from_system())
	if entry.source != "":
		source = FileAccess.open(entry.source, FileAccess.READ)
		if source == null:
			return "cannot read '%s', %s" % [entry.path, error_string(FileAccess.get_open_error())]
		time = FileAccess.get_modified_time(entry.source)
	var is_packed := entry.path.get_extension().to_lower() in PACKED
	packer.compression_level = ZIPPacker.COMPRESSION_NONE if is_packed else ZIPPacker.COMPRESSION_FAST
	var error := packer.start_file(job.folder.path_join(entry.path), 420, time)
	if error != OK:
		return error_string(error)
	if source == null:
		error = packer.write_file(entry.text.to_utf8_buffer())
		job.written += entry.size
	var left := source.get_length() if source != null else 0
	while left > 0 and error == OK and not job.is_cancelled:
		var block := source.get_buffer(mini(left, BLOCK))
		if block.is_empty():
			return "cannot read '%s'" % entry.path
		error = packer.write_file(block)
		left -= block.size()
		job.written += block.size()
	if error != OK:
		return error_string(error)
	error = packer.close_file()
	return error_string(error) if error != OK else ""
