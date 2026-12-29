extends TestCase
## Events in the project file, temporary changes and the work of events. Time is given by the tests.

const TREE := "builtin:models/christmas_tree.glb"
const Files := preload("res://tests/test_project_files.gd")
const Voices := preload("res://tests/test_voice.gd")

var model := ProjectModel.new()
var live := LiveGraph.new()
var commands: Commands
var host: EventHost
var tracking := Tracking.new()
var now := 100.0
var file := OS.get_cache_dir().path_join("vtube-events-%d.glb" % OS.get_process_id())


func link(from: String, to: String) -> Dictionary:
	return {"from": Array(from.split(".")), "to": Array(to.split("."))}


## A model with the clip "open", which lasts a second.
func write_model() -> void:
	var root := Node3D.new()
	var box := MeshInstance3D.new()
	box.mesh = BoxMesh.new()
	box.name = "Box"
	root.add_child(box)
	box.owner = root
	var animation := Animation.new()
	animation.length = 1.0
	var track := animation.add_track(Animation.TYPE_POSITION_3D)
	animation.track_set_path(track, "Box")
	animation.position_track_insert_key(track, 0.0, Vector3.ZERO)
	animation.position_track_insert_key(track, 1.0, Vector3.UP)
	var library := AnimationLibrary.new()
	library.add_animation("open", animation)
	var player := AnimationPlayer.new()
	player.add_animation_library("", library)
	root.add_child(player)
	player.owner = root
	var document := GLTFDocument.new()
	var state := GLTFState.new()
	document.append_from_scene(root, state)
	check_eq(document.write_to_filesystem(state, file), OK, "write a model")
	root.free()


## Scene "main" with hidden confetti, a gift and two cameras is shown; "break" is not.
func data(events: Array) -> Dictionary:
	var main := SceneRegistry.new_scene("main", "Main")
	main["objects"].append_array(
		[
			{"id": "confetti", "type": "particles", "visible": false},
			{"id": "stars", "type": "text", "text": "*", "visible": false},
			{"id": "gift", "type": "model", "model": file, "play": "event"},
			{"id": "side", "type": "camera", "position": [80, 0, 80]},
			{"id": "music", "type": "sound", "autostart": false},
		]
	)
	# A character needs all the tracking, so it is here only when it is moved.
	if "\"type\": \"pose\"" in str(events):
		main["objects"].append({"id": "me", "type": "avatar", "visible": false})
	return {
		"format_version": 7,
		"output": {"width": 64, "height": 36, "fps": 30},
		"nodes":
		[
			{"id": "cam", "type": "CameraSource"},
			{"id": "mask", "type": "PersonMask"},
			{"id": "show", "type": "SceneRender", "params": {"scene": "main"}},
			{"id": "blur", "type": "BackgroundBlur", "params": {"radius": 5}},
			{"id": "view", "type": "Output"},
		],
		"links":
		[
			link("cam.video", "mask.video"), link("cam.video", "show.video"),
			link("mask.mask", "show.mask"), link("show.video", "blur.video"),
			link("mask.mask", "blur.mask"), link("blur.video", "view.video"),
		],
		"scenes": [main, SceneRegistry.new_scene("break", "Break")],
		"events": events,
	}


func event(id: String, trigger: Dictionary, actions: Array, more: Dictionary = {}) -> Dictionary:
	return {"id": id, "trigger": trigger, "actions": actions}.merged(more)


func on_key(key: String) -> Dictionary:
	return {"type": "key", "key": key}


func showing(object: String, visible := true) -> Dictionary:
	return {"type": "object", "scene": "main", "object": object, "visible": visible}


func start(events: Array) -> void:
	write_model()
	var text := JSON.stringify(data(events))
	check_eq(model.load_text(text, "C:/p/a.vtube"), PackedStringArray(), "open")
	check_eq(model.errors, PackedStringArray(), "errors")
	tree.root.add_child(live)
	check_eq(live.apply(model.project), "", "apply")
	commands = Commands.new(live.stage)
	host = EventHost.new(commands, tracking)
	use()


## Gives the edited project to the events, as `LiveShow` does.
func use() -> void:
	commands.rebase(model.working)
	host.set_events(model.working.events)


func stop() -> void:
	live.free()
	model.free()
	DirAccess.remove_absolute(file)


func tick(seconds := 0.0) -> PackedStringArray:
	now += seconds
	tracking.advance(now)
	host.tick(now, commands.take_signals())
	return commands.flush(live.apply)


