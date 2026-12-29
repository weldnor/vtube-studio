extends TestCase
## ProjectModel and ProjectStore, without any interface.

const PATH := "res://tests/test.vtube"
const FUTURE := {
	"id": "fog", "type": "Fog", "params": {"density": 0.1, "deep": {"a": [1.0, null]}}, "extra": "x"
}

var folder := OS.get_cache_dir().path_join("vtube-studio-model-%d" % OS.get_process_id())


func link(from: String, to: String) -> Dictionary:
	return {"from": Array(from.split(".")), "to": Array(to.split("."))}


## cam -> mask -> blur -> hat -> view
func sample(extra_nodes: Array = [], extra: Dictionary = {}) -> Dictionary:
	var data := {
		"format_version": 7,
		"name": "Test",
		"nodes":
		[
			{"id": "cam", "type": "CameraSource", "position": [0, 0]},
			{"id": "mask", "type": "PersonMask", "position": [100, 100]},
			{"id": "blur", "type": "BackgroundBlur", "params": {"radius": 5}, "position": [200, 0]},
			{"id": "hat", "type": "BackgroundBlur", "params": {"radius": 1.5}, "position": [300, 0]},
			{"id": "view", "type": "Output", "position": [400, 0]},
		],
		"links":
		[
			link("cam.video", "mask.video"),
			link("cam.video", "blur.video"),
			link("mask.mask", "blur.mask"),
			link("blur.video", "hat.video"),
			link("mask.mask", "hat.mask"),
			link("hat.video", "view.video"),
		],
	}
	data["nodes"].append_array(extra_nodes)
	return data.merged(extra, true)


func open(data: Dictionary = sample(), path: String = PATH) -> ProjectModel:
	var model := ProjectModel.new()
	check_eq(model.load_text(JSON.stringify(data, "", false), path), PackedStringArray(), "open")
	return model


func parse(text: String) -> Dictionary:
	return JSON.parse_string(text)


## Runs the command and checks that it is one step of the history.
func check_step(model: ProjectModel, name: String, command: Callable) -> void:
	var before := model.to_text()
	command.call()
	var after := model.to_text()
	check(before != after, "%s changes the project" % name)
	model.undo()
	check_eq(model.to_text(), before, "%s: undo" % name)
	model.redo()
	check_eq(model.to_text(), after, "%s: redo" % name)


func test_add_node() -> void:
	var model := open()
	check_step(model, "add", func() -> void: model.add_node("BackgroundBlur", Vector2(10.4, 20)))
	check_eq(model.node_type("background_blur"), "BackgroundBlur", "type")
	check_eq(model.node_position("background_blur"), Vector2(10, 20), "position")
	check_eq(model.param("background_blur", "radius"), 12.0, "default")
	check_eq(model.add_node("BackgroundBlur", Vector2.ZERO), "background_blur_2", "second id")
	check_eq(model.add_node("CameraSource", Vector2.ZERO), "", "only one camera")
	check_eq(model.add_node("Fog", Vector2.ZERO), "", "unknown type")
	model.free()


func test_remove_nodes_with_links() -> void:
	var model := open()
	check_step(model, "remove", func() -> void: model.remove_nodes(["blur", "mask"]))
	check_eq(Array(model.node_ids()), ["cam", "hat", "view"], "nodes")
	check_eq(model.links(), [link("hat.video", "view.video")], "links")
	model.undo()
	check_eq(model.links().size(), 6, "links are back")
	check_eq(model.param("blur", "radius"), 5.0, "parameters are back")
	model.free()


func test_dissolve_nodes_links_around_them() -> void:
	var model := open()
	check_step(model, "dissolve", func() -> void: model.dissolve_nodes(["blur"]))
	check_eq(Array(model.node_ids()), ["cam", "mask", "hat", "view"], "nodes")
	check(link("cam.video", "hat.video") in model.links(), "video goes around: %s" % [model.links()])
	check(link("mask.mask", "hat.mask") in model.links(), "other links stay")
	check_eq(model.links().size(), 4, "the mask of the blur is not linked anywhere")
	check(model.project != null, "the graph works: %s" % model.errors)
	model.undo()

	# Through several nodes in a row.
	model.dissolve_nodes(["blur", "hat"])
	check(link("cam.video", "view.video") in model.links(), "through both: %s" % [model.links()])
	model.undo()

	# Nothing goes through a node without the same port on both sides.
	model.dissolve_nodes(["mask"])
	check_eq(model.links().size(), 3, "only the links of the mask are gone: %s" % [model.links()])
	model.free()


func test_detach_nodes_keeps_them() -> void:
	var model := open()
	check_step(model, "detach", func() -> void: model.detach_nodes(["hat"]))
	check(model.node_ids().has("hat"), "the node stays")
	check(link("blur.video", "view.video") in model.links(), "video goes around: %s" % [model.links()])
	check(
		model.links().all(func(l: Dictionary) -> bool: return "hat" not in [l["from"][0], l["to"][0]]),
		"the node has no links"
	)
	check_eq(model.node_position("hat"), Vector2(300, 0), "and stays where it was")
	model.free()


