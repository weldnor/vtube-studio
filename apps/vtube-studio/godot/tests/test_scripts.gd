extends TestCase
## Lua scripts of scenes and objects. Time is given by the tests, files are in a folder of their own.

const STEP := 0.05
const Files := preload("res://tests/test_project_files.gd")

var model := ProjectModel.new()
var live := LiveGraph.new()
var commands: Commands
var events: EventHost
var host: ScriptHost
var tracking := Tracking.new()
var now := 100.0
var folder := OS.get_cache_dir().path_join("vtube-scripts-%d" % OS.get_process_id())


func link(from: String, to: String) -> Dictionary:
	return {"from": Array(from.split(".")), "to": Array(to.split("."))}


func write(name: String, text: String) -> void:
	var file := FileAccess.open(folder.path_join("scripts").path_join(name), FileAccess.WRITE)
	file.store_string(text)
	file.close()


## Scene "main" is shown: a box with a small ball in it, snow, a title. "break" has a title too.
## `scripts` maps "scene" or "scene/object" to the text of its script.
func start(scripts: Dictionary, project_events: Array = []) -> void:
	DirAccess.make_dir_recursive_absolute(folder.path_join("scripts"))
	var main := SceneRegistry.new_scene("main", "Main")
	main["objects"].append_array(
		[
			# The child comes first in the file: the order must be that of the tree.
			{"id": "ball", "type": "light", "parent": "box", "position": [0, 10, 0]},
			{"id": "box", "type": "light", "position": [1, 2, 3]},
			{"id": "snow", "type": "particles", "visible": false, "appear": "none"},
			{"id": "title", "type": "text", "text": "Hi"},
			{"id": "side", "type": "camera", "position": [80, 0, 80]},
			{"id": "timer", "type": "timer"},
			{"id": "auto", "type": "timer", "parent": "box", "wait_time": 0.48, "autostart": true},
			{"id": "me", "type": "avatar", "visible": false},
		]
	)
	var pause := SceneRegistry.new_scene("break", "Break")
	pause["objects"].append({"id": "title", "type": "text", "text": "Soon"})
	for scene: Dictionary in [main, pause]:
		for key: String in scripts:
			var file := key.replace("/", "-") + ".lua"
			var owner := scene if key == scene["id"] else {}
			if key.begins_with(scene["id"] + "/"):
				owner = ProjectModel.find_in(scene["objects"], key.get_slice("/", 1))
			if not owner.is_empty():
				owner["script"] = "scripts/" + file
				write(file, scripts[key])
	var data := {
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
		"scenes": [main, pause],
		"events": project_events,
	}
	var path := folder.path_join("a.vtube")
	check_eq(model.load_text(JSON.stringify(data), path), PackedStringArray(), "open")
	check_eq(model.errors, PackedStringArray(), "errors")
	tree.root.add_child(live)
	check_eq(live.apply(model.project), "", "apply")
	commands = Commands.new(live.stage)
	events = EventHost.new(commands, tracking)
	host = ScriptHost.new(commands, live.stage, tracking)
	use()


## Gives the edited project to everybody, as `LiveShow` does.
func use() -> void:
	commands.rebase(model.working)
	events.set_events(model.working.events)
	host.set_project(model.working)


func stop() -> void:
	live.free()
	model.free()
	for file in DirAccess.get_files_at(folder.path_join("scripts")):
		DirAccess.remove_absolute(folder.path_join("scripts").path_join(file))
	DirAccess.remove_absolute(folder.path_join("scripts"))
	DirAccess.remove_absolute(folder)


func tick(count := 1) -> void:
	for i in count:
		now += STEP
		tracking.advance(now)
		var signals := commands.take_signals()
		events.tick(now, signals)
		host.tick(now, signals)
		check_eq(commands.flush(live.apply), PackedStringArray(), "flush")


func press(key: String) -> void:
	events.press_key(key)
	host.press_key(key)
	tick()
	events.release_key(key)
	tick()


func field(object: String, name: String, scene := "main") -> Variant:
	return live.stage.runtimes[scene].objects[object].data[name]


func scene_field(name: String) -> Variant:
	return live.stage.runtimes["main"].data[name]


func param(id: String, key: String) -> Variant:
	return commands.effective().nodes[id].params[key]


func texts() -> Array:
	return host.entries.map(func(entry: ScriptHost.Entry) -> String: return entry.text)


## The only mistake in the log.
func check_mistake(file: String, line: int, part: String) -> void:
	var wrong := host.entries.filter(func(entry: ScriptHost.Entry) -> bool: return entry.is_error)
	check_eq(wrong.size(), 1, "mistakes in %s" % [texts()])
	if wrong.size() == 1:
		check_eq(wrong[0].place(), "%s:%d" % [file, line], "place of '%s'" % wrong[0].text)
		check(part in wrong[0].text, "'%s' is not in '%s'" % [part, wrong[0].text])