func press(key: String) -> void:
	host.press_key(key)
	tick(0.03)


func tap(key: String) -> void:
	press(key)
	host.release_key(key)
	tick(0.03)


func shows(object: String) -> bool:
	return live.stage.runtimes["main"].objects[object].data["visible"]


func texts() -> Array:
	return host.recent.map(func(item: Dictionary) -> String: return item["text"])


func test_mistakes_are_found_at_once() -> void:
	write_model()
	var bad := [
		event("a", {"type": "shout"}, [{"type": "dance"}], {"mode": "often"}),
		event("b", on_key("Ctrl+Ω"), [showing("cat")]),
		event("c", on_key("F5"), [{"type": "animation", "scene": "main", "object": "gift", "clip": "x"}]),
		event("d", on_key("F5"), [{"type": "node", "node": "fog", "values": {}}]),
		event("e", {"type": "timer", "period": 1}, [{"type": "scene", "scene": "end"}], {"mode": "hold"}),
		event("f", on_key("Ctrl+S"), [{"type": "node", "node": "blur", "values": {"radius": 900}}]),
		event("g", {"type": "key", "key": "A", "global": true}, [], {"scene": "nowhere"}),
		event("h", {"type": "smile", "level": 2}, [{"type": "camera", "scene": "main", "camera": "gift"}]),
		event("h", on_key("F6"), []),
		event("i", {"type": "signal", "name": ""}, [{"type": "mute", "node": "cam", "muted": true}]),
		event("ok", on_key("F7"), [showing("confetti")]),
		"text",
	]
	model.load_text(JSON.stringify(data(bad)), "C:/p/a.vtube")
	var expected := [
		["'a'", "cause 'shout'"], ["'a'", "action 1", "'dance'"], ["'a'", "'mode'"],
		["'b'", "Ctrl+Ω"], ["'b'", "action 1", "'cat'", "'main'"],
		["'c'", "action 1", "'gift'", "clip 'x'"], ["'d'", "node 'fog'"],
		["'d'", "F5", "event 'c'"], ["'e'", "scene 'end'"], ["'e'", "'hold'", "'timer'"],
		["'f'", "Ctrl+S", "saves"], ["'f'", "'radius'", "'blur'", "900"],
		["'g'", "needs Ctrl, Alt or Cmd"], ["'g'", "scene 'nowhere'"], ["'h'", "'level'"],
		["'h'", "'gift'", "not a camera"], ["'h'", "more than once"], ["'i'", "'name'"],
		["'i'", "'cam' cannot be muted"], ["event number 12"],
	]
	for words: Array in expected:
		var is_found := Array(model.errors).any(
			func(error: String) -> bool:
				return words.all(func(word: String) -> bool: return word in error)
		)
		check(is_found, "no error with %s in %s" % [words, model.errors])
	check(model.project != null and model.working == model.project, "the picture goes on")
	check_eq(
		model.working.events.map(func(item: Dictionary) -> String: return item["id"]), ["ok"],
		"other events work"
	)
	model.free()
	live.free()
	DirAccess.remove_absolute(file)


func test_events_survive_a_broken_graph() -> void:
	await start([event("pause", on_key("F2"), [{"type": "scene", "scene": "break"}])])
	model.add_node("BackgroundBlur", Vector2.ZERO)
	check(model.project == null and model.working != null, "only a node aside is broken")
	use()
	tap("F2")
	check_eq(commands.shown_scenes(), PackedStringArray(["break"]), "the scene that was not shown")
	check_eq(live.shown.nodes["show"].params["scene"], "break", "in the picture")
	stop()


