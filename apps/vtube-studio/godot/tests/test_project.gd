extends TestCase

const CAMERA := {"id": "cam", "type": "CameraSource"}
const MASK := {"id": "mask", "type": "PersonMask"}
const BLUR := {"id": "blur", "type": "BackgroundBlur"}
const HAT := {"id": "hat", "type": "SceneRender", "params": {"scene": "hats"}}
const OUTPUT := {"id": "view", "type": "Output"}


func link(from: String, to: String) -> Dictionary:
	return {"from": Array(from.split(".")), "to": Array(to.split("."))}


func with_params(node: Dictionary, params: Dictionary) -> Dictionary:
	return node.merged({"params": params})


func load_graph(nodes: Array, links: Array, extra: Dictionary = {}) -> Dictionary:
	var data := {
		"format_version": 7, "nodes": nodes, "links": links,
		"scenes": [scene([], {"id": "hats"}), scene([], {"id": "more"})],
	}
	return load_data(JSON.stringify(data.merged(extra, true)))


func load_data(text: String, path: String = "res://tests/test.vtube") -> Dictionary:
	var loader := ProjectLoader.new()
	var project := loader.load_text(text, path)
	check_eq(project == null, not loader.errors.is_empty(), "project or errors")
	return {"project": project, "errors": loader.errors}


## Exactly these errors, in any order; each is given as a list of parts of the text.
func check_errors(result: Dictionary, expected: Array) -> void:
	var errors: PackedStringArray = result["errors"]
	check_eq(errors.size(), expected.size(), "number of errors in %s" % errors)
	for parts: Array in expected:
		var found := false
		for error in errors:
			found = found or parts.all(func(part: String) -> bool: return part in error)
		check(found, "no error with %s in %s" % [parts, errors])


func test_registry_has_all_mvp_nodes() -> void:
	var ports := {}
	for type: String in NodeRegistry.TYPES:
		var spec: Dictionary = NodeRegistry.TYPES[type]
		ports[type] = [spec["inputs"].keys(), spec["outputs"].keys()]
		for key: String in spec["params"]:
			var param: Dictionary = spec["params"][key]
			var error := ParamSpec.check(param, param["default"])
			if param["kind"] == "scene":
				error = ""  # a new node gets a scene, see `ProjectModel.add_node`
			if param["kind"] in ["image", "lut", "sound"]:
				error = ""  # the user chooses a file
			check_eq(error, "", "default of %s.%s" % [type, key])
	var expected := {
		"CameraSource": [[], ["video"]],
		"ImageSource": [[], ["video"]],
		"PersonMask": [["video"], ["mask"]],
		"ShapeMask": [[], ["mask"]],
		"AlphaMask": [["video"], ["mask"]],
		"MaskInvert": [["mask"], ["mask"]],
		"MaskCombine": [["mask", "other"], ["mask"]],
		"BackgroundBlur": [["video", "mask"], ["video"]],
		"Blend": [["video", "overlay", "mask"], ["video"]],
		"Transform": [["video"], ["video"]],
		"ColorSource": [[], ["video"]],
		"ColorCorrection": [["video", "mask"], ["video"]],
		"ApplyLut": [["video", "mask"], ["video"]],
		"ColorKey": [["video"], ["mask"]],
		"SceneRender": [["video", "mask"], ["video"]],
		"VideoPreview": [["video"], ["video"]],
		"MaskPreview": [["mask"], ["mask"]],
		"Output": [["video"], []],
		"AudioMicrophone": [[], ["audio"]],
		"AudioFile": [[], ["audio"]],
		"AudioSounds": [[], ["audio"]],
		"AudioMix": [["a", "b", "c", "d"], ["audio"]],
		"AudioOutput": [["audio"], []],
		"AudioVoice": [["audio", "sample"], ["audio"]],
	}
	for type: String in [
		"AudioGate", "AudioEq", "AudioLowPass", "AudioHighPass", "AudioCompressor", "AudioLimiter",
		"AudioReverb", "AudioDelay", "AudioChorus", "AudioDistortion", "AudioPitchShift",
		"AudioFormantShift", "AudioRobot", "AudioPreview", "AudioRecorder", "AudioDenoise",
	]:
		expected[type] = [["audio"], ["audio"]]
	check_eq(ports, expected, "ports")


func test_example_project_is_valid() -> void:
	var loader := ProjectLoader.new()
	var folder := ProjectSettings.globalize_path("res://").path_join("../projects")
	var project := loader.load_file(folder.simplify_path().path_join("new-year.vtube"))
	check_eq(loader.errors, PackedStringArray(), "errors")
	if project == null:
		return
	check_eq(project.size, Vector2i(1280, 720), "size")
	check_eq(Array(project.analyses()), ["pose", "expression", "mask"], "analyses")
	check_eq(project.nodes["scene"].params["scene"], "main", "scene")
	var output := project.find_type("Output")
	check(output.params["mirror_preview"] and not output.params["mirror_output"], "mirrors")


func test_nodes_are_sorted_by_links() -> void:
	var result := load_graph(
		[OUTPUT, BLUR, MASK, CAMERA],
		[
			link("blur.video", "view.video"),
			link("cam.video", "blur.video"),
			link("mask.mask", "blur.mask"),
			link("cam.video", "mask.video"),
		]
	)
	check_errors(result, [])
	check_eq((result["project"] as Project).nodes.keys(), ["cam", "mask", "blur", "view"], "order")


func test_broken_json_names_the_line() -> void:
	check_errors(load_data('{\n"format_version": 7,\n!}'), [["line 3"]])
	check_errors(load_data("[]"), [["JSON object"]])


func test_newer_format_is_refused() -> void:
	check_errors(
		load_graph([{"id": "x", "type": "Future"}], [], {"format_version": 8}),
		[["version 8", "up to 7", "update"]]
	)
	check_errors(load_graph([], [], {"format_version": "1"}), [["format_version"]])


