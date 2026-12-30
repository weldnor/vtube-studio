class_name AudioGraphRunner
extends Node
## Runs the sound nodes of a project on the buses of Godot. The sound may go to several ends at once: the
## voice output, the place that the user listens to, recordings and a sound file that is played alone.
## Every end has its own buses, from the last to the first: sources -> one bus for every chain of
## effects -> the bus of the end. So nothing that the user listens to or records changes what the others
## get. Two links from one output get two chains, because a bus sends its sound to one place only.
##
## The sources and the bus of an end stay while the graph is being edited, only the chains between them
## are replaced, so the sound goes on.
##
## A "Voice changer" and a "Noise removal" split the graph: what comes into such a node is an end of its
## own that goes to another process, and what comes back is a source for the nodes after it, see `Detour`. When
## the node cannot work, it is like a muted one.
##
## The speakers play one thing at a time, or the same voice would be heard twice with a small delay:
## a place that the user listens to turns off the place before it, and "Monitor" is silent meanwhile.

## The next 10 ms of the result, `BLOCK` frames of 48 kHz. `timestamp_us` is when the first of them
## was heard by the microphone.
signal block_captured(sequence: int, timestamp_us: int, frames: PackedVector2Array)
## The file has come to its end by itself, or cannot be played.
signal file_finished(id: String)
## The recording ended because of the error. `stop_recording` still gives what was written.
signal recording_failed(id: String, error: String)

const RATE := Resampler.RATE
const BLOCK := 480
const BLOCK_US := 10_000
## How many times one source may come to one end by different ways. The players of the microphone for
## one end start all together: one that starts later has another delay, and the two would sound like
## in a pipe.
const BRANCHES := 4
const TOO_MANY := "the sound of '%s' goes to '%s' by more than %d ways"
## `AudioStreamMicrophone` gives the sound so much later than `AudioServer.get_input_frames`. Measured
## on Windows, see design.md of the change add-virtual-microphone.
const MICROPHONE_LAG_US := 45_000
## When the mixer misses its time, the microphone stays later by as much for good, and its clock is not
## the one of the speakers. A little is caught up by playing faster, too much by playing anew.
const LATE_S := 0.008
const IN_TIME_S := 0.002
const TOO_LATE_S := 0.06
const SMOOTH_S := 1.0  # both sounds come in portions
const CATCH_UP := 0.05  # part of the lateness in a second
const MAX_SPEED_UP := 0.003  # nobody hears 5 cents
## The capture keeps so much while the application is busy.
const CAPTURE_S := 0.5
## Blocks come in bunches, but the sound does not: the clock of blocks follows the real one slowly.
const CLOCK_GAIN := 0.02
const CLOCK_JUMP_US := 200_000

## A stopped player still fades out for a step of the driver, 93 ms with the Dummy one. Without its bus
## that would be heard in the speakers, so the buses are removed later.
const FADE_MS := 120
const SILENT_DB := -80.0

const MICROPHONE := "AudioMicrophone"
const SOUNDS := "AudioSounds"
const FILE := "AudioFile"
const MIX := "AudioMix"
const MIX_INPUTS: Array[String] = ["a", "b", "c", "d"]
const PREVIEW := "AudioPreview"
const RECORDER := "AudioRecorder"
const OUTPUT := "AudioOutput"
## Nodes that let the sound through and look at it.
const TAPS: Array[String] = [PREVIEW, RECORDER]
const CHANGER := "AudioVoice"
const DENOISER := "AudioDenoise"

const VOICE_END := "output"
const LISTEN_END := "listen"
const CHANGER_END := "changer"
const DENOISER_END := "denoiser"


## Effect nodes in a row and what comes into them.
class Chain:
	## Node ids in the order of the sound, and their types.
	var effects: PackedStringArray = []
	var types: PackedStringArray = []
	## Type of the node at the beginning, empty when nothing is connected.
	var source := ""
	var source_id := ""
	## The chains of a mix: input -> Chain.
	var inputs: Dictionary = {}

	## Two graphs with the same text differ only in parameters.
	func text() -> String:
		var parts: PackedStringArray = [source, source_id, ",".join(effects), ",".join(types)]
		for input: String in inputs:
			parts.append("%s(%s)" % [input, inputs[input].text()])
		return "|".join(parts)

	func passes(id: String) -> bool:
		return id in effects or source_id == id or inputs.values().any(
			func(chain: Chain) -> bool: return chain.passes(id)
		)

	func hears(type: String) -> bool:
		return source == type or inputs.values().any(
			func(chain: Chain) -> bool: return chain.hears(type)
		)


## The effects of one node in one chain.
class Running:
	var id: String
	var type: String
	var effects: Array[AudioEffect]
	var gate: NoiseGate  # only of a gate that the microphone goes through
	var tap: AudioEffectCapture  # only of `TAPS`, and of a changer or a file node that is recorded


## A bus that sources play into.
class Slot:
	var bus: String
	var players: Array[AudioStreamPlayer] = []
	var voices: Dictionary = {}  # SceneSounds.Voice -> its player, which is in `players` too

	func is_playing() -> bool:
		return players.any(
			func(player: AudioStreamPlayer) -> bool: return is_instance_valid(player) and player.playing
		)

	func stop() -> void:
		for player in players:
			if is_instance_valid(player):
				player.stop()
				player.queue_free()
		players.clear()
		voices.clear()

	func stop_voice(voice: SceneSounds.Voice) -> void:
		var player: Variant = voices[voice]
		voices.erase(voice)
		if is_instance_valid(player):
			player.stop()
			player.queue_free()


