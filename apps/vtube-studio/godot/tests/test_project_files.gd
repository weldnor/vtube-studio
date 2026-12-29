extends TestCase
## Files that are brought into the folder of a project.

const TREE := "res://assets/models/christmas_tree.glb"

static var _count := 0

var base: String
var outside: String
var model := ProjectModel.new()
var files: ProjectFiles
var errors: PackedStringArray = []


func begin() -> void:
	_count += 1
	base = OS.get_cache_dir().path_join("vtube-files-%d-%d" % [OS.get_process_id(), _count])
	outside = base.path_join("Τα αρχεια μου")
	DirAccess.make_dir_recursive_absolute(outside)
	DirAccess.make_dir_recursive_absolute(base.path_join("p"))
	open_project("a")
	files = model.files
	files.failed.connect(func(text: String) -> void: errors.append(text))


func open_project(name: String) -> void:
	var text := JSON.stringify({"format_version": 7, "nodes": [], "links": [], "scenes": []})
	model.load_text(text, base.path_join("p/%s.vtube" % name))


func end() -> void:
	model.free()
	AppCase._remove(base)


func image(path: String, color := Color.RED) -> String:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var picture := Image.create_empty(8, 8, false, Image.FORMAT_RGBA8)
	picture.fill(color)
	picture.save_png(path)
	return path


func text(path: String, content: String) -> String:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(content)
	file.close()
	return path


## A triangle that uses "<name>.bin" and "textures/wood.png".
func chair(folder: String, name := "chair", height := 1.0, color := Color.RED) -> String:
	var data := PackedFloat32Array([0, 0, 0, 1, 0, 0, 0, height, 0]).to_byte_array()
	DirAccess.make_dir_recursive_absolute(folder)
	var file := FileAccess.open(folder.path_join(name + ".bin"), FileAccess.WRITE)
	file.store_buffer(data)
	file.close()
	image(folder.path_join("textures/wood.png"), color)
	return text(folder.path_join(name + ".gltf"), JSON.stringify({
		"asset": {"version": "2.0"}, "scene": 0, "scenes": [{"nodes": [0]}],
		"nodes": [{"mesh": 0, "name": "Chair"}],
		"meshes": [{"primitives": [{"attributes": {"POSITION": 0}, "material": 0}]}],
		"materials": [{"pbrMetallicRoughness": {"baseColorTexture": {"index": 0}}}],
		"textures": [{"source": 0}], "images": [{"uri": "textures/wood.png"}],
		"accessors": [{"bufferView": 0, "componentType": 5126, "count": 3, "type": "VEC3",
			"min": [0, 0, 0], "max": [1, height, 0]}],
		"bufferViews": [{"buffer": 0, "byteLength": 36}],
		"buffers": [{"uri": name + ".bin", "byteLength": 36}],
	}))


## Imports the file and returns its path in the project, or "" when it did not come.
func bring(file: String, kind: String, answer := ProjectFiles.Answer.CANCEL) -> String:
	var got: PackedStringArray = []
	asked = null
	files.ask = func(conflict: ProjectFiles.Conflict, give: Callable) -> void:
		asked = conflict
		give.call(answer)
	files.bring(file, kind, func(path: String) -> void: got.append(path))
	check(await until(func() -> bool: return not files.is_busy()), "the import of '%s' ends" % file)
	await frames(3)
	return got[0] if not got.is_empty() else ""


var asked: ProjectFiles.Conflict


func at(path: String) -> String:
	return base.path_join("p").path_join(path)


func everything() -> Array:
	var found := Array(ProjectFiles._files_in(base.path_join("p")))
	found.sort()
	return found


func test_copies() -> void:
	begin()
	var logo := image(outside.path_join("το λογοτυπο 1.png"))
	check_eq(await bring(logo, "image"), "assets/το λογοτυπο 1.png", "with spaces and Greek letters")
	check_eq(
		FileAccess.get_sha256(at("assets/το λογοτυπο 1.png")), FileAccess.get_sha256(logo), "the same content"
	)
	check_eq(everything(), ["assets/το λογοτυπο 1.png"], "nothing else is left")
	check_eq(await bring(logo, "image"), "assets/το λογοτυπο 1.png", "again")
	check(asked == null and everything().size() == 1, "the same file: no question and no second copy")
	check(FileAccess.file_exists(logo), "the original stays")

	check_eq(await bring(image(at("props/hat.png")), "image"), "props/hat.png", "a file of the project")
	check_eq(await bring("props/hat.png", "image"), "props/hat.png", "by its path in the project")
	check(not FileAccess.file_exists(at("assets/hat.png")), "is not copied")
	var script := text(outside.path_join("wave.lua"), "-- hi")
	check_eq(await bring(script, "script"), "scripts/wave.lua", "a script")
	check_eq(await bring("builtin:models/christmas_tree.glb", "model"), "builtin:models/christmas_tree.glb", "built-in")
	var empty: Array = []
	files.bring("", "image", empty.append)
	check_eq(empty, [""], "no file is a value too")
	check_eq(errors, PackedStringArray(), "errors")
	end()