## Projects of older versions are next to each other and share their folder.
func test_project_without_its_own_folder() -> void:
	var folder := OS.get_cache_dir().path_join("vtube-studio-shared-%d" % OS.get_process_id())
	DirAccess.make_dir_recursive_absolute(folder)
	var data := {
		"format_version": 7, "nodes": [CAMERA, OUTPUT], "links": [link("cam.video", "view.video")],
	}
	var texts := {"Old.vtube": JSON.stringify(data), "Other.vtube": JSON.stringify(data), "a.txt": "mine"}
	for name: String in texts:
		check_eq(ProjectStore.write(folder.path_join(name), texts[name]), "", "write")
	var model := ProjectModel.new()
	check_eq(model.load_file(folder.path_join("Old.vtube")), PackedStringArray(), "opened")
	check_eq(model.errors, PackedStringArray(), "without errors")
	model.set_param("cam", "fov", 80)
	check_eq(model.save(), "", "saved")
	check_eq(DirAccess.get_directories_at(folder).size(), 0, "no new folders")
	check_eq(DirAccess.get_files_at(folder).size(), 3, "no new files")
	for name: String in ["Other.vtube", "a.txt"]:
		check_eq(FileAccess.get_file_as_string(folder.path_join(name)), texts[name], "untouched " + name)
	model.free()
	for name: String in texts:
		DirAccess.remove_absolute(folder.path_join(name))
	DirAccess.remove_absolute(folder)


func test_missing_file() -> void:
	var loader := ProjectLoader.new()
	check(loader.load_file("res://tests/nowhere.vtube") == null, "loaded a missing file")
	check("nowhere.vtube" in loader.errors[0], "error names the file")


func test_mask_into_video_is_refused() -> void:
	check_errors(
		load_graph([CAMERA, MASK, HAT], [link("cam.video", "mask.video"), link("mask.mask", "hat.video")]),
		[["node 'hat'", "expects video", "input 'video'", "gets mask"]]
	)


func test_unknown_types_and_parameters() -> void:
	var links := [link("cam.video", "hat.video"), link("cam.video", "fog.video")]
	check_errors(
		load_graph([with_params(CAMERA, {"fow": 1}), HAT, {"id": "fog", "type": "Fog"}], links),
		[["node 'cam'", "unknown parameter 'fow'"], ["node 'fog'", "unknown type 'Fog'"]]
	)


func test_wrong_values() -> void:
	check_errors(
		load_graph(
			[
				with_params(CAMERA, {"device": 1.5, "fov": 5}),
				with_params(BLUR, {"radius": "big", "feather": -1}),
				with_params(OUTPUT, {"mirror_output": 1}),
				{"id": "scene", "type": "SceneRender"},
				{"id": "other", "type": "SceneRender", "params": {"scene": "ghost"}},
				MASK,
			],
			[
				link("cam.video", "mask.video"),
				link("mask.mask", "blur.mask"),
				link("cam.video", "blur.video"),
				link("blur.video", "view.video"),
				link("cam.video", "scene.video"),
				link("cam.video", "other.video"),
			]
		),
		[
			["'cam'", "'device'", "index or name"],
			["'cam'", "'fov'", "between 10"],
			["'blur'", "'radius'", "a number"],
			["'blur'", "'feather'", "between"],
			["'view'", "'mirror_output'", "true or false"],
			["'scene'", "'scene'", "id of a scene"],
			["'other'", "no scene 'ghost'"],
		]
	)


func test_old_versions_are_refused() -> void:
	var folder := OS.get_cache_dir().path_join("vtube-studio-old-%d" % OS.get_process_id())
	DirAccess.make_dir_recursive_absolute(folder)
	var path := folder.path_join("old.vtube")
	var text := '{"format_version": 3, "nodes": [{"id": "s", "type": "Scene3D"}]}'
	ProjectStore.write(path, text)
	var model := ProjectModel.new()
	var errors := model.load_file(path)
	check_eq(errors.size(), 1, "one reason: %s" % errors)
	check("version 3" in errors[0] and "not supported any more" in errors[0], errors[0])
	check_eq(FileAccess.get_file_as_string(path), text, "the file is the same")
	model.free()
	DirAccess.remove_absolute(path)
	DirAccess.remove_absolute(folder)
	for version: int in [1, 2]:
		check_errors(load_graph([], [], {"format_version": version}), [["version %d" % version]])


const OLD_VIEW := {"id": "view", "type": "Preview", "params": {"mirror": false}}
const OLD_CAMERA := {
	"id": "out", "type": "VirtualCameraOutput", "params": {"mirror": true}, "position": [5, 6]
}


## The data of a file of version 4 in the current format.
func upgrade(nodes: Array, links: Array, extra: Dictionary = {}) -> Dictionary:
	var data := {"format_version": 4, "nodes": nodes, "links": links}.merged(extra)
	var loader := ProjectLoader.new()
	var result := loader.parse(JSON.stringify(data))
	check_eq(loader.errors, PackedStringArray(), "errors")
	check_eq(result.get("format_version"), 7, "version")
	return result


func test_version_4_with_one_source() -> void:
	var data := upgrade(
		[CAMERA, OLD_VIEW, OLD_CAMERA.merged({"muted": true})],
		[link("cam.video", "view.video"), link("cam.video", "out.video")],
		{"frames": [{"id": "a", "nodes": ["view", "cam"]}, {"id": "b", "nodes": ["view"]}]}
	)
	var expected := {
		"id": "out", "type": "Output", "position": [5.0, 6.0],
		"params": {"mirror_output": true, "mirror_preview": false},
	}
	check_eq(data["nodes"], [CAMERA, expected], "one node, both mirrors, no mute")
	check_eq(data["links"], [link("cam.video", "out.video")], "links")
	check_eq(data["frames"], [{"id": "a", "nodes": ["cam"]}], "frames")
	check(ProjectLoader.new().check(data, "res://t.vtube") != null, "it works")