func test_values_of_several_sources() -> void:
	await start([])
	var before := model.to_text()
	var radius := func() -> float: return commands.value(["node", "blur", "radius"])
	for order: Array in [["a", "b"], ["b", "a"]]:
		commands.set_node("a", "blur", {"radius": 10.0})
		commands.set_node("b", "blur", {"radius": 20.0})
		commands.set_object("a", "main", "stars", {"visible": true})
		commands.set_object("b", "main", "stars", {"visible": true, "text": "!"})
		check_eq(shows("stars"), false, "nothing before the flush")
		check_eq(tick(), PackedStringArray(), "flush")
		check_eq(radius.call(), 20.0, "the last one works")
		check_eq(live.shown.nodes["blur"].params["radius"], 20.0, "in the picture")
		commands.clear_source(order[0])
		tick()
		check_eq(radius.call(), 20.0 if order[0] == "a" else 10.0, "the other one is left")
		check(shows("stars"), "still visible")
		commands.clear_source(order[1])
		tick()
		check_eq(radius.call(), 5.0, "the saved one")
		check_eq(live.shown.nodes["blur"].params["radius"], 5.0, "the saved one in the picture")
		check(not shows("stars"), "hidden again")
	check(not commands.has_values(), "nothing is left")

	commands.set_node("a", "blur", {"radius": 10.0})
	commands.set_object("a", "main", "stars", {"visible": true, "size": 30.0})
	commands.show_camera("a", "main", "side")
	commands.set_scene("a", "main", {"ambient": 0.1})
	tick()
	check_eq(live.stage.runtimes["main"].data["camera"], "side", "the camera")
	model.scenes.set_object_value("main", "stars", "size", 40)
	use()
	tick()
	var stars: Dictionary = live.stage.runtimes["main"].objects["stars"].data
	check_eq(stars["visible"], true, "other fields stay temporary")
	check_eq(commands.value(["object", "main", "stars", "size"]), 40.0, "the edited one does not")
	model.undo()
	use()
	commands.reset()
	tick()
	check(not commands.has_values(), "Reset")
	check(not shows("stars"), "hidden")
	check_eq(live.stage.runtimes["main"].data["camera"], "camera", "the camera is back")
	check_eq(model.to_text(), before, "the file is the same")
	check(not model.can_undo(), "the history too")
	stop()


func test_nodes_with_one_scene() -> void:
	await start([event("pause", on_key("F2"), [{"type": "scene", "scene": "break"}])])
	# It comes first in the graph, but it is a view of its own.
	var next := model.copy_state()
	next["nodes"].insert(
		2, {"id": "corner", "type": "SceneRender", "params": {"scene": "main", "camera": "side"}}
	)
	next["nodes"].append({"id": "blend", "type": "Blend"})
	next["links"] = next["links"].filter(
		func(item: Dictionary) -> bool: return item["to"] != ["view", "video"]
	)
	next["links"].append_array(
		[
			link("cam.video", "corner.video"), link("mask.mask", "corner.mask"),
			link("blur.video", "blend.video"), link("corner.video", "blend.overlay"),
			link("blend.video", "view.video"),
		]
	)
	model.commit(next)
	check_eq(model.errors, PackedStringArray(), "errors")
	use()
	check_eq(live.apply(model.project), "", "apply")
	check_eq(commands.shown_scenes(), PackedStringArray(["main"]), "each scene once")
	check_eq(commands.scene_node(), "show", "the node with the active camera")
	tap("F2")
	check_eq(live.shown.nodes["show"].params["scene"], "break", "another scene")
	check_eq(live.shown.nodes["corner"].params["scene"], "main", "the corner keeps its own")
	commands.reset()
	tick()

	check("no camera 'gift'" in commands.set_node("a", "corner", {"camera": "gift"}), "only a camera")
	check_eq(commands.set_node("a", "corner", {"camera": "camera"}), "", "another camera")
	check_eq(commands.set_node("b", "corner", {"scene": "break"}), "", "a scene without the camera")
	check_eq(tick(), PackedStringArray(), "both")
	commands.reset()
	tick()

	# Unmuting may give the nodes different pictures, then nothing changes.
	next = model.copy_state()
	next["nodes"].append({"id": "key", "type": "ColorCorrection", "muted": true})
	next["links"] = next["links"].filter(
		func(item: Dictionary) -> bool: return item["to"] != ["corner", "video"]
	)
	next["links"].append_array([link("cam.video", "key.video"), link("key.video", "corner.video")])
	model.commit(next)
	check_eq(model.errors, PackedStringArray(), "a muted node lets the video through")
	use()
	check_eq(live.apply(model.project), "", "apply")
	commands.set_muted("a", "key", false)
	var errors := tick()
	check(errors.size() == 1 and "several nodes" in errors[0], "told: %s" % errors)
	check(live.shown.nodes["key"].muted, "the picture goes on without it")
	stop()


func test_wrong_commands_change_nothing() -> void:
	await start([])
	for error: String in [
		commands.set_object("a", "main", "cat", {"visible": true}),
		commands.set_object("a", "main", "stars", {"visible": 1}),
		commands.set_object("a", "main", "stars", {"parent": ""}),
		commands.set_object("a", "main", "gift", {"model": "nothing.glb"}),
		commands.set_node("a", "fog", {}),
		commands.set_node("a", "blur", {"radius": -1.0}),
		commands.set_node("a", "show", {"scene": "end"}),
		commands.set_muted("a", "cam", true),
		commands.show_scene("a", "end"),
		commands.show_camera("a", "main", "gift"),
		commands.play("main", "stars", "open"),
	]:
		check(error != "", "an error text")
	check(not commands.has_values(), "nothing was set")
	stop()