## A place where the sound goes, with all of its buses.
class End:
	var bus: String
	var plan: Chain
	var structure := ""
	var chains: PackedStringArray = []  # names of the buses between the sources and the end
	var running: Array[Running] = []
	var volumes: Array = []  # [bus, mix node, input]
	var slots: Dictionary = {}  # id of a source, but not of the microphone -> Array of Slot
	var inputs: Array[Slot] = []  # BRANCHES of the microphone, or nothing
	var tick: AudioStreamPlayer  # silence that keeps the bus awake


## A file that plays now.
class Playing:
	var path: String
	var stream: AudioStream  # a copy, the loop is its own
	var length := 0.0  # in seconds, without what `SoundFiles.copy` adds
	var place := 0.0  # in seconds, to go on in other buses
	var is_started := false
	## The user started it, so it is heard also when nothing else runs.
	var by_button := false


## Reads the dry sound for the channels of the voice and for the noise gate, and says when the
## microphone is open. Set it before anything runs.
var microphone: Microphone:
	set(value):
		assert(microphone == null)
		microphone = value
		microphone.opened.connect(_play_microphone)
		microphone.closing.connect(_stop_microphone)
## Changes the voice for the "Voice changer" node.
var changer := VoiceLink.new():
	set(value):
		changer = value
		_detours[CHANGER].link = value
## Removes the noise for the "Noise removal" node.
var denoiser := DenoiseLink.new():
	set(value):
		denoiser = value
		_detours[DENOISER].link = value
## Makes the sound of the microphone; tests have their own.
var create_input := func() -> AudioStream: return AudioStreamMicrophone.new()
var is_capturing := false
var is_monitoring := false
## The place that is heard in the speakers: one node id or nothing. Not saved.
var listening: Array[String] = []

var _project: Project
var _ends: Dictionary = {}  # VOICE_END, LISTEN_END, "record <id>" or "file <id>" -> End
var _capture: AudioEffectCapture  # of the voice output, null without it
var _clock := ""  # a silent bus that works while anything does, empty when nothing runs
var _clock_player: AudioStreamPlayer
var _clock_capture: AudioEffectCapture
var _files: Dictionary = {}  # node id -> Playing
var _stopped_files: Dictionary = {}  # those that play all the time, but the user has stopped them
var _writers: Dictionary = {}  # node id -> SoundWriter
var _written: Dictionary = {}  # node id -> path of a recording that ended by itself
var _places: Dictionary = {}  # id of a preview -> SoundPlace
var _loudest: Dictionary = {}  # node id -> dB since the last `levels`
var _zeros: AudioStreamWAV
var _inputs: Array = []  # groups of BRANCHES slots of the microphone, they grow and never shrink
var _fading: Array = []  # [names of buses, when to remove them]
var _made := 0  # for the names of buses
var _is_playing_input := false
var _played_s := 0.0  # sound of the buses since the players started
var _lost := 0  # frames that the clock had no place for
var _learnt_s := 0.0  # how long `_ahead` is
var _ahead: Array[float] = []  # how much more was heard than played, in the first second
var _ahead_s := NAN  # their mean: this much is normal
var _late_s := 0.0  # smoothed
var _is_catching_up := false
var _resume_at := 0  # in ms, 0 is never, see `_stop_microphone`
var _sequence := 0
var _next_us := 0  # when the first frame of `_pending` was heard, 0 is unknown
var _pending := PackedVector2Array()  # already 48 kHz
var _resampler := Resampler.new()
## Type of a node -> its way to a process.
var _detours := {CHANGER: Detour.new(CHANGER_END), DENOISER: Detour.new(DENOISER_END)}


func _init() -> void:
	_detours[CHANGER].link = changer
	_detours[DENOISER].link = denoiser
	for detour: Detour in _detours.values():
		detour.passing_changed.connect(_on_passing_changed)


## Uses this project from now on, also when nothing has to be heard yet. New parameters go to the working
## effects, another graph gets new buses. Returns an error text and keeps the old sound, or an empty
## string.
func apply(project: Project) -> String:
	var before := _project
	_project = project
	var wanted := _wanted_ends()
	for key: String in wanted:
		var error := _check(wanted[key], key)
		if error != "":
			_project = before
			return error
	for id in listening.duplicate():
		if _node(id, PREVIEW) == null:
			listening.erase(id)
	for id: String in _writers.keys():
		if _recorded_node(id) == null:
			_finish_recording(id)
	for id: String in _files.keys():
		var node := _node(id, FILE)
		if node == null or node.muted:
			_forget_file(id)
			file_finished.emit(id)
	_update()
	return ""


## `capture` gives blocks for the virtual microphone, `monitor` plays the sound to the speakers.
## Listening, recordings and files that the user plays go on without both.
func set_running(capture: bool, monitor: bool) -> void:
	if capture == is_capturing and monitor == is_monitoring:
		return
	if capture and not is_capturing:
		_sequence = 0
		_forget_blocks()
	is_capturing = capture
	is_monitoring = monitor
	_update()


## Stops everything and forgets the project. Recordings are finished.
func clear() -> void:
	listening.clear()
	for id: String in _writers.keys():
		_finish_recording(id)
	_files.clear()
	_stopped_files.clear()
	_places.clear()
	_project = null
	_update()


func is_running() -> bool:
	return _clock != ""


## Whether the user listens, records or plays a file, so that the project must be up to date here also
## without the output and the monitor.
func needs_running() -> bool:
	return not listening.is_empty() or not _writers.is_empty() or _files.values().any(
		func(file: Playing) -> bool: return file.by_button
	)


