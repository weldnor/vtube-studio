class_name AvatarLoader
extends RefCounted
## Loads characters in the VRM format. Only this file and `AvatarSprings` know about the godot-vrm
## add-on. A big character takes a second, so `start` does the work in another thread.

const Vrm0 := preload("res://addons/vrm/vrm_extension.gd")
const Vrm1 := preload("res://addons/vrm/1.0/VRMC_vrm.gd")
const Constraints := preload("res://addons/vrm/1.0/VRMC_node_constraint.gd")
const Springs := preload("res://addons/vrm/1.0/VRMC_springBone.gd")
const Mtoon := preload("res://addons/vrm/1.0/VRMC_materials_mtoon.gd")
const Emission := preload("res://addons/vrm/1.0/VRMC_materials_hdr_emissiveMultiplier.gd")

const SKELETON := "%GeneralSkeleton"
## Without them there is nothing to move.
const REQUIRED: Array[String] = ["Hips", "Spine", "Head"]
const NOT_VRM := "is not a VRM character"
const DAMAGED := "is damaged and cannot be opened"

## A new shader stops the picture for some time when it is used first on this computer. They are made
## one by one, with this pause, so that every frame gets at most one.
const SHADER_PAUSE_MS := 40
const SHADERS := "res://addons/Godot-MToon-Shader/"
## The first frame of a character needs its pipelines. They are ready when none was made for so long.
const QUIET_MS := 200
const MAX_WAIT_MS := 3000
## 1x1 white PNG.
const PIXEL := (
	"data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGP4//8/AAX+Av4N70a4"
	+ "AAAAAElFTkSuQmCC"
)

## For tests: loaded characters wait while it is set, as on a slow computer.
static var is_held := false

static var _extensions: Array[GLTFDocumentExtension] = []
static var _shaders: Dictionary = {}  # file name -> Shader
static var _jobs: Array[Job] = []
static var _pipelines := 0
static var _quiet_since := 0
static var _checked: Dictionary = {}  # path -> [size and time of the file, result of `_read`]
# Only for the thread that has `_lock`.
static var _lock := Mutex.new()
static var _warm: Dictionary = {}  # look of a material -> what keeps its shader


## A character that is being loaded.
class Job:
	extends RefCounted
	## `model` is null when the file cannot be shown. The receiver owns it.
	signal finished(model: Node3D)

	var path := ""
	var is_cancelled := false
	var _task := -1
	var _model: Node3D
	var _loaded_at := 0  # in ms, 0 while it is loading

	func _run() -> void:
		if not is_cancelled:
			_model = AvatarLoader.load_file(path, true)


## The add-on complains about every other model without this.
class OnlyVrm0:
	extends Vrm0

	func _import_preflight(
		state: GLTFState, extensions := PackedStringArray(), unused: Variant = null
	) -> Error:
		if "VRM" not in extensions or "VRMC_vrm" in extensions:
			return ERR_SKIP
		return super(state, extensions, unused)


## The add-on needs a field that a file may leave out.
class ToleratedVrm1:
	extends Vrm1

	func _import_preflight(state: GLTFState, extensions := PackedStringArray()) -> Error:
		if "VRMC_vrm" in extensions:
			var meta: Variant = state.json["extensions"]["VRMC_vrm"].get("meta")
			if meta is Dictionary and not meta.has("modification"):
				meta["modification"] = "prohibited"
		return super(state, extensions)


## Teaches Godot the format. Call it in the main thread before the first `load_file`.
static func prepare() -> void:
	if not _extensions.is_empty():
		return
	# Each one is put before the others, so the last one works first, as in the plugin of the add-on.
	_extensions = [
		Mtoon.new(), Emission.new(), Springs.new(), Constraints.new(), ToleratedVrm1.new(), OnlyVrm0.new()
	]
	for extension in _extensions:
		GLTFDocument.register_gltf_document_extension(extension, true)
	# `load` of a shader in another thread waits for the next frame, and there is none when the application
	# is being closed. Here it takes about 1 ms for each, the slow part is in `_warm_up`.
	for file in ResourceLoader.list_directory(SHADERS):
		if file.get_extension() == "gdshader":
			_shaders[file] = load(SHADERS + file)
	(Engine.get_main_loop() as SceneTree).root.tree_exiting.connect(_shut_down)