func test_muting_keeps_the_picture() -> void:
	await start([])
	var video := Protocol.Packet.new()
	video.type = Protocol.PacketType.VIDEO
	video.width = 64
	video.height = 36
	video.payload.resize(64 * 36 * 3)
	video.payload.fill(200)
	live.update_video(video)
	live.render()
	await tree.process_frame
	await RenderingServer.frame_post_draw
	live.finish_frame()
	var runner := live.runner
	for muted: bool in [true, false]:
		commands.set_muted("a", "blur", muted)
		check_eq(tick(), PackedStringArray(), "flush")
		check(live.runner == runner, "the old passes stay until the new ones have drawn")
		check_eq(live.shown.nodes["blur"].muted, muted, "muted")
		check("mask" in live.shown.analyses(), "the mask goes on")
		live.render()
		await RenderingServer.frame_post_draw
		check(live.finish_frame() and live.runner != runner, "new passes")
		runner = live.runner
		var picture := runner.input_texture(live.shown.find_type("Output")).get_image()
		check(picture.get_pixel(2, 2).r > 0.5, "not an empty frame")
	stop()


func test_modes() -> void:
	await start(
		[
			event("once", on_key("F1"), [showing("stars")]),
			event("hold", on_key("F2"), [showing("confetti")], {"mode": "hold"}),
			event("timed", on_key("F4"), [showing("confetti")], {"mode": "timed", "time": 5}),
			event("toggle", on_key("F5"), [showing("confetti")], {"mode": "toggle"}),
		]
	)
	tap("F1")
	tick(1000)
	check(shows("stars"), "once stays")
	host.reset()
	tick()
	check(not shows("stars"), "until Reset")

	press("F2")
	tick(3)
	check(shows("confetti"), "while the key is held")
	host.release_key("F2")
	tick()
	check(not shows("confetti"), "and no longer")

	tap("F4")
	tick(3)
	tap("F4")
	tick(4.9)
	check(shows("confetti"), "the repetition starts the time again")
	tick(0.2)
	check(not shows("confetti"), "over")

	tap("F5")
	check(shows("confetti"), "on")
	tap("F5")
	check(not shows("confetti"), "off")

	press("F2")
	tap("F4")
	host.release_key("F2")
	tick()
	check(shows("confetti"), "the second event still shows it")
	tick(6)
	check(not shows("confetti"), "nobody does")
	stop()


func test_actions_come_together() -> void:
	await start(
		[
			event(
				"party", on_key("Ctrl+Alt+1"),
				[
					showing("confetti"),
					{"type": "animation", "scene": "main", "object": "gift", "clip": "open"},
					{"type": "camera", "scene": "main", "camera": "side"},
					{"type": "signal", "name": "music"},
				]
			),
			event("music", {"type": "signal", "name": "music"}, [showing("stars")]),
			event(
				"pause", on_key("F2"),
				[
					{"type": "scene", "scene": "break"},
					{"type": "node", "node": "blur", "values": {"radius": 40}},
				],
				{"mode": "toggle"}
			),
			event("back", {"type": "scene_shown", "scene": "break"}, [showing("stars", false)]),
			event("only_break", on_key("F6"), [showing("confetti", false)], {"scene": "break"}),
		]
	)
	press("Ctrl+Alt+1")
	var runtime: SceneRuntime = live.stage.runtimes["main"]
	check(shows("confetti"), "confetti")
	check_eq(runtime.data["camera"], "side", "the camera")
	runtime.advance(0.5)
	check(absf(runtime.objects["gift"].animation_position() - 0.5) < 0.001, "the clip")
	check(not shows("stars"), "the signal is heard in the next frame")
	tick(0.03)
	check(shows("stars"), "now")
	tap("F6")
	check(shows("confetti"), "an event of another scene")
	press("F2")
	check_eq(live.shown.nodes["show"].params["scene"], "break", "the scene")
	check_eq(live.shown.nodes["blur"].params["radius"], 40.0, "the node")
	host.release_key("F2")
	tick()
	check(not shows("stars"), "the scene was shown")
	tap("F6")
	check(not shows("confetti"), "the event of this scene")
	tap("F2")
	check_eq(live.shown.nodes["show"].params["scene"], "main", "the previous scene")
	stop()