func test_a_ball_swings_at_any_rate() -> void:
	start({"main/ball": """
local time = 0
function update(dt)
	time = time + dt
	self.position.y = 10 + math.sin(time * 2) * 5
end
"""})
	var before := model.to_text()
	tick(21)
	check(absf(field("ball", "position")[1] - (10 + sin(2.0) * 5)) < 0.001, "after a second")
	check_eq([field("ball", "position")[0], field("ball", "position")[2]], [0.0, 0.0], "the rest")
	now += 0.5 - STEP
	tick()
	check(absf(field("ball", "position")[1] - (10 + sin(3.0) * 5)) < 0.001, "one long frame")
	check_eq(model.to_text(), before, "the file")
	check(not model.is_modified() and not model.can_undo(), "nothing to save or undo")
	stop()


func test_nil_takes_the_change_back() -> void:
	start({"main": """
function on_key(key)
	if key == "A" then
		self.ambient = 2
		self.background = "#102030"
		object("box").position = {7, 8, 9}
		node("blur").radius = 40
	else
		self.ambient = nil
		self.background = nil
		object("box").position = nil
		node("blur").radius = nil
	end
end
"""})
	tick()
	press("A")
	check_eq([scene_field("ambient"), scene_field("background")], [2.0, "#102030"], "scene")
	check_eq(field("box", "position"), [7.0, 8.0, 9.0], "object")
	check_eq(param("blur", "radius"), 40.0, "node")
	press("B")
	check_eq([scene_field("ambient"), scene_field("background")], [0.5, "video"], "scene is back")
	check_eq(field("box", "position"), [1.0, 2.0, 3.0], "object is back")
	check_eq(param("blur", "radius"), 5.0, "node is back")
	check(not commands.has_values(), "nothing is left")
	check_eq(texts(), [], "log")
	stop()


func test_a_key_changes_the_emotion() -> void:
	start({"main/me": """
function on_key(key)
	if key == "H" then self.expression = "happy" elseif key == "N" then self.expression = nil end
	if key == "S" then self.strength = 0.5 end
	if key == "X" then self.expression = "" end
end
"""})
	var before := model.to_text()
	tick()
	check_eq(field("me", "expression"), "none", "calm")
	press("H")
	check_eq(field("me", "expression"), "happy", "a key makes it happy")
	press("S")
	check_eq(field("me", "strength"), 0.5, "another field")
	press("N")
	check_eq(field("me", "expression"), "none", "and calm again")
	check_eq(model.to_text(), before, "the file")
	check(not model.is_modified() and not model.can_undo(), "nothing to save or undo")
	press("X")
	check_mistake("main-me.lua", 5, "name of an expression")
	stop()


func test_an_event_and_a_script_on_one_field() -> void:
	var show := {"type": "object", "scene": "main", "object": "snow", "visible": true}
	start(
		{"main": "function on_key(key) object('snow').visible = key == 'B' and nil end"},
		[{"id": "e", "trigger": {"type": "key", "key": "F5"}, "actions": [show]}]
	)
	tick()
	press("F5")
	check_eq(field("snow", "visible"), false, "the script was the last")
	press("B")
	check_eq(field("snow", "visible"), true, "the event is under it")
	stop()


func test_a_key_of_an_event_comes_as_a_signal() -> void:
	start(
		{
			"main/box": "function on_event(name, data) print(name, data) send('back', {1, {on = true}}) end",
			"main/ball": "function on_event(name, data) if data then print(data[1], data[2].on) end end",
		},
		[
			{
				"id": "a", "trigger": {"type": "key", "key": "Ctrl+Alt+1", "global": true},
				"actions": [{"type": "signal", "name": "party"}],
			},
			{
				"id": "b", "trigger": {"type": "signal", "name": "back"},
				"actions": [{"type": "node", "node": "blur", "values": {"radius": 30}}],
			},
		]
	)
	tick()
	events.press_key("Ctrl+Alt+1")
	tick(3)
	check_eq(texts()[0], "party\tnil", "the signal of the event")
	check("1\ttrue" in texts(), "data goes to another script: %s" % [texts()])
	check_eq(param("blur", "radius"), 30.0, "the signal of the script starts an event")
	tick(40)
	check_eq(events.stopped_text("b") != "", true, "an endless circle is stopped")
	stop()


func test_the_order_of_calls() -> void:
	var text := """
print("load NAME")
function start() print("start NAME") end
function update() if not done then done = true print("update NAME") end end
"""
	var scripts := {}
	for name: String in ["main", "main/box", "main/ball"]:
		scripts[name] = text.replace("NAME", name.get_file())
	start(scripts)
	tick(3)
	var order := func(word: String) -> Array:
		return texts().filter(func(line: String) -> bool: return line.begins_with(word))
	check_eq(order.call("start"), ["start ball", "start box", "start main"], "start")
	check_eq(order.call("update"), ["update main", "update box", "update ball"], "update")
	stop()


func test_a_hidden_object_shows_itself() -> void:
	start({"main/snow": "function on_event(name) if name == 'snow' then self.visible = true end end"})
	tick()
	commands.send("rain")
	tick()
	check_eq(field("snow", "visible"), false, "another event")
	commands.send("snow")
	tick()
	check_eq(field("snow", "visible"), true, "shown")
	stop()