func test_the_same_name() -> void:
	begin()
	await bring(image(outside.path_join("a/logo.png")), "image")
	var other := image(outside.path_join("b/logo.png"), Color.BLUE)
	var before := FileAccess.get_sha256(at("assets/logo.png"))
	check_eq(await bring(other, "image"), "", "no answer")
	check(asked != null and asked.free_name == "logo 2.png" and asked.why_not_replace == "", "the question")
	check_eq(everything(), ["assets/logo.png"], "nothing is copied")
	check_eq(await bring(other, "image", ProjectFiles.Answer.USE_EXISTING), "assets/logo.png", "the old one")
	check_eq(FileAccess.get_sha256(at("assets/logo.png")), before, "it did not change")
	check_eq(await bring(other, "image", ProjectFiles.Answer.KEEP_BOTH), "assets/logo 2.png", "both")
	check_eq(FileAccess.get_sha256(at("assets/logo.png")), before, "it did not change")
	check_eq(AssetCache.image(at("assets/logo 2.png")).get_image().get_pixel(1, 1), Color.BLUE, "the new one")
	image(other, Color.GREEN)
	await bring(other, "image")
	check_eq(asked.free_name, "logo 3.png", "the next number")

	var replaced: PackedStringArray = []
	files.file_replaced.connect(func(path: String) -> void: replaced.append(path))
	check_eq(await bring(other, "image", ProjectFiles.Answer.REPLACE), "assets/logo.png", "replaced")
	check_eq(replaced, PackedStringArray([at("assets/logo.png")]), "it is told")
	check_eq(AssetCache.image(at("assets/logo.png")).get_image().get_pixel(1, 1), Color.GREEN, "the new content")
	before = FileAccess.get_sha256(at("assets/logo.png"))
	var broken := text(outside.path_join("c/logo.png"), "not a picture")
	check_eq(await bring(broken, "image", ProjectFiles.Answer.REPLACE), "", "a broken file")
	check(errors.size() == 1 and "logo.png" in errors[0] and "damaged" in errors[0], "why: %s" % errors)
	check_eq(FileAccess.get_sha256(at("assets/logo.png")), before, "the old file stays")
	check_eq(everything(), ["assets/logo 2.png", "assets/logo.png"], "no temporary files")
	end()


func test_errors_leave_nothing() -> void:
	begin()
	check_eq(await bring(text(outside.path_join("bad.glb"), "glTF nonsense"), "model"), "", "a broken model")
	check_eq(await bring(outside.path_join("no.glb"), "model"), "", "a missing model")
	check_eq(await bring(text(outside.path_join("song.mp3"), "la"), "model"), "", "another format")
	check_eq(await bring(text(outside.path_join("hat.vrm"), "not a character"), "avatar"), "", "a broken character")
	check_eq(errors.size(), 4, "each is told: %s" % errors)
	check_eq(everything(), [], "nothing is copied")
	check(not DirAccess.dir_exists_absolute(at("assets")), "and no empty folder")
	# A file is where the folder should be.
	text(at("assets"), "in the way")
	check_eq(await bring(image(outside.path_join("logo.png")), "image"), "", "cannot write")
	check("logo.png" in errors[-1], "the file is named: %s" % errors[-1])
	check_eq(everything(), ["assets"], "nothing changed")
	end()


func big(name: String) -> String:
	var path := outside.path_join(name)
	var file := FileAccess.open(path, FileAccess.WRITE)
	var block := PackedByteArray()
	block.resize(1 << 22)
	for i in 30:
		file.store_buffer(block)
	file.close()
	return path


