extends "res://tests/test_voice_changer.gd"
## The "Noise removal" node, alone and with a "Voice changer". Both processes are fake ones: each makes the
## sound quieter.

var noise := FakeProcess.new()
var noise_link := DenoiseLink.new()
var noise_request := request + "-noise"


func poll() -> void:
	super()
	noise_link.poll()
	noise.poll()


func begin(project: Project = clean_voice()) -> void:
	noise.delay = 2400
	noise.portion = 480
	noise_link.connect_to(noise.server.get_local_port(), noise_request)
	start()
	link.connect_to(process.server.get_local_port(), request)
	runner.changer = link
	runner.denoiser = noise_link
	check_eq(runner.apply(project), "", "applied")
	noise_link.use(1.0)
	check(await until(func() -> bool: return noise.controls.size() >= 2), "the process is told")


func begin_both(project: Project) -> void:
	await begin(project)
	link.use("auto", "C:/voice.wav")
	check(await until(func() -> bool: return process.controls.size() >= 2), "the other one too")
	await to_state("working")


func end() -> void:
	noise_link.use_nothing()
	noise_link.stop()
	check(not FileAccess.file_exists(noise_request), "the process is not needed any more")
	link.use_nothing()
	super()


func noise_to(state: String, more := {}) -> void:
	noise.tell(state, more)
	check(await until(func() -> bool: return noise_link.state == state), state)


static func clean_voice(muted: Array = []) -> Project:
	return voice({"noise": ["AudioDenoise", {}]}, muted)


static func both(first := "noise") -> Project:
	var effects := {"noise": ["AudioDenoise", {}], "changer": ["AudioVoice", {}]}
	if first == "changer":
		effects = {"changer": ["AudioVoice", {}], "noise": ["AudioDenoise", {}]}
	return voice(effects)


func check_level(wanted: float, text: String) -> void:
	await listen(0.5)
	var now := level(await listen(0.3))
	check(absf(now - wanted) < 0.012, "%s: %s, not %s" % [text, now, wanted])


func test_the_sound_goes_through_until_it_works() -> void:
	await begin()
	check_eq(noise.controls[0], {"type": "amount", "value": 1.0}, "the amount comes first")
	check_eq(noise.controls[1], {"type": "configure"}, "settings")
	runner.set_running(true, false)
	check_eq(noise_link.state, DenoiseLink.STARTING, "the process starts")
	await check_level(0.25, "starting")
	for state: String in ["consent", "downloading", "loading", "failed"]:
		await noise_to("working")
		await check_level(0.25 * QUIETER, "working before " + state)
		await noise_to(state)
		await check_level(0.25, state)
	end()


func test_a_process_that_ends_in_a_call() -> void:
	await begin()
	await noise_to("working")
	runner.set_running(true, false)
	await check_level(0.25 * QUIETER, "working")
	noise.leave()
	noise.controls.clear()
	var left_at := Time.get_ticks_msec()
	while level(await listen(0.05)) < 0.24 and Time.get_ticks_msec() - left_at < 3000:
		pass
	var gone := Time.get_ticks_msec() - left_at
	check(gone < 1000, "the unchanged voice is back in %d ms" % gone)
	check(await until(func() -> bool: return noise.controls.size() >= 2), "told again")
	await noise_to("working")
	await check_level(0.25 * QUIETER, "removed again")
	end()


func test_a_muted_node() -> void:
	await begin(clean_voice(["noise"]))
	await noise_to("working")
	runner.set_running(true, false)
	await check_level(0.25, "muted")
	check(noise.sound.is_empty(), "it hears nothing")
	check(is_nan(runner.noise_latency_ms()), "no latency")
	end()


func test_the_amount_changes_without_loading() -> void:
	await begin()
	noise.controls.clear()
	noise_link.use(0.4)
	noise_link.use(0.4)
	check(await until(func() -> bool: return not noise.controls.is_empty()), "told")
	await until(func() -> bool: return false, 100)
	check_eq(noise.controls, [{"type": "amount", "value": 0.4}] as Array[Dictionary], "once")
	end()