func test_one_file_on_two_objects() -> void:
	start({"main/box": "", "main/ball": """
count = 0
local sum = 0
function update()
	local step = self.id == "ball" and 1 or 2
	count, sum = count + step, sum + step
	self.energy = count + sum
end
"""})
	model.scenes.set_object_value("main", "box", "script", "scripts/main-ball.lua")
	use()
	tick(3)
	check_eq([field("ball", "energy"), field("box", "energy")], [6.0, 12.0], "own variables")
	stop()


func test_another_scene() -> void:
	start({
		"main": """
local count = 0
function start() print("main starts") self.ambient = 3 node("blur").radius = 33 end
function on_key(key) if key == "F2" then show_scene("break") end end
""",
		"break": """
function start() print("break starts") object("title").text = "Now" end
function on_key(key) if key == "F2" then show_scene("main") end end
""",
	})
	tick()
	check_eq(commands.value(["scene", "main", "ambient"]), 3.0, "changed")
	host.press_key("F2")
	tick()
	check_eq(commands.shown_scenes(), PackedStringArray(["break"]), "another scene")
	check_eq(field("title", "text", "break"), "Now", "it starts before its first frame")
	check_eq(commands.value(["scene", "main", "ambient"]), 0.5, "values of a hidden scene are gone")
	check_eq(param("blur", "radius"), 33.0, "nodes keep them")
	host.press_key("F2")
	tick()
	check_eq(texts(), ["main starts", "break starts", "main starts"], "log")
	stop()


func test_names_of_scripts() -> void:
	start({"main/ball": """
assert(self.id == "ball" and self.type == "light" and self == object("ball"))
assert(self.position.x == 0 and self.position[2] == 10 and #self.position == 3)
assert(tostring(self.position) == "(0.0, 10.0, 0.0)", tostring(self.position))
assert(self.visible == true and self.kind == "point" and self.color == "#ffffff")
assert(scene.id == "main" and scene.camera == "camera" and scene.background == "video")
local home = self.position
self.position.y = 50
assert(home.y == 10 and self.position.y == 50, "a position that was taken stays")
self.position = home
assert(self.position.y == 10)
self.position = {x = 1, y = 2, z = 3}
self.color = "#ff0000"
object("title").position = {5, 6}
object("title").text = "Score: " .. 5
assert(object("title").position.y == 6)
assert(object("snow").amount == 1500 and math.type(object("snow").amount) == "integer")
show_camera("side")
assert(scene.camera == "side")
assert(node("blur").enabled and node("blur").radius == 5)
node("blur").enabled = false
assert(not node("blur").enabled)
assert(head.visible == false and head.position.x == 0)
print("a", 1, nil, true)
"""})
	tick()
	check_eq(texts(), ["a\t1\tnil\ttrue"], "log")
	check_eq(host.entries[0].place(), "main-ball.lua:24", "place of print")
	check_eq(field("ball", "position"), [1.0, 2.0, 3.0], "position")
	check_eq(field("ball", "color"), "#ff0000", "color")
	check_eq(field("title", "position"), [5.0, 6.0], "percent of the frame")
	check_eq(field("title", "text"), "Score: 5", "text")
	check_eq(scene_field("camera"), "side", "camera")
	check_eq(commands.effective().nodes["blur"].muted, true, "the node is off")
	stop()


func test_the_head() -> void:
	start({"main": """
function update()
	object("box").position = head.position
	object("box").rotation = head.rotation
	object("snow").visible = head.visible
	assert(object("head").position.x == head.position.x)
end
"""})
	check("pose" in model.project.analyses(), "scripts need the pose")
	var place := Transform3D(Basis(Vector3.UP, 0.5), Vector3(5, 7, -61.1859))
	var o := place.origin
	var b := place.basis
	live.stage.set_pose(PackedFloat32Array([
		b.x.x, b.x.y, b.x.z, 0, b.y.x, b.y.y, b.y.z, 0, b.z.x, b.z.y, b.z.z, 0, o.x, o.y, o.z, 1,
	]), true)
	var runtime: SceneRuntime = live.stage.runtimes["main"]
	runtime.advance(0.01)
	tick()
	check_eq(field("snow", "visible"), true, "the face is seen")
	var pivot: Vector3 = runtime.objects["head"].pivot.global_position * 100.0
	check(SceneMath.to_vector(field("box", "position")).distance_to(pivot) < 0.01,
		"in the place of the object: %s and %s" % [field("box", "position"), pivot])
	check(pivot.length() > 1.0, "not in the middle")
	check(absf(field("box", "rotation")[1] - rad_to_deg(0.5)) < 0.01, "turned")
	runtime.advance(1.0)
	live.stage.set_pose(PackedFloat32Array(), false)
	runtime.advance(1.0)
	tick()
	check_eq(field("snow", "visible"), false, "the face is lost")
	stop()


func test_pose_only_for_scenes_that_need_it() -> void:
	start({"main/title": ""})
	model.scenes.remove_object("main", "head")
	model.scenes.remove_object("main", "me")
	check("pose" in model.project.analyses(), "a script may ask for the head")
	model.scenes.set_object_value("main", "title", "script", "")
	check("pose" not in model.project.analyses(), "nobody needs it")
	stop()


