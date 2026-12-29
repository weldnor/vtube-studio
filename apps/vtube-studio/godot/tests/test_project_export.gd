extends TestCase
## The archive of a project.

const Files := preload("res://tests/test_project_files.gd")
const TREE := "builtin:models/christmas_tree.glb"

var help := Files.new()  # its files and folders
var model: ProjectModel


func begin(name := "Το στριμ") -> void:
	help.tree = tree
	help.begin()
	model = help.model
	load_project([], [], name)


func end() -> void:
	failures.append_array(help.failures)
	help.end()


func load_project(objects: Array, events: Array = [], name := "Το στριμ") -> void:
	var scene := SceneRegistry.new_scene("main", "Living room")
	scene["objects"].append_array(objects)
	model.load_text(JSON.stringify({
		"format_version": 7, "nodes": [{"id": "pic", "type": "ImageSource"}], "links": [], "scenes": [scene],
		"events": events,
	}), help.base.path_join("p/%s.vtube" % name))


func paths(plan: ProjectExport) -> Array:
	var result := plan.entries.map(func(entry: ProjectExport.Entry) -> String: return entry.path)
	result.sort()
	return result


func written(plan: ProjectExport, target: String) -> ProjectExport.Job:
	var job := plan.start(target)
	check(await until(job.is_over), "written")
	job.join()
	return job


func unpack(archive: String, folder: String) -> PackedStringArray:
	var reader := ZIPReader.new()
	check_eq(reader.open(archive), OK, "the archive opens")
	var names := PackedStringArray(
		Array(reader.get_files()).filter(func(name: String) -> bool: return not name.ends_with("/"))
	)
	for name in names:
		DirAccess.make_dir_recursive_absolute(folder.path_join(name).get_base_dir())
		var file := FileAccess.open(folder.path_join(name), FileAccess.WRITE)
		file.store_buffer(reader.read_file(name))
		file.close()
	reader.close()
	return names