func test_insert_node_into_a_link() -> void:
	var extra := [
		{"id": "grade", "type": "ColorCorrection", "position": [250, 0]},
		{"id": "invert", "type": "MaskInvert", "position": [150, 100]},
		{"id": "key", "type": "ColorKey", "position": [250, 100]},
		{"id": "tint", "type": "ColorCorrection", "position": [350, 100]},
	]
	var model := open(sample(extra))
	var into := link("blur.video", "hat.video")
	check_step(model, "insert", func() -> void: model.insert_node("grade", into))
	check(into not in model.links(), "the link is replaced: %s" % [model.links()])
	check(link("blur.video", "grade.video") in model.links(), "the source goes into the node")
	check(link("grade.video", "hat.video") in model.links(), "the node goes into the target")
	check_eq(model.links().size(), 7, "the optional mask of the node stays free")

	check_eq(
		model.insert_ports("invert", link("mask.mask", "blur.mask")),
		{"input": "mask", "output": "mask"},
		"a mask goes into a mask node"
	)
	check_eq(model.insert_ports("key", link("hat.video", "view.video")), {}, "its output does not fit")
	check_eq(model.insert_ports("tint", link("mask.mask", "hat.mask")), {}, "a mask in, video out")
	check_eq(model.insert_ports("blur", link("hat.video", "view.video")), {}, "a node with links")
	check_eq(model.insert_ports("key", link("cam.video", "view.video")), {}, "a link that is not there")
	var before := model.to_text()
	check(model.insert_node("key", link("hat.video", "view.video")) != "", "an error")
	check_eq(model.to_text(), before, "and no change")
	check_eq(Array(model.nodes_after("hat")), ["hat", "view"], "nodes after a node")
	model.free()


func test_remove_links() -> void:
	var model := open()
	var removed := [link("mask.mask", "hat.mask"), link("cam.video", "blur.video")]
	check_step(model, "remove links", func() -> void: model.remove_links(removed))
	check_eq(model.links().size(), 4, "links")
	check(removed.all(func(l: Dictionary) -> bool: return l not in model.links()), "the right ones")
	check_eq(model.node_ids().size(), 5, "nodes stay")
	model.free()


func test_move_nodes() -> void:
	var model := open()
	var moved: Array = []
	model.positions_changed.connect(func(ids: PackedStringArray) -> void: moved.append(Array(ids)))
	model.graph_changed.connect(func() -> void: moved.append("graph"))
	var command := func() -> void:
		model.move_nodes({"hat": Vector2(1, 2), "view": Vector2(400, 0)})
	check_step(model, "move", command)
	check_eq(moved, [["hat"], ["hat"], ["hat"]], "signals of do, undo and redo")
	model.free()


func test_connect_and_disconnect() -> void:
	var model := open()
	check_step(
		model, "disconnect", func() -> void: model.disconnect_input("hat", "video")
	)
	check(model.project == null and model.node_errors.has("hat"), "the open input is an error")
	check_step(
		model, "connect", func() -> void: model.connect_ports("cam", "video", "hat", "video")
	)
	check(model.project != null, "the graph works again: %s" % model.errors)

	# A busy input: the new link replaces the old one.
	check_step(
		model, "replace", func() -> void: model.connect_ports("blur", "video", "hat", "video")
	)
	check_eq(model.links().filter(func(l: Dictionary) -> bool: return l["to"] == ["hat", "video"]),
		[link("blur.video", "hat.video")], "one link")
	# One output feeds several inputs: the mask, the blur.
	check_eq(model.links().filter(func(l: Dictionary) -> bool: return l["from"][0] == "cam").size(),
		2, "links of the camera")
	model.free()


func test_wrong_connections_are_refused() -> void:
	var model := open()
	var before := model.to_text()
	for case: Array in [
		["mask", "mask", "hat", "video", "expects video"],
		["hat", "video", "mask", "video", "CameraSource"],
		["hat", "video", "blur", "video", "cycle"],
		["hat", "video", "hat", "video", "cycle"],
		["cam", "sound", "hat", "video", "no output"],
		["ghost", "video", "hat", "video", "unknown"],
	]:
		var error := model.connect_ports(case[0], case[1], case[2], case[3])
		check(case[4] in error, "%s: '%s'" % [case, error])
	check_eq(model.to_text(), before, "nothing changed")
	check(not model.can_undo(), "nothing to undo")
	model.free()


func test_set_param() -> void:
	var model := open()
	var edited: Array = []
	model.params_changed.connect(func(ids: PackedStringArray) -> void: edited.append(Array(ids)))
	check_step(model, "parameter", func() -> void: model.set_param("cam", "fov", 70))
	check_eq(edited, [["cam"], ["cam"], ["cam"]], "signals")
	check_eq(model.project.nodes["cam"].params["fov"], 70.0, "checked project")
	check("between" in model.set_param("cam", "fov", 500), "range")
	check("no parameter" in model.set_param("cam", "zoom", 1), "unknown")
	check_eq(model.param("cam", "fov"), 70.0, "unchanged")
	model.free()


func test_mute() -> void:
	var model := open()
	var command := func() -> void: model.set_muted(["blur", "hat", "cam", "view"], true)
	check_step(model, "mute", command)
	check(model.is_muted("blur"), "muted")
	check(not model.is_muted("cam") and not model.is_muted("view"), "these cannot be muted")
	check_eq(Array(model.project.analyses()), [], "analyses")
	check_step(model, "unmute", func() -> void: model.set_muted(["blur"], false))
	check(not model.node("blur").has("muted"), "no extra key in the file")
	model.free()