func test_cancel_and_another_project() -> void:
	begin()
	var path := big("hero.vrm")
	var got: Array = []
	for is_closed: bool in [false, true]:
		files.bring(path, "avatar", func(result: String) -> void: got.append(result))
		var is_copying := func() -> bool: return "Copying hero.vrm" in str(files.status().get("title", ""))
		check(await until(is_copying), "copying")
		if is_closed:
			open_project("b")
		else:
			files.cancel()
		check(not files.is_busy(), "stopped at once")
		check(await until(func() -> bool: return everything().is_empty()), "nothing is left: %s" % [everything()])
		check(not DirAccess.dir_exists_absolute(at("assets")), "no empty folder")
	check_eq(got, [], "nobody gets it")
	check_eq(errors, PackedStringArray(), "it is not an error")
	# The question of an old project must not touch the new one.
	await bring(image(outside.path_join("a/logo.png")), "image")
	var answers: Array[Callable] = []
	files.ask = func(_conflict: ProjectFiles.Conflict, answer: Callable) -> void: answers.append(answer)
	files.bring(image(outside.path_join("b/logo.png"), Color.BLUE), "image", got.append)
	check(await until(func() -> bool: return not answers.is_empty()), "asked")
	open_project("a")
	answers[0].call(ProjectFiles.Answer.KEEP_BOTH)
	await frames(10)
	check_eq(got, [], "too late")
	check_eq(everything(), ["assets/logo.png"], "nothing is copied")
	end()


func test_model_with_parts() -> void:
	begin()
	var first := chair(outside.path_join("a"))
	check_eq(ProjectFiles.parts_of(first)["parts"], PackedStringArray(["chair.bin", "textures/wood.png"]), "parts")
	check_eq(await bring(first, "model"), "assets/chair/chair.gltf", "in a folder of its own")
	var all := ["assets/chair/chair.bin", "assets/chair/chair.gltf", "assets/chair/textures/wood.png"]
	check_eq(everything(), all, "with all parts")
	check_eq(files.list(), PackedStringArray(["assets/chair/chair.gltf"]), "the parts are not in the list")
	check_eq(await bring(first, "model"), "assets/chair/chair.gltf", "again")
	check(asked == null, "no question")

	# Only a part differs.
	var second := chair(outside.path_join("b"), "chair", 1.0, Color.BLUE)
	check_eq(await bring(second, "model", ProjectFiles.Answer.KEEP_BOTH), "assets/chair 2/chair.gltf", "both")
	check_eq(asked.free_name, "chair 2", "the name of the folder")
	check_eq(everything().size(), 6, "every model has its parts")
	var third := chair(outside.path_join("c"), "chair", 2.0)
	check_eq(await bring(third, "model", ProjectFiles.Answer.REPLACE), "assets/chair/chair.gltf", "replaced")
	check_eq(
		FileAccess.get_sha256(at("assets/chair/chair.bin")), FileAccess.get_sha256(outside.path_join("c/chair.bin")),
		"with its parts"
	)
	check_eq(everything().size(), 6, "nothing else is left")
	text(at("assets/chair/notes.txt"), "mine")
	check_eq(await bring(first, "model", ProjectFiles.Answer.KEEP_BOTH), "assets/chair 3/chair.gltf", "a strange file")
	check(asked.why_not_replace != "", "cannot be replaced")
	check(FileAccess.file_exists(at("assets/chair/notes.txt")), "the strange file stays")
	check_eq(errors, PackedStringArray(), "errors")
	end()


func test_parts_that_cannot_be_copied() -> void:
	begin()
	var bad := {
		"../shared/wood.png": ".glb", "C:/wood.png": ".glb", "/wood.png": ".glb",
		"https://example.com/wood.png": ".glb", "textures/../../wood.png": ".glb", "lost.png": "not found",
	}
	for uri: String in bad:
		var path := text(outside.path_join("bad.gltf"), JSON.stringify({"images": [{"uri": uri}]}))
		check_eq(await bring(path, "model"), "", uri)
		check(uri in errors[-1] and bad[uri] in errors[-1], "the link is named: %s" % errors[-1])
	check_eq(everything(), [], "nothing is copied")
	var data := text(outside.path_join("own.gltf"), JSON.stringify({
		"images": [{"uri": "data:image/png;base64,AAAA"}, {"uri": "wood%20one.png"}]
	}))
	image(outside.path_join("wood one.png"))
	check_eq(ProjectFiles.parts_of(data)["parts"], PackedStringArray(["wood one.png"]), "a name with a space")
	end()