func test_mistakes_name_the_line() -> void:
	var cases := {
		"node('blur').raduis = 5": "node 'blur' has no parameter 'raduis'",
		"print(node('blur').raduis)": "node 'blur' has no parameter 'raduis'",
		"node('fog')": "there is no working node 'fog'",
		"object('cat')": "there is no object 'cat'",
		"object(snow)": "object() needs a name in quotes",
		"self.colour = 1": "object 'ball' has no field 'colour'",
		"scene.fog = 1": "the scene has no field 'fog'",
		"head.size = 1": "the head has no field 'size'",
		"head.visible = false": "comes from the tracker",
		"object('head').position = {1, 2, 3}": "comes from the tracker",
		"self.position.w = 1": "'position' has no part 'w'",
		"object('title').position.z = 1": "'position' has no part 'z'",
		"self.position.x = 'a'": "must be a number",
		"self.position.x = 0/0": "must be a number",
		"self.position = {1, 2}": "must be a number",
		"self.position = 5": "must be a number",
		"self.energy = 100": "must be between",
		"self.script = 'x.lua'": "has no field 'script' to change",
		"self.id = 'x'": "has no field 'id'",
		"show_scene('end')": "there is no working scene 'end'",
		"show_camera('ball')": "there is no camera 'ball'",
		"send('a', print)": "can be sent",
		"local a\n\n\na.b = 1": "attempt to index a nil value",
		"error('mine')": "mine",
	}
	start({"main/ball": ""})
	for text: String in cases:
		host.clear_log()
		host.files.write(folder.path_join("scripts/main-ball.lua"), "\n\nfunction start()\n\t%s\nend" % text)
		tick()
		check_mistake("main-ball.lua", 7 if "\n" in text else 4, cases[text])
		check(host.is_stopped("main", "ball"), "stopped by %s" % text)
	stop()


func test_a_loop_without_an_end() -> void:
	start({
		"main": "function update() while true do end end",
		"main/snow": "function on_key() table.sort({3, 2, 1}, function() while true do end end) end",
		"main/box": """
function on_key()
	while true do pcall(function() while true do end end) end
end
""",
		"main/title": """
function on_key()
	while true do pcall(string.gsub, "aa", "a", function() while true do end end) end
end
""",
		"main/ball": "function update() self.energy = (self.energy + 1) % 10 end",
	})
	var began := Time.get_ticks_msec()
	tick()
	check(Time.get_ticks_msec() - began < 400, "the frame goes on")
	check_mistake("main.lua", 1, "longer than 100 ms")
	host.press_key("A")
	began = Time.get_ticks_msec()
	tick()
	check(Time.get_ticks_msec() - began < 800, "also inside of functions of Lua")
	check_eq(host.entries.size(), 4, "all of them are stopped")
	var energy: float = field("ball", "energy")
	began = Time.get_ticks_msec()
	tick(2)
	check(Time.get_ticks_msec() - began < 100, "they are not called any more")
	check_eq(field("ball", "energy"), fmod(energy + 2, 10), "the neighbour works")
	check(not host.is_stopped("main", "ball"), "it is not stopped")
	stop()


func test_reset_starts_again() -> void:
	start({
		"main": """
function start() print("start") end
function on_key(key) node("blur").radius = 40 if key == "F9" then error("no") end end
""",
	})
	tick()
	press("F9")
	check_eq(param("blur", "radius"), 40.0, "changed")
	check(host.is_stopped("main", ""), "stopped")
	check(host.error_of(folder.path_join("scripts/main.lua")) != null, "the line is marked")
	events.reset()
	host.reset()
	tick()
	check_eq(param("blur", "radius"), 5.0, "as it is saved")
	check(not host.is_stopped("main", ""), "works again")
	check_eq(host.error_of(folder.path_join("scripts/main.lua")), null, "no mark")
	check_eq(texts(), ["start", "no", "start"], "log")
	stop()


func test_another_program_changes_a_file() -> void:
	start({"main/box": "", "main/ball": "function start() self.energy = 2 end"})
	model.scenes.set_object_value("main", "box", "script", "scripts/main-ball.lua")
	use()
	tick()
	check_eq([field("ball", "energy"), field("box", "energy")], [2.0, 2.0], "the old text")
	write("main-ball.lua", "function start() self.scale = 3 end")
	host.files.poll(now + 1)
	tick()
	check_eq([field("ball", "scale"), field("box", "scale")], [3.0, 3.0], "both have the new text")
	check_eq(field("ball", "energy"), 1.0, "what the old one changed is taken back")

	write("main-ball.lua", "function start()\n\tself.scale = 4\n")
	host.files.poll(now + 3)
	tick()
	check_eq(field("ball", "scale"), 3.0, "the old text goes on")
	check_mistake("main-ball.lua", 3, "'end' expected")
	check(not host.is_stopped("main", "ball"), "not stopped")
	host.reset()
	commands.reset()
	tick()
	check_eq(field("ball", "scale"), 3.0, "also after a reset")

	DirAccess.remove_absolute(folder.path_join("scripts/main-ball.lua"))
	host.files.poll(now + 5)
	tick()
	check_eq(field("ball", "scale"), 3.0, "also without the file")
	check("not found" in texts()[-1], "but it is told")
	stop()


