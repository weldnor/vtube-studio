class_name Thumbnails
extends RefCounted
## Small pictures of files, made one at a time so that the outputs keep running: files are read in
## another thread, models are drawn in a small viewport. They are kept on the disk between runs.

## The picture of the file is ready, or it is known that there will be none.
signal made(file: String)

const SIZE := Vector2i(168, 128)
## Bigger files are not read only for a picture.
const MAX_FILE := 50 << 20
const MAX_CACHE := 100 << 20
const FOV := 30.0
## The size in a menu. An icon of a type takes as much, so that nothing moves when a picture comes.
const MENU_SIZE := Vector2i(28, 22)
const TEMPORARY := ".tmp"


class Job:
	extends RefCounted
	var file := ""
	var kind := ""
	var version := []
	## Where the picture is between the runs.
	var kept := ""
	var is_built_in := false
	var is_drawn := false
	var image: Image
	var model: Node3D
	var data := PackedByteArray()  # from the video card
	var task := -1

	func start(work: Callable) -> void:
		task = WorkerThreadPool.add_task(work, false, "Make a thumbnail")

	func is_over() -> bool:
		return task < 0 or WorkerThreadPool.is_task_completed(task)

	## A task can be waited for only once.
	func join() -> void:
		if task >= 0:
			WorkerThreadPool.wait_for_task_completion(task)
		task = -1


static var _icons: Dictionary = {}  # kind -> Texture2D

## The folder of the pictures; tests use another one.
var folder := "user://thumbnails"
var max_cache := MAX_CACHE
## While something goes out: a material that this computer has not seen yet can stop the picture for a
## second. Models without a picture wait, those that are in memory already are drawn.
var holds_models := false:
	set(value):
		holds_models = value
		if not value:
			for file in _held:
				_add(file)
			_held.clear()
## How many models were drawn, for tests.
var drawn := 0

var _known: Dictionary = {}  # file -> [version, Texture2D or null]
var _queue: PackedStringArray = []
var _held: PackedStringArray = []
var _job: Job
var _stage: SubViewport
var _is_polling := false
# Only for the thread of the current job.
var _kept_size := -1  # in bytes, -1 before the first look into the folder


## The color of the type in the middle of a transparent picture, for menus.
static func icon(kind: String) -> Texture2D:
	if not _icons.has(kind):
		var color: Color = AppTheme.FILE_COLORS.get(kind, AppTheme.TEXT_DIM)
		var place := (Vector2(MENU_SIZE) - Vector2(12, 12)) / 2.0
		_icons[kind] = AppTheme.icon(
			MENU_SIZE.x, MENU_SIZE.y,
			'<rect x="%.1f" y="%.1f" width="11" height="11" rx="3" fill="#%s" stroke="#8a8a90"/>'
			% [place.x + 0.5, place.y + 0.5, color.to_html(false)]
		)
	return _icons[kind]


## The picture of a file that can be opened, or null: then it is being made, or there is none.
func picture(file: String) -> Texture2D:
	var version := _version_of(file)
	if _known.has(file) and _known[file][0] == version:
		return _known[file][1]
	if file not in _held:
		_add(file)
	return null


func _add(file: String) -> void:
	if file in _queue or _job != null and _job.file == file:
		return
	_queue.append(file)
	if not _is_polling:
		_is_polling = true
		(Engine.get_main_loop() as SceneTree).process_frame.connect(_poll)


## The picture for a menu, or the icon of the type. `on_made` is told by `made`.
func menu_icon(file: String) -> Texture2D:
	var found := picture(file)
	return found if found != null else icon(Assets.kind_of(file))


func is_busy() -> bool:
	return _is_polling


## Another content is in the file, although its size and time may be the same.
func forget(file: String) -> void:
	_known.erase(file)
	var kept := _place_of(file, _version_of(file))
	if FileAccess.file_exists(kept):
		DirAccess.remove_absolute(kept)


## Another project is open.
func clear() -> void:
	_queue.clear()
	_held.clear()
	_known.clear()


## Waits for the other thread. The application goes away.
func shut_down() -> void:
	clear()
	if _job != null:
		# The other thread may wait until this one has done its work for the renderer.
		while not _job.is_over():
			RenderingServer.force_sync()
			OS.delay_msec(1)
		_job.join()
		if _job.model != null:
			_job.model.free()
		_job = null
	if _stage != null:
		_stage.free()
		_stage = null
	_stop_polling()