## Whether a parameter that works now follows the voice. Then the microphone is needed even if its sound
## is not.
func needs_voice() -> bool:
	for end: End in _ends.values():
		for id in _ids(end.plan):
			if "voice" in Tracking.analyses(NodeLinks.channels(_project.nodes[id].links)):
				return true
	return false


## Plays into the "Sounds" node. Returns false when no such node is heard now.
func play_sound(stream: AudioStream, volume_db: float = 0.0) -> bool:
	var slots := _slots_of_type(SOUNDS)
	AudioServer.lock()
	for slot in slots:
		slot.players = slot.players.filter(is_instance_valid)
		var player := _play(stream, slot)
		player.volume_db = volume_db
		player.finished.connect(player.queue_free)
	AudioServer.unlock()
	return not slots.is_empty()


## Plays what the objects of the scenes play, also into the "Sounds" node. New places join a sound where it
## is now. Returns false when no such node is heard now.
func play_scenes(voices: Array[SceneSounds.Voice]) -> bool:
	var slots := _slots_of_type(SOUNDS)
	AudioServer.lock()
	for slot in slots:
		slot.players = slot.players.filter(is_instance_valid)
		for voice: SceneSounds.Voice in slot.voices.keys():
			if voice.is_over:
				slot.voices.erase(voice)  # its player ends by itself
			elif voice not in voices:
				slot.stop_voice(voice)
		for voice in voices:
			if not slot.voices.has(voice):
				var player := _play(voice.stream, slot, voice.place, voice.loudness_db())
				player.finished.connect(player.queue_free)
				slot.voices[voice] = player
			elif is_instance_valid(slot.voices[voice]):
				slot.voices[voice].volume_db = voice.loudness_db()
	AudioServer.unlock()
	return not slots.is_empty()


func stop_sounds() -> void:
	for slot in _slots_of_type(SOUNDS):
		slot.stop()


## False for a node that was added while the project has errors: the last correct one goes on.
func knows(id: String) -> bool:
	return _project != null and _project.nodes.has(id)


# --- What the user does with nodes

## Only for him or her, and only the last place that was turned on. Does nothing for an unknown node.
func set_listening(id: String, on: bool) -> void:
	if not on:
		if id not in listening:
			return
		listening.erase(id)
	else:
		var node := _node(id, PREVIEW)
		if node == null or _check(_plan_of(node), id) != "":
			return
		listening = [id]
	_update()


## From the beginning. A file that no output and no listener gets goes to the speakers.
func play_file(id: String, on: bool) -> void:
	if _files.has(id):
		_forget_file(id)
	var node := _node(id, FILE)
	if node == null:
		return
	_stopped_files.erase(id)
	if on:
		if node.muted or not _open_file(node, true):
			file_finished.emit(id)
	else:
		_stopped_files[id] = true
	_update()


func is_playing_file(id: String) -> bool:
	return _files.has(id)


## From 0 to 1.
func file_position(id: String) -> float:
	if not _files.has(id):
		return 0.0
	_note_place(id)
	return clampf(_files[id].place / _files[id].length, 0.0, 1.0)


## Of a "Sound recording", of what comes into a "Voice changer", or of the microphone for a "Sound file", which
## is silent meanwhile. Returns an error text, or an empty string.
func start_recording(id: String, path: String) -> String:
	if _writers.has(id):
		return "This node is recording already."
	var node := _recorded_node(id)
	if node == null:
		return "There is no such node."
	var error := _check(_plan_of(node), id)
	if error != "":
		return error
	var writer := SoundWriter.new()
	error = writer.start(path)
	if error != "":
		return error
	_written.erase(id)
	_read_places()  # the sound before the press of the button
	_writers[id] = writer
	if _files.has(id):
		_forget_file(id)
	_update()
	return ""


## Returns the path of the file, or an empty string when there was no sound; then there is no file.
func stop_recording(id: String) -> String:
	if _writers.has(id):
		_finish_recording(id)
		_update()
	var path: String = _written.get(id, "")
	_written.erase(id)
	return path


func recorded_s(id: String) -> float:
	return _writers[id].seconds if _writers.has(id) else 0.0


## How much later the voice leaves the changer than it came in, NAN when it does not work now.
func changer_latency_ms() -> float:
	return _latency_ms(CHANGER)


## The same for the noise removal.
func noise_latency_ms() -> float:
	return _latency_ms(DENOISER)


## Node id -> the peak in dB since the last call, only for nodes that work now.
func levels() -> Dictionary:
	_note_levels()
	var result := _loudest
	_loudest = {}
	return result


## (lowest, highest) values of a "Sound preview", the newest last, see `SoundPlace`.
func waveform(id: String) -> PackedVector2Array:
	return _places[id].waveform if _places.has(id) else PackedVector2Array()


func _exit_tree() -> void:
	is_capturing = false
	is_monitoring = false
	clear()
	if not _fading.is_empty():
		OS.delay_msec(FADE_MS)  # nobody comes back to do it later
		_remove_faded(INF)
	if _resume_at > 0:
		microphone.resume()


func _process(delta: float) -> void:
	_remove_faded(Time.get_ticks_msec())
	if _resume_at > 0 and Time.get_ticks_msec() >= _resume_at:
		_resume_at = 0
		microphone.resume()
	if not is_running():
		return
	if microphone != null and microphone.is_held:
		microphone.listen(Time.get_ticks_usec() / 1e6)
		var analyzer := microphone.analyzer
		if analyzer != null:
			for end: End in _ends.values():
				for item in end.running:
					if item.gate != null:
						item.gate.advance(analyzer.db, analyzer.floor_db, delta)
	_count_played()
	for type: String in _detours:
		_run_detour(type, delta)
	_read()
	_read_places()
	_note_levels()
	if _is_playing_input:
		_keep_time(delta)
	_look_for_ends_of_files()
	for id: String in _writers.keys():
		var error: String = _writers[id].error()
		if error != "":
			_finish_recording(id)
			_update()
			recording_failed.emit(id, error)


