extends "res://tests/test_project_files.gd"
## Small pictures of files.

const PERFECT := "res://tests/avatars/perfect.vrm"

var thumbs: Thumbnails


func begin() -> void:
	super()
	thumbs = files.thumbnails
	thumbs.folder = base.path_join("thumbnails")


func made(file: String) -> Texture2D:
	thumbs.picture(file)
	check(await until(func() -> bool: return not thumbs.is_busy()), "ready: %s" % file.get_file())
	return thumbs.picture(file)


## Forgets what is in the memory, as a new start does.
func restart() -> void:
	thumbs.clear()
	AssetCache.clear()


## A .glb without a scene, only with a picture inside.
func vrm(path: String, extensions: Dictionary) -> String:
	var picture := Image.create_empty(20, 10, false, Image.FORMAT_RGB8)
	picture.fill(Color.BLUE)
	var png := picture.save_png_to_buffer()
	while png.size() % 4 != 0:
		png.append(0)
	var json := JSON.stringify({
		"asset": {"version": "2.0"}, "extensions": extensions,
		"textures": [{"source": 5}, {"source": 0}],
		"images": [{"bufferView": 1, "mimeType": "image/png"}],
		"bufferViews": [{"buffer": 0, "byteLength": 4}, {"buffer": 0, "byteOffset": 4, "byteLength": png.size()}],
	}).to_utf8_buffer()
	while json.size() % 4 != 0:
		json.append(32)
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_buffer("glTF".to_ascii_buffer())
	for number: int in [2, 12 + 8 + json.size() + 8 + 4 + png.size(), json.size(), 0x4E4F534A]:
		file.store_32(number)
	file.store_buffer(json)
	file.store_32(4 + png.size())
	file.store_32(0x004E4942)
	file.store_32(0)
	file.store_buffer(png)
	file.close()
	return path


func test_every_kind() -> void:
	begin()
	var picture := await made(image(outside.path_join("a.png")))
	check(picture != null and picture.get_image().get_pixel(2, 2).is_equal_approx(Color.RED), "a picture")
	var wide := Image.create_empty(1000, 200, false, Image.FORMAT_RGB8)
	wide.save_png(outside.path_join("wide.png"))
	picture = await made(outside.path_join("wide.png"))
	check_eq(Vector2i(picture.get_size()), Vector2i(168, 34), "a big one keeps its shape")
	for file: String in [TREE, chair(outside.path_join("c"))]:
		picture = await made(file)
		check(picture != null, "a model: " + file)
		if picture != null:
			var used := picture.get_image().get_used_rect()
			check(used.size.y > 40, "it fills the picture: %s" % used)
			check_eq(picture.get_image().get_pixel(0, 0).a, 0.0, "nothing around it")
	check_eq(thumbs.drawn, 2, "drawn")
	check(await made("res://assets/particles/snowflake.png") != null, "a built-in picture")
	for extensions: Dictionary in [
		{"VRM": {"meta": {"texture": 1}}}, {"VRMC_vrm": {"meta": {"thumbnailImage": 0}}}
	]:
		picture = await made(vrm(outside.path_join("%s.vrm" % extensions.keys()[0]), extensions))
		check(picture != null and picture.get_image().get_pixel(5, 5).is_equal_approx(Color.BLUE), "%s" % extensions)
	end()


func test_files_without_a_picture() -> void:
	begin()
	var broken := text(outside.path_join("bad.glb"), "glTF nonsense")
	var bad_image := text(outside.path_join("bad.png"), "nothing")
	var bare := vrm(outside.path_join("bare.vrm"), {"VRM": {"meta": {"texture": 7}}})
	for file: String in [broken, bad_image, bare, big("huge.glb")]:
		check_eq(await made(file), null, file.get_file())
		check(not thumbs.is_busy(), "it is not tried again: %s" % file.get_file())
		check_eq(thumbs.menu_icon(file), Thumbnails.icon(Assets.kind_of(file)), "the icon of the type")
	check(await made(image(outside.path_join("good.png"))) != null, "the others are made")
	end()


func test_kept_between_runs() -> void:
	begin()
	var path := outside.path_join("m.glb")
	DirAccess.copy_absolute(ProjectSettings.globalize_path(TREE), path)
	await made(path)
	check_eq(thumbs.drawn, 1, "drawn")
	restart()
	check(await made(path) != null, "again")
	check_eq(thumbs.drawn, 1, "from the disk")
	DirAccess.copy_absolute(ProjectSettings.globalize_path("res://assets/hats/santa_hat.glb"), path)
	check(await made(path) != null, "another model")
	check_eq(thumbs.drawn, 2, "is drawn")
	# The same size and time: only the application knows that it was replaced.
	thumbs.forget(path)
	await made(path)
	check_eq(thumbs.drawn, 3, "drawn after a replacement")
	# A damaged file of the cache.
	for file in DirAccess.get_files_at(thumbs.folder):
		text(thumbs.folder.path_join(file), "x")
	restart()
	check(await made(path) != null, "made again")
	end()


func test_the_folder_does_not_grow() -> void:
	begin()
	for i in 6:
		await made(image(outside.path_join("%d.png" % i), Color(i / 6.0, 0, 0)))
	var all := DirAccess.get_files_at(thumbs.folder)
	check_eq(all.size(), 6, "all are kept: %s" % [all])
	var one := ProjectFiles._size_of(thumbs.folder.path_join(all[0]))
	thumbs.max_cache = one * 4
	await made(image(outside.path_join("new.png"), Color.GREEN))
	var left := DirAccess.get_files_at(thumbs.folder)
	check(left.size() < 5 and left.size() > 1, "the old ones are gone: %d" % left.size())
	restart()
	await made(outside.path_join("new.png"))
	check_eq(DirAccess.get_files_at(thumbs.folder).size(), left.size(), "the newest one stays")
	end()


func test_models_wait_while_something_goes_out() -> void:
	begin()
	var model_file := outside.path_join("m.glb")
	DirAccess.copy_absolute(ProjectSettings.globalize_path(TREE), model_file)
	thumbs.holds_models = true
	check_eq(await made(model_file), null, "a new model waits")
	check(not thumbs.is_busy(), "nothing is asked again")
	check(await made(image(outside.path_join("a.png"))) != null, "a picture does not")
	await bring(model_file, "model")
	check(await made(at("assets/m.glb")) != null, "nor a model that is in the memory")
	thumbs.holds_models = false
	check(await made(model_file) != null, "then it is made")
	end()