func test_timer() -> void:
	await start([event("tick", {"type": "timer", "period": 60}, [showing("stars")], {"mode": "toggle"})])
	tick()
	tick(59)
	check(not shows("stars"), "not yet")
	tick(1.1)
	check(shows("stars"), "after a minute")
	tick(59.95)
	check(not shows("stars"), "exactly every minute")
	tick(1000)
	check_eq(host.recent.size(), 3, "one start after a long sleep")
	stop()


func test_circles_are_broken() -> void:
	var to := func(scene: String) -> Array: return [{"type": "scene", "scene": scene}]
	await start(
		[
			event("self", {"type": "signal", "name": "a"}, [{"type": "signal", "name": "a"}]),
			event("there", {"type": "scene_shown", "scene": "break"}, to.call("main")),
			event("back", {"type": "scene_shown", "scene": "main"}, to.call("break"), {"enabled": false}),
		]
	)
	for step: float in [0.01, 0.1]:  # both too often and too long
		commands.send("a")
		for i in 60:
			tick(step)
		check("circle" in texts()[0] or "20 times" in texts()[0], "the reason: %s" % [texts()[0]])
		check(host.stopped_text("self") != "", "it is off")
		var count := host.recent.size()
		commands.send("a")
		tick(2.0)
		check_eq(host.recent.size(), count, "and stays so")
		host.reset()
	model.events.set_value("back", "enabled", true)
	use()
	commands.show_scene("test", "break")
	for i in 100:
		tick(0.1)
	check(host.stopped_text("there") != "" or host.stopped_text("back") != "", "scenes in a circle")
	stop()


## What the tracker sends when the channels must be like this.
func look(values: Dictionary) -> void:
	var movements := PackedFloat32Array()
	movements.resize(Protocol.FACE_MOVEMENTS.size())
	var full := {
		"smile": ["mouthSmileLeft", "mouthSmileRight", 0.8], "blink_left": ["eyeBlinkLeft", 0.7],
		"blink_right": ["eyeBlinkRight", 0.7],
	}
	for channel: String in values:
		for name: String in full[channel].slice(0, -1):
			movements[Protocol.FACE_MOVEMENTS.find(name)] = values[channel] * full[channel][-1]
	tracking.receive_expression(movements, true)


## Feeds one number as an expression, 30 times in a second.
func act(field: String, values: Array) -> void:
	for value: float in values:
		look({field: value})
		tracking.receive_pose(PackedFloat32Array([1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, -60, 1]), true)
		tick(1 / 30.0)


func repeat(value: float, count: int) -> Array:
	var result: Array = []
	result.resize(count)
	result.fill(value)
	return result


func test_expressions() -> void:
	await start(
		[
			event("glow", {"type": "smile", "level": 0.6}, [showing("stars")], {"mode": "hold"}),
			event("wink", {"type": "wink_left", "level": 0.4}, [showing("confetti")], {"mode": "hold"}),
			event("found", {"type": "face_found"}, []),
			event("lost", {"type": "face_lost"}, []),
		]
	)
	check_eq(model.project.analyses(), PackedStringArray(["pose", "expression", "mask"]), "analyses")
	tick(1)
	check_eq(host.recent.size(), 0, "nobody was here")
	act("smile", [0.9, 0.9])
	check(not shows("stars"), "too short")
	act("smile", [0.0])
	act("smile", repeat(0.9, 8))
	check(shows("stars"), "a smile of 0.27 s")
	var count := host.recent.size()
	for i in 20:
		act("smile", [0.55, 0.65])
	check(shows("stars"), "trembling near the level")
	check_eq(host.recent.size(), count, "one start")
	act("smile", [0.45])
	check(not shows("stars"), "over")

	for i in 10:
		look({"blink_left": 1.0, "blink_right": 0.9})
		tick(1 / 30.0)
	check(not shows("confetti"), "an ordinary blink")
	act("blink_right", repeat(1.0, 10))
	check(not shows("confetti"), "the other eye")
	act("blink_left", repeat(1.0, 10))
	check(shows("confetti"), "a wink")

	# The camera is gone: no packets at all.
	for i in 30:
		tick(0.05)
	check(not shows("confetti"), "no face, no expression")
	var titles := host.recent.map(func(item: Dictionary) -> String: return item["title"])
	check_eq(titles.count("found"), 1, "found once: %s" % [titles])
	check_eq(titles.count("lost"), 1, "lost once: %s" % [titles])
	stop()