func test_duplicate() -> void:
	var model := open()
	var command := func() -> void: model.duplicate_nodes(["blur", "hat", "cam"], Vector2(20, 30))
	check_step(model, "duplicate", command)
	check_eq(model.param("hat_2", "radius"), 1.5, "parameters")
	check_eq(model.node_position("hat_2"), Vector2(320, 30), "position")
	check(link("blur_2.video", "hat_2.video") in model.links(), "the link between the copies")
	check_eq(model.links().size(), 7, "no other new links")
	check(model.node("cam_2").is_empty(), "only one camera")
	check_eq(Array(model.duplicate_nodes(["hat_2"], Vector2.ZERO)), ["hat_3"], "id of a copy")
	model.free()


func test_gesture_is_one_step() -> void:
	var model := open()
	var before := model.to_text()
	var seen: Array = []
	model.params_changed.connect(
		func(_ids: PackedStringArray) -> void: seen.append(model.param("blur", "radius"))
	)
	model.begin_gesture()
	for radius in range(6, 21):
		model.set_param("blur", "radius", radius)
	model.end_gesture()
	check_eq(seen.size(), 15, "every value is applied at once")
	model.undo()
	check_eq(model.to_text(), before, "one undo")
	check_eq(model.param("blur", "radius"), 5.0, "radius")
	check(not model.can_undo(), "nothing more to undo")
	model.redo()
	check_eq(model.param("blur", "radius"), 20.0, "redo")

	model.undo()
	model.begin_gesture()
	model.set_param("blur", "radius", 9)
	model.set_param("blur", "radius", 5)
	model.end_gesture()
	check(not model.can_undo() and not model.is_modified(), "dragged back")
	model.free()


func test_modified_flag_follows_the_saved_state() -> void:
	DirAccess.make_dir_recursive_absolute(folder)
	var path := folder.path_join("a.vtube")
	var model := open(sample(), path)
	check(not model.is_modified(), "just opened")
	model.set_param("blur", "radius", 6)
	check(model.is_modified(), "edited")
	check_eq(model.save(), "", "save")
	check(not model.is_modified(), "saved")
	model.undo()
	check(model.is_modified(), "undone after saving")
	model.set_param("blur", "radius", 7)
	check(model.is_modified(), "another branch of the history")
	model.free()
	DirAccess.remove_absolute(path)
	DirAccess.remove_absolute(folder)


func test_unknown_data_is_kept() -> void:
	var data := sample([FUTURE], {"author": {"name": "A", "year": 2026}})
	data["links"].append(link("fog.smoke", "hat.fog"))
	var model := open(data)
	check(model.project == null, "the graph has an error")
	check("unknown type 'Fog'" in model.node_errors["fog"][0], "it is on the node")
	model.set_param("blur", "radius", 8)
	model.move_nodes({"hat": Vector2(5, 5)})
	var saved := parse(model.to_text())
	check(FUTURE in saved["nodes"], "the node is the same: %s" % [saved["nodes"]])
	check_eq(saved["author"], parse(JSON.stringify(data["author"])), "top level")
	check(link("fog.smoke", "hat.fog") in saved["links"], "its link")
	check(link("fog.smoke", "hat.fog") in model.links(), "the editor sees the link")
	model.free()


func test_text_is_readable_and_exact() -> void:
	var data := sample(
		[], {"format_version": 7, "scenes": [], "output": {"width": 1280, "height": 720, "fps": 30}}
	)
	data["nodes"][3]["params"]["radius"] = 0.1
	var model := open(data)
	var text := model.to_text()
	check_eq(parse(text), parse(JSON.stringify(data)), "content")
	check('"width": 1280, ' in text, "integers stay integers")
	check('"radius": 0.1}' in text, "short fractions")
	check_eq(text.count("\n"), 5 + 6 + 10, "a line for each node and link:\n%s" % text)
	model.free()


func test_unreadable_files() -> void:
	var model := ProjectModel.new()
	check("line 1" in model.load_text("{", PATH)[0], "broken JSON")
	check("version 9" in model.load_text('{"format_version": 9, "nodes": []}', PATH)[0], "version")
	check("'links'" in model.load_text('{"format_version": 7, "nodes": [], "links": 1}', PATH)[0], "links")
	check("nowhere" in model.load_file("res://nowhere.vtube")[0], "missing file")
	model.free()


func test_interrupted_write_keeps_the_old_file() -> void:
	DirAccess.make_dir_recursive_absolute(folder)
	var path := folder.path_join("b.vtube")
	check_eq(ProjectStore.write(path, "old"), "", "first write")

	# The application died in the middle of writing.
	var partial := FileAccess.open(path + ".tmp", FileAccess.WRITE)
	partial.store_string("ne")
	partial.close()
	check_eq(FileAccess.get_file_as_string(path), "old", "after a crash")
	check_eq(ProjectStore.write(path, "new"), "", "the next write works")
	check_eq(FileAccess.get_file_as_string(path), "new", "new content")
	check(not FileAccess.file_exists(path + ".tmp"), "no temporary file is left")

	# The new content cannot be written at all.
	DirAccess.make_dir_absolute(path + ".tmp")
	check("cannot write" in ProjectStore.write(path, "newer"), "error text")
	check_eq(FileAccess.get_file_as_string(path), "new", "after an error")
	DirAccess.remove_absolute(path + ".tmp")
	DirAccess.remove_absolute(path)
	DirAccess.remove_absolute(folder)