## Loads the file in another thread. A job that nobody needs any more must be cancelled.
static func start(path: String) -> Job:
	prepare()
	var job := Job.new()
	job.path = path
	job._task = WorkerThreadPool.add_task(job._run, false, "Load a character")
	if _jobs.is_empty():
		(Engine.get_main_loop() as SceneTree).process_frame.connect(_poll)
	_jobs.append(job)
	return job


static func _poll() -> void:
	if is_held:
		return
	for job: Job in _jobs.duplicate():
		if WorkerThreadPool.is_task_completed(job._task) and (job.is_cancelled or _is_quiet(job)):
			_jobs.erase(job)
			_finish(job)
	if _jobs.is_empty():
		(Engine.get_main_loop() as SceneTree).process_frame.disconnect(_poll)


static func _is_quiet(job: Job) -> bool:
	var now := Time.get_ticks_msec()
	var made := 0
	for kind: RenderingServer.RenderingInfo in [
		RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_MESH,
		RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_SURFACE,
		RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_SPECIALIZATION,
	]:
		made += RenderingServer.get_rendering_info(kind)
	if job._loaded_at == 0:
		job._loaded_at = now
	if made != _pipelines or _quiet_since == 0:
		_pipelines = made
		_quiet_since = now
	var is_ready := now - maxi(_quiet_since, job._loaded_at) >= QUIET_MS
	return is_ready or now - job._loaded_at >= MAX_WAIT_MS


static func _finish(job: Job) -> void:
	WorkerThreadPool.wait_for_task_completion(job._task)
	var model := job._model
	job._model = null
	if not job.is_cancelled:
		job.finished.emit(model)
	elif model != null:
		model.free()


static func _shut_down() -> void:
	for job in _jobs:
		job.is_cancelled = true
		# The other thread waits until this one has done its work for the renderer.
		while not WorkerThreadPool.is_task_completed(job._task):
			RenderingServer.force_sync()
			OS.delay_msec(1)
		_finish(job)
	_jobs.clear()
	for extension in _extensions:
		GLTFDocument.unregister_gltf_document_extension(extension)
	_extensions.clear()
	_warm.clear()
	_shaders.clear()


## Reads only the description of the character. Returns an error text or an empty string.
static func check(path: String) -> String:
	return _about(path)["error"]


## How high the head is over the feet, in metres. 0 for a file that cannot be read.
static func head_height(path: String) -> float:
	return _about(path)["head"]