func test_a_missing_file_stops_only_the_script() -> void:
	start({"main/box": "function start() self.energy = 5 end"})
	model.scenes.set_object_value("main", "ball", "script", "scripts/none.lua")
	check(model.project != null, "the project works")
	check_eq(
		model.project.scenes["main"]["objects"].filter(
			func(item: Dictionary) -> bool: return item["id"] == "ball"
		)[0]["script"],
		folder.path_join("scripts/none.lua"), "the path is relative to the project"
	)
	use()
	tick()
	check(host.is_stopped("main", "ball"), "stopped")
	check("not found" in texts()[0], "told")
	check_eq(field("box", "energy"), 5.0, "the other one works")
	write("none.lua", "function start() self.energy = 7 end")
	host.files.poll(now + 1)
	tick()
	check_eq(field("ball", "energy"), 7.0, "it starts when the file is there")
	stop()


func test_removed_scripts_take_their_changes_along() -> void:
	start({"main/ball": "function update() self.energy = 5 node('blur').radius = 40 end"})
	tick()
	model.scenes.set_object_value("main", "ball", "script", "")
	use()
	tick()
	check_eq([field("ball", "energy"), param("blur", "radius")], [1.0, 5.0], "taken back")
	model.undo()
	use()
	tick()
	check_eq(field("ball", "energy"), 5.0, "undo brings the script back")
	stop()


## Scripts of docs/scripts.md, word for word.
func test_examples_of_the_docs() -> void:
	var page := ProjectSettings.globalize_path("res://").path_join("../../../docs/scripts.md")
	var parts := FileAccess.get_file_as_string(page).replace("\r\n", "\n").split("```lua\n")
	check_eq(parts.size(), 9, "eight examples")
	var examples: Array = Array(parts).slice(1).map(
		func(part: String) -> String: return part.get_slice("```", 0)
	)
	start({"main/box": examples[0], "main/ball": examples[1], "main": examples[2]})
	model.scenes.set_object_value("main", "ball", "parent", "head")
	use()
	turn_head(Vector3(0, 0, -60))
	tick(10)
	check(field("box", "position")[1] != 2.0, "swings")
	check(absf(field("box", "position")[1] - 2.0) <= 5.0, "around its place")
	tick(40)
	check(absf(field("ball", "position")[0]) < 0.01, "at rest")
	turn_head(Vector3(6, 0, -60))
	tick()
	check(field("ball", "position")[0] < -1.0, "stays behind: %s" % field("ball", "position")[0])
	tick(40)
	check(absf(field("ball", "position")[0]) < 0.01, "catches up")
	press("F5")
	check_eq([param("blur", "radius"), field("snow", "visible")], [40.0, true], "F5")
	press("F6")
	check(commands.effective().nodes["blur"].muted, "F6")
	press("F6")
	check(not commands.effective().nodes["blur"].muted, "F6 again")
	check_eq(texts(), [], "log")
	stop()

	# The timer and the signal.
	model = ProjectModel.new()
	live = LiveGraph.new()
	start({"main/box": examples[3], "main/ball": examples[4]})
	tick()
	var brightness: float = field("ball", "energy")
	tick(21)
	check(field("box", "energy") != 1.0, "the timer works")
	check(field("ball", "energy") != brightness, "the other object hears it")
	check_eq(texts(), [], "log of the timer")
	stop()

	# The sounds. The file is not there, so only the volume is seen.
	model = ProjectModel.new()
	live = LiveGraph.new()
	start({"main": examples[5], "main/box": examples[6]})
	for id: String in ["music", "intro"]:
		model.scenes.add_object("main", "sound", {}, id)
	use()
	host.reset()
	host.clear_log()
	tick(20)
	check(commands.value(["object", "main", "music", "volume"]) < -3.0, "the music gets quieter")
	check_eq(texts(), [], "log of the sounds")
	stop()

	# The bones.
	model = ProjectModel.new()
	live = LiveGraph.new()
	start({"main/me": examples[7]})
	tick()
	var me: SceneObject = live.stage.runtimes["main"].objects["me"]
	check(me.data.has("bone:Head"), "nods")
	press("F5")
	check((me.content as SceneAvatar).poses.is_playing_once(), "waves")
	press("F6")
	check_eq(me.data["pose"], "res://assets/poses/sit.vrma", "sits")
	press("F6")
	check_eq(me.data["pose"], "", "stands")
	check_eq(texts(), [], "log of the bones")
	stop()


## A face in this place, in centimeters, looking at the camera.
func turn_head(place: Vector3) -> void:
	live.stage.set_pose(PackedFloat32Array(
		[1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, place.x, place.y, place.z, 1]
	), true)
	live.stage.runtimes["main"].advance(1.0)