# --- The plan

func _node(id: String, type: String) -> Project.GraphNodeData:
	var node: Project.GraphNodeData = _project.nodes.get(id) if _project != null else null
	return node if node != null and node.type == type else null


func _recorded_node(id: String) -> Project.GraphNodeData:
	for type: String in [RECORDER, CHANGER, FILE]:
		var node := _node(id, type)
		if node != null:
			return node
	return null


## Everything that has to work now: key of `_ends` -> Chain.
func _wanted_ends() -> Dictionary:
	var result := {}
	if _project == null:
		return result
	var output := _project.find_type(OUTPUT)
	if output != null and not output.muted and (is_capturing or is_monitoring):
		result[VOICE_END] = _follow(_project, output, "audio")
	for id in listening:
		var node := _node(id, PREVIEW)
		if node != null:
			result[LISTEN_END] = _plan_of(node)
	var heard: Array = result.values()
	if not is_capturing and not listening.is_empty():
		heard = [result.get(LISTEN_END)]  # the monitor is silent
	_add_detours(result)
	for end in _detours_of(heard, result):
		heard.append(result[end])
	for id: String in _writers:
		var alone := _node(id, CHANGER) if _node(id, CHANGER) != null else _node(id, FILE)
		if alone != null:
			result["record " + id] = _plan_of(alone)
			continue
		var node := _node(id, RECORDER)
		# Usually the sound comes by on its way to another end.
		if node != null and not result.values().any(func(c: Chain) -> bool: return c.passes(id)):
			result["record " + id] = _plan_of(node)
	_add_detours(result)
	for id: String in _files:
		var node := _node(id, FILE)
		if node == null or node.muted or not _files[id].by_button:
			continue
		if not heard.any(func(c: Chain) -> bool: return c != null and c.passes(id)):
			var alone := Chain.new()
			alone.source = FILE
			alone.source_id = id
			result["file " + id] = alone
	return result


## A detour works only when somebody gets its sound, maybe another detour.
func _add_detours(ends: Dictionary) -> void:
	var is_new := true
	while is_new:
		is_new = false
		for type: String in _detours:
			var key: String = _detours[type].end
			if not ends.has(key) and ends.values().any(func(c: Chain) -> bool: return c.hears(type)):
				ends[key] = _follow(_project, _project.find_type(type), "audio")
				is_new = true


## Keys of the detours that these chains hear, also one behind another. `ends` has all of them.
func _detours_of(chains: Array, ends: Dictionary) -> PackedStringArray:
	var result: PackedStringArray = []
	var queue := chains.duplicate()
	while not queue.is_empty():
		var chain: Chain = queue.pop_back()
		for type: String in _detours:
			var key: String = _detours[type].end
			if chain != null and key not in result and chain.hears(type):
				result.append(key)
				queue.append(ends[key])
	return result


## The sound of the place of a preview or a recording, also of a muted one. A file node has no input and
## records the microphone, also when the project has no node for it.
func _plan_of(node: Project.GraphNodeData) -> Chain:
	var chain := _follow(_project, node, "audio")
	if node.type == FILE:
		chain.source = MICROPHONE
		chain.source_id = node.id
	chain.effects.append(node.id)
	chain.types.append(node.type)
	return chain


func _check(plan: Chain, where: String) -> String:
	var ways := {}
	_count(plan, ways)
	for id: String in ways:
		if ways[id] > BRANCHES:
			return TOO_MANY % [NodeRegistry.title(_project.nodes[id].type), where, BRANCHES]
	return ""


## Source id -> how many times it is in the plan.
static func _count(chain: Chain, ways: Dictionary) -> void:
	if chain.source != "" and chain.source != MIX:
		ways[chain.source_id] = ways.get(chain.source_id, 0) + 1
	for input: Chain in chain.inputs.values():
		_count(input, ways)


static func _ids(chain: Chain) -> PackedStringArray:
	var result := chain.effects.duplicate()
	if chain.source != "":
		result.append(chain.source_id)
	for input: Chain in chain.inputs.values():
		result.append_array(_ids(input))
	return result


func _follow(project: Project, node: Project.GraphNodeData, port: String) -> Chain:
	var chain := Chain.new()
	while node.inputs.has(port):
		node = _source_of(project, node, port)
		if node == null:
			break
		if AudioEffects.handles(node.type) or node.type in TAPS and not node.muted:
			chain.effects.insert(0, node.id)
			chain.types.insert(0, node.type)
			port = "audio"
			continue
		if _detours.has(node.type) and _detours[node.type].passes and not node.muted:
			port = "audio"
			continue
		if node.muted:
			break  # a source or a mix has nothing to let through
		chain.source = node.type
		chain.source_id = node.id
		if node.type == MIX:
			for input in MIX_INPUTS:
				if node.inputs.has(input):
					chain.inputs[input] = _follow(project, node, input)
		break
	return chain


## Like `Project.source_of`, but a muted node without an input is the end, not a mistake.
static func _source_of(
	project: Project, node: Project.GraphNodeData, port: String
) -> Project.GraphNodeData:
	var source: Project.GraphNodeData = project.nodes.get(node.inputs[port][0])
	while source != null and source.muted and source.inputs.has("audio"):
		source = project.nodes.get(source.inputs["audio"][0])
	return source


# --- The ends