func test_files_and_paths() -> void:
	begin()
	var inside := help.image(help.at("assets/gift.png"))
	var other := help.image(help.outside.path_join("gift.png"), Color.BLUE)
	var chair := help.chair(help.outside.path_join("c"))
	help.chair(help.at("assets/seat"), "seat")
	for name: String in ["logo.png", "flag.png", "cheer.png"]:
		help.image(help.at("assets").path_join(name))
	help.text(help.at("scripts/wave.lua"), "-- a\nlocal a = \"assets/flag.png\"\nlocal b = 'C:/Users/me/x.png'\n")
	help.text(help.at("scripts/sub/spare.lua"), "local c = \"~/y.GLB\" -- \"/etc/passwd\"")
	help.text(help.at("Letter.txt"), "private")
	load_project([
		{"id": "a", "type": "image", "image": "assets/gift.png"},
		{"id": "b", "type": "image", "image": other},
		{"id": "b2", "type": "image", "image": other},
		{"id": "c", "type": "model", "model": chair},
		{"id": "d", "type": "model", "model": help.at("assets/seat/seat.gltf")},
		{"id": "e", "type": "model", "model": TREE, "script": "scripts/wave.lua"},
	], [{"id": "ev", "trigger": {"type": "key", "key": "F9"},
		"actions": [{"type": "node", "node": "pic", "values": {"image": "assets/cheer.png"}}]}])
	var before := model.to_text()
	var on_disk := help.everything()
	var plan := ProjectExport.new(model, {help.at("scripts/wave.lua"): "-- new\n\"assets/flag.png\"\n'C:/Users/me/x.png'"})
	check_eq(plan.problems.map(str), [], "problems")
	check_eq(paths(plan), [
		"assets/chair/chair.bin", "assets/chair/chair.gltf", "assets/chair/textures/wood.png",
		"assets/cheer.png", "assets/flag.png", "assets/gift 2.png", "assets/gift.png",
		"assets/seat/seat.bin", "assets/seat/seat.gltf", "assets/seat/textures/wood.png",
		"scripts/sub/spare.lua", "scripts/wave.lua", "Το στριμ.vtube",
	], "the files")
	check_eq(plan.left_out, PackedStringArray(["assets/logo.png"]), "left out")
	check_eq(plan.warnings.map(func(w: ProjectExport.Warning) -> Array: return [w.script_name, w.line, w.path]),
		[["spare.lua", 1, "~/y.GLB"], ["wave.lua", 3, "C:/Users/me/x.png"]] if plan.warnings[0].script_name == "spare.lua"
		else [["wave.lua", 3, "C:/Users/me/x.png"], ["spare.lua", 1, "~/y.GLB"]], "paths in scripts")
	check(plan.has_models, "a reminder about models")
	check(not help.base in plan.entries[0].text, "no full paths: %s" % plan.entries[0].text)
	check_eq(model.to_text(), before, "the project is the same")

	var target := help.base.path_join("out/Αρχειο.zip")
	DirAccess.make_dir_recursive_absolute(target.get_base_dir())
	help.text(target, "an old archive")
	var job := await written(plan, target)
	check_eq(job.error, "", "error")
	check_eq(job.written, job.total, "the progress")
	check_eq(DirAccess.get_files_at(target.get_base_dir()), PackedStringArray(["Αρχειο.zip"]), "no temporary files")
	check_eq(help.everything(), on_disk, "the folder of the project is the same")
	var away := help.base.path_join("away")
	var names := unpack(target, away)
	check(Array(names).all(func(name: String) -> bool: return name.begins_with("Το στριμ/")), "one folder: %s" % names)
	check_eq(FileAccess.get_file_as_string(away.path_join("Το στριμ/scripts/wave.lua")).left(6), "-- new", "unsaved code")
	DirAccess.rename_absolute(help.base.path_join("p"), help.base.path_join("gone"))
	DirAccess.rename_absolute(help.outside, help.base.path_join("gone2"))
	var next := ProjectModel.new()
	check_eq(next.load_file(away.path_join("Το στριμ/Το στριμ.vtube")), PackedStringArray(), "it opens")
	check_eq(next.scene_problems.map(str), [], "every file is found")
	check_eq(next.scenes.object_value("main", "b", "image"), "assets/gift 2.png", "the other gift")
	check_eq(next.scenes.object_value("main", "b2", "image"), "assets/gift 2.png", "one copy for both")
	var pixel := Image.load_from_file(away.path_join("Το στριμ/assets/gift 2.png")).get_pixel(1, 1)
	check_eq(pixel, Color.BLUE, "with its own content")
	next.free()
	DirAccess.rename_absolute(help.base.path_join("gone"), help.base.path_join("p"))
	check(FileAccess.file_exists(inside), "the original stays")
	end()


func test_samples_of_a_voice() -> void:
	begin()
	var voice := Files.tone(help.outside.path_join("me.wav"))
	Files.tone(help.at("assets/bell.wav"))
	var load_with := func(links: Array) -> ProjectExport:
		model.load_text(JSON.stringify({
			"format_version": 7, "nodes": [
				{"id": "voice", "type": "AudioFile", "params": {"file": voice}},
				{"id": "bell", "type": "AudioFile", "params": {"file": "assets/bell.wav"}},
				{"id": "changer", "type": "AudioVoice"},
			], "links": links, "scenes": [], "events": [],
		}), help.base.path_join("p/a.vtube"))
		return ProjectExport.new(model)
	var to_sample := {"from": ["voice", "audio"], "to": ["changer", "sample"]}
	var played := {"from": ["bell", "audio"], "to": ["changer", "audio"]}
	var plan: ProjectExport = load_with.call([to_sample, played])
	check_eq(plan.samples, PackedStringArray(["assets/me.wav"]), "only the voice")
	check("assets/me.wav" in paths(plan), "it is in the archive")
	var dialog := ExportDialog.new(plan)
	var texts := func(window: ExportDialog) -> String:
		return "\n".join(window.find_children("*", "Label", true, false).map(func(l: Label) -> String: return l.text))
	check("Recording of a voice\nassets/me.wav\nWhoever gets the project" in texts.call(dialog), texts.call(dialog))
	dialog.free()
	plan = load_with.call([played])
	check_eq(plan.samples, PackedStringArray(), "a file that is only played")
	dialog = ExportDialog.new(plan)
	check(not "Recording" in texts.call(dialog), "no note")
	dialog.free()
	end()