## The goal of the design is 1 ms, tests on slow computers get more.
func test_five_scripts_are_quick() -> void:
	var text := """
local time = 0
local home = self.position
function update(dt)
	time = time + dt
	self.position.y = home.y + math.sin(time * 2) * 5
	self.rotation.z = math.cos(time) * 10
	if head.visible then self.energy = 2 end
end
"""
	start({"main/ball": text, "main/box": text, "main/side": text.replace("self.energy", "self.fov"),
		"main/title": "function update() self.position.x = (self.position.x + 1) % 50 end",
		"main": "function update(dt) self.ambient = (self.ambient + dt) % 2 end"})
	tick(20)
	var times: Array = []
	for i in 300:
		now += STEP
		var began := Time.get_ticks_usec()
		host.tick(now, [])
		times.append(Time.get_ticks_usec() - began)
		commands.flush(live.apply)
	times.sort()
	print("     five scripts: median %.3f ms, p95 %.3f ms" % [times[150] / 1000.0, times[285] / 1000.0])
	check_eq(texts(), [], "log")
	check(times[150] < 5000, "median %d us" % times[150])
	stop()


func test_a_timer() -> void:
	start({"main": """
local timer = object("timer")
timer:connect("timeout", function() print("timer") end)
object("auto"):connect("timeout", function() print("auto") end)
function on_key(key)
	if key == "A" then timer:start(0.18) end
	if key == "B" then timer:stop() end
	if key == "C" then timer.one_shot = true timer:start() end
	if key == "D" then print(timer:is_stopped(), timer.time_left, timer.wait_time) end
end
"""})
	var key := func(name: String) -> void:
		host.press_key(name)
		tick()
	tick()
	key.call("D")
	check_eq(texts(), ["true\t0.0\t1.0"], "it waits for start()")
	host.clear_log()
	tick(8)
	check_eq(texts(), [], "too early")
	tick()
	check_eq(texts(), ["auto"], "starts with the scene")
	tick(10)
	check_eq(texts(), ["auto", "auto"], "again and again")
	host.clear_log()
	key.call("A")
	tick(3)
	check_eq(texts(), [], "has all its time")
	tick()
	check_eq(texts(), ["timer"], "after the new wait time")
	key.call("B")
	host.clear_log()
	key.call("C")
	tick(12)
	check_eq(texts().count("timer"), 1, "one shot: %s" % [texts()])
	host.clear_log()
	key.call("D")
	check("true\t0.0\t0.18" in texts(), "stopped by itself: %s" % [texts()])
	check(not live.stage.runtimes["main"].objects.has("timer"), "nothing to draw")
	stop()


func test_timers_live_with_the_scene() -> void:
	start({"main": """
object("auto"):connect("timeout", function() print("auto") end)
function on_key(key) show_scene("break") end
""", "break": "function on_key(key) show_scene('main') end"})
	tick(8)
	host.press_key("A")
	tick(20)
	check_eq(texts(), [], "a hidden scene has no timers")
	host.press_key("A")
	tick(10)
	check_eq(texts(), [], "from the beginning")
	tick()
	check_eq(texts(), ["auto"], "goes again")
	host.clear_log()
	host.reset()
	tick(10)
	check_eq(texts(), [], "reset")
	tick()
	check_eq(texts(), ["auto"], "after a reset")
	model.scenes.set_object_value("main", "auto", "autostart", false)
	model.scenes.set_object_value("main", "timer", "autostart", true)
	model.scenes.set_object_value("main", "timer", "wait_time", 0.1)
	use()
	host.clear_log()
	tick(2)
	check(not host._timers.is_stopped("main", "timer"), "switched on by the user")
	stop()


func test_objects_call_one_another() -> void:
	start({
		"main/box": """
local count = 0
function add(n, place)
	count = count + n
	if place then self.position = place end
	return {sum = count, place = self.position}, "second"
end
function nothing(a, b, c) return a == nil and b == nil and c == 3 end
""",
		"main/ball": """
function start()
	local box = object("box")
	assert(box:add(1).sum == 1)
	local answer = box:add(2, {7, 8, 9})
	assert(answer.sum == 3 and answer.place.y == 8 and answer.second == nil)
	assert(box:nothing(nil, nil, 3) == true)
	assert(scene:hello("ball") == "hello ball")
	assert(self:own() == 5)
	print("done")
end
function own() return 5 end
""",
		"main": "function hello(name) return 'hello ' .. name end",
	})
	tick()
	check_eq(texts(), ["done"], "log")
	check_eq(field("box", "position"), [7.0, 8.0, 9.0], "the box moved itself")
	stop()


func test_signals_of_objects() -> void:
	start({
		"main/box": """
function on_key(key) self:emit("hit", 5, {deep = {1, 2}}) print("after") end
""",
		"main/ball": """
local function once(power, data)
	print("once", power, data.deep[2])
	object("box"):disconnect("hit", once)
end
function start()
	once_again = function(power) print("ball", power) end
	object("box"):connect("hit", once_again)
	object("box"):connect("hit", once_again)
	object("box"):connect("other", once_again)
end
""",
		"main": "object('box'):connect('hit', function() error('oops') end)",
		"main/title": """
local heard
heard = function(power, data)
	print("title", data.deep[2])
	object("box"):disconnect("hit", heard)
end
object("box"):connect("hit", heard)
""",
	})
	tick()
	host.press_key("A")
	tick()
	var log := texts()
	check_eq(log[-1], "after", "at once, inside of emit: %s" % [log])
	log.sort()
	check_eq(log, ["after", "ball\t5", "oops", "title\t2"], "everybody, once")
	check(host.is_stopped("main", "") and not host.is_stopped("main", "box"), "the guilty one stops")
	host.clear_log()
	host.press_key("A")
	tick()
	check_eq(texts(), ["ball\t5", "after"], "without those that left")
	write("main-ball.lua", "")
	host.files.poll(now + 1)
	host.clear_log()
	host.press_key("A")
	tick()
	check_eq(texts(), ["after"], "a new text has no old connections")
	stop()