func test_list_and_outside() -> void:
	begin()
	check_eq(files.list(), PackedStringArray(), "no folder")
	for name: String in ["b.png", "a.glb", "notes.txt", "x.cube", "sub/hero.vrm", "1/2/3/4/deep.png", "old.tmp/c.png", ".hidden.png"]:
		text(at("assets").path_join(name), "x")
	text(at("near.png"), "x")
	check_eq(
		files.list(), PackedStringArray(["assets/a.glb", "assets/b.png", "assets/x.cube", "assets/sub/hero.vrm"]), "list"
	)
	check_eq(files.list(Assets.IMAGE_EXTENSIONS), PackedStringArray(["assets/b.png"]), "of one kind")
	text(at("assets/new.png"), "x")
	check_eq(files.list(Assets.IMAGE_EXTENSIONS).size(), 2, "a new file is seen at once")
	var expected := {
		"": false, "assets/b.png": false, "builtin:models/christmas_tree.glb": false, at("near.png"): false,
		"../far.png": true, outside.path_join("a.png"): true,
	}
	for value: String in expected:
		check_eq(files.is_outside(value), expected[value], "outside: '%s'" % value)
	var shown: Array = []
	files.show_in_system = shown.append
	files.show_folder()
	open_project("b")
	AppCase._remove(at("assets"))
	files.show_folder()
	check_eq(shown, [at("assets"), base.path_join("p")], "the folder that opens")
	end()


func test_the_file_is_read_once() -> void:
	begin()
	var path := outside.path_join("tree.glb")
	DirAccess.copy_absolute(ProjectSettings.globalize_path(TREE), path)
	check_eq(await bring(path, "model"), "assets/tree.glb", "a model")
	check_eq(AssetCache.size(), 1, "one sample")
	DirAccess.remove_absolute(at("assets/tree.glb"))  # nobody needs the disk any more
	var first := Assets.load_model(at("assets/tree.glb"))
	var second := Assets.load_model(at("assets/tree.glb"))
	check(first != null and first != second, "copies")
	var meshes := [first, second].map(
		func(node: Node3D) -> Mesh: return node.find_children("*", "MeshInstance3D", true, false)[0].mesh
	)
	check(meshes[0] == meshes[1], "with common meshes")
	first.free()
	second.free()
	open_project("b")
	check_eq(AssetCache.size(), 0, "nothing is kept of a closed project")
	end()


## A tone of 440 Hz as a WAV file.
static func tone(path: String, seconds := 0.1, loud := 0.5) -> String:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var data := PackedByteArray()
	data.resize(int(seconds * 48000) * 2)
	for i in data.size() / 2:
		data.encode_s16(i * 2, int(sin(TAU * 440.0 * i / 48000) * loud * 32767))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = 48000
	stream.data = data
	stream.save_to_wav(path)
	return path


func test_sounds() -> void:
	begin()
	for name: String in ["beep.ogg", "beep.mp3"]:
		var source := ProjectSettings.globalize_path("res://tests/sounds").path_join(name)
		check_eq(await bring(source, "sound"), "assets/" + name, name)
		var stream := SoundFiles.stream(at("assets").path_join(name))
		check(stream != null and stream.get_length() > 0.15, "%s has a sound" % name)
	check_eq(await bring(tone(outside.path_join("bell.wav")), "sound"), "assets/bell.wav", "a WAV file")
	check_eq(Array(files.list()), ["assets/beep.mp3", "assets/beep.ogg", "assets/bell.wav"], "the list")
	check_eq(files.list(Assets.SOUND_EXTENSIONS).size(), 3, "of one kind")

	var bell := at("assets/bell.wav")
	check(SoundFiles.is_fresh(bell), "ready after the import")
	var first := SoundFiles.stream(bell)
	check(SoundFiles.stream(bell) == first, "read once")
	# The same size, and maybe the same second.
	await bring(tone(outside.path_join("b/bell.wav"), 0.1, 0.2), "sound", ProjectFiles.Answer.REPLACE)
	check(SoundFiles.stream(bell) != first, "the old sound is dropped")
	tone(bell, 0.3)
	check(absf(SoundFiles.stream(bell).get_length() - 0.3) < 0.01, "changed by another program")

	check_eq(errors, PackedStringArray(), "errors")
	for name: String in ["bad.wav", "bad.ogg", "bad.mp3"]:
		check_eq(await bring(text(outside.path_join(name), "not a sound"), "sound"), "", name)
		check(name in errors[-1] and "damaged" in errors[-1], "why: %s" % errors[-1])
	check_eq(await bring(image(outside.path_join("a.png")), "sound"), "", "a picture")
	check_eq(files.list().size(), 3, "nothing else is copied")
	open_project("b")
	check_eq(SoundFiles.size(), 0, "nothing is kept of a closed project")
	end()