func test_older_versions_are_saved_in_the_new_format() -> void:
	for version: int in [5, 6]:
		check_older_version(version)


func check_older_version(version: int) -> void:
	var model := ProjectModel.new()
	var scene := SceneRegistry.new_scene("main", "Main")
	var ball := {"id": "ball", "type": "model", "model": "builtin:models/christmas_tree.glb"}
	scene["objects"].append(ball)
	var data := {
		"format_version": version, "nodes": [{"id": "cam", "type": "CameraSource"}], "scenes": [scene]
	}
	check_eq(model.load_text(JSON.stringify(data), "C:/p/a.vtube"), PackedStringArray(), "open")
	check_eq(model.errors, PackedStringArray(), "it works")
	check(not model.is_modified(), "nothing to save")
	var object: Dictionary = model.project.scenes["main"]["objects"][-1]
	check_eq(
		[object["play"], object["speed"], object["motion"], object["appear"], object["appear_time"]],
		["loop", 1.0, "none", "fade", 0.2],
		"it looks as before"
	)
	check('"format_version": 7' in model.to_text(), "the new version")
	check("motion" not in model.to_text(), "defaults are not written")
	check_eq([object["script"], model.project.scenes["main"]["script"]], ["", ""], "no scripts")
	check("script" not in model.to_text(), "they are not written")
	model.free()


func test_version_4_is_not_an_unsaved_change() -> void:
	DirAccess.make_dir_recursive_absolute(folder)
	var path := folder.path_join("four.vtube")
	var recovery := folder.path_join("recovery")
	var text := (
		'{"format_version": 4, "nodes": [{"id": "cam", "type": "CameraSource"},'
		+ ' {"id": "view", "type": "Preview"}],'
		+ ' "links": [{"from": ["cam", "video"], "to": ["view", "video"]}], "scenes": []}'
	)
	ProjectStore.write(path, text)
	var model := ProjectModel.new()
	check_eq(model.load_file(path), PackedStringArray(), "open")
	check(model.project != null, "it works: %s" % model.errors)
	check(not model.is_modified(), "nothing to save")
	check_eq(FileAccess.get_file_as_string(path), text, "the file is the same")
	# A copy that the previous application left after a crash.
	ProjectStore.save_recovery(path, JSON.parse_string(text), {}, recovery)
	var copy := ProjectStore.load_recovery(path, recovery)
	check_eq(ProjectStore.to_text(copy["project"]), model.to_text(), "the copy is the same project")
	model.set_param("cam", "fov", 70)
	check_eq(model.save(), "", "save")
	check('"format_version": 7' in FileAccess.get_file_as_string(path), "saved in the new format")
	model.free()
	ProjectStore.clear_recovery(path, recovery)
	DirAccess.remove_absolute(recovery)
	DirAccess.remove_absolute(path)
	DirAccess.remove_absolute(folder)


func test_recovery_copy() -> void:
	DirAccess.make_dir_recursive_absolute(folder)
	var path := folder.path_join("c.vtube")
	var recovery := folder.path_join("recovery")
	var model := open(sample([FUTURE]), path)
	check_eq(model.save(), "", "save")
	var saved := FileAccess.get_file_as_string(path)
	check(ProjectStore.load_recovery(path, recovery).is_empty(), "nothing yet")
	model.set_param("blur", "radius", 33)
	check_eq(ProjectStore.save_recovery(path, model.state(), {"out": "out"}, recovery), "", "write")
	var edited := model.to_text()
	model.free()

	model = ProjectModel.new()
	model.load_file(path)
	var copy := ProjectStore.load_recovery(path, recovery)
	check_eq(copy.get("outputs"), {"out": "out"}, "running outputs")
	model.restore(copy["project"])
	check_eq(model.to_text(), edited, "the edits are back")
	check(model.is_modified(), "they are not saved")
	check_eq(FileAccess.get_file_as_string(path), saved, "the file is untouched")
	model.free()
	ProjectStore.clear_recovery(path, recovery)
	check(ProjectStore.load_recovery(path, recovery).is_empty(), "cleared")
	DirAccess.remove_absolute(recovery)
	DirAccess.remove_absolute(path)
	DirAccess.remove_absolute(folder)


const TREE := "builtin:models/christmas_tree.glb"


## The sample with two scenes: "main" has a tree with a gift in it, "other" is on the air too.
func open_scenes() -> ProjectModel:
	var main := SceneRegistry.new_scene("main", "Main")
	main["objects"].append_array(
		[
			{
				"id": "tree", "type": "model", "model": TREE, "position": [70, -60, -200.5],
				"rotation": [0, 90, 0], "scale": 2,
			},
			{"id": "gift", "type": "model", "model": TREE, "parent": "tree", "position": [10, 0, 0]},
			{"id": "sign", "type": "text"},
		]
	)
	var node := {"id": "show", "type": "SceneRender", "params": {"scene": "main"}}
	var data := sample([node], {"scenes": [main]})
	data["links"][5] = link("show.video", "view.video")
	data["links"].append_array([link("hat.video", "show.video"), link("mask.mask", "show.mask")])
	var model := open(data)
	check_eq(model.errors, PackedStringArray(), "errors")
	return model


func object_ids(model: ProjectModel, scene: String = "main") -> Array:
	return model.scenes.objects(scene).map(func(object: Dictionary) -> String: return object["id"])