func test_mistakes_between_scripts() -> void:
	var cases := {
		"object('box'):open()": "and its script has no such function",
		"object('box'):print()": "and its script has no such function",
		"object('snow'):open()": "and its script has no such function",
		"object('box').ok()": "use a colon",
		"self.emit('a')": "use a colon",
		"self:connect('a')": "needs a function",
		"self:connect(nil, print)": "connect() needs a name in quotes",
		"self:emit('a', print)": "can be sent",
		"object('box'):ok(print)": "can be sent",
		"object('timer'):start(-1)": "must be between",
		"object('timer').time_left = 3": "has no field 'time_left'",
		"object('box'):start_circle()": "in a circle",
	}
	start({"main/ball": "", "main/box": """
function ok() end
function start_circle() return object("ball"):circle() end
"""})
	for text: String in cases:
		host.reset()
		host.clear_log()
		host.files.write(
			folder.path_join("scripts/main-ball.lua"),
			"function circle() return object('box'):start_circle() end\nfunction start()\n\t%s\nend" % text
		)
		tick()
		var wrong := host.entries.filter(func(entry: ScriptHost.Entry) -> bool: return entry.is_error)
		check_eq(wrong.size(), 1, "mistakes of %s: %s" % [text, texts()])
		check(cases[text] in wrong[0].text, "'%s' is not in '%s'" % [cases[text], wrong[0].text])
		if "circle" not in text:
			check_eq(wrong[0].place(), "main-ball.lua:3", "place of %s" % text)
	stop()


func test_only_the_script_that_hangs_is_stopped() -> void:
	start({
		"main": "function on_key() print('main', object('box'):pass()) end",
		"main/box": "function pass() object('ball'):hang() return 'passed' end",
		"main/ball": "function hang() while true do end end",
		"main/title": "function on_event() while true do object('snow'):slow() end end",
		"main/snow": "function slow() for i = 1, 300000 do end end",
	})
	tick()
	host.press_key("A")
	tick()
	check_mistake("main-ball.lua", 1, "longer than 100 ms")
	check("main\tpassed" in texts(), "the others go on: %s" % [texts()])
	host.press_key("A")
	tick()
	check_eq(texts().count("main\tpassed"), 2, "a stopped script gives nil")
	host.clear_log()
	commands.send("go")
	var began := Time.get_ticks_msec()
	tick()
	check(Time.get_ticks_msec() - began < 500, "a loop of calls ends")
	check_mistake("main-title.lua", 1, "longer than 100 ms")
	stop()


func test_sounds() -> void:
	Files.tone(folder.path_join("scripts/bell.wav"))
	start({"main/ball": """
function start()
	sound.play("scripts/bell.wav")
	sound.play("scripts/bell.wav", -6.5)
end
"""})
	var heard: Array = []
	commands.sound_out = func(stream: AudioStream, volume: float) -> bool:
		heard.append([stream, volume])
		return true
	tick()
	check_eq(heard.map(func(item: Array) -> float: return item[1]), [0.0, -6.5], "the volume")
	check(heard.size() == 2 and heard[0][0] == heard[1][0], "the file is read once")
	var outside := Files.tone(OS.get_cache_dir().path_join("vtube-far-%d.wav" % OS.get_process_id()))
	write("bad.wav", "not a sound")
	var cases := {
		"sound.play()": "needs a name in quotes",
		"sound.play('scripts/no.wav')": "was not found",
		"sound.play('scripts/bad.wav')": "is damaged",
		"sound.play('scripts/main-ball.lua')": "only WAV, OGG and MP3",
		"sound.play('scripts/bell.wav', 'loud')": "needs a number",
		"sound.play('scripts/bell.wav', 50)": "must be between",
		"sound.play('scripts/bell.wav', 0/0)": "must be a number",
		"sound.play('%s')" % outside: "in the folder of the project",
		"sound.play('../%s')" % outside.get_file(): "in the folder of the project",
		"sound.play('%s/../%s')" % [folder, outside.get_file()]: "in the folder of the project",
		"sound.play('res://project.wav')": "in the folder of the project",
	}
	for text: String in cases:
		host.clear_log()
		host.files.write(folder.path_join("scripts/main-ball.lua"), "\n\nfunction start()\n\t%s\nend" % text)
		tick()
		check_mistake("main-ball.lua", 4, cases[text])
	check_eq(heard.size(), 2, "nothing more is played")
	DirAccess.remove_absolute(outside)
	stop()


