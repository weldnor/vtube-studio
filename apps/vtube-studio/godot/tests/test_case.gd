class_name TestCase
extends RefCounted
## Base of the test suites run by `run_tests.gd`: every `test_*` method is a test.

var tree: SceneTree
var failures: PackedStringArray = []


func check(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)


func check_eq(actual: Variant, expected: Variant, message: String = "") -> void:
	if typeof(actual) != typeof(expected) or actual != expected:
		failures.append("%s: got %s, expected %s" % [message, actual, expected])


## How long `until` waits by default. Generous: CI runs the renderer on the CPU.
const WAIT_MS := 6000


## Called before every look of `until` and every frame of `frames`; suites with fake peers
## read their sockets here.
func poll() -> void:
	pass


## Waits frame by frame until the condition is true; false after `timeout_ms`. Prefer it over a
## fixed number of frames: a slow machine needs more of them.
func until(condition: Callable, timeout_ms := WAIT_MS) -> bool:
	var deadline := Time.get_ticks_msec() + timeout_ms
	while true:
		poll()
		if condition.call():
			return true
		if Time.get_ticks_msec() >= deadline:
			return false
		await tree.process_frame
	return false


## A few frames, for what takes effect on the next frame, such as input events.
func frames(count := 3) -> void:
	for i in count:
		poll()
		await tree.process_frame