func _update() -> void:
	var wanted := _wanted_ends()
	if wanted.is_empty():
		_stop()
		return
	if not is_running():
		_start()
	_open_files_of_all_time(wanted)
	for id: String in _files:
		_note_place(id)
	var is_same_graph := _ends.size() == wanted.size() and wanted.keys().all(
		func(key: String) -> bool: return _ends.has(key) and _ends[key].structure == wanted[key].text()
	)
	if not is_same_graph:
		_read_places()  # the captures there are about to be replaced
	for key: String in _ends.keys():
		if not wanted.has(key):
			_close_end(key)
	for key: String in wanted:
		if not _ends.has(key):
			_open_end(key)
		var end: End = _ends[key]
		end.plan = wanted[key]
		var structure := end.plan.text()
		if structure != end.structure:
			_rebuild(end)
			end.structure = structure
		else:
			for item in end.running:
				var params: Dictionary = _project.nodes[item.id].params
				AudioEffects.apply(item.type, params, item.effects)
				if item.gate != null:
					item.gate.set_params(params)
			_apply_volumes(end)
	if _ends.has(VOICE_END):
		var is_heard := is_monitoring and listening.is_empty()
		AudioServer.set_bus_mute(AudioServer.get_bus_index(_ends[VOICE_END].bus), not is_heard)
	_play_files()
	for type: String in _detours:
		_play_detour(type)
	_hold_microphone()


func _start() -> void:
	_zeros = AudioStreamWAV.new()
	_zeros.format = AudioStreamWAV.FORMAT_16_BITS
	_zeros.mix_rate = int(RATE)
	var data := PackedByteArray()
	data.resize(2 * BLOCK * 11)  # the mixer reads past the end of a loop, and garbage there clicks
	_zeros.data = data
	_zeros.loop_mode = AudioStreamWAV.LOOP_FORWARD
	_zeros.loop_end = BLOCK * 10
	_clock = _add_bus("Master", 1, true)
	_clock_capture = _add_capture(_clock)
	_clock_player = _keep_awake(_clock)
	_lost = 0


func _stop() -> void:
	if not is_running():
		return
	_read_places()
	for key: String in _ends.keys():
		_close_end(key)
	_files.clear()
	_stopped_files.clear()
	_hold_microphone()
	_clock_player.stop()
	_clock_player.queue_free()
	var names := PackedStringArray([_clock])
	for group: Array in _inputs:
		for slot: Slot in group:
			names.append(slot.bus)
	_inputs.clear()
	_fade(names)
	_clock = ""
	_clock_player = null
	_clock_capture = null
	_loudest = {}


func _open_end(key: String) -> void:
	var end := End.new()
	# Heard only by a listener, or when a file plays alone. The voice output is opened by `_update`.
	var is_heard := key == LISTEN_END or key.begins_with("file ")
	end.bus = _add_bus("Master", 1, not is_heard)
	end.tick = _keep_awake(end.bus)
	if key == VOICE_END:
		_capture = _add_capture(end.bus)
	for detour: Detour in _detours.values():
		if key == detour.end:
			detour.open(_add_capture(end.bus))
	_ends[key] = end


func _close_end(key: String) -> void:
	var end: End = _ends[key]
	_ends.erase(key)
	if key == VOICE_END:
		_capture = null
		_forget_blocks()
	for detour: Detour in _detours.values():
		if key == detour.end:
			detour.close()
	AudioServer.set_bus_mute(AudioServer.get_bus_index(end.bus), true)
	end.tick.stop()
	end.tick.queue_free()
	var names := end.chains.duplicate()
	for slots: Array in end.slots.values():
		for slot: Slot in slots:
			slot.stop()
			names.append(slot.bus)
	_free_inputs(end)
	names.append(end.bus)
	_fade(names)


## The new chains are ready before the sound goes to them.
func _rebuild(end: End) -> void:
	var old_chains := end.chains
	var old_gates := {}
	for item in end.running:
		if item.gate != null:
			old_gates[item.id] = item.gate
	end.chains = []
	end.running = []
	end.volumes = []
	var routes := {}  # source id -> names of the buses that want it
	var input_routes: PackedStringArray = []
	_build(end, end.plan, end.bus, routes, input_routes)
	for item in end.running:
		if item.gate != null and old_gates.has(item.id):
			item.gate.take_over(old_gates[item.id])
	if not input_routes.is_empty() and end.inputs.is_empty():
		end.inputs = _take_inputs()
	var unused: PackedStringArray = []
	for id: String in end.slots.keys() + routes.keys():
		var slots: Array = end.slots.get_or_add(id, [])
		var count: int = routes[id].size() if routes.has(id) else 0
		if slots.size() != count and _files.has(id):
			for slot: Slot in slots:
				slot.stop()  # all ways of a file start together again, see `_play_files`
		elif slots.size() != count:
			for slot: Slot in slots:
				for voice: SceneSounds.Voice in slot.voices.keys():
					slot.stop_voice(voice)  # the same, see `play_scenes`
		while slots.size() > count:
			var slot: Slot = slots.pop_back()
			slot.stop()
			AudioServer.set_bus_mute(AudioServer.get_bus_index(slot.bus), true)
			unused.append(slot.bus)
		while slots.size() < count:
			var slot := Slot.new()
			slot.bus = _add_bus(_clock, AudioServer.bus_count, false)
			slots.append(slot)
		if count == 0:
			end.slots.erase(id)
	_apply_volumes(end)
	AudioServer.lock()
	for id: String in end.slots:
		for i in end.slots[id].size():
			AudioServer.set_bus_send(AudioServer.get_bus_index(end.slots[id][i].bus), routes[id][i])
	for i in end.inputs.size():
		_route_input(end.inputs[i], input_routes[i] if i < input_routes.size() else "")
	AudioServer.unlock()
	if input_routes.is_empty():
		_free_inputs(end)
	if not unused.is_empty():
		_fade(unused)
	_remove_buses(old_chains)