func test_version_4_with_two_sources() -> void:
	var data := upgrade(
		[CAMERA, HAT, OLD_VIEW, OLD_CAMERA],
		[link("cam.video", "hat.video"), link("cam.video", "view.video"), link("hat.video", "out.video")],
		{"scenes": [scene([], {"id": "hats"})]}
	)
	check_eq(data["nodes"][2], OLD_VIEW.merged({"type": "VideoPreview"}, true), "still shows its own")
	check_eq(data["nodes"][3]["type"], "Output", "output")
	check_eq(data["links"].size(), 3, "links stay")
	var project := ProjectLoader.new().check(data, "res://t.vtube")
	check(project != null and project.find_type("Output").inputs["video"][0] == "hat", "on the air")


func test_version_4_with_a_preview_only() -> void:
	var show := link("cam.video", "view.video")
	var data := upgrade([CAMERA, OLD_VIEW], [show])
	var expected := {"id": "view", "type": "Output", "params": {"mirror_preview": false}}
	check_eq(data["nodes"], [CAMERA, expected], "it becomes the output")
	check_eq(data["links"], [show], "its link")
	data = upgrade([CAMERA, OLD_VIEW, OLD_CAMERA], [show])
	check_eq(data["nodes"].size(), 2, "the virtual camera without a link")
	check_eq(data["links"], [link("cam.video", "out.video")], "gets the link of the preview")


func test_version_4_with_mistakes() -> void:
	var data := upgrade(
		[5, {"type": "Preview"}, {"id": "view", "type": "Preview", "params": 1}, OLD_VIEW,
		{"id": "out", "type": "VirtualCameraOutput", "params": 1}, {"id": "x", "type": "Fog"}],
		[7, link("ghost.video", "out.video")], {"frames": 3}
	)
	check_eq(data["nodes"].size(), 5, "only the merged preview is gone: %s" % [data["nodes"]])
	check_eq(data["links"], [7.0, link("ghost.video", "out.video")], "links")
	check(ProjectLoader.new().check(data, "res://t.vtube") == null, "the mistakes are reported")
	upgrade([], [])
	check_errors(load_data('{"format_version": 4, "nodes": 1}'), [["'nodes' must be a list"]])


func test_cycle_and_open_input_are_reported_together() -> void:
	var second := {"id": "hat2", "type": "SceneRender", "params": {"scene": "more"}}
	check_errors(
		load_graph(
			[CAMERA, HAT, second, OUTPUT, MASK],
			[
				link("hat.video", "hat2.video"),
				link("hat2.video", "hat.video"),
				link("hat.video", "view.video"),
			]
		),
		[["cycle", "hat, hat2"], ["node 'mask'", "'video' is not connected"]]
	)


func test_bad_links() -> void:
	check_errors(
		load_graph(
			[CAMERA, OUTPUT],
			[
				link("cam.video", "view.video"),
				link("cam.video", "view.video"),
				link("cam.image", "view.picture"),
				link("cam.video", "ghost.video"),
				{"from": "cam"},
			]
		),
		[
			["'video' of node 'view' is already used"],
			["no output 'image'"],
			["no input 'picture'"],
			["no node 'ghost'"],
			["link number 5"],
		]
	)


func test_mask_needs_the_camera_directly() -> void:
	check_errors(
		load_graph([CAMERA, HAT, MASK], [link("cam.video", "hat.video"), link("hat.video", "mask.video")]),
		[["'mask'", "directly to CameraSource"]]
	)


func test_errors_are_attributed_to_nodes() -> void:
	var loader := ProjectLoader.new()
	var data := {
		"format_version": 7,
		"nodes": [CAMERA, {"id": "fog", "type": "Fog"}, HAT, OUTPUT, MASK, BLUR],
		"scenes": [scene([], {"id": "hats"})],
		"links":
		[
			link("fog.video", "hat.video"),
			link("cam.video", "blur.video"),
			link("cam.video", "blur.mask"),
		]
	}
	check(loader.check(data, "res://tests/test.vtube") == null, "errors block the project")
	var ids := loader.node_errors.keys()
	ids.sort()
	# The hat itself is connected, only its source is unknown.
	check_eq(ids, ["blur", "fog", "mask", "view"], "nodes with errors")
	check("expects mask" in loader.node_errors["blur"][0], "text %s" % loader.node_errors)


## Ids of the nodes that work in spite of errors, or null.
func working_ids(nodes: Array, links: Array, scenes: Array = []) -> Variant:
	var data := {"format_version": 7, "nodes": nodes, "links": links, "scenes": scenes}
	check(ProjectLoader.new().check(data, "res://t.vtube") == null, "there are errors")
	var project := ProjectLoader.load_working(data, "res://t.vtube", [])
	if project == null:
		return null
	var ids := project.nodes.keys()
	ids.sort()
	return ids


