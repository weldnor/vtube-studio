extends TestCase
## Commands of other programs, directly and through the server.


var model: ProjectModel
var commands: ControlCommands


func start() -> void:
	var data := {
		"format_version": 5,
		"nodes": [{"id": "cam", "type": "CameraSource"}, {"id": "view", "type": "Output"}],
		"links": [{"from": ["cam", "video"], "to": ["view", "video"]}],
	}
	model = ProjectModel.new()
	check_eq(model.load_text(JSON.stringify(data), "res://t.vtube"), PackedStringArray(), "open")
	commands = ControlCommands.new(model)


func run(method: String, params: Dictionary = {}) -> Dictionary:
	var answer := commands.run(method, params)
	check(answer.has("result"), "%s: %s" % [method, answer])
	return answer.get("result", {})


## The command fails with this text and changes nothing.
func fails(method: String, params: Dictionary, text: String) -> void:
	var before := model.state()
	var answer := commands.run(method, params)
	check(text in str(answer.get("error", "")), "%s %s: %s" % [method, params, answer])
	check(is_same(model.state(), before), "%s changed the project" % method)


func test_building_a_graph() -> void:
	start()
	var blur: String = run("add_node", {"type": "BackgroundBlur", "params": {"radius": 30}})["node"]
	check_eq(model.param(blur, "radius"), 30.0, "radius")
	model.undo()
	check(model.node(blur).is_empty(), "the node with its parameters is one step")
	model.redo()
	run("add_node", {"type": "PersonMask"})
	for link: Array in [
		["cam", "video", blur, "video"], ["cam", "video", "person_mask", "video"],
		["person_mask", "mask", blur, "mask"], [blur, "video", "view", "video"],
	]:
		run("connect", {
			"from_node": link[0], "output": link[1], "to_node": link[2], "input": link[3]
		})
	check_eq(run("set_node", {"node": blur, "muted": true})["errors"], [], "no errors")
	check(model.is_muted(blur), "muted")
	fails("set_node", {"node": blur, "params": {"radius": 5, "feather": "x"}}, "'feather'")
	fails("set_node", {"node": "cam", "muted": true}, "cannot be muted")
	fails("set_node", {"node": "view", "muted": true}, "cannot be muted")
	fails("add_node", {"type": "Output"}, "cannot have more")
	fails("add_node", {"type": "CameraSource"}, "cannot have more")
	fails("add_node", {"type": "Fog"}, "unknown type")
	fails("connect",
		{"from_node": "cam", "output": "video", "to_node": blur, "input": "mask"}, "mask")
	run("disconnect", {"node": blur, "input": "mask"})
	fails("disconnect", {"node": blur, "input": "mask"}, "nothing is connected")
	run("remove_nodes", {"nodes": [blur], "reconnect": true})
	check(model.project != null, "the camera goes to the preview again")
	fails("remove_nodes", {"nodes": ["ghost"]}, "no node 'ghost'")
	model.free()


func test_editing_a_scene() -> void:
	start()
	var scene: String = run("add_scene", {"values": {"name": "Party", "ambient": 1}})["scene"]
	check_eq(model.scenes.title(scene), "Party", "name")
	var hat: String = run("add_object", {
		"scene": scene, "type": "model",
		"values": {"model": "builtin:hats/santa_hat.glb", "parent": "head"},
	})["object"]
	run("set_object", {"scene": scene, "object": hat,
		"values": {"parent": "", "position": [1, 2, 3], "scale": 2}})
	check_eq(model.scenes.object_value(scene, hat, "position"), [1.0, 2.0, 3.0], "position")
	check_eq(model.scenes.object_value(scene, hat, "parent"), "", "parent")
	model.undo()
	check_eq(model.scenes.object_value(scene, hat, "parent"), "head", "one step")
	fails("set_object", {"scene": scene, "object": hat,
		"values": {"position": [0, 0, 0], "scale": "big"}}, "'scale'")
	fails("set_object", {"scene": scene, "object": hat, "values": {"model": "no.glb"}}, "not found")
	fails("add_object", {"scene": scene, "type": "head"}, "Webcam")
	fails("set_scene", {"scene": scene, "values": {"camera": hat}}, "'camera'")
	fails("remove_object", {"scene": scene, "object": "camera"}, "at least one camera")
	run("set_scene", {"scene": scene, "values": {"background": "#00ff00"}})
	run("remove_object", {"scene": scene, "object": hat})
	run("remove_scene", {"scene": scene})
	model.free()