func _build(
	end: End, chain: Chain, target: String, routes: Dictionary, input_routes: PackedStringArray
) -> String:
	# A bus can send only to one before it.
	var bus := _add_bus(target, AudioServer.get_bus_index(target) + 1, false)
	end.chains.append(bus)
	for id in chain.effects:
		var node: Project.GraphNodeData = _project.nodes[id]
		var item := Running.new()
		item.id = id
		item.type = node.type
		if node.type in TAPS or node.type in [CHANGER, FILE]:
			item.tap = _add_capture(bus)
		item.effects = AudioEffects.create(node.type, node.params)
		for effect in item.effects:
			AudioServer.add_bus_effect(AudioServer.get_bus_index(bus), effect)
		if node.type == "AudioGate" and chain.hears(MICROPHONE):
			item.gate = NoiseGate.new(item.effects[0])
			item.gate.set_params(node.params)
		end.running.append(item)
	if chain.source == MICROPHONE:
		input_routes.append(bus)
	elif chain.source != "" and chain.source != MIX:
		routes.get_or_add(chain.source_id, []).append(bus)
	for input: String in chain.inputs:
		var branch := _build(end, chain.inputs[input], bus, routes, input_routes)
		end.volumes.append([branch, chain.source_id, input])
	return bus


func _apply_volumes(end: End) -> void:
	for item: Array in end.volumes:
		var volume: float = _project.nodes[item[1]].params["volume_" + item[2]]
		AudioServer.set_bus_volume_db(AudioServer.get_bus_index(item[0]), volume)
	for id: String in end.slots:
		for slot: Slot in end.slots[id]:
			var volume: float = _project.nodes[id].params.get("volume", 0.0)
			AudioServer.set_bus_volume_db(AudioServer.get_bus_index(slot.bus), volume)


func _slots_of_type(type: String) -> Array[Slot]:
	var result: Array[Slot] = []
	for end: End in _ends.values():
		for id: String in end.slots:
			if _project.nodes[id].type == type:
				result.append_array(end.slots[id])
	return result


# --- Buses and players

func _add_bus(target: String, position: int, is_muted: bool) -> String:
	_made += 1
	var bus := "vtube %d %d" % [get_instance_id(), _made]
	AudioServer.lock()
	AudioServer.add_bus(position)
	AudioServer.set_bus_name(position, bus)
	AudioServer.set_bus_send(position, target)
	AudioServer.set_bus_mute(position, is_muted)
	AudioServer.unlock()
	return bus


func _add_capture(bus: String) -> AudioEffectCapture:
	var capture := AudioEffectCapture.new()
	capture.buffer_length = CAPTURE_S
	AudioServer.add_bus_effect(AudioServer.get_bus_index(bus), capture)
	return capture


## Godot turns off a bus that nobody plays to, and its capture would stop in a pause.
func _keep_awake(bus: String) -> AudioStreamPlayer:
	var player := AudioStreamPlayer.new()
	player.stream = _zeros
	player.bus = bus
	add_child(player)
	player.play()
	return player


func _play(stream: AudioStream, slot: Slot, from := 0.0, volume_db := 0.0) -> AudioStreamPlayer:
	var player := AudioStreamPlayer.new()
	player.stream = stream
	player.volume_db = volume_db
	player.bus = slot.bus
	add_child(player)
	slot.players.append(player)
	player.play(from)
	return player


func _fade(names: PackedStringArray) -> void:
	_fading.append([names, Time.get_ticks_msec() + FADE_MS])


static func _remove_buses(names: PackedStringArray) -> void:
	for name in names:
		AudioServer.remove_bus(AudioServer.get_bus_index(name))


func _remove_faded(now: float) -> void:
	while not _fading.is_empty() and now >= _fading[0][1]:
		_remove_buses(_fading.pop_front()[0])


# --- Files

## Returns whether the file can be played.
func _open_file(node: Project.GraphNodeData, by_button: bool) -> bool:
	var path := str(node.params["file"])
	var stream := SoundFiles.stream(path) if path != "" else null
	if stream == null:
		return false
	var file := Playing.new()
	file.path = path
	file.stream = SoundFiles.copy(stream, _is_loop(node))
	file.length = stream.get_length()
	file.by_button = by_button
	_files[node.id] = file
	return true


static func _is_loop(node: Project.GraphNodeData) -> bool:
	return node.params["loop"] or node.params["plays"] == "always"


func _set_loop(node: Project.GraphNodeData) -> void:
	SoundFiles.set_loop(_files[node.id].stream, _files[node.id].length, _is_loop(node))


## Files that play all the time begin with the first end that gets them.
func _open_files_of_all_time(wanted: Dictionary) -> void:
	for node: Project.GraphNodeData in _project.nodes.values():
		if node.type != FILE or node.muted or _writers.has(node.id):
			continue
		if _files.has(node.id):
			if _files[node.id].path != str(node.params["file"]):
				var by_button: bool = _files[node.id].by_button
				_forget_file(node.id)
				if not _open_file(node, by_button):
					file_finished.emit(node.id)
			else:
				_set_loop(node)
		elif node.params["plays"] == "always" and not _stopped_files.has(node.id):
			if wanted.values().any(func(c: Chain) -> bool: return c.passes(node.id)):
				_open_file(node, false)


func _forget_file(id: String) -> void:
	_files.erase(id)
	for slot in _slots_of(id):
		slot.stop()