func test_errors_away_from_the_outputs() -> void:
	var fog := {"id": "fog", "type": "Fog"}
	var show := link("cam.video", "view.video")
	var hats := [scene([], {"id": "hats"})]
	check_eq(working_ids([CAMERA, OUTPUT, BLUR, fog], [show]), ["cam", "view"], "unused nodes")
	check_eq(
		working_ids([CAMERA, OUTPUT, BLUR], [show, link("cam.video", "blur.video")]),
		["cam", "view"], "a dead end after the camera"
	)
	check_eq(
		working_ids([CAMERA, OUTPUT, BLUR.merged({"id": "a"}), BLUR.merged({"id": "b"})],
			[show, link("a.video", "b.video"), link("b.video", "a.video")]),
		["cam", "view"], "a cycle"
	)
	check_eq(
		working_ids([CAMERA, OUTPUT, HAT, HAT.merged({"id": "copy"}, true)],
			[link("cam.video", "hat.video"), link("hat.video", "view.video")], hats),
		["cam", "hat", "view"], "a copy that shows the same scene"
	)
	check_eq(
		working_ids([CAMERA, OUTPUT, fog, BLUR.merged({"muted": true})],
			[link("cam.video", "blur.video"), link("fog.mask", "blur.mask"),
			link("blur.video", "view.video")]),
		["blur", "cam", "view"], "an input that a muted node does not use"
	)
	var views := [{"id": "good", "type": "VideoPreview"}, {"id": "bad", "type": "VideoPreview"}]
	check_eq(
		working_ids([CAMERA, OUTPUT] + views, [show, link("cam.video", "good.video")]),
		["cam", "good", "view"], "pictures on nodes go on"
	)
	check_eq(working_ids([CAMERA, OUTPUT], []), null, "an output without a source")
	check_eq(
		working_ids([CAMERA, OUTPUT, BLUR],
			[link("cam.video", "blur.video"), link("blur.video", "view.video")]),
		null, "on the way to the output"
	)
	check_eq(working_ids([CAMERA, BLUR], []), null, "nothing to show")


func test_muted_nodes() -> void:
	var blur := BLUR.merged({"muted": true})
	var nodes := [CAMERA, MASK, blur, HAT, OUTPUT]
	var links := [
		link("cam.video", "mask.video"),
		link("cam.video", "blur.video"),
		link("mask.mask", "blur.mask"),
		link("blur.video", "hat.video"),
		link("hat.video", "view.video"),
	]
	var result := load_graph(nodes, links)
	check_errors(result, [])
	var project: Project = result["project"]
	if project == null:
		return
	check_eq(project.source_of(project.nodes["hat"], "video").id, "cam", "video goes around")
	check_eq(Array(project.analyses()), [], "nobody needs the mask")

	check_errors(
		load_graph(
			[
				CAMERA.merged({"muted": true}), OUTPUT.merged({"muted": true}),
				{"id": "seen", "type": "VideoPreview", "muted": 1},
			],
			[link("cam.video", "view.video"), link("cam.video", "seen.video")]
		),
		[["'cam'", "cannot be muted"], ["'view'", "cannot be muted"], ["'seen'", "'muted' must be"]]
	)


func test_duplicates() -> void:
	check_errors(
		load_graph([CAMERA, CAMERA, {"id": "cam2", "type": "CameraSource"}, {"type": "Output"}], []),
		[["'cam'", "more than once"], ["'cam2'", "only 1 CameraSource"], ["number 4", "'id'"]]
	)
	check_errors(
		load_graph(
			[CAMERA, OUTPUT, OUTPUT.merged({"id": "second"}, true)],
			[link("cam.video", "view.video"), link("cam.video", "second.video")]
		),
		[["'second'", "only 1 Output"]]
	)


func test_output_settings() -> void:
	check_errors(
		load_graph([], [], {"output": {"width": 0, "height": 720.5, "fsp": 30}}),
		[["'width'"], ["'height'"], ["unknown setting 'fsp'"]]
	)


const TREE := {"id": "tree", "type": "model", "model": "builtin:models/christmas_tree.glb"}
const YOU := {"id": "you", "type": "webcam"}
const HEAD := {"id": "head", "type": "head", "parent": "you"}


func scene(objects: Array, extra: Dictionary = {}) -> Dictionary:
	var data := {"id": "main", "camera": "camera", "objects": [{"id": "camera", "type": "camera"}]}
	data["objects"].append_array(objects)
	return data.merged(extra, true)


## cam -> scene, with the mask when `has_mask`.
func load_scenes(scenes: Array, has_mask := false, path := "res://t.vtube") -> Dictionary:
	var node := {"id": "scene", "type": "SceneRender", "params": {"scene": "main"}}
	var links := [
		link("cam.video", "mask.video"),
		link("cam.video", "scene.video"),
		link("scene.video", "view.video"),
	]
	if has_mask:
		links.append(link("mask.mask", "scene.mask"))
	var data := {
		"format_version": 7, "nodes": [CAMERA, MASK, node, OUTPUT], "links": links, "scenes": scenes
	}
	return load_data(JSON.stringify(data), path)


func test_defaults_of_scenes_are_valid() -> void:
	check_eq(SceneRegistry.TYPES.size(), 12, "types")
	for type: String in SceneRegistry.TYPES:
		var fields := SceneRegistry.fields(type)
		for key: String in fields:
			var is_file: bool = fields[key]["kind"] in ["model", "image", "sound"] and type != "particles"
			if not is_file:  # a file has to be chosen
				var error := ParamSpec.check(fields[key], fields[key]["default"])
				check_eq(error, "", "default of %s.%s" % [type, key])
	check_errors(load_scenes([SceneRegistry.new_scene("main", "New")], true), [])


func test_mask_is_needed_only_for_the_person() -> void:
	check_errors(load_scenes([scene([TREE])]), [])
	check_errors(load_scenes([scene([TREE, YOU])], true), [])
	check_errors(load_scenes([scene([TREE, YOU])]), [["node 'scene'", "'main'", "'you'", "mask"]])
	check_errors(
		load_graph([CAMERA, BLUR], [link("cam.video", "blur.video")]),
		[["node 'blur'", "input 'mask' is not connected"]]
	)
	# A muted scene only lets the video through.
	var muted := {"id": "s", "type": "SceneRender", "muted": true, "params": {"scene": "main"}}
	check_errors(
		load_graph([CAMERA, muted], [link("cam.video", "s.video")], {"scenes": [scene([YOU])]}), []
	)