## A project is checked after every edit, but the file rarely changes.
static func _about(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if not _checked.has(path) or _checked[path][0] != _version_of(path, file):
		_checked[path] = read_about(path)
	return _checked[path][1]


## Reads what `check` and `head_height` need, in any thread. Give the result to `remember`.
static func read_about(path: String) -> Array:
	var file := FileAccess.open(path, FileAccess.READ)
	return [_version_of(path, file), _read_about(file)]


## `about` is from `read_about` of the same file, or of a copy with the same content that has just
## been put there.
static func remember(path: String, about: Array) -> void:
	_checked[path] = [_version_of(path, FileAccess.open(path, FileAccess.READ)), about[1]]


## The file was replaced: its time has whole seconds, so the new one may look like the old one.
static func forget(path: String) -> void:
	_checked.erase(path)


static func _version_of(path: String, file: FileAccess) -> Array:
	return [file.get_length() if file != null else -1, FileAccess.get_modified_time(path)]


static func _read_about(file: FileAccess) -> Dictionary:
	var json := _read_json(file)
	if json.is_empty():
		return {"error": DAMAGED, "head": 0.0}
	var extensions: Variant = json.get("extensions")
	for name: String in ["VRMC_vrm", "VRM"]:
		var about: Variant = extensions.get(name) if extensions is Dictionary else null
		if about is Dictionary and about.get("humanoid") is Dictionary:
			var head := _head_node(about["humanoid"].get("humanBones"))
			if head >= 0:
				return {"error": "", "head": _height_of(json.get("nodes"), head)}
	return {"error": NOT_VRM, "head": 0.0}


## The picture that the author has put into the file, or null. Works in any thread.
static func read_picture(path: String) -> Image:
	var file := FileAccess.open(path, FileAccess.READ)
	var json := _read_json(file)
	var meta := _meta_of(json)
	# VRM 1.0 names the image, VRM 0.x a texture with it.
	var index := _index(meta.get("thumbnailImage"))
	if index < 0:
		index = _index(_item(json.get("textures"), _index(meta.get("texture"))).get("source"))
	var view := _item(json.get("bufferViews"), _index(_item(json.get("images"), index).get("bufferView")))
	if view.is_empty():
		return null
	var start := file.get_position() + 8 + maxi(_index(view.get("byteOffset")), 0)
	var length := _index(view.get("byteLength"))
	if length <= 0 or start + length > file.get_length():
		return null
	file.seek(start)
	var bytes := file.get_buffer(length)
	var image := Image.new()
	var error := ERR_FILE_UNRECOGNIZED
	if bytes.slice(0, 4) == PackedByteArray([0x89, 0x50, 0x4E, 0x47]):
		error = image.load_png_from_buffer(bytes)
	elif bytes.slice(0, 2) == PackedByteArray([0xFF, 0xD8]):
		error = image.load_jpg_from_buffer(bytes)
	elif bytes.slice(0, 4).get_string_from_ascii() == "RIFF":
		error = image.load_webp_from_buffer(bytes)
	return image if error == OK and not image.is_empty() else null


## Who made the character and what is allowed, as the file says it: {"author", "license"}.
static func read_rights(path: String) -> Dictionary:
	var meta := _meta_of(_read_json(FileAccess.open(path, FileAccess.READ)))
	var authors: Variant = meta.get("authors", meta.get("author", ""))
	if authors is Array:
		authors = ", ".join(authors.map(func(author: Variant) -> String: return str(author)))
	var license := ""
	for key: String in ["licenseUrl", "otherLicenseUrl", "licenseName"]:
		if license == "" and meta.get(key) is String:
			license = (meta[key] as String).strip_edges()
	return {"author": str(authors).strip_edges(), "license": license}


static func _meta_of(json: Dictionary) -> Dictionary:
	var extensions: Variant = json.get("extensions")
	for name: String in ["VRMC_vrm", "VRM"]:
		var about: Variant = extensions.get(name) if extensions is Dictionary else null
		if about is Dictionary and about.get("meta") is Dictionary:
			return about["meta"]
	return {}


static func _index(value: Variant) -> int:
	return int(value) if value is float or value is int else -1


static func _item(list: Variant, index: int) -> Dictionary:
	if list is Array and index >= 0 and index < list.size() and list[index] is Dictionary:
		return list[index]
	return {}


static func _read_json(file: FileAccess) -> Dictionary:
	if file == null or file.get_length() < 20 or file.get_buffer(4).get_string_from_ascii() != "glTF":
		return {}
	file.seek(12)
	var length := file.get_32()
	if file.get_32() != 0x4E4F534A or length > file.get_length() - 20:  # "JSON"
		return {}
	var json := JSON.new()
	if json.parse(file.get_buffer(length).get_string_from_utf8()) != OK or not json.data is Dictionary:
		return {}
	return json.data


## The list of VRM 0.x or the dictionary of VRM 1.0. Returns -1 without a head.
static func _head_node(bones: Variant) -> int:
	var bone: Variant = bones.get("head") if bones is Dictionary else null
	if bones is Array:
		for item: Variant in bones:
			if item is Dictionary and item.get("bone") == "head":
				bone = item
	var node: Variant = bone.get("node") if bone is Dictionary else null
	return int(node) if ParamSpec.is_number(node) else -1


static func _height_of(nodes: Variant, index: int) -> float:
	if not nodes is Array:
		return 0.0
	var parents := {}
	for i: int in nodes.size():
		var children: Variant = nodes[i].get("children") if nodes[i] is Dictionary else null
		for child: Variant in children if children is Array else []:
			parents[int(child)] = i
	var place := Transform3D.IDENTITY
	for step in 100:  # a damaged file may have a circle
		if index < 0 or index >= nodes.size() or not nodes[index] is Dictionary:
			break
		var node: Dictionary = nodes[index]
		var at: Array = node.get("translation", [0, 0, 0])
		var turn: Array = node.get("rotation", [0, 0, 0, 1])
		var size: Array = node.get("scale", [1, 1, 1])
		if at.size() == 3 and turn.size() == 4 and size.size() == 3:
			var basis := Basis(Quaternion(turn[0], turn[1], turn[2], turn[3]).normalized())
			basis = basis * Basis.from_scale(Vector3(size[0], size[1], size[2]))
			place = Transform3D(basis, Vector3(at[0], at[1], at[2])) * place
		index = parents.get(index, -1)
	return maxf(place.origin.y, 0.0)


## The character without a parent, or null. Works outside of the main thread too, `is_smooth` is for
## such a call: it takes longer, but the picture does not stop for new shaders.
static func load_file(path: String, is_smooth := false) -> Node3D:
	# The add-on keeps something between its calls.
	_lock.lock()
	if is_smooth:
		_warm_up(path)
	var model := _load(path)
	_lock.unlock()
	return model


static func _load(path: String) -> Node3D:
	var document := GLTFDocument.new()
	var state := GLTFState.new()
	state.handle_binary_image_mode = GLTFState.HANDLE_BINARY_IMAGE_MODE_EMBED_AS_UNCOMPRESSED
	# Skins must find bones by name: the add-on renames and turns them.
	var error := document.append_from_file(path, state, 16)  # IMPORT_USE_NAMED_SKIN_BINDS
	if error != OK:
		return null
	var root := document.generate_scene(state) as Node3D
	if root == null:
		return null
	var skeleton := root.get_node_or_null(SKELETON) as Skeleton3D
	if skeleton == null or not REQUIRED.all(func(bone: String) -> bool: return skeleton.find_bone(bone) >= 0):
		root.free()
		return null
	# Godot 4.7 keeps the old order of bones after the add-on has changed them, and the character is
	# distorted: https://github.com/V-Sekai/godot-vrm/issues/157
	skeleton.set_bone_parent(0, skeleton.get_bone_parent(0))
	return root


## Makes the shaders of this file, those that no other file has needed yet.
static func _warm_up(path: String) -> void:
	var json := _read_json(FileAccess.open(path, FileAccess.READ))
	for file: String in _shaders:
		if not _warm.has(file):
			var material := ShaderMaterial.new()
			material.shader = _shaders[file]
			_warm[file] = material
			OS.delay_msec(SHADER_PAUSE_MS)
	var materials: Variant = json.get("materials")
	for item: Variant in materials if materials is Array else []:
		if not item is Dictionary:
			continue
		var look := _look_of(item)
		var key := JSON.stringify(look)
		if not _warm.has(key):
			_warm[key] = _load_material(look)
			OS.delay_msec(SHADER_PAUSE_MS)


## The material without everything that does not change its shader.
static func _look_of(material: Dictionary) -> Dictionary:
	var result := {}
	for key: String in ["alphaMode", "doubleSided", "emissiveFactor", "pbrMetallicRoughness"]:
		if material.has(key):
			result[key] = material[key]
	for key: String in ["normalTexture", "occlusionTexture", "emissiveTexture"]:
		if material.has(key):
			result[key] = {"index": 0}
	if result.has("emissiveFactor"):
		result["emissiveFactor"] = [1, 1, 1] if result["emissiveFactor"].max() > 0 else [0, 0, 0]
	if result.get("pbrMetallicRoughness") is Dictionary:
		var base := {}
		for key: String in ["baseColorTexture", "metallicRoughnessTexture"]:
			if result["pbrMetallicRoughness"].has(key):
				base[key] = {"index": 0}
		result["pbrMetallicRoughness"] = base
	if material.get("extensions") is Dictionary and material["extensions"].has("KHR_materials_unlit"):
		result["extensions"] = {"KHR_materials_unlit": {}}
	return result


## The same way as in a real file, so the shader is the same too.
static func _load_material(look: Dictionary) -> Array:
	var state := GLTFState.new()
	state.handle_binary_image_mode = GLTFState.HANDLE_BINARY_IMAGE_MODE_EMBED_AS_UNCOMPRESSED
	var text := JSON.stringify({
		"asset": {"version": "2.0"}, "materials": [look], "textures": [{"source": 0}],
		"images": [{"uri": PIXEL}], "extensionsUsed": ["KHR_materials_unlit"],
	})
	GLTFDocument.new().append_from_buffer(text.to_utf8_buffer(), "", state)
	return state.materials