func test_both_nodes_in_both_orders() -> void:
	process.delay = 8100
	await begin_both(both())
	for first: String in ["noise", "changer"]:
		runner.set_running(false, false)
		check_eq(runner.apply(both(first)), "", "applied")
		await noise_to("working")
		runner.set_running(true, false)
		await listen(1.0)
		await check_level(0.25 * QUIETER * QUIETER, first + " first")
		var one := runner.noise_latency_ms()
		var other := runner.changer_latency_ms()
		check(one > 50.0 and other > 250.0, "%s and %s" % [one, other])
		var way := runner._way_latency_ms(runner._ends[AudioGraphRunner.VOICE_END])
		check(absf(way - one - other) < 1.0, "%s first: %s is the sum" % [first, way])
		await listen(2.0)  # the clock of the blocks is slow
		var age := (Protocol.now_us() - times[-1]) / 1000.0
		check(age > 300.0 and age < 900.0, "the blocks know both: %s" % age)
		await noise_to("failed")
		await check_level(0.25 * QUIETER, "one passes")
		way = runner._way_latency_ms(runner._ends[AudioGraphRunner.VOICE_END])
		check(absf(way - runner.changer_latency_ms()) < 1.0, "only the other one counts")
	end()


func test_two_ways_next_to_each_other() -> void:
	var project := graph({
		"mic": ["AudioMicrophone", {}, {}],
		"noise": ["AudioDenoise", {}, {"audio": "mic"}],
		"changer": ["AudioVoice", {}, {"audio": "mic"}],
		"mix": ["AudioMix", {}, {"a": "noise", "b": "changer"}],
		"out": ["AudioOutput", {}, {"audio": "mix"}],
	})
	await begin_both(project)
	await noise_to("working")
	runner.set_running(true, false)
	await listen(1.0)
	var way := runner._way_latency_ms(runner._ends[AudioGraphRunner.VOICE_END])
	check(absf(way - maxf(runner.noise_latency_ms(), runner.changer_latency_ms())) < 1.0, "the longer one: %s" % way)
	end()


func test_nobody_hears_the_real_voice_when_the_noise_stays() -> void:
	await begin_both(both())
	await noise_to("working")
	runner.set_running(true, false)
	await listen(1.0)
	for state: String in ["failed", "working", "loading"]:
		await noise_to(state)
		var loud := loudest(await listen(0.8))
		check(loud < 0.25 * QUIETER + 0.03, "%s: never louder than the changed voice: %s" % [state, loud])
	var came := process.sound.slice(process.sound.size() - 9600)
	check(absf(level(came) - 0.25) < 0.012, "the changer goes on with the microphone")
	end()


func test_a_phrase_is_recorded_without_the_noise() -> void:
	await begin_both(both())
	await noise_to("working")
	var path := OS.get_cache_dir().path_join("vtube-clean-phrase-%d.wav" % OS.get_process_id())
	check_eq(runner.start_recording("changer", path), "", "started")
	check(await until(func() -> bool: return runner.recorded_s("changer") > 1.0), "it records")
	check(process.sound.is_empty(), "nothing goes to the stream of the changer")
	check_eq(runner.stop_recording("changer"), path, "stopped")
	check(not runner.is_running(), "and nothing runs")
	var wav := AudioStreamWAV.load_from_file(path)
	var frames := PackedVector2Array()
	for i in range(24_000, 38_400):
		frames.append(Vector2.ONE * wav.data.decode_s16(i * 4) / 32768.0)
	check(absf(level(frames) - 0.25 * QUIETER) < 0.012, "what comes to the changer: %s" % level(frames))
	DirAccess.remove_absolute(path)
	end()


func test_one_node_in_a_project() -> void:
	var loader := ProjectLoader.new()
	loader.load_text(JSON.stringify({
		"format_version": 7,
		"nodes": [{"id": "a", "type": "AudioDenoise"}, {"id": "b", "type": "AudioDenoise"}],
		"links": [],
	}), "res://t.vtube")
	check("only 1 AudioDenoise" in "\n".join(loader.errors), "\n".join(loader.errors))