func test_pose_is_needed_only_for_a_head_that_is_shown() -> void:
	var other := scene([YOU, HEAD], {"id": "other"})
	for case: Array in [
		[[scene([])], []],
		[[scene([YOU]), other], ["mask"]],
		[[scene([YOU, HEAD.merged({"visible": false})])], ["mask", "pose"]],
	]:
		var project: Project = load_scenes(case[0], true)["project"]
		if project == null:
			continue
		var analyses := Array(project.analyses())
		analyses.erase("mask")
		check_eq(analyses, case[1].filter(func(a: String) -> bool: return a == "pose"), str(case[0]))


func test_avatar_needs_the_whole_face() -> void:
	var avatar := {"id": "me", "type": "avatar"}
	var shown: Project = load_scenes([scene([avatar])])["project"]
	check_eq(Array(shown.analyses()), ["pose", "expression", "hands"], "shown")
	var still: Project = load_scenes([scene([avatar.merged({"hands": false})])])["project"]
	check_eq(Array(still.analyses()), ["pose", "expression"], "the arms hang")
	var held := [avatar.merged({"hands": false}), {"id": "palm", "type": "hand", "parent": "me"}]
	var holding: Project = load_scenes([scene(held)])["project"]
	check_eq(Array(holding.analyses()), ["pose", "expression"], "a hand of the character follows its arm")
	var hidden: Project = load_scenes([scene([]), scene([avatar], {"id": "other"})])["project"]
	check_eq(Array(hidden.analyses()), [], "another scene is shown")


func test_avatar_works_without_a_camera() -> void:
	var show := {"id": "scene", "type": "SceneRender", "params": {"scene": "main"}}
	var shown := scene([{"id": "me", "type": "avatar"}], {"background": "#203040"})
	var color := {"id": "color", "type": "ColorSource"}
	var links := [link("color.video", "scene.video"), link("scene.video", "view.video")]
	var result := load_graph([color, show, OUTPUT], links, {"scenes": [shown]})
	check_errors(result, [])
	check(not (result["project"] as Project).follows_camera(), "it has a pace of its own")


func test_mistakes_of_avatars() -> void:
	var folder := OS.get_cache_dir().path_join("vtube-avatars-%d" % OS.get_process_id())
	DirAccess.make_dir_recursive_absolute(folder)
	var broken := folder.path_join("broken.vrm")
	var file := FileAccess.open(broken, FileAccess.WRITE)
	file.store_string("glTF but not really a file of this format")
	file.close()
	var hat := folder.path_join("hat.vrm")
	DirAccess.copy_absolute("res://tests/not_a_character.bin", hat)
	for case: Array in [
		[{"avatar": folder.path_join("no.vrm")}, ["no.vrm", "was not found"]],
		[{"avatar": broken}, ["broken.vrm", AvatarLoader.DAMAGED]],
		[{"avatar": hat}, ["hat.vrm", AvatarLoader.NOT_VRM]],
		[{"avatar": "builtin:models/christmas_tree.glb"}, ["only .vrm characters are supported"]],
		[{"expression": ""}, ["'expression'", "name of an expression"]],
		[{"motion": "sway"}, ["unknown field 'motion'"]],
	]:
		var avatar: Dictionary = {"id": "me", "type": "avatar"}.merged(case[0])
		check_errors(load_scenes([scene([avatar])]), [["'main'", "'me'"] + case[1]])
	for path: String in [broken, hat, folder]:
		DirAccess.remove_absolute(path)
	var inside := {"id": "head", "type": "head", "parent": "me"}
	check_errors(load_scenes([scene([{"id": "me", "type": "avatar"}, inside])]), [])
	inside["parent"] = ""
	check_errors(load_scenes([scene([inside])]), [["'head'", "Webcam or an Avatar"]])
	# Its own expression is known only after the file is loaded, and a hand may hold something.
	var own := {"id": "me", "type": "avatar", "expression": "Blush"}
	var palm := {"id": "palm", "type": "hand", "parent": "me"}
	check_errors(load_scenes([scene([own, palm])]), [])
	palm["parent"] = ""
	check_errors(load_scenes([scene([palm])]), [["'palm'", "Webcam or an Avatar"]])


func test_one_scene_in_two_nodes() -> void:
	var nodes := [CAMERA]
	for id: String in ["a", "b", "c"]:
		nodes.append({"id": id, "type": "SceneRender", "params": {"scene": "main"}})
	nodes[3]["muted"] = true
	var links := [link("cam.video", "a.video"), link("a.video", "b.video"), link("b.video", "c.video")]
	check_errors(load_graph(nodes, links, {"scenes": [scene([])]}), [["a, b", "'main'", "'video'"]])

	# The same pictures come to both, to one of them through a muted node.
	nodes.append({"id": "blur", "type": "BackgroundBlur", "muted": true})
	links = [
		link("cam.video", "a.video"), link("cam.video", "blur.video"), link("blur.video", "b.video"),
		link("b.video", "c.video"),
	]
	check_errors(load_graph(nodes, links, {"scenes": [scene([])]}), [])


func test_camera_of_a_scene_node() -> void:
	var show := {"id": "a", "type": "SceneRender", "params": {"scene": "main", "camera": "side"}}
	var links := [link("cam.video", "a.video")]
	check_errors(load_graph([CAMERA, show], links, {"scenes": [scene([])]}), [["'a'", "'side'", "'main'"]])
	var side := {"id": "side", "type": "camera"}
	check_errors(load_graph([CAMERA, show], links, {"scenes": [scene([side])]}), [])
	side = {"id": "side", "type": "light"}
	check_errors(load_graph([CAMERA, show], links, {"scenes": [scene([side])]}), [["'side'"]])