func test_analyses_only_when_needed() -> void:
	await start([event("glow", {"type": "smile"}, [], {"enabled": false}), event("k", on_key("F2"), [])])
	check("expression" not in model.project.analyses(), "a disabled event")
	model.events.set_value("glow", "enabled", true)
	check("expression" in model.project.analyses(), "an enabled one")
	stop()


func test_test_button() -> void:
	await start(
		[
			event("a", on_key("F2"), [showing("stars")], {"mode": "hold", "scene": "break"}),
			event("b", on_key("F4"), [showing("confetti")], {"enabled": false}),
		]
	)
	var before := model.to_text()
	host.test("a")
	host.test("b")
	tick()
	check(shows("stars") and shows("confetti"), "both work")
	tick(EventHost.TEST_HOLD_S + 0.1)
	check(not shows("stars"), "an event without its cause ends itself")
	check_eq(model.to_text(), before, "the file is the same")
	stop()


func test_deleting_cleans_events() -> void:
	await start(
		[
			event("party", on_key("F2"), [showing("confetti"), showing("stars")], {"name": "Party"}),
			event("limited", on_key("F4"), [], {"scene": "break"}),
			event("shown", {"type": "scene_shown", "scene": "break"}, []),
			event("soft", on_key("F5"), [{"type": "node", "node": "blur", "values": {"radius": 1}}]),
		]
	)
	var before := model.to_text()
	var said: Array[String] = []
	model.events_cleaned.connect(func(text: String) -> void: said.append(text))
	model.scenes.remove_object("main", "confetti")
	check_eq(model.events.actions("party").size(), 1, "the action is gone")
	check("1 action" in said[-1] and "Party" in said[-1], "it is said: %s" % [said])
	check_eq(model.errors, PackedStringArray(), "no errors")
	model.undo()
	check_eq(model.to_text(), before, "both are back in one step")
	model.scenes.remove_scene("break")
	check_eq(model.events.ids(), PackedStringArray(["party", "soft"]), "events of the scene")
	model.undo()
	model.dissolve_nodes(["blur"])
	check_eq(model.events.actions("soft"), [], "an event without actions stays")
	model.undo()
	check_eq(model.to_text(), before, "back again")
	stop()


## Everything that can be made in the editor has no mistakes.
func test_model_makes_correct_events() -> void:
	await start([])
	var events := model.events
	var id := events.add_event()
	check_eq(model.errors, PackedStringArray(), "a new event")
	for type: String in EventRegistry.TRIGGERS:
		check_eq(events.set_trigger_type(id, type), "", type)
		check_eq(model.errors, PackedStringArray(), type)
		check_eq(events.set_value(id, "mode", "hold") == "", EventRegistry.can_hold(type), type)
	for type: String in EventRegistry.ACTIONS:
		check_eq(events.add_action(id, type), "", type)
		if type in ["sound", "pose"]:  # the user chooses the file, and there is no avatar
			check(not model.event_problems.is_empty(), "nothing to choose yet")
			events.remove_action(id, events.actions(id).size() - 1)
		check_eq(model.errors, PackedStringArray(), type)
	events.set_action_value(id, 0, "scene", "break")
	check_eq(model.errors, PackedStringArray(), "objects of another scene")
	events.set_trigger_type(id, "key")
	check("saves" in events.set_trigger_value(id, "key", "Ctrl+S"), "a busy key")
	check("Ctrl, Alt or Cmd" in events.check_key(id, "A", true), "a letter")
	check_eq(events.set_trigger_value(id, "key", "F2"), "", "a key")
	var other := events.duplicate_event(id)
	check("already starts" in events.set_trigger_value(other, "key", "F2"), "the key of another event")
	events.set_value(id, "scene", "main")
	events.set_value(other, "scene", "break")
	check_eq(events.set_trigger_value(other, "key", "F2"), "", "events of different scenes")
	check("already starts" in events.set_value(other, "scene", ""), "the scene separates them")
	check_eq(model.errors, PackedStringArray(), "correct")
	events.remove_event(other)
	check_eq(events.ids(), PackedStringArray([id]), "removed")
	stop()