## Where the object is in the scene.
func place(model: ProjectModel, id: String, heads: Dictionary = {}) -> Transform3D:
	var objects := {}
	for object: Dictionary in model.checked_scenes["main"]["objects"]:
		objects[object["id"]] = object
	return SceneMath.global(objects, id, heads)


func test_scene_commands() -> void:
	var model := open_scenes()
	var scenes := model.scenes
	var signals: Array = []
	model.graph_changed.connect(func() -> void: signals.append("graph"))
	model.scenes_changed.connect(func() -> void: signals.append("scenes"))
	check_step(model, "add", func() -> void: scenes.add_scene())
	check_eq(signals, ["scenes", "scenes", "scenes"], "the graph is the same")
	check_eq(Array(scenes.ids()), ["main", "scene"], "ids")
	check_eq(object_ids(model, "scene"), ["camera", "you", "head"], "a new scene")
	check(model.project != null, "no errors: %s" % model.errors)
	check_step(model, "rename", func() -> void: scenes.set_value("scene", "name", "Close"))
	check_eq(scenes.title("scene"), "Close", "title")
	check_step(model, "duplicate", func() -> void: scenes.duplicate_scene("main"))
	check_eq(Array(scenes.ids()), ["main", "main_2", "scene"], "next to the original")
	check_eq(object_ids(model, "main_2"), object_ids(model), "objects")
	check_step(model, "remove", func() -> void: scenes.remove_scene("main_2"))
	check("Scene node" in scenes.remove_scene("main"), "a scene on the air stays")
	check_step(model, "color", func() -> void: scenes.set_value("main", "background", "#102030"))
	check_step(model, "ambient", func() -> void: scenes.set_value("main", "ambient", 1))
	check_eq(model.project.scenes["main"]["ambient"], 1.0, "checked project")
	check("between" in scenes.set_value("main", "ambient", 99), "range")
	check("camera" in scenes.set_value("main", "camera", "tree"), "only a camera")
	model.free()


func test_scene_of_a_new_node() -> void:
	var model := open_scenes()
	model.scenes.add_scene()
	check_step(model, "add", func() -> void: model.add_node("SceneRender", Vector2.ZERO))
	check_eq(model.param("scene_render", "scene"), "scene", "the scene that nobody shows")
	check_step(model, "add", func() -> void: model.add_node("SceneRender", Vector2.ZERO))
	check_eq(model.param("scene_render_2", "scene"), "scene_2", "a new scene")
	check_eq(model.scenes.ids().size(), 3, "in the project")
	model.free()


func test_camera_of_a_node() -> void:
	var model := open_scenes()
	model.scenes.add_object("main", "camera", {"name": "Side"}, "side")
	model.scenes.add_scene()
	check_eq(
		model.scenes.cameras("main").map(func(item: Dictionary) -> String: return item["title"]),
		["Camera", "Side"], "for the list"
	)
	check_step(model, "camera", func() -> void: model.set_param("show", "camera", "side"))
	check_eq(model.project.nodes["show"].params["camera"], "side", "in the project")
	check_step(model, "remove", func() -> void: model.scenes.remove_object("main", "side"))
	check_eq(model.param("show", "camera"), "", "the active camera")
	check(model.project != null, "no errors: %s" % model.errors)
	model.undo()
	check_step(model, "scene", func() -> void: model.set_param("show", "scene", "scene"))
	check_eq(model.param("show", "camera"), "", "the other scene does not have it")
	check(model.project != null, "no errors: %s" % model.errors)
	model.free()


func test_object_commands() -> void:
	var model := open_scenes()
	var scenes := model.scenes
	check_step(
		model, "add", func() -> void: scenes.add_object("main", "light", {"position": [1, 2, 3]})
	)
	check_eq(object_ids(model).back(), "light", "added")
	check_eq(scenes.object_value("main", "light", "position"), [1.0, 2.0, 3.0], "values")
	check_eq(scenes.object_value("main", "light", "energy"), 1.0, "default")
	check_eq(scenes.add_object("main", "head", {"parent": "tree"}), "", "a head needs a webcam")
	check_step(
		model, "rename", func() -> void: scenes.set_object_value("main", "tree", "name", "Pine")
	)
	check_eq(scenes.object_title("main", "tree"), "Pine", "title")
	check_eq(scenes.object_title("main", "sign"), "sign", "without a name")
	check_step(
		model, "hide", func() -> void: scenes.set_object_value("main", "tree", "visible", false)
	)
	check_step(model, "duplicate", func() -> void: scenes.duplicate_object("main", "tree"))
	check_eq(
		object_ids(model),
		["camera", "you", "head", "tree", "gift", "tree_2", "gift_2", "sign", "light"],
		"with the branch"
	)
	check_eq(scenes.object_value("main", "gift_2", "parent"), "tree_2", "the copy of the gift")
	check_eq(scenes.object_value("main", "gift", "parent"), "tree", "the gift")
	check_step(model, "remove", func() -> void: scenes.remove_object("main", "tree"))
	check("gift" not in object_ids(model) and "gift_2" in object_ids(model), "only this branch")
	check("between" in scenes.set_object_value("main", "tree_2", "scale", 0), "range")
	check("no field" in scenes.set_object_value("main", "tree_2", "colour", 1), "unknown field")
	check("no field" in scenes.set_object_value("main", "ghost", "scale", 1), "unknown object")
	model.free()