func test_scenes_get_defaults_and_paths() -> void:
	var result := load_scenes([scene([TREE])])
	check_errors(result, [])
	if result["project"] == null:
		return
	var data: Dictionary = (result["project"] as Project).scenes["main"]
	check_eq(data["background"], "video", "background")
	check_eq(data["ambient"], 0.5, "ambient")
	var tree_data: Dictionary = data["objects"][1]
	check_eq(tree_data["position"], [0.0, 0.0, 0.0], "position")
	check_eq(tree_data["visible"], true, "visible")
	check_eq(tree_data["model"], "res://assets/models/christmas_tree.glb", "a built-in model")


func test_mistakes_in_scenes_are_reported_together() -> void:
	check_errors(
		load_scenes(
			[
				scene(
					[
						TREE.merged({"colour": "red"}),
						TREE,
						{"id": "fog", "type": "fog"},
						{"id": "in_fog", "type": "light", "parent": "fog"},
						{"id": "big", "type": "light", "scale": "big", "position": [0, 0, 50000]},
						{"id": "head", "type": "head"},
						{"id": "text", "type": "text", "visible": 1, "color": "red", "position": [1, 2, 3]},
						{"id": "sign", "type": "text", "parent": "tree"},
						{"id": "gift", "type": "model", "model": "a.tscn", "parent": "ghost"},
						{"id": "lost", "type": "model", "model": "builtin:nowhere.glb"},
						{"id": "logo", "type": "image"},
						{"id": "x", "type": "light", "parent": "y"},
						{"id": "y", "type": "light", "parent": "x"},
						{"type": "light"},
						5,
					],
					{"background": "green", "ambient": -1, "fog": 1}
				),
				scene([], {"id": "second", "camera": "ghost"}),
				scene([], {"id": "second"}),
				{"id": "third", "objects": 5},
				{"name": "No id"},
			],
		),
		[
			["scene 'main'", "'tree'", "unknown field 'colour'"],
			["scene 'main'", "'tree'", "more than once"],
			["scene 'main'", "'fog'", "unknown type 'fog'"],
			["scene 'main'", "'big'", "'scale'", "a number"],
			["scene 'main'", "'big'", "'position'", "50000"],
			["scene 'main'", "'head'", "inside of a Webcam"],
			["scene 'main'", "'text'", "'visible'", "true or false"],
			["scene 'main'", "'text'", "'color'", "#ffcc00"],
			["scene 'main'", "'text'", "'position'", "2 numbers"],
			["scene 'main'", "'sign'", "cannot be mixed"],
			["scene 'main'", "'gift'", "'model'", ".glb and .gltf"],
			["scene 'main'", "'gift'", "no parent 'ghost'"],
			["scene 'main'", "'lost'", "nowhere.glb", "not found"],
			["scene 'main'", "'logo'", "'image'"],
			["scene 'main'", "'x'", "inside of itself"],
			["scene 'main'", "'y'", "inside of itself"],
			["scene 'main'", "number 15", "'id'"],
			["scene 'main'", "number 16", "'id'"],
			["scene 'main'", "'background'", "video", "transparent", "#ffcc00"],
			["scene 'main'", "'ambient'", "between"],
			["scene 'main'", "unknown field 'fog'"],
			["scene 'second'", "'camera'", "ghost"],
			["scene 'second'", "more than once"],
			["scene 'third'", "'objects'", "a list"],
			["scene number 5", "'id'"],
		]
	)
	check_errors(load_graph([], [], {"scenes": {}}), [["'scenes' must be a list"]])


func test_files_move_with_the_project() -> void:
	var folder := OS.get_cache_dir().path_join("vtube-studio-scene-%d" % OS.get_process_id())
	var scenes := [scene([TREE.merged({"model": "assets/tree.glb"}, true)])]
	for place: String in ["here", "there"]:
		var base := folder.path_join(place)
		var model := base.path_join("assets/tree.glb")
		DirAccess.make_dir_recursive_absolute(base.path_join("assets"))
		check_errors(
			load_scenes(scenes, false, base.path_join("a.vtube")), [["'main'", "'tree'", model]]
		)
		DirAccess.copy_absolute("res://assets/hats/santa_hat.glb", model)
		var result := load_scenes(scenes, false, base.path_join("a.vtube"))
		check_errors(result, [])
		if result["project"] != null:
			var data: Dictionary = (result["project"] as Project).scenes["main"]
			check_eq(data["objects"][1]["model"], model, "path")
			var node := Assets.load_model(model)
			check(node != null, "the user model is loaded without an import")
			if node != null:
				node.free()
		DirAccess.remove_absolute(model)
		DirAccess.remove_absolute(base.path_join("assets"))
		DirAccess.remove_absolute(base)
	DirAccess.remove_absolute(folder)


func test_cube_files() -> void:
	var good := CubeLut.parse(
		"# a comment\nTITLE \"x\"\nDOMAIN_MIN 0 0 0\nLUT_3D_SIZE 2\n"
		+ "0 0 0\n1 0 0\n0 1 0\n1 1 0\n0 0 1\n1 0 1\n0 1 1\n1 1 1\n"
	)
	check_eq(good.error, "", "a good table")
	check_eq(good.size, 2, "size")
	check(good.texture != null, "a texture")
	var cases := {
		"LUT_3D_SIZE 2\n0 0 0\n1 1 1\n": "line 3: LUT_3D_SIZE 2 needs 8 entries, but the table has 2",
		"LUT_3D_SIZE 2\n0 0 zero\n": "line 2: expected three numbers, got '0 0 zero'",
		"0 0 0\n": "line 1: LUT_3D_SIZE must come before the table",
		"LUT_1D_SIZE 16\n": "line 1: 1D tables are not supported, use a 3D table",
		"LUT_3D_SIZE 1\n": "line 1: LUT_3D_SIZE is 1, but must be between 2 and 128",
		"TITLE \"empty\"\n": "line 2: the file has no LUT_3D_SIZE",
	}
	for text: String in cases:
		var table := CubeLut.parse(text)
		check_eq(table.error, cases[text], text)
		check(table.texture == null, "no texture for %s" % text)