func test_key_names() -> void:
	var press_of := func(code: Key, control := false, alt := false, physical := KEY_NONE) -> String:
		var key := InputEventKey.new()
		key.keycode = code
		key.physical_keycode = physical
		key.ctrl_pressed = control
		key.alt_pressed = alt
		return KeyNames.from_event(key)
	check_eq(press_of.call(KEY_1, true, true), "Ctrl+Alt+1", "with modifiers")
	check_eq(press_of.call(KEY_F12), "F12", "alone")
	check_eq(press_of.call(KEY_CTRL, true), "", "a modifier")
	check_eq(press_of.call(0x03C2, true, false, KEY_Q), "Ctrl+Q", "another layout")
	for text: String in ["Alt+Ctrl+1", "Ctrl+", "F25", "Ctrl+Ctrl+A", "Enter"]:
		check(KeyNames.check(text, false) != "", text)
	for text: String in ["F1", "Shift+F1", "Ctrl+Alt+1", "Cmd+Space"]:
		check_eq(KeyNames.check(text, true), "", text)
	model.free()
	live.free()


func test_an_avatar_moves() -> void:
	const SIT := "builtin:poses/sit.vrma"
	const WAVE := "builtin:poses/wave.vrma"
	var act := func(more: Dictionary) -> Array:
		return [{"type": "pose", "scene": "main", "object": "me", "pose": SIT}.merged(more, true)]
	start([
		event("sit", on_key("F2"), act.call({"play": "keep"}), {"mode": "toggle"}),
		event("wave", on_key("F4"), act.call({"pose": WAVE})),
	])
	var me: SceneObject = live.stage.runtimes["main"].objects["me"]
	var poses := (me.content as SceneAvatar).poses
	var before := model.to_text()
	tap("F2")
	check_eq(me.data["pose"], Assets.resolve(SIT, ""), "sits")
	check(not poses.is_playing_once(), "it is kept")
	tap("F4")
	check(poses.is_playing_once(), "waves")
	check_eq(me.data["pose"], Assets.resolve(SIT, ""), "and sits on")
	tap("F2")
	check_eq(me.data["pose"], "", "stands up")
	check_eq(model.to_text(), before, "the file is the same")
	stop()

	for bad: Array in [
		[{"object": "gift"}, "is not an avatar"], [{"pose": "no.vrma"}, "was not found"],
		[{"pose": "a.png"}, ".vrma"], [{"play": "often"}, "must be one of"],
	]:
		var checker := EventChecker.new(
			{"main": {"objects": [{"id": "me", "type": "avatar"}, {"id": "gift", "type": "model"}]}}, {}, ""
		)
		checker.check([event("a", on_key("F2"), act.call(bad[0]))])
		check(bad[1] in str(checker.problems), "%s: %s" % [bad[0], checker.problems])


func test_sounds() -> void:
	var folder := OS.get_cache_dir().path_join("vtube-event-sounds-%d" % OS.get_process_id())
	var bell := Files.tone(folder.path_join("bell.wav"))
	var played := [
		event("ding", on_key("F2"), [{"type": "sound", "file": bell, "volume": -6}, showing("stars")]),
		event("ding2", on_key("F4"), [{"type": "sound", "file": bell}], {"enabled": false}),
	]
	start(played)
	press("F2")
	check(shows("stars"), "other actions work without a Sounds node")
	host.release_key("F2")
	host.press_key("F2")
	host.tick(now, [])
	check_eq(commands.flush(live.apply), PackedStringArray(), "told once")

	var heard: Array = []
	commands.sound_out = func(stream: AudioStream, volume: float) -> bool:
		heard.append([stream, volume])
		return true
	host.test("ding2")
	host.test("ding")
	check_eq(tick(), PackedStringArray(), "no errors")
	check_eq(heard.map(func(item: Array) -> float: return item[1]), [0.0, -6.0], "both with their volume")
	check(heard[0][0] is AudioStreamWAV and heard[0][0] == heard[1][0], "the file is read once")
	commands.sound_out = func(_stream: AudioStream, _volume: float) -> bool: return false
	host.test("ding")
	host.test("ding2")
	check_eq(tick(), PackedStringArray([Commands.NOT_HEARD]), "one note for two sounds")
	host.test("ding")
	check_eq(tick(), PackedStringArray(), "and no more")

	heard.clear()
	DirAccess.remove_absolute(bell)
	host.test("ding")
	tick()
	check("bell.wav" in texts()[-1] or "bell.wav" in texts()[0], "a missing file: %s" % [texts()])
	stop()
	AppCase._remove(folder)


