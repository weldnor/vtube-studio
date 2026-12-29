extends TestCase
## Links on the air: their layer under events and scripts, and scripts that read channels.

const Scripts := preload("res://tests/test_scripts.gd")
const Faces := preload("res://tests/test_tracking.gd")

var show := Scripts.new()
var links: LinkHost


## The scene of the script tests, where the title follows the mouth and the smile.
func start(scripts: Dictionary = {}) -> void:
	show.tree = tree
	show.start(scripts)
	links = LinkHost.new(show.tracking)
	show.model.scenes.set_object_value("main", "title", "links", [
		{"field": "visible", "channel": "mouth_open", "above": 0.3},
		{"field": "position", "axis": "x", "channel": "smile", "from": [0, 1], "to": [0, 10]},
	])
	use()


## The edited project goes to the picture first, as in the application.
func use() -> void:
	show.live.apply(show.model.working)
	show.use()


func stop() -> void:
	failures.append_array(show.failures)
	show.stop()


func tick(face: Dictionary, count := 15) -> void:
	for i in count:
		show.tracking.receive_pose(Faces.matrix(), true)
		show.tracking.receive_expression(Faces.movements(face), true)
		show.tracking.advance(show.now + Scripts.STEP)
		links.tick(show.commands)
		show.tick()


func shown(field: String) -> Variant:
	return show.live.stage.runtimes["main"].objects["title"].data[field]


const TALK := {"jawOpen": 0.7, "mouthSmileLeft": 0.4, "mouthSmileRight": 0.4}


func test_the_lowest_layer() -> void:
	start()
	var before := show.model.to_text()
	tick({})
	check_eq(shown("visible"), false, "a closed mouth")
	tick(TALK)
	check_eq(shown("visible"), true, "an open mouth")
	check(absf(shown("position")[0] - 5.0) < 0.01, "a half of the smile: %s" % [shown("position")])
	var key := ["object", "main", "title", "visible"]
	check_eq(show.commands.value(key), true, "others see the value that works")
	for source: String in ["event:a", "script:b"]:
		show.commands.set_object(source, "main", "title", {"visible": false})
		tick(TALK, 3)
		check_eq(shown("visible"), false, source + " is stronger")
		tick({}, 3)
		tick(TALK)
		check_eq(shown("visible"), false, source + " stays stronger")
		show.commands.clear_source(source)
		tick(TALK, 1)
		check_eq(shown("visible"), true, "the link works again")
	show.commands.set_object("event:a", "main", "title", {"visible": false})
	show.commands.reset()
	check_eq(show.commands.value(key), true, "Reset does not touch the link")
	tick(TALK, 1)
	check_eq(shown("visible"), true, "and it goes on")
	check_eq(show.model.to_text(), before, "nothing in the project")

	show.model.scenes.set_object_value("main", "title", "position", [3.0, 1.0])
	use()
	tick(TALK, 1)
	check(absf(shown("position")[0] - 8.0) < 0.01, "moved together with its link")
	show.model.scenes.set_object_value("main", "title", "links", [])
	use()
	tick(TALK, 1)
	check_eq(shown("position"), [3.0, 1.0], "without links as saved")
	stop()


func test_channels_in_scripts() -> void:
	start({"main/ball": """
function update()
	self.energy = 1 + tracking.smile * 2
	assert(object("title").visible == (tracking.mouth_open > 0.3))
	assert(tracking["jawOpen"] >= 0 and tracking.head_turn == 0)
end
"""})
	check(show.host.reads_tracking(), "the script may read channels")
	tick(TALK)
	check(absf(show.field("ball", "energy") - 2.0) < 0.01, "light of a smile: %s" % show.field("ball", "energy"))
	tick({})
	check(absf(show.field("ball", "energy") - 1.0) < 0.01, "no smile")
	check_eq(show.host.entries.size(), 0, "no mistakes")
	stop()


func test_mistakes_in_scripts() -> void:
	var cases := {
		"\nprint(tracking.smlie)": "unknown channel 'smlie'",
		"\ntracking.smile = 1": "'smile' comes from the tracker",
		"\nprint(tracking.head)": "use head.position",
		"\nprint(self.links)": "has no field 'links'",
	}
	for text: String in cases:
		show = Scripts.new()
		start({"main/ball": text})
		tick({}, 1)
		var entry := show.host.entries[0] if not show.host.entries.is_empty() else null
		check(entry != null and cases[text] in entry.text and entry.line == 2,
			"%s: %s" % [text, entry.text if entry != null else "nothing"])
		stop()