func test_lut_files_are_checked_like_images() -> void:
	check_eq(ParamSpec.check({"kind": "lut"}, "look.cube"), "", "a cube file")
	check(ParamSpec.check({"kind": "lut"}, "look.png") != "", "not a table")
	check(ParamSpec.check({"kind": "lut"}, "") != "", "no file")


func test_eyedropper_averages_without_alpha() -> void:
	var image := Image.create_empty(10, 10, false, Image.FORMAT_RGBA8)
	image.fill(Color(0.2, 0.4, 0.0, 0.5))  # half transparent (0.4, 0.8, 0.0)
	var color := Eyedropper.average(image, Vector2i(5, 5))
	check(absf(color.r - 0.4) < 0.01 and absf(color.g - 0.8) < 0.01 and color.a == 1.0, "%s" % color)
	image.fill(Color.BLACK)
	image.set_pixel(0, 0, Color.WHITE)
	# A corner: only 3 x 3 of the 5 x 5 pixels are inside, one of them white.
	var corner := Eyedropper.average(image, Vector2i(0, 0))
	check(absf(corner.r - 1.0 / 9.0) < 0.01, "the corner: %s" % corner)


func test_eyedropper_finds_the_pixel_under_the_cursor() -> void:
	var rect := TextureRect.new()
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	var image := Image.create_empty(160, 90, false, Image.FORMAT_RGBA8)
	rect.texture = ImageTexture.create_from_image(image)
	tree.root.add_child(rect)
	rect.position = Vector2(100, 100)
	rect.size = Vector2(320, 360)  # the picture is 320 x 180 in the middle, from y 190
	check_eq(Eyedropper.pixel_at(rect, Vector2(101, 191)), Vector2i(0, 0), "top left")
	check_eq(Eyedropper.pixel_at(rect, Vector2(419, 369)), Vector2i(159, 89), "bottom right")
	check_eq(Eyedropper.pixel_at(rect, Vector2(200, 150)), Vector2i(-1, -1), "the margin")
	rect.flip_h = true
	check_eq(Eyedropper.pixel_at(rect, Vector2(101, 191)), Vector2i(159, 0), "mirrored")
	rect.free()


func _settings_file(text: String) -> String:
	var path := OS.get_cache_dir().path_join("vtube-studio-settings-%d.json" % OS.get_process_id())
	if text == "":
		DirAccess.remove_absolute(path)
	else:
		ProjectStore.write(path, text)
	return path


func test_settings_without_a_file() -> void:
	var path := _settings_file("")
	var settings := AppSettings.open(path)
	check(settings.warnings.is_empty(), "no warnings")
	check_eq(settings.get_value("tracker_port"), 7710, "a default")
	check(not FileAccess.file_exists(path), "nothing is written by reading")
	check_eq(settings.set_value("open_last_project", true), "", "saved")
	check_eq(AppSettings.open(path).get_value("open_last_project"), true, "read back")
	DirAccess.remove_absolute(path)


func test_damaged_settings() -> void:
	var settings := AppSettings.open(_settings_file("{not json"))
	check_eq(settings.warnings.size(), 1, "one warning")
	check_eq(settings.get_value("mcp"), true, "the defaults")

	var text := JSON.stringify({
		"version": 1, "tracker_port": "abc", "open_last_project": true, "interface_scale": 3,
		"camera": 5, "output_port": 7799.0, "from_a_newer_version": [1, 2],
	})
	var path := _settings_file(text)
	settings = AppSettings.open(path)
	check_eq(settings.warnings.size(), 3, "a warning for each bad value: %s" % settings.warnings)
	check_eq(settings.get_value("tracker_port"), 7710, "a bad port")
	check_eq(settings.get_value("output_port"), 7799, "a whole number from JSON")
	check_eq(settings.get_value("open_last_project"), true, "good values stay")
	check_eq(settings.get_value("interface_scale"), 1.0, "an unknown scale")
	check_eq(settings.get_value("camera"), "", "a camera that is not a name")

	check_eq(settings.set_value("camera", "Logitech C920"), "", "saved")
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	check_eq(data["from_a_newer_version"], [1.0, 2.0], "unknown keys are kept")
	check_eq(data["camera"], "Logitech C920", "the new value")
	check_eq(data["version"], 1.0, "the version")

	path = _settings_file(JSON.stringify({"tracker_port": 7711, "mcp_port": 7800}))
	settings = AppSettings.open(path)
	check_eq(settings.warnings.size(), 1, "equal ports")
	check_eq(settings.get_value("tracker_port"), 7710, "the default ports")
	check_eq(settings.get_value("mcp_port"), 7713, "all of them")
	DirAccess.remove_absolute(path)


func test_settings_refuse_bad_values() -> void:
	var path := _settings_file("")
	var settings := AppSettings.open(path)
	var changes: Array[String] = []
	settings.changed.connect(func(key: String) -> void: changes.append(key))
	check("1024" in settings.set_value("tracker_port", 80), "too low")
	check("output port" in settings.set_value("tracker_port", 7711), "taken by another port")
	check(settings.set_value("start_outputs", "yes") != "", "a wrong type")
	check(settings.set_value("interface_scale", 1.3) != "", "not one of the sizes")
	check(not FileAccess.file_exists(path), "nothing is written")
	check(changes.is_empty(), "nothing changed")

	check_eq(settings.set_value("tracker_port", 7720), "", "a free port")
	check_eq(settings.set_value("tracker_port", 7720), "", "the same again")
	check_eq(changes, ["tracker_port"] as Array[String], "one change")
	check(settings.needs_restart("tracker_port", 7710), "after a restart")
	check(not settings.needs_restart("camera", ""), "the camera works at once")

	check_eq(settings.set_value("interface_scale", 1.5), "", "a size")
	check_eq(settings.reset(), "", "reset")
	check_eq(settings.get_value("tracker_port"), 7710, "the default port")
	var expected: Array[String] = ["tracker_port", "interface_scale", "interface_scale", "tracker_port"]
	check_eq(changes, expected, "the reset tells what it changed")
	DirAccess.remove_absolute(path)