func test_mistakes_in_sounds() -> void:
	var bell := Files.tone(file.get_basename() + ".wav")
	var bad := [
		event("a", on_key("F2"), [{"type": "sound"}]),
		event("b", on_key("F4"), [{"type": "sound", "file": "no.ogg"}]),
		event("c", on_key("F6"), [{"type": "sound", "file": "a.flac"}]),
		event("d", on_key("F7"), [{"type": "sound", "file": bell, "volume": 40}]),
		event("ok", on_key("F8"), [{"type": "sound", "file": bell}]),
	]
	model.load_text(JSON.stringify(data(bad)), "C:/p/a.vtube")
	check_eq(model.event_problems.map(str), [
		"event 'a': action 1: choose a sound file",
		"event 'b': action 1: file 'no.ogg' was not found",
		"event 'c': action 1: 'file' cannot load 'a.flac': only WAV, OGG and MP3 sounds are supported",
		"event 'd': action 1: 'volume' is 40.0, but must be between -60.0 and 12.0",
	], "mistakes")
	check(model.events.set_action_value("ok", 0, "volume", 99.0) != "", "too loud")
	check(model.events.set_action_value("ok", 0, "file", "a.txt") != "", "not a sound")
	check_eq(model.events.set_action_value("ok", 0, "volume", -3.0), "", "a good volume")
	check_eq(model.events.add_action("ok", "sound"), "", "another action")
	check_eq(model.events.actions("ok")[1], {"type": "sound", "file": "", "volume": 0.0}, "its fields")
	model.free()
	live.free()
	DirAccess.remove_absolute(bell)


## Sound goes the whole way: the microphone, its analysis, the channel, the event.
func test_a_loud_voice() -> void:
	start([event("loud", {"type": "voice"}, [showing("stars")], {"mode": "hold"})])
	var voices := Voices.new()
	voices.random.seed = 3
	var device := Voices.FakeDevice.new()
	var microphone := Microphone.new()
	microphone.device = device
	var say := func(sound: PackedVector2Array) -> float:
		var top := 0.0
		for begin in range(0, sound.size(), 1600):
			device.frames = sound.slice(begin, begin + 1600)
			var values := microphone.poll(now, model.project.analyses().has("voice"))
			if not values.is_empty():
				tracking.receive_voice(values)
			tick(1600 / Voices.RATE)
			top = maxf(top, host.strength(model.working.events[0]["trigger"]))
		return top
	var strength: float = say.call(voices.noise(1.5, 0.0005))
	check(strength < 0.15 and not shows("stars"), "silence: %s" % strength)
	check_eq(host.recent.size(), 0, "nothing has started")
	strength = say.call(voices.sing("aa", 0.6))
	check(strength > 0.7 and shows("stars"), "loud speech: %s" % strength)
	say.call(voices.noise(0.8, 0.0005))
	check(not shows("stars"), "silence again")
	check_eq(host.recent.size(), 1, "started once")
	model.events.set_value("loud", "enabled", false)
	microphone.poll(now, model.project.analyses().has("voice"))
	check_eq(device.log[-1], "stop", "the microphone is closed for a disabled event")
	stop()


func test_sound_objects() -> void:
	var path := preload("res://tests/test_project_files.gd").tone(
		OS.get_cache_dir().path_join("vtube-events-%d.wav" % OS.get_process_id()), 1.0
	)
	var playing := func(action := "play", scene := "main") -> Dictionary:
		return {"type": "scene_sound", "scene": scene, "object": "music", "do": action}
	await start([
		event("once", on_key("A"), [playing.call()]),
		event("stop", on_key("B"), [playing.call("stop")]),
		event("held", on_key("C"), [playing.call()], {"mode": "hold"}),
		event("away", on_key("D"), [{"type": "scene", "scene": "break"}]),
	])
	check_eq(model.scenes.set_object_value("main", "music", "file", path), "", "the file")
	use()
	var is_on := func() -> bool: return host.sounds.is_playing("main", "music")
	press("A")
	check(is_on.call(), "started")
	host.release_key("A")
	tick()
	check(is_on.call(), "once: it goes on")
	tap("B")
	check(not is_on.call(), "stopped")
	press("C")
	check(is_on.call(), "while the key is held")
	host.release_key("C")
	tick(0.03)
	check(not is_on.call(), "released")
	press("A")
	tap("D")
	check(not is_on.call(), "the scene is gone")
	host.release_key("A")
	tap("A")
	check("not on the air" in texts()[0], "told: %s" % texts()[0])
	var wrong: Array = [event("bad", on_key("E"), [playing.call().merged({"object": "stars"}, true)])]
	check_eq(EventChecker.new(model.checked_scenes, {}, "").check(wrong), [], "only a sound can play")
	stop()
	DirAccess.remove_absolute(path)