func test_views_of_a_scene() -> void:
	start()
	var scene: String = run("add_scene")["scene"]
	var other: String = run("add_scene")["scene"]
	var side: String = run("add_object", {"scene": scene, "type": "camera", "values": {"name": "Side"}})["object"]
	fails("add_node", {"type": "SceneRender", "params": {"camera": side}}, "needs 'scene'")
	fails("add_node", {"type": "SceneRender", "params": {"scene": other, "camera": side}}, "no camera")
	var node: String = run("add_node", {"type": "SceneRender", "params": {"scene": scene, "camera": side}})["node"]
	check_eq(model.param(node, "camera"), side, "camera")
	fails("set_node", {"node": node, "params": {"camera": "you"}}, "no camera 'you'")
	run("set_node", {"node": node, "params": {"scene": other}})
	check_eq(model.param(node, "camera"), "", "the other scene does not have it")
	run("set_node", {"node": node, "params": {"camera": side, "scene": scene}})
	check_eq(model.param(node, "camera"), side, "both at once")
	run("set_scene", {"scene": scene, "values": {"camera_time": 1.5}})
	check_eq(model.scenes.value(scene, "camera_time"), 1.5, "the time of the move")
	model.free()


func test_links() -> void:
	start()
	var types := run("list_types")
	check(types["channels"].has("mouth_open") and types["channels"].has("jawOpen"), "channels")
	check("axis" in types["links"], "how to write links")
	var scene: String = run("add_scene")["scene"]
	var object: String = run("add_object", {"scene": scene, "type": "text"})["object"]
	var link := {"field": "rotation", "channel": "head_tilt", "from": [-30, 30], "to": [15, -15]}
	run("set_object", {"scene": scene, "object": object, "values": {"links": [link]}})
	check_eq(
		model.scenes.object_value(scene, object, "links"), [ProjectModel.to_floats(link)], "linked"
	)
	model.undo()
	check_eq(model.scenes.object_value(scene, object, "links"), [], "one step")
	link["channel"] = "head_tlit"
	fails("set_object", {"scene": scene, "object": object, "values": {"links": [link]}}, "'head_tlit'")
	model.free()


func test_avatars() -> void:
	start()
	var types := run("list_types")
	check("builtin:avatars/godette.vrm" in types["built_in_avatars"], "built-in characters")
	check("surprised" in JSON.stringify(types), "emotions are described")
	var scene: String = run("add_scene")["scene"]
	var me: String = run("add_object", {"scene": scene, "type": "avatar"})["object"]
	run("set_object", {"scene": scene, "object": me,
		"values": {"expression": "happy", "strength": 1.5, "physics": false}})
	var fields := func() -> Array: return ["expression", "strength", "physics"].map(
		func(field: String) -> Variant: return model.scenes.object_value(scene, me, field)
	)
	check_eq(fields.call(), ["happy", 1.5, false], "set")
	model.undo()
	check_eq(fields.call(), ["none", 1.0, true], "one step")
	fails("set_object", {"scene": scene, "object": me, "values": {"expression": ""}}, "'expression'")
	fails("set_object", {"scene": scene, "object": me,
		"values": {"avatar": "builtin:hats/santa_hat.glb"}}, ".vrm")
	model.free()


func test_scripts() -> void:
	start()
	var types := run("list_types")
	check("script" in JSON.stringify(types), "the field is described")
	var file := OS.get_cache_dir().path_join("vtube-control-%d.lua" % OS.get_process_id())
	FileAccess.open(file, FileAccess.WRITE).store_string("-- nothing")
	var scene: String = run("add_scene")["scene"]
	var object: String = run("add_object", {"scene": scene, "type": "text"})["object"]
	run("set_scene", {"scene": scene, "values": {"script": file}})
	run("set_object", {"scene": scene, "object": object, "values": {"script": file}})
	check_eq(
		[model.scenes.value(scene, "script"), model.scenes.object_value(scene, object, "script")],
		[file, file], "set"
	)
	run("set_object", {"scene": scene, "object": object, "values": {"script": ""}})
	check_eq(model.scenes.object_value(scene, object, "script"), "", "taken away")
	fails("set_scene", {"scene": scene, "values": {"script": 5}}, "'script'")
	fails("set_scene", {"scene": scene, "values": {"script": "scripts/no.lua"}}, "not found")
	DirAccess.remove_absolute(file)
	model.free()