func _stop_polling() -> void:
	if _is_polling:
		_is_polling = false
		(Engine.get_main_loop() as SceneTree).process_frame.disconnect(_poll)


## Size and time of the file and of its parts. Built-in files change only with the application.
static func _version_of(file: String) -> Array:
	var result := AssetCache.version_of(file)
	if file.begins_with(Assets.BUILTIN_DIR):
		result.append(ProjectSettings.get_setting("application/config/version"))
	elif file.get_extension().to_lower() == "gltf" and not result.is_empty():
		for part in ProjectFiles._known_parts(file):
			result.append_array(AssetCache.version_of(file.get_base_dir().path_join(part)))
	return result


func _place_of(file: String, version: Array) -> String:
	return folder.path_join(JSON.stringify([file, version]).md5_text() + ".png")


func _poll() -> void:
	if _job == null:
		if _queue.is_empty():
			_stop_polling()
		else:
			_start(_queue[0])
			_queue.remove_at(0)
		return
	if not _job.is_over():
		return
	_job.join()
	if _job.model != null:
		_draw()
	elif _job.is_drawn and _job.image == null:
		if not _job.data.is_empty():
			_take_drawn()
	else:
		_finish()


func _start(file: String) -> void:
	_job = Job.new()
	_job.file = file
	_job.kind = Assets.kind_of(file)
	_job.version = _version_of(file)
	_job.kept = _place_of(file, _job.version)
	_job.is_built_in = file.begins_with(Assets.BUILTIN_DIR)
	if _job.kind == "model":
		AvatarLoader.prepare()  # not while another thread reads a model
		if not FileAccess.file_exists(_job.kept):
			if AssetCache.is_fresh(file, AssetCache.MODEL):
				_job.model = AssetCache.model(file)
				return
			if holds_models:
				_held.append(file)
				_job = null
				return
	_job.start(_make.bind(_job))


func _finish() -> void:
	var job := _job
	_job = null
	var texture: Texture2D = null
	if job.image != null:
		texture = ImageTexture.create_from_image(job.image)
	_known[job.file] = [job.version, texture]
	made.emit(job.file)


# Models.


## The model fills the picture and is seen a little from above and from the side.
func _draw() -> void:
	var model := _job.model
	_job.model = null
	_job.is_drawn = true
	if _stage == null:
		_stage = _create_stage()
		(Engine.get_main_loop() as SceneTree).root.add_child(_stage)
	var holder := Node3D.new()
	_stage.add_child(holder)
	holder.add_child(model)
	var box := AABB()
	for part: GeometryInstance3D in model.find_children("*", "GeometryInstance3D", true, false):
		if part.is_visible_in_tree():
			var own := part.global_transform * part.get_aabb()
			box = box.merge(own) if box.has_surface() else own
	var radius := box.size.length() / 2.0
	if not is_finite(radius) or radius <= 0.0:
		holder.free()
		_job.is_drawn = false  # nothing to see: ends without a picture
		return
	holder.scale = Vector3.ONE / radius
	holder.position = -box.get_center() / radius
	drawn += 1
	_stage.render_target_update_mode = SubViewport.UPDATE_ONCE
	RenderingServer.frame_post_draw.connect(_read_stage.bind(_job, holder), CONNECT_ONE_SHOT)


## Without waiting for the video card, which would delay the outputs.
func _read_stage(job: Job, holder: Node3D) -> void:
	if _stage == null or job != _job:
		return  # the application goes away
	holder.queue_free()
	var texture := _stage.get_texture()
	var device := RenderingServer.get_rendering_device()
	if device != null:
		var source := RenderingServer.texture_get_rd_texture(texture.get_rid())
		var error := device.texture_get_data_async(
			source, 0, func(data: PackedByteArray) -> void: job.data = data
		)
		if error == OK:
			return
	var image := texture.get_image()
	if image == null:
		job.is_drawn = false
		return
	image.convert(Image.FORMAT_RGBA8)
	job.data = image.get_data()


func _take_drawn() -> void:
	if _job.data.size() != SIZE.x * SIZE.y * 4:
		_job.is_drawn = false
		return
	var image := Image.create_from_data(SIZE.x, SIZE.y, false, Image.FORMAT_RGBA8, _job.data)
	_job.image = image
	_job.start(_keep.bind(_job, image))


