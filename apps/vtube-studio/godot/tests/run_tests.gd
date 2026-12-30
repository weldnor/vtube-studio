extends SceneTree
## Test runner: godot --path godot --script res://tests/run_tests.gd [-- suite ...]
## Suites that render are skipped with --headless, which has no renderer.

const SUITES: Array[String] = [
	"protocol", "project", "model", "bridge", "control", "tracking", "voice",
	"audio_effects", "audio_graph", "voice_changer", "noise_removal", "voice_dsp",
	"project_files", "project_export"
]
const RENDER_SUITES: Array[String] = [
	"render", "live_graph", "events", "scripts", "links", "session", "sound_show", "editor", "scene_editor", "app",
	"events_tab", "script_editor", "avatar_app", "avatars", "poses",
	"palette", "log", "thumbnails", "bottom_panel", "assets_panel"
]


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var only := OS.get_cmdline_user_args()
	var headless := DisplayServer.get_name() == "headless"
	var failed := 0
	var passed := 0
	for suite: String in SUITES + RENDER_SUITES:
		if not only.is_empty() and suite not in only:
			continue
		if headless and suite in RENDER_SUITES:
			print("SKIP %s (needs a renderer)" % suite)
			continue
		var script: GDScript = load("res://tests/test_%s.gd" % suite)
		if script == null or not script.can_instantiate():
			print("FAIL %s: the suite does not compile" % suite)
			failed += 1
			continue
		# A suite may use the helpers of another one, whose tests run on their own.
		var inherited := script.get_base_script().get_script_method_list().map(
			func(method: Dictionary) -> String: return method["name"]
		)
		for method: Dictionary in script.get_script_method_list():
			var name: String = method["name"]
			if not name.begins_with("test_") or name in inherited:
				continue
			var case: TestCase = script.new()
			case.tree = self
			@warning_ignore("redundant_await")
			await case.call(name)
			if case.failures.is_empty():
				passed += 1
				print("ok   %s.%s" % [suite, name])
			else:
				failed += 1
				for failure in case.failures:
					print("FAIL %s.%s: %s" % [suite, name, failure])
	print("%d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 or passed == 0 else 0)