func test_missing_files() -> void:
	begin()
	var bad := help.text(help.outside.path_join("bad.gltf"), JSON.stringify({"images": [{"uri": "../x.png"}]}))
	load_project([
		{"id": "a", "type": "model", "name": "Gift", "model": "assets/gift.glb"},
		{"id": "b", "type": "model", "name": "Bad", "model": bad},
		{"id": "c", "type": "text", "name": "Hi", "script": "scripts/no.lua"},
	])
	var found := ProjectExport.new(model).problems.map(str)
	check_eq(found.size(), 3, "problems: %s" % [found])
	check_eq(found[0], "Hi in Living room: scripts/no.lua" if "Hi" in found[0] else "Gift in Living room: assets/gift.glb", "the owner")
	check("../x.png" in str(found), "a part of a model")
	end()


func test_cancel_and_errors() -> void:
	begin()
	help.big("hero.glb")
	DirAccess.make_dir_recursive_absolute(help.at("assets"))
	DirAccess.rename_absolute(help.outside.path_join("hero.glb"), help.at("assets/hero.glb"))
	load_project([{"id": "a", "type": "model", "model": "assets/hero.glb"}])
	var out := help.base.path_join("out")
	DirAccess.make_dir_recursive_absolute(out)
	var target := help.text(out.path_join("a.zip"), "old")
	var plan := ProjectExport.new(model)
	var job := plan.start(target)
	check(await until(func() -> bool: return job.written > 0), "started")
	job.is_cancelled = true
	check(await until(job.is_over), "stops")
	job.join()
	check_eq(DirAccess.get_files_at(out), PackedStringArray(["a.zip"]), "nothing is left")
	check_eq(FileAccess.get_file_as_string(target), "old", "the old archive stays")
	DirAccess.remove_absolute(help.at("assets/hero.glb"))
	job = await written(plan, target)
	check("hero.glb" in job.error, "the file is named: %s" % job.error)
	check_eq(DirAccess.get_files_at(out), PackedStringArray(["a.zip"]), "nothing is left")
	check_eq(FileAccess.get_file_as_string(target), "old", "the old archive stays")
	job = await written(plan, out.path_join("no/such/folder.zip"))
	check(job.error != "", "cannot write")
	end()


func test_a_project_in_a_common_folder() -> void:
	begin("Old")
	help.text(help.at("Taxes.png"), "private")
	help.text(help.at("Other.vtube"), "{}")
	help.image(help.at("near.png"))
	load_project([{"id": "a", "type": "image", "image": "near.png"}], [], "Old")
	check_eq(paths(ProjectExport.new(model)), ["Old.vtube", "near.png"], "only what it uses")
	end()


func test_sounds_of_events_and_scripts() -> void:
	begin("Party")
	Files.tone(help.at("assets/bell.wav"))
	Files.tone(help.at("assets/spare.wav"))
	var far := Files.tone(help.outside.path_join("bell.wav"), 0.2)
	help.text(help.at("assets/hello.ogg"), "x")
	help.text(help.at("scripts/a.lua"), "sound.play('assets/hello.ogg')\nsound.play('C:/far/x.mp3')")
	var trigger := {"type": "key", "key": "F9"}
	load_project([{"id": "a", "type": "text", "script": "scripts/a.lua"}], [
		{"id": "near", "trigger": trigger, "actions": [{"type": "sound", "file": "assets/bell.wav"}]},
		{"id": "far", "trigger": {"type": "smile"}, "actions": [{"type": "sound", "file": far}]},
	], "Party")
	var plan := ProjectExport.new(model)
	check_eq(plan.problems.map(str), [], "problems")
	check_eq(
		paths(plan), ["Party.vtube", "assets/bell 2.wav", "assets/bell.wav", "assets/hello.ogg", "scripts/a.lua"],
		"the files"
	)
	check_eq(plan.left_out, PackedStringArray(["assets/spare.wav"]), "left out")
	check_eq(
		plan.warnings.map(func(w: ProjectExport.Warning) -> String: return w.path), ["C:/far/x.mp3"],
		"a path in a script"
	)
	var texts := plan.entries.map(func(entry: ProjectExport.Entry) -> String: return entry.text)
	check(texts.any(func(text: String) -> bool: return "assets/bell 2.wav" in text), "the new path")
	end()