func test_files_of_the_project() -> void:
	var root := OS.get_cache_dir().path_join("vtube-studio-control-%d" % OS.get_process_id())
	var folder := root.path_join("project")
	DirAccess.make_dir_recursive_absolute(folder.path_join("assets"))
	var far := root.path_join("far.png")
	var picture := Image.create_empty(4, 4, false, Image.FORMAT_RGBA8)
	for file: String in [far, folder.path_join("assets/logo.png")]:
		check_eq(picture.save_png(file), OK, "a picture")
	start()
	check_eq(model.load_text(model.to_text(), folder.path_join("t.vtube")), PackedStringArray(), "open")
	var project := run("get_project")
	check_eq(project["project_files"], ["assets/logo.png"], "the list")
	check_eq(project["warnings"], [], "nothing to warn about")

	var added := run("add_scene")
	check_eq(added["warnings"], [], "also in the answers to changes")
	var scene: String = added["scene"]
	var answer := run("add_object", {"scene": scene, "type": "image", "values": {"image": far}})
	check_eq(model.scenes.object_value(scene, answer["object"], "image"), far, "accepted as it is")
	check_eq(answer["errors"], [], "it is not an error")
	check_eq(answer["warnings"].size(), 1, "one warning: %s" % [answer["warnings"]])
	for part: String in [far, answer["object"], scene, "another computer"]:
		check(part in str(answer["warnings"]), "the warning has '%s'" % part)
	check_eq(run("get_project")["warnings"], answer["warnings"], "it stays")
	check_eq(Array(DirAccess.get_files_at(folder)), [], "nothing is written next to the project")
	check_eq(Array(DirAccess.get_files_at(folder.path_join("assets"))), ["logo.png"], "nothing is copied")

	var inside := folder.path_join("assets/logo.png")
	answer = run("set_object", {
		"scene": scene, "object": answer["object"], "values": {"image": inside}
	})
	check_eq(answer["warnings"], [], "a file of the project")
	model.free()
	for file: String in [far, inside]:
		DirAccess.remove_absolute(file)
	for path: String in [folder.path_join("assets"), folder, root]:
		DirAccess.remove_absolute(path)


func test_reading_and_wrong_requests() -> void:
	start()
	var project := run("get_project")
	check_eq(project["nodes"].size(), 2, "nodes")
	check_eq(project["nodes"][0]["params"]["fov"], 63.0, "defaults are filled in")
	check(run("list_types")["built_in_models"].size() > 0, "built-in models")
	fails("quit", {}, "unknown method")
	fails("add_node", {}, "'type' is missing")
	fails("add_node", {"type": 5}, "wrong type")
	fails("undo", {"steps": 2}, "unknown argument")
	fails("undo", {}, "nothing to undo")
	model.begin_gesture()
	fails("add_scene", {}, "dragging")
	model.end_gesture()
	commands.is_open = func() -> bool: return false
	fails("get_project", {}, "no project is open")
	model.free()


## Sends the text and returns what comes back until the end of a line or of the connection.
func ask(server: ControlServer, text: String) -> String:
	var peer := StreamPeerTCP.new()
	peer.connect_to_host("127.0.0.1", server.local_port())
	var answer := ""
	var is_sent := false
	var deadline := Time.get_ticks_msec() + WAIT_MS
	while Time.get_ticks_msec() < deadline and not answer.ends_with("\n"):
		await tree.process_frame
		peer.poll()
		if peer.get_status() == StreamPeerTCP.STATUS_CONNECTED:
			if not is_sent:
				peer.put_data(text.to_utf8_buffer())
				is_sent = true
			if peer.get_available_bytes() > 0:
				answer += peer.get_utf8_string(peer.get_available_bytes())
		elif is_sent:
			return answer + "closed"
	return answer


func test_server() -> void:
	start()
	var server := ControlServer.new(commands)
	tree.root.add_child(server)
	check_eq(server.listen(0), "", "listen")
	var second := ControlServer.new(commands)
	check(str(server.local_port()) in second.listen(server.local_port()), "a busy port")
	second.free()
	var request := '{"id": 7, "method": "add_node", "params": {"type": "ColorSource"}}\n'
	var answer: Variant = JSON.parse_string(await ask(server, request))
	check(answer is Dictionary and answer["id"] == 7, "the id comes back: %s" % answer)
	check(not model.node("color_source").is_empty(), "the node is there")
	var before := model.state()
	var page := "POST / HTTP/1.1\r\nHost: x\r\n\r\n" + request
	check_eq(await ask(server, page), "closed", "a web page is not listened to")
	check(is_same(model.state(), before), "and changes nothing")
	server.free()
	model.free()


func test_sound_nodes() -> void:
	start()
	var follow := {"field": "semitones", "channel": "smile", "from": [0, 1], "to": [0, 4]}
	var pitch: String = run("add_node", {
		"type": "AudioPitchShift", "params": {"semitones": 2}, "links": [follow]
	})["node"]
	var shown: Dictionary = run("get_project")["nodes"].filter(
		func(node: Dictionary) -> bool: return node["id"] == pitch
	)[0]
	check_eq(shown["links"].size(), 1, "links")
	model.undo()
	check(model.node(pitch).is_empty(), "one step")
	model.redo()
	run("set_node", {"node": pitch, "links": []})
	check_eq(model.param_links(pitch), [], "no links")
	fails("set_node", {"node": pitch, "links": [follow.merged({"channel": "x"}, true)]}, "unknown channel")
	fails("set_node", {"node": "view", "links": [follow]}, "only sound nodes")
	fails("connect", {
		"from_node": pitch, "output": "audio", "to_node": "view", "input": "video"
	}, "expects video")
	check(run("list_types")["nodes"].has("AudioMix"), "types")
	model.free()