func _slots_of(id: String) -> Array[Slot]:
	var result: Array[Slot] = []
	for end: End in _ends.values():
		result.append_array(end.slots.get(id, []))
	return result


func _note_place(id: String) -> void:
	for slot in _slots_of(id):
		if slot.is_playing():
			_files[id].place = fmod(slot.players[0].get_playback_position(), _files[id].length)
			return


## New places join a file where it is now.
func _play_files() -> void:
	AudioServer.lock()
	for id: String in _files:
		var file: Playing = _files[id]
		for slot in _slots_of(id):
			if slot.players.is_empty():
				_play(file.stream, slot, file.place)
				file.is_started = true
	AudioServer.unlock()


func _look_for_ends_of_files() -> void:
	for id: String in _files.keys():
		if not _files.has(id):
			continue  # it went away with another one
		var slots := _slots_of(id)
		if slots.is_empty():
			if not _files[id].by_button:
				_files.erase(id)  # nobody gets it any more
		elif _files[id].is_started and not slots.any(func(slot: Slot) -> bool: return slot.is_playing()):
			_forget_file(id)
			_update()
			file_finished.emit(id)


# --- The detours

func _on_passing_changed() -> void:
	if _project != null:
		_update()


## How much later the sound leaves the node than it came in, NAN when it does not work now.
func _latency_ms(type: String) -> float:
	var slots := _slots_of_type(type)
	if not _detours[type].is_working() or slots.is_empty():
		return NAN
	return (_detours[type].link.waiting + _stock_size(slots)) / RATE * 1000.0


## How much later the sound comes to this end than to the first node, through all detours on its way. Of two
## ways next to each other the longer one counts.
func _way_latency_ms(end: End) -> float:
	var longest := 0.0
	for type: String in _detours:
		if end.plan.hears(type):
			var own := _latency_ms(type)
			var behind := _way_latency_ms(_ends[_detours[type].end])
			longest = maxf(longest, behind + (0.0 if is_nan(own) else own))
	return longest


## Whether the end hears the microphone, also through detours.
func _hears_microphone(end: End) -> bool:
	return not end.inputs.is_empty() or _detours.keys().any(
		func(type: String) -> bool:
			return end.plan.hears(type) and _hears_microphone(_ends[_detours[type].end])
	)


## Frames that are given to the players and not played yet.
static func _stock_size(slots: Array[Slot]) -> int:
	for slot in slots:
		if not slot.players.is_empty():
			var player := slot.players[0]
			var playback: AudioStreamGeneratorPlayback = player.get_stream_playback()
			return int(player.get_meta("capacity")) - playback.get_frames_available()
	return 0


## All players start together and get the same frames, or two ways of the voice would sound like in a pipe.
func _play_detour(type: String) -> void:
	var slots := _slots_of_type(type)
	if slots.is_empty():
		_detours[type].forget_players()
		return
	if slots.all(func(slot: Slot) -> bool: return not slot.players.is_empty()):
		return
	var unplayed: PackedVector2Array = _detours[type].restart_players(_stock_size(slots))
	AudioServer.lock()
	for slot in slots:
		slot.stop()
		var generator := AudioStreamGenerator.new()
		generator.mix_rate = RATE
		generator.buffer_length = Detour.BUFFER_S
		var playback: AudioStreamGeneratorPlayback = _play(generator, slot).get_stream_playback()
		slot.players[0].set_meta("capacity", playback.get_frames_available())
		playback.push_buffer(unplayed)
	AudioServer.unlock()


func _run_detour(type: String, delta: float) -> void:
	var detour: Detour = _detours[type]
	detour.send()
	var frames := detour.take()
	var slots := _slots_of_type(type)
	if not slots.is_empty():
		_give_to_players(slots, detour.portion(frames, _stock_size(slots), delta))


static func _give_to_players(slots: Array[Slot], frames: PackedVector2Array) -> void:
	if frames.is_empty():
		return
	AudioServer.lock()
	for slot in slots:
		var playback: AudioStreamGeneratorPlayback = slot.players[0].get_stream_playback()
		playback.push_buffer(frames.slice(0, playback.get_frames_available()))
	AudioServer.unlock()


# --- Recordings, waveforms and levels

func _finish_recording(id: String) -> void:
	_read_places()
	var writer: SoundWriter = _writers[id]
	_writers.erase(id)
	_written[id] = writer.finish()


func _read_places() -> void:
	var seen := {}
	for end: End in _ends.values():
		for item in end.running:
			if item.tap == null:
				continue
			var frames := item.tap.get_buffer(item.tap.get_frames_available())
			if seen.has(item.id):
				continue  # the same place on the way to another end
			seen[item.id] = true
			if item.type == PREVIEW:
				_places.get_or_add(item.id, SoundPlace.new()).add(frames, AudioServer.get_mix_rate())
			elif _writers.has(item.id):
				_writers[item.id].add(frames, AudioServer.get_mix_rate())


func _note_levels() -> void:
	for key: String in _ends:
		var end: End = _ends[key]
		if key == VOICE_END:
			_note_level(_project.find_type(OUTPUT).id, end.chains[0])
		for id: String in end.slots:
			if _project.nodes[id].type == FILE:
				_note_level(id, end.slots[id][0].bus)
		for item in end.running:
			if item.type == PREVIEW and _places.has(item.id):
				_note_db(item.id, linear_to_db(_places[item.id].take_peak()))
	var source := _project.find_type(MICROPHONE) if _is_playing_input else null
	if source != null:  # a file node records without it
		_note_level(source.id, _used_input())