const MICROPHONE := {"id": "mic", "type": "AudioMicrophone"}
const PITCH := {"id": "pitch", "type": "AudioPitchShift"}
const VOICE := {"id": "voice", "type": "AudioOutput"}
const SMILE := {"field": "semitones", "channel": "smile", "from": [0, 1], "to": [0, 4]}


func voice_links() -> Array:
	return [link("mic.audio", "pitch.audio"), link("pitch.audio", "voice.audio")]


func test_sound_nodes() -> void:
	var links := [link("cam.video", "view.video")] + voice_links()
	var result := load_graph([CAMERA, OUTPUT, MICROPHONE, PITCH, VOICE], links)
	check_errors(result, [])
	var project: Project = result["project"]
	check(project.has_audio_output(), "has a voice output")
	check_eq(project.audio_structure().size(), 3, "sound")
	check_eq(project.structure().keys(), ["size", "cam", "view"], "the picture has no sound")
	check_eq(project.used_nodes().size(), 2, "used by the picture")
	check_eq(project.nodes["voice"].params["monitor"], false, "monitor is off")
	check_errors(load_graph([MICROPHONE, PITCH, VOICE], voice_links()), [])
	check_errors(
		load_graph([CAMERA, MICROPHONE, OUTPUT], [link("mic.audio", "view.video")]),
		[["expects video", "gets audio"]]
	)
	check_errors(
		load_graph([MICROPHONE, MASK, BLUR, CAMERA],
			[link("mic.audio", "blur.mask"), link("cam.video", "blur.video"), link("cam.video", "mask.video")]),
		[["expects mask", "gets audio"]]
	)
	check_errors(
		load_graph([CAMERA, VOICE], [link("cam.video", "voice.audio")]), [["expects audio", "gets video"]]
	)
	check_errors(
		load_graph([MICROPHONE, VOICE, VOICE.merged({"id": "more"}, true)],
			[link("mic.audio", "voice.audio"), link("mic.audio", "more.audio")]),
		[["only 1 AudioOutput"]]
	)


func test_broken_sound_keeps_the_picture() -> void:
	var show := link("cam.video", "view.video")
	check_eq(
		working_ids([CAMERA, OUTPUT, MICROPHONE, PITCH, VOICE], [show, link("pitch.audio", "voice.audio")]),
		["cam", "view"], "without the sound"
	)
	check_eq(
		working_ids([CAMERA, OUTPUT, BLUR, MICROPHONE, PITCH, VOICE], [show] + voice_links()),
		["cam", "mic", "pitch", "view", "voice"], "the sound goes on when another node is broken"
	)


func test_links_of_sound_nodes() -> void:
	var nodes := [MICROPHONE, PITCH.merged({"links": [SMILE], "params": {"semitones": 10}}), VOICE]
	var result := load_graph(nodes, voice_links())
	check_errors(result, [])
	var project: Project = result["project"]
	var pitch: Project.GraphNodeData = project.nodes["pitch"]
	check_eq(pitch.links.size(), 1, "links")
	check_eq(Array(project.analyses()), ["pose", "expression"], "analyses")
	for item: Array in [[0.0, 10.0], [0.25, 11.0], [1.0, 12.0]]:
		var number := func(channel: String) -> float: return item[0] if channel == "smile" else -1.0
		check_eq(NodeLinks.values(pitch, number), {"semitones": item[1]}, "smile %s" % item[0])
	var changed := project.changed({"pitch": {"semitones": 2.0}})
	check_eq(changed.nodes["pitch"].links, pitch.links, "links stay with other parameters")
	nodes[1] = nodes[1].merged({"muted": true})
	check_eq(Array(load_graph(nodes, voice_links())["project"].analyses()), [], "a muted node needs nothing")
	for item: Array in [
		[{"channel": "nothing"}, "unknown channel"], [{"field": "quality"}, "cannot be linked"],
		[{"field": "speed"}, "no such parameter"], [{"from": [1, 0]}, "smaller number"],
		[{"to": [1]}, "list of 2 numbers"], [{"above": 1}, "unknown setting"],
	]:
		nodes[1] = PITCH.merged({"links": [SMILE.merged(item[0], true)]})
		check_errors(load_graph(nodes, voice_links()), [["pitch", item[1]]])
	nodes[1] = PITCH.merged({"links": [SMILE, SMILE]})
	check_errors(load_graph(nodes, voice_links()), [["another link"]])
	check_errors(
		load_graph([CAMERA, OUTPUT.merged({"links": [SMILE]})], [link("cam.video", "view.video")]),
		[["only sound nodes"]]
	)


func test_a_loud_voice_needs_no_camera() -> void:
	var events := [
		{"id": "loud", "trigger": {"type": "voice"}}, {"id": "glad", "trigger": {"type": "smile"}},
	]
	var alone: Project = load_graph([], [], {"events": events})["project"]
	check_eq(Array(alone.analyses()), ["voice"], "only the microphone works without a camera")
	var both: Project = load_graph([CAMERA], [], {"events": events})["project"]
	check_eq(Array(both.analyses()), ["voice", "pose", "expression"], "with a camera")
	events[0]["enabled"] = false
	var off: Project = load_graph([], [], {"events": events})["project"]
	check_eq(Array(off.analyses()), [], "the event is off")