func test_another_model_has_other_clips() -> void:
	var model := open_scenes()
	model.scenes.set_object_value("main", "tree", "animation", "blink")
	model.scenes.set_object_value("main", "tree", "model", "builtin:hats/santa_hat.glb")
	check_eq(model.scenes.object_value("main", "tree", "animation"), "", "no clip")
	model.free()


func test_last_camera_stays() -> void:
	var model := open_scenes()
	var scenes := model.scenes
	var before := model.to_text()
	check_eq(scenes.remove_object("main", "camera"), SceneModel.LAST_CAMERA, "why")
	check_eq(scenes.move_object("main", "camera", "tree"), "", "a camera in a branch")
	check_eq(scenes.remove_object("main", "tree"), SceneModel.LAST_CAMERA, "with the branch")
	model.undo()
	check_eq(model.to_text(), before, "nothing changed")
	check_eq(scenes.add_object("main", "camera"), "camera_2", "a second one")
	check_step(model, "remove", func() -> void: scenes.remove_object("main", "camera"))
	check_eq(scenes.value("main", "camera"), "camera_2", "the other one is shown")
	check(model.project != null, "no errors: %s" % model.errors)
	model.free()


func test_object_stays_in_place_in_another_parent() -> void:
	var model := open_scenes()
	var scenes := model.scenes
	var before := place(model, "gift")
	check(before.origin.is_equal_approx(Vector3(70, -60, -220.5)), "in the tree: %s" % before)
	check_step(model, "out", func() -> void: scenes.move_object("main", "gift", ""))
	check(place(model, "gift").is_equal_approx(before), "outside: %s" % place(model, "gift"))
	check(not scenes.object("main", "gift").has("parent"), "no parent")
	# Into a head that the tracker has turned and moved.
	var basis := Basis.from_euler(Vector3(0.2, 0.5, -0.1)).scaled(Vector3.ONE * 1.3)
	var heads := {"head": Transform3D(basis, Vector3(5, 10, 0))}
	check_step(model, "in", func() -> void: scenes.move_object("main", "gift", "head", "", heads))
	var after := place(model, "gift", heads)
	check(after.origin.distance_to(before.origin) < 0.01, "on the head: %s" % after)
	check(after.basis.x.distance_to(before.basis.x) < 0.001, "turned the same way")
	check(model.project != null, "no errors: %s" % model.errors)

	check("itself" in scenes.move_object("main", "tree", "tree"), "into itself")
	scenes.move_object("main", "gift", "tree")
	var text := model.to_text()
	check("itself" in scenes.move_object("main", "tree", "gift"), "into its child")
	check("mixed" in scenes.move_object("main", "sign", "tree"), "a text in a tree")
	check("Webcam" in scenes.move_object("main", "head", ""), "a head without a webcam")
	check_eq(model.to_text(), text, "nothing changed")
	check_step(model, "order", func() -> void: scenes.move_object("main", "tree", "", "camera"))
	check_eq(object_ids(model)[0], "tree", "first")
	model.free()


func test_object_drag_is_one_step() -> void:
	var model := open_scenes()
	var before := model.to_text()
	model.begin_gesture()
	for i in range(1, 11):
		model.scenes.set_object_value("main", "tree", "scale", 1 + i / 10.0)
	model.end_gesture()
	check_eq(model.scenes.object_value("main", "tree", "scale"), 2.0, "scale")
	check(not model.can_undo(), "dragged back to 2")
	model.scenes.set_object_value("main", "tree", "scale", 3)
	model.undo()
	check_eq(model.to_text(), before, "one undo")
	model.free()


func test_mistakes_of_objects_are_repaired_one_by_one() -> void:
	var scene := SceneRegistry.new_scene("main", "Main")
	scene["objects"].append_array(
		[{"id": "a", "type": "light", "scale": "x"}, {"id": "b", "type": "light", "scale": "y"}]
	)
	var model := open(sample([], {"scenes": [scene]}))
	check_eq(model.scene_problems.size(), 2, "two objects")
	check_eq(model.scenes.set_object_value("main", "a", "scale", 2), "", "the first one")
	check_eq(model.scene_problems.size(), 1, "the second one is left")
	check(model.checked_scenes.has("main"), "the editor can show it")
	model.free()


func test_every_object_has_its_line() -> void:
	var model := open_scenes()
	var text := model.to_text()
	var lines := text.split("\n")
	for id: String in ["camera", "tree"]:
		var found := Array(lines).filter(
			func(line: String) -> bool: return line.begins_with('      {"id": "%s", ' % id)
		)
		check_eq(found.size(), 1, "a line for '%s' in\n%s" % [id, text])
	var again := ProjectModel.new()
	check_eq(again.load_text(text, PATH), PackedStringArray(), "load again")
	check(again.state() == model.state(), "the same state")
	again.free()
	model.free()