func _note_level(id: String, bus: String) -> void:
	var index := AudioServer.get_bus_index(bus)
	_note_db(
		id,
		maxf(
			AudioServer.get_bus_peak_volume_left_db(index, 0),
			AudioServer.get_bus_peak_volume_right_db(index, 0)
		)
	)


func _note_db(id: String, db: float) -> void:
	_loudest[id] = maxf(_loudest.get(id, SILENT_DB), db)


# --- The microphone

func _hold_microphone() -> void:
	if microphone == null:
		return
	var is_needed := _ends.values().any(func(end: End) -> bool: return not end.inputs.is_empty())
	if is_needed == microphone.is_held:
		return
	microphone.is_held = is_needed
	if is_needed:
		microphone.listen(Time.get_ticks_usec() / 1e6)
		if microphone.is_on:
			_play_microphone()  # it was open already for the channels
	else:
		_stop_microphone()


## A free group of buses with the sound of the microphone. The players of a group are never stopped alone:
## that would close the input for the others.
func _take_inputs() -> Array[Slot]:
	for group: Array in _inputs:
		if not _ends.values().any(func(end: End) -> bool: return is_same(end.inputs, group)):
			return group
	var made: Array[Slot] = []
	for i in BRANCHES:
		var slot := Slot.new()
		slot.bus = _add_bus(_clock, AudioServer.bus_count, true)
		made.append(slot)
	_inputs.append(made)
	if _is_playing_input:
		_play_inputs(made)
	return made


func _free_inputs(end: End) -> void:
	for slot in end.inputs:
		_route_input(slot, "")
	end.inputs = []


func _route_input(slot: Slot, target: String) -> void:
	var index := AudioServer.get_bus_index(slot.bus)
	AudioServer.set_bus_mute(index, target == "")
	AudioServer.set_bus_send(index, target if target != "" else _clock)


func _used_input() -> String:
	for end: End in _ends.values():
		if not end.inputs.is_empty():
			return end.inputs[0].bus
	return _inputs[0][0].bus


func _play_inputs(group: Array[Slot]) -> void:
	AudioServer.lock()
	for slot in group:
		_play(create_input.call(), slot)
	AudioServer.unlock()


func _play_microphone() -> void:
	if not is_running() or not microphone.is_held or _is_playing_input:
		return
	_is_playing_input = true
	for group: Array[Slot] in _inputs:
		_play_inputs(group)
	_ahead.clear()
	_learnt_s = 0.0
	_ahead_s = NAN
	_late_s = 0.0
	_is_catching_up = false


## Compares how much was heard directly and through the buses.
func _keep_time(delta: float) -> void:
	var ahead := microphone.heard_s - _played_s
	if is_nan(_ahead_s):
		_ahead.append(ahead)
		_learnt_s += delta
		if _learnt_s >= SMOOTH_S:
			_ahead_s = _ahead.reduce(func(sum: float, one: float) -> float: return sum + one) / _ahead.size()
		return
	_late_s = lerpf(_late_s, ahead - _ahead_s, 1.0 - exp(-delta / SMOOTH_S))
	if absf(_late_s) > TOO_LATE_S:
		_stop_microphone()
		_play_microphone()
		return
	if not _is_catching_up and absf(_late_s) < LATE_S:
		return
	_is_catching_up = absf(_late_s) > IN_TIME_S
	var speed := clampf(_late_s * CATCH_UP, -MAX_SPEED_UP, MAX_SPEED_UP) if _is_catching_up else 0.0
	AudioServer.lock()  # all together, see `BRANCHES`
	for group: Array in _inputs:
		for slot: Slot in group:
			for player in slot.players:
				player.pitch_scale = 1.0 + speed
	AudioServer.unlock()
	# The buses play as long as before, but they get more of the microphone.
	_played_s += speed * delta


## A player closes the input of Godot when it has faded out, also for those who still need it.
func _stop_microphone() -> void:
	if _is_playing_input:
		_resume_at = Time.get_ticks_msec() + FADE_MS
	_is_playing_input = false
	for group: Array in _inputs:
		for slot: Slot in group:
			slot.stop()


# --- The blocks

func _forget_blocks() -> void:
	_pending.clear()
	_resampler.clear()
	_next_us = 0
	if _capture != null:
		_capture.clear_buffer()


## To know how late the microphone is.
func _count_played() -> void:
	var count := _clock_capture.get_frames_available()
	_clock_capture.clear_buffer()
	var lost := _clock_capture.get_discarded_frames()
	_played_s += (count + lost - _lost) / AudioServer.get_mix_rate()
	_lost = lost


func _read() -> void:
	if _capture == null:
		return
	var frames := _capture.get_buffer(_capture.get_frames_available())
	if not is_capturing or frames.is_empty():
		return
	_pending.append_array(_resampler.convert(frames, AudioServer.get_mix_rate()))
	var heard := Protocol.now_us() - roundi(_pending.size() / RATE * 1e6)
	heard -= roundi(_way_latency_ms(_ends[VOICE_END]) * 1e3)
	if _hears_microphone(_ends[VOICE_END]):
		heard -= MICROPHONE_LAG_US + roundi(_late_s * 1e6)
	if _next_us == 0 or absi(heard - _next_us) > CLOCK_JUMP_US:
		_next_us = heard
	else:
		_next_us += roundi((heard - _next_us) * CLOCK_GAIN)
	var start := 0
	while _pending.size() - start >= BLOCK:
		block_captured.emit(_sequence, _next_us, _pending.slice(start, start + BLOCK))
		_sequence += 1
		_next_us += BLOCK_US
		start += BLOCK
	if start > 0:
		_pending = _pending.slice(start)