static func _create_stage() -> SubViewport:
	var stage := SubViewport.new()
	stage.size = SIZE
	stage.own_world_3d = true
	stage.msaa_3d = Viewport.MSAA_4X  # as in the passes that show scenes: the same shaders
	stage.transparent_bg = true
	stage.render_target_update_mode = SubViewport.UPDATE_DISABLED
	var environment := Environment.new()
	environment.background_mode = Environment.BG_CLEAR_COLOR
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color.WHITE
	environment.ambient_light_energy = 0.6
	var camera := Camera3D.new()
	camera.environment = environment
	camera.fov = FOV
	var distance := 1.0 / sin(deg_to_rad(FOV) / 2.0)
	camera.near = distance - 1.2
	camera.far = distance + 1.2
	var direction := Vector3(0.45, 0.35, 1.0).normalized()
	camera.look_at_from_position(direction * distance, Vector3.ZERO)
	stage.add_child(camera)
	var light := DirectionalLight3D.new()
	light.look_at_from_position(Vector3(-0.6, 1.0, 0.9), Vector3.ZERO)
	stage.add_child(light)
	return stage


# In the other thread.


func _make(job: Job) -> void:
	if _take_kept(job):
		return
	match job.kind:
		"image":
			if job.is_built_in or _size_of(job.file) <= MAX_FILE:
				job.image = Assets._read_image(job.file)
		"avatar":
			job.image = AvatarLoader.read_picture(job.file)
		"model":
			if job.is_built_in:
				job.model = Assets.load_model(job.file)
			elif _size_of(job.file) <= MAX_FILE:
				job.model = Assets.read_model(job.file)
	if job.image != null:
		_shrink(job.image)
		_keep(job, job.image)


## With the parts of a model.
static func _size_of(file: String) -> int:
	var is_split := file.get_extension().to_lower() == "gltf"
	var parts := ProjectFiles._known_parts_now(file) if is_split else PackedStringArray()
	return ProjectFiles._describe(file, parts)["size"]


static func _shrink(image: Image) -> void:
	if image.is_compressed():
		image.decompress()
	image.clear_mipmaps()
	image.convert(Image.FORMAT_RGBA8)
	var ratio := minf(float(SIZE.x) / image.get_width(), float(SIZE.y) / image.get_height())
	if ratio < 1.0:
		var small := (Vector2(image.get_size()) * ratio).round().max(Vector2.ONE)
		image.resize(int(small.x), int(small.y), Image.INTERPOLATE_TRILINEAR)


## The time of the file tells when it was used, so it is written again.
func _take_kept(job: Job) -> bool:
	if not FileAccess.file_exists(job.kept):
		return false
	var bytes := FileAccess.get_file_as_bytes(job.kept)
	var image := Image.new()
	if bytes.is_empty() or image.load_png_from_buffer(bytes) != OK:
		return false
	job.image = image
	image.generate_mipmaps()
	_write(job.kept, bytes)
	return true


func _keep(job: Job, image: Image) -> void:
	var bytes := image.save_png_to_buffer()
	image.generate_mipmaps()
	DirAccess.make_dir_recursive_absolute(folder)
	_write(job.kept, bytes)
	if _kept_size < 0:
		_kept_size = 0
		for file in DirAccess.get_files_at(folder):
			_kept_size += maxi(ProjectFiles._size_of(folder.path_join(file)), 0)
	else:
		_kept_size += bytes.size()
	if _kept_size > max_cache:
		_remove_old(job.kept)


## A failure only means that the picture is made again the next time.
static func _write(path: String, bytes: PackedByteArray) -> void:
	var temporary := "%s.%d%s" % [path, OS.get_process_id(), TEMPORARY]
	var file := FileAccess.open(temporary, FileAccess.WRITE)
	if file == null:
		return
	file.store_buffer(bytes)
	var error := file.get_error()
	file.close()
	if error != OK or DirAccess.rename_absolute(temporary, path) != OK:
		DirAccess.remove_absolute(temporary)


## Leaves some room, so that it does not happen after every picture.
func _remove_old(newest: String) -> void:
	var files: Array = []
	_kept_size = 0
	for name in DirAccess.get_files_at(folder):
		var path := folder.path_join(name)
		var size := maxi(ProjectFiles._size_of(path), 0)
		_kept_size += size
		if path != newest:
			files.append([FileAccess.get_modified_time(path), path, size])
	files.sort()
	for file: Array in files:
		if _kept_size <= max_cache * 0.9:
			return
		DirAccess.remove_absolute(file[1])
		_kept_size -= file[2]