func test_frames() -> void:
	var model := open()
	var seen: Array = []
	model.graph_changed.connect(func() -> void: seen.append("graph"))
	model.frames_changed.connect(func() -> void: seen.append("frames"))
	check_eq(model.frame_nodes([]), "", "nothing to frame")
	check_step(model, "frame", func() -> void: model.frame_nodes(["mask", "blur"]))
	check_eq(seen, ["frames", "frames", "frames"], "the renderer is not disturbed")
	check_step(model, "title", func() -> void: model.set_frame_value("frame", "title", "Background"))
	check_step(model, "color", func() -> void: model.set_frame_value("frame", "color", "blue"))
	var expected := {"id": "frame", "title": "Background", "color": "blue", "nodes": ["mask", "blur"]}
	check_eq(model.frames(), [expected], "the frame")
	var again := open()
	again.load_text(model.to_text(), PATH)
	check_eq(again.frames(), [expected], "saved and opened")
	again.free()

	check_step(model, "add", func() -> void: model.add_to_frame("frame", ["hat", "blur"]))
	check_eq(model.frame("frame")["nodes"], ["mask", "blur", "hat"], "added once")
	check_eq(model.frame_nodes(["hat"]), "frame_2", "another frame")
	check_eq(model.frame("frame")["nodes"], ["mask", "blur"], "a node has one frame")
	check_step(model, "take out", func() -> void: model.remove_from_frames(["hat", "blur"]))
	check_eq(model.frames().size(), 1, "an empty frame disappears")
	check_step(model, "copy", func() -> void: model.duplicate_nodes(["mask"], Vector2.ONE))
	check_eq(model.frame("frame")["nodes"], ["mask", "mask_2"], "a copy stays in the frame")
	var command := func() -> void: model.duplicate_nodes(["mask", "mask_2"], Vector2.ONE, ["frame"])
	check_step(model, "copy of the frame", command)
	check_eq(model.frame("frame_2")["nodes"], ["mask_3", "mask_4"], "with its nodes")
	check_step(model, "remove the frame", func() -> void: model.remove_nodes([], ["frame"]))
	check(not model.node("mask").is_empty(), "the nodes stay")
	model.remove_nodes(["mask_3", "mask_4"])
	check_eq(model.frames(), [], "gone with its last node")
	model.free()


func test_broken_frames_do_not_matter() -> void:
	var frames := [
		7, {"id": "a"}, {"id": "b", "nodes": ["no", 1]}, {"id": "c", "color": 5, "nodes": ["cam"]},
		{"id": "d", "nodes": ["cam"]},
	]
	var model := open(sample([], {"frames": frames}))
	check_eq(model.frames(), [{"id": "c", "title": "", "color": "gray", "nodes": ["cam"]}], "frames")
	check(model.project != null, "no errors: %s" % model.errors)
	model.free()


func test_output_format() -> void:
	var model := open()
	check_step(
		model, "format", func() -> void: model.set_output_format(Vector2i(1920, 1080), 60)
	)
	check_eq(model.project.size, Vector2i(1920, 1080), "size")
	check_eq(int(model.project.fps), 60, "FPS")
	var before := model.to_text()
	check(model.set_output_format(Vector2i(1, 1080), 60) != "", "too small")
	check_eq(model.to_text(), before, "nothing has changed")
	model.free()


func test_all_uses_of_files_are_found() -> void:
	var state := {
		"nodes": [
			{"id": "photo", "type": "ImageSource", "params": {"image": "assets/photo.png"}},
			{"id": "color", "type": "ApplyLut", "params": {"lut": "assets/warm.cube"}},
			{"id": "empty", "type": "ImageSource"},
		],
		"scenes": [{
			"id": "main", "script": "scripts/main.lua",
			"objects": [
				{"id": "gift", "type": "model", "model": "assets/gift.glb", "script": "scripts/gift.lua"},
				{"id": "me", "type": "avatar", "avatar": "assets/me.vrm", "pose": "assets/sit.vrma"},
				{"id": "logo", "type": "image", "image": "C:/far/logo.png"},
				{"id": "snow", "type": "particles", "image": "assets/leaf.png"},
			],
		}],
		"events": [{"id": "night", "actions": [
			{"type": "signal", "name": "x"},
			{"type": "node", "node": "photo", "values": {"image": "assets/night.png", "fit": "cover"}},
			{"type": "node", "node": "color", "values": {"lut": "assets/night.cube"}},
			{"type": "sound", "file": "assets/bell.ogg", "volume": -6}, {"type": "sound"},
			{"type": "pose", "scene": "main", "object": "me", "pose": "assets/wave.vrma"},
		]}],
	}
	var found := AssetUsage.of(state)
	var paths := {}
	for usage in found:
		paths[usage.path] = [
			usage.kind, usage.node, usage.param, usage.scene, usage.object, usage.field, usage.event,
			usage.action,
		]
		check(usage.place != "" and not usage.is_part, "the place of %s" % usage.path)
	check_eq(paths, {
		"assets/photo.png": ["image", "photo", "image", "", "", "", "", -1],
		"assets/warm.cube": ["lut", "color", "lut", "", "", "", "", -1],
		"scripts/main.lua": ["script", "", "", "main", "", "script", "", -1],
		"assets/gift.glb": ["model", "", "", "main", "gift", "model", "", -1],
		"scripts/gift.lua": ["script", "", "", "main", "gift", "script", "", -1],
		"assets/me.vrm": ["avatar", "", "", "main", "me", "avatar", "", -1],
		"assets/sit.vrma": ["pose", "", "", "main", "me", "pose", "", -1],
		"C:/far/logo.png": ["image", "", "", "main", "logo", "image", "", -1],
		"assets/leaf.png": ["image", "", "", "main", "snow", "image", "", -1],
		"assets/night.png": ["image", "photo", "image", "", "", "", "night", 1],
		"assets/night.cube": ["lut", "color", "lut", "", "", "", "night", 2],
		"assets/bell.ogg": ["sound", "", "", "", "", "file", "night", 3],
		"assets/wave.vrma": ["pose", "", "", "", "", "pose", "night", 5],
	}, "all places")
	check_eq(found.size(), paths.size(), "each once, and nothing for an empty value")
	var kinds := found.map(func(usage: AssetUsage) -> String: return usage.kind)
	for kind: String in Assets.FILE_KINDS:
		check(kind in kinds, "the kind '%s'" % kind)
	for usage in found:
		usage.set_in(state, "new/" + usage.path.get_file())
	check(
		AssetUsage.of(state).all(func(usage: AssetUsage) -> bool: return usage.path.begins_with("new/")),
		"every place takes another path"
	)

	var broken := {
		"nodes": [
			5, {"id": "a"}, {"id": "b", "type": "Fog"}, {"id": "c", "type": "ImageSource", "params": 7},
			{"id": "d", "type": "ImageSource", "params": {"image": 5}},
		],
		"scenes": [{"id": "s", "script": [], "objects": 3}, {"id": "t", "objects": [{"id": "x"}, null]}],
		"events": [
			{"id": "e"}, {"id": "f", "actions": [
				1, {"type": "node"}, {"type": "node", "node": "no", "values": {}},
				{"type": "node", "node": ["d"], "values": {"image": "a.png"}},
				{"type": "node", "node": "d", "values": 5}, {"type": ["node"]}, {"type": "sound", "file": 5},
			]},
		],
	}
	check_eq(AssetUsage.of(broken).size(), 0, "a malformed project")
	check_eq(AssetUsage.of({"nodes": 1, "scenes": null}).size(), 0, "an empty project")