func test_a_sound_object() -> void:
	var path := preload("res://tests/test_project_files.gd").tone(
		OS.get_cache_dir().path_join("vtube-scripts-%d.wav" % OS.get_process_id()), 0.5
	)
	start({"main": """
local bell = object("bell")
function start() object("quiet"):stop() end
bell:connect("finished", function() print("finished") end)
function on_key(key)
	if key == "A" then bell:play() end
	if key == "B" then bell:stop() end
	if key == "C" then bell.loop = true bell.volume = -6 bell:play() end
	if key == "D" then print(bell:is_playing(), object("quiet"):is_playing()) end
	if key == "E" then object("empty"):play() end
end
"""})
	var add := func(id: String, values: Dictionary) -> void:
		model.scenes.add_object("main", "sound", values, id)
	add.call("bell", {"file": path, "autostart": false, "fade_in": 0.1, "fade_out": 0.1})
	add.call("quiet", {"file": path, "loop": true, "fade_out": 0.0})
	add.call("empty", {})
	use()
	host.sounds.set_project(model.working)
	host.reset()
	host.sounds.reset()
	host.clear_log()
	var step := func(count := 1) -> void:
		for i in count:
			host.sounds.advance(0.05)
			tick()
	var key := func(name: String) -> void:
		host.press_key(name)
		step.call()
	step.call(2)
	key.call("D")
	check_eq(texts(), ["false\tfalse"], "start() can stop a sound that plays by itself")
	host.clear_log()
	key.call("A")
	check_eq(host.sounds.voices().size(), 1, "one plays")
	var voice := host.sounds.voices()[0]
	check_eq(voice.gain, 0.0, "from silence")
	step.call(2)
	check_eq(voice.gain, 1.0, "faded in")
	step.call(9)
	check_eq(texts(), ["finished"], "the end")
	check(voice.is_over and host.sounds.voices().is_empty(), "nothing plays")
	host.clear_log()
	key.call("C")
	step.call(30)
	voice = host.sounds.voices()[0]
	check(texts().is_empty() and voice.place < 0.5, "a loop has no end")
	check_eq(voice.volume_db, -6.0, "the volume of the script")
	key.call("B")
	check(voice.is_ending and not host.sounds.is_playing("main", "bell"), "stopped")
	check_eq(host.sounds.voices().size(), 1, "it fades out")
	step.call(3)
	check(host.sounds.voices().is_empty(), "silence")
	key.call("E")
	check("has no file" in "".join(texts()), "a mistake: %s" % [texts()])
	stop()
	DirAccess.remove_absolute(path)


func test_bones_and_poses_of_an_avatar() -> void:
	start({"main/me": """
local head = self.bones.Head
function on_key(key)
	if key == "A" then head.rotation = {10, 20, 0} end
	if key == "B" then head.rotation.y = head.rotation.y + 5 end
	if key == "C" then self.bones.LeftUpperArm.rotation = {x = 0, y = 0, z = 30} end
	if key == "D" then head.rotation = nil end
	if key == "W" then self:play("builtin:poses/wave.vrma") end
	if key == "Q" then self:stop() end
	if key == "S" then self.pose = "builtin:poses/sit.vrma" end
	if key == "N" then self.pose = "" end
end
""", "main/box": """
function on_key(key)
	if key == "E" then object("me").bones.Tail.rotation = {0, 0, 0} end
end
""", "main/title": "function on_key(key) if key == 'F' then object('me').bones.Head.position = {1, 2, 3} end end",
	"main/snow": "function on_key(key) if key == 'G' then object('me'):play('../far.vrma') end end",
	"main/ball": "function on_key(key) if key == 'H' then print(object('timer').bones) end end",
	})
	var before := model.to_text()
	tick()
	var me: SceneObject = live.stage.runtimes["main"].objects["me"]
	var poses := (me.content as SceneAvatar).poses
	press("A")
	press("B")
	check_eq(me.data.get("bone:Head"), [10.0, 25.0, 0.0], "a bone")
	press("C")
	check_eq(me.data.get("bone:LeftUpperArm"), [0.0, 0.0, 30.0], "another one")
	model.scenes.set_object_value("main", "me", "strength", 0.5)
	use()
	tick()
	check_eq(me.data.get("bone:Head"), [10.0, 25.0, 0.0], "an edit of the project changes nothing")
	press("D")
	check(not me.data.has("bone:Head"), "taken back")
	press("W")
	check(poses.is_playing_once(), "waves")
	press("Q")
	check(not poses.is_playing_once(), "stopped")
	press("S")
	check_eq(me.data["pose"], "res://assets/poses/sit.vrma", "sits")
	press("N")
	check_eq(me.data["pose"], "", "stands")
	check(not host.is_stopped("main", "me"), "no mistakes")
	for bad: Array in [
		["E", "box", "no bone 'Tail'"], ["F", "title", "only 'rotation'"],
		["G", "snow", "in the folder of the project"], ["H", "ball", "no field 'bones'"],
	]:
		press(bad[0])
		check(host.is_stopped("main", bad[1]), "%s is stopped" % bad[1])
		check(bad[2] in host.entries[-1].text, "%s: %s" % [bad[1], host.entries[-1].text])
	model.undo()
	check_eq(model.to_text(), before, "the file is the same")
	stop()