func test_parts_of_a_model_are_used_where_it_is() -> void:
	var chair := folder.path_join("assets/chair")
	DirAccess.make_dir_recursive_absolute(chair.path_join("textures"))
	var json := {
		"asset": {"version": "2.0"}, "buffers": [{"uri": "chair.bin", "byteLength": 4}],
		"images": [{"uri": "textures/wood.png"}],
	}
	var files := {
		"chair.gltf": JSON.stringify(json), "chair.bin": "abcd", "textures/wood.png": "not read",
	}
	for file: String in files:
		check_eq(ProjectStore.write(chair.path_join(file), files[file]), "", "write")
	var object := {"id": "chair", "type": "model", "model": "assets/chair/chair.gltf"}
	var lost := {"id": "lost", "type": "model", "model": "assets/no.gltf"}
	var state := {"nodes": [], "scenes": [{"id": "main", "objects": [object, lost]}]}
	var found := AssetUsage.with_parts(AssetUsage.of(state), folder)
	var parts := {}
	for usage in found:
		check_eq(usage.is_part, usage.path.get_extension() != "gltf", "is a part: %s" % usage.path)
		parts[usage.path] = usage.object
	check_eq(parts, {
		"assets/chair/chair.gltf": "chair", "assets/chair/chair.bin": "chair",
		"assets/chair/textures/wood.png": "chair", "assets/no.gltf": "lost",
	}, "the same place")
	for file: String in files:
		DirAccess.remove_absolute(chair.path_join(file))
	for path: String in ["assets/chair/textures", "assets/chair", "assets"]:
		DirAccess.remove_absolute(folder.path_join(path))


func test_sound_nodes_are_saved_unchanged() -> void:
	var data := sample([
		{"id": "mic", "type": "AudioMicrophone", "position": [0, 300]},
		{
			"id": "pitch", "type": "AudioPitchShift", "position": [100, 300], "params": {"semitones": 3},
			"links": [{"field": "semitones", "channel": "smile", "from": [0, 1], "to": [0, 4]}],
		},
		{"id": "mix", "type": "AudioMix", "position": [200, 300], "params": {"volume_b": -6}},
		{"id": "voice", "type": "AudioOutput", "position": [300, 300]},
	])
	data["links"].append_array(
		[link("mic.audio", "pitch.audio"), link("pitch.audio", "mix.b"), link("mix.audio", "voice.audio")]
	)
	data["scenes"] = []
	var model := open(data)
	check_eq(model.errors, PackedStringArray(), "errors")
	check_eq(parse(model.to_text()), parse(JSON.stringify(data)), "the same file")
	model.free()


func test_links_of_parameters() -> void:
	var model := open(sample([{"id": "pitch", "type": "AudioPitchShift"}]))
	var signals: Array = []
	model.graph_changed.connect(func() -> void: signals.append("graph"))
	model.params_changed.connect(func(ids: PackedStringArray) -> void: signals.append(Array(ids)))
	var wanted := NodeLinks.suggest("AudioPitchShift", "semitones", "smile")
	check_step(
		model, "link", func() -> void: check_eq(model.set_param_link("pitch", "semitones", wanted), "", "link")
	)
	check_eq(signals, [["pitch"], ["pitch"], ["pitch"]], "only parameters changed")
	model.set_param_link("pitch", "semitones", wanted)
	check_eq(model.param_links("pitch").size(), 1, "linked")
	check(model.set_param_link("pitch", "semitones", {"field": "semitones", "channel": "x"}) != "", "refused")
	check(model.set_param_link("blur", "radius", wanted.merged({"field": "radius"}, true)) != "", "a video node")
	model.set_param_link("pitch", "semitones", {})
	check(not model.node("pitch").has("links"), "nothing is left")
	model.free()
