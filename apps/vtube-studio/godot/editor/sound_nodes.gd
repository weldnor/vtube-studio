class_name SoundNodes
extends Node
## Lets the buttons of the sound nodes work: plays files, listens to previews and records. None of this is
## in the project or its history, except the files and nodes that the user adds.

## Files were brought into the project for the graph, see `ProjectFiles.bring_all`.
signal files_added(items: Array[ProjectFiles.Item])
## A recording is in the file.
signal recorded(path: String)
## The user takes the advice of a Voice changer node.
signal video_delay_requested(delay_ms: float)

const HEADPHONES := "Use headphones: with speakers the microphone hears itself and howls."
const NOTHING_HEARD := "Nothing was heard, so there is no recording."
const DAMAGED := "The file %s." % SoundFiles.NOT_READABLE
const CANNOT_PLAY := "The file cannot be played."
const CANNOT_LISTEN := "Cannot listen here: too many links lead to this place."
const NOT_YET := "Fix the errors of the project first: this node does not work yet."
## A tried phrase is long enough for the model to learn the voice and short enough to wait for.
const MOST_TRIED_S := 20.0
const GAP := 20.0  # between a node and the one that was made from it

## What plays the graph, an `AudioGraphRunner`.
var runner: Object
## Gives the runner the newest project, see `LiveShow.run_sound`.
var update := Callable()
## Changes the voice, and `is_sending` tells whether an output gets the sound now.
var voice := VoiceLink.new()
## Removes the noise.
var noise := DenoiseLink.new()
var is_sending := func() -> bool: return false
## Gives the video delay that fits the voice, or 0, see `Session.advised_video_delay`.
var advised_delay := func() -> float: return 0.0
## For the phrases of "Try it", they are deleted at once.
var temporary_folder := OS.get_cache_dir()
## Gives the folder for recordings.
var folder: Callable = AppSettings.default_captures_folder

var _graph: GraphView
var _model: ProjectModel
var _files: Dictionary = {}  # node id -> the full path that `_lengths` is about
var _lengths: Dictionary = {}  # node id -> seconds
var _started: Dictionary = {}  # ids of the nodes whose file was started here
var _recording: Dictionary = {}  # node id -> path
var _takes: Dictionary = {}  # node id -> path of the last recording
var _given: Dictionary = {}  # paths of all recordings: a file may appear only at the end
var _linked: Dictionary = {}  # ids of the nodes that have an input
var _with_microphone: Dictionary = {}  # ids of the nodes that get the sound of a microphone
var _readings: Array[Reading] = []
var _player := AudioStreamPlayer.new()  # of the recordings
var _played_take := ""  # node id
var _tried := ""  # id of the node that tries the voice now
var _phrase := ""  # path of the recorded phrase
var _is_converting := false
var _tries := 0


## A sound file that is being read in another thread.
class Reading:
	extends RefCounted
	var path := ""
	var task := -1
	var stream: AudioStream
	var done: Callable


func _init(graph: GraphView, model: ProjectModel) -> void:
	_graph = graph
	_model = model
	add_child(_player)
	_player.finished.connect(
		func() -> void:
			_played_take = ""
			if _tried != "" and _phrase == "":
				_tried = ""
	)


## Call it before the others that use these signals: they stop the runner, and a recording must be
## closed before that.
func start(
	new_runner: Object, new_voice := VoiceLink.new(), new_noise := DenoiseLink.new()
) -> void:
	runner = new_runner
	voice = new_voice
	noise = new_noise
	runner.connect("recording_failed", _on_recording_failed)
	_model.opened.connect(forget)
	_model.graph_changed.connect(_follow_graph)
	_model.params_changed.connect(func(_ids: PackedStringArray) -> void: _read_lengths())
	_model.files.file_replaced.connect(
		func(_path: String) -> void:
			_files.clear()
			_read_lengths()
			voice.reload()
	)
	voice.converted.connect(_on_converted)
	_graph.sound_requested.connect(act)


func _exit_tree() -> void:
	stop_all()
	for reading in _readings:
		WorkerThreadPool.wait_for_task_completion(reading.task)
	_readings.clear()


## Everything that the buttons have started. The recordings are saved.
func stop_all() -> void:
	if not is_instance_valid(runner):
		return
	for id: String in _started.keys():
		_stop_file(id)
	for id: String in runner.get("listening").duplicate():
		runner.call("set_listening", id, false)
	for id: String in _recording.keys():
		_stop_recording(id)
	_stop_take()
	_stop_try()


## Another project was opened.
func forget() -> void:
	stop_all()
	for id: String in _graph.views:
		_graph.set_sound_error(id, "")
	_files.clear()
	_lengths.clear()
	_takes.clear()


func act(id: String, action: SoundPanel.Action) -> void:
	_graph.set_sound_error(id, "")
	if action in [
		SoundPanel.Action.PLAY, SoundPanel.Action.LISTEN, SoundPanel.Action.RECORD, SoundPanel.Action.TRY
	]:
		if update.is_valid():
			update.call()
		if not _recording.has(id) and not runner.call("knows", id):
			_graph.set_sound_error(id, NOT_YET)
			return
	match action:
		SoundPanel.Action.PLAY:
			if runner.call("is_playing_file", id):
				_stop_file(id)
			else:
				_started[id] = true
				runner.call("play_file", id, true)
				if not runner.call("is_playing_file", id):
					_started.erase(id)
					_graph.set_sound_error(id, CANNOT_PLAY)
		SoundPanel.Action.LISTEN:
			var is_on: bool = id not in runner.get("listening")
			runner.call("set_listening", id, is_on)
			if is_on and id not in runner.get("listening"):
				_graph.set_sound_error(id, CANNOT_LISTEN)
		SoundPanel.Action.RECORD:
			if not _recording.has(id):
				_start_recording(id)
			elif _model.node_type(id) == "AudioFile":
				_use_recording(id, _stop_recording(id))
			else:
				_stop_recording(id)
		SoundPanel.Action.PLAY_TAKE:
			if _played_take == id:
				_stop_take()
			else:
				_play_take(id)
		SoundPanel.Action.USE_TAKE:
			_use_take(id)
		SoundPanel.Action.SHOW_TAKE:
			_model.files.show_file(_takes[id])
		SoundPanel.Action.TRY:
			if _tried == "":
				_start_try(id)
			elif _phrase != "" and not _is_converting:
				_convert_phrase()
			else:
				_stop_try()
		SoundPanel.Action.DOWNLOAD:
			_link_of(id).agree()
		SoundPanel.Action.RETRY:
			_link_of(id).retry()
		SoundPanel.Action.SET_DELAY:
			video_delay_requested.emit(advised_delay.call())


## Of a node with a process.
func _link_of(id: String) -> ProcessLink:
	return noise if _model.node_type(id) == "AudioDenoise" else voice


## Makes a "Sound file" node for each file at the point of the canvas. A single file that comes on such a
## node replaces its file.
func add_files(paths: PackedStringArray, at: Vector2) -> void:
	var target := _file_node_at(at) if paths.size() == 1 else ""
	_bring(paths, target, func() -> Vector2: return at)


func _bring(paths: PackedStringArray, target: String, place: Callable) -> void:
	var items: Array[ProjectFiles.Item] = []
	for path in paths:
		items.append(ProjectFiles.Item.new(path, "sound"))
	_model.files.bring_all(
		items,
		func(ready: Array[ProjectFiles.Item]) -> void:
			_graph.follow_drag()
			_model.begin_gesture()
			var added: PackedStringArray = []
			var at: Vector2 = place.call()
			for item in ready:
				if item.path == "":
					continue
				if target != "" and _model.node_type(target) == "AudioFile":
					_model.set_param(target, "file", item.path)
					continue
				var id := _model.add_node("AudioFile", at)
				_model.set_param(id, "file", item.path)
				added.append(id)
				at.y += _graph.views[id].get_combined_minimum_size().y + GAP
			_model.end_gesture()
			if not added.is_empty():
				_graph.select_only(added)
			files_added.emit(ready)
	)


func _file_node_at(at: Vector2) -> String:
	var found := ""
	for id: String in _graph.views:
		var view: NodeView = _graph.views[id]
		if _model.node_type(id) == "AudioFile" and Rect2(view.position_offset, view.size).has_point(at):
			found = id
	return found


func _use_take(id: String) -> void:
	var place := func() -> Vector2:
		return _free_place_below(id) if _graph.views.has(id) else _graph.to_graph(_graph.size / 2.0)
	_bring([_takes[id]], "", place)


## The recording of a "Sound file" becomes its file. If the node is deleted while the file is copied, a new
## one gets it.
func _use_recording(id: String, path: String) -> void:
	if path == "":
		return
	var at: Vector2 = _graph.views[id].position_offset
	_bring([path], id, func() -> Vector2: return at)


func _free_place_below(id: String) -> Vector2:
	var source: NodeView = _graph.views[id]
	# As large as the node that will be there.
	var area := Rect2(source.position_offset + Vector2(0, source.size.y + GAP), Vector2(source.size.x, 240))
	var is_free := false
	while not is_free:
		is_free = true
		for view: NodeView in _graph.views.values():
			var other := Rect2(view.position_offset, view.size)
			if area.intersects(other):
				area.position.y = other.end.y + GAP
				is_free = false
	return area.position


func _stop_file(id: String) -> void:
	_started.erase(id)
	runner.call("play_file", id, false)


func _start_recording(id: String) -> void:
	_stop_take()  # the microphone would hear it
	var path := _free_path()
	var error := error_string(DirAccess.make_dir_recursive_absolute(path.get_base_dir()))
	if error == error_string(OK):
		error = runner.call("start_recording", id, path)
	else:
		error = "Cannot create the folder '%s': %s." % [path.get_base_dir(), error]
	if error != "":
		_graph.set_sound_error(id, error)
		return
	_started.erase(id)  # a file node does not play while it records
	_given[path] = true
	_recording[id] = path


## Returns the path of the file, or an empty string when nothing was heard.
func _stop_recording(id: String) -> String:
	_recording.erase(id)
	var path: String = runner.call("stop_recording", id)
	if path == "":
		_graph.set_sound_error(id, NOTHING_HEARD)
		return ""
	if _model.node_type(id) == "AudioRecorder":
		_takes[id] = path
	recorded.emit(path)
	return path


func _on_recording_failed(id: String, error: String) -> void:
	if id == _tried:
		_stop_try()
	if _recording.has(id):
		_stop_recording(id)  # what was written before the error is good
	_graph.set_sound_error(id, error)


# --- "Try it": the phrase is recorded without the changer, then converted alone, and nobody else hears it.

func _start_try(id: String) -> void:
	if is_sending.call():
		_graph.set_sound_error(id, VoicePanel.OUTPUT_IS_ON + ".")
		return
	_stop_take()
	_tries += 1
	var name := "vtube-voice-%d-%d" % [OS.get_process_id(), _tries]
	var path := temporary_folder.path_join(name + ".wav")
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)
	var error: String = runner.call("start_recording", id, path)
	if error != "":
		_graph.set_sound_error(id, error)
		return
	_tried = id
	_phrase = path


func _convert_phrase() -> void:
	if runner.call("stop_recording", _tried) == "":
		var id := _tried
		_stop_try()
		_graph.set_sound_error(id, "Nothing was heard.")
		return
	_is_converting = true
	voice.try_phrase(_phrase, _result_of(_phrase))


func _on_converted(result: String, error: String) -> void:
	# An empty result: the process has stopped, and no answer will come.
	if not _is_converting or result != "" and result != _result_of(_phrase):
		if FileAccess.file_exists(result):
			DirAccess.remove_absolute(result)  # of a try that was stopped
		return
	var id := _tried
	var stream: AudioStream = SoundFiles.read(_result_of(_phrase)) if error == "" else null
	_stop_try()
	if stream == null:
		_graph.set_sound_error(id, error if error != "" else CANNOT_PLAY)
		return
	_tried = id
	_player.stream = stream
	_player.play()


func _stop_try() -> void:
	if _tried == "":
		return
	if _phrase != "":
		if not _is_converting:
			runner.call("stop_recording", _tried)
		for path: String in [_phrase, _result_of(_phrase)]:
			if FileAccess.file_exists(path):
				DirAccess.remove_absolute(path)
	else:
		_player.stop()
		_player.stream = null
	_tried = ""
	_phrase = ""
	_is_converting = false


static func _result_of(phrase: String) -> String:
	return phrase.get_basename() + "-changed.wav"


func _show_changer(id: String, panel: VoicePanel) -> void:
	panel.show_state(voice.state, voice.about, runner.call("changer_latency_ms"))
	panel.show_delay(advised_delay.call() if voice.state == VoiceLink.WORKING else 0.0)
	var is_recording := _tried != "" and _phrase != "" and not _is_converting
	var seconds: float = runner.call("recorded_s", id) if is_recording else 0.0
	if is_recording and (is_sending.call() or voice.passes()):
		_stop_try()  # the user has turned an output on, or the voice cannot be changed any more
		return
	if seconds >= MOST_TRIED_S:
		_convert_phrase()
	var why_not := ""
	if _is_converting:
		why_not = VoicePanel.CONVERTING
	elif is_sending.call():
		why_not = VoicePanel.OUTPUT_IS_ON
	elif voice.state not in [VoiceLink.LEARNING, VoiceLink.WORKING]:
		why_not = VoicePanel.NOT_READY
	panel.show_try(is_recording, seconds, _tried != "" and _phrase == "", why_not)


## Named as photos and videos, see `Session`.
func _free_path() -> String:
	var time := Time.get_datetime_string_from_system(false, true).replace(":", "-")
	var name := "%s %s" % [_model.path.get_file().get_basename(), time]
	var start: String = str(folder.call()).path_join(name)
	var path := start + ".wav"
	var number := 1
	while _given.has(path) or FileAccess.file_exists(path):
		number += 1
		path = "%s (%d).wav" % [start, number]
	return path


func _play_take(id: String) -> void:
	_stop_take()
	_played_take = id
	var path: String = _takes[id]
	_read(
		path,
		func(stream: AudioStream) -> void:
			if _played_take != id or _takes.get(id) != path:
				return
			if stream == null:
				_played_take = ""
				_graph.set_sound_error(id, "Cannot play '%s'." % path.get_file())
				return
			_player.stream = stream
			_player.play()
	)


func _stop_take() -> void:
	_played_take = ""
	_player.stop()
	_player.stream = null


## A muted or deleted node stops what it was doing.
func _follow_graph() -> void:
	var is_over := func(id: String, type: String) -> bool:
		return _model.node_type(id) != type or _model.is_muted(id)
	for id: String in _started.keys():
		if is_over.call(id, "AudioFile"):
			_stop_file(id)
	for id: String in runner.get("listening").duplicate():
		if is_over.call(id, "AudioPreview"):
			runner.call("set_listening", id, false)
	for id: String in _recording.keys():
		if is_over.call(id, "AudioRecorder") and is_over.call(id, "AudioFile"):
			_stop_recording(id)
	if _played_take != "" and is_over.call(_played_take, "AudioRecorder"):
		_stop_take()
	if _tried != "" and is_over.call(_tried, "AudioVoice"):
		_stop_try()
	for known: Dictionary in [_takes, _files, _lengths]:
		for id: String in known.keys():
			if _model.node_type(id) not in SoundPanel.TYPES:
				known.erase(id)
				_graph.set_sound_error(id, "")
	_linked.clear()
	for link: Dictionary in _model.links():
		_linked[link["to"][0]] = true
	_with_microphone.clear()
	for id in _model.node_ids():
		if _model.node_type(id) == "AudioMicrophone" and not _model.is_muted(id):
			for after in _model.nodes_after(id):
				_with_microphone[after] = true
	_read_lengths()


func _read_lengths() -> void:
	for id in _model.node_ids():
		if _model.node_type(id) != "AudioFile":
			continue
		var value: Variant = _model.param(id, "file")
		var path := _model.files.resolve(value) if value is String and value != "" else ""
		if _files.get(id, "") == path:
			continue
		_files[id] = path
		_lengths.erase(id)
		_graph.set_sound_error(id, "")
		# The project itself tells about a wrong or missing file.
		if Assets.kind_of(path) == "sound" and FileAccess.file_exists(path):
			_read(path, _show_length.bind(id, path))


func _show_length(stream: AudioStream, id: String, path: String) -> void:
	if _files.get(id) != path:
		return
	if stream == null:
		_graph.set_sound_error(id, DAMAGED)
		return
	_lengths[id] = stream.get_length()
	SoundFiles.keep(path, stream)  # so that "Play" does not wait


## Gives the sound to `done`, or null. A long file must not stop the picture.
func _read(path: String, done: Callable) -> void:
	if SoundFiles.is_fresh(path):
		done.call(SoundFiles.stream(path))
		return
	var reading := Reading.new()
	reading.path = path
	reading.done = done
	reading.task = WorkerThreadPool.add_task(
		func() -> void: reading.stream = SoundFiles.read(reading.path)
	)
	_readings.append(reading)


func _process(_delta: float) -> void:
	for reading: Reading in _readings.duplicate():
		if WorkerThreadPool.is_task_completed(reading.task):
			WorkerThreadPool.wait_for_task_completion(reading.task)
			_readings.erase(reading)
			reading.done.call(reading.stream)
	if runner == null or not _graph.is_visible_in_tree():
		return
	_graph.show_levels(runner.call("levels"))
	for id: String in _graph.views:
		if _graph.views[id].sound_panel != null:
			_show(id, _graph.views[id])
		if _graph.views[id].voice_panel != null:
			_show_changer(id, _graph.views[id].voice_panel)
		elif _graph.views[id].process_panel != null:
			var latency: float = runner.call("noise_latency_ms")
			_graph.views[id].process_panel.show_state(noise.state, noise.about, latency)


func _show(id: String, view: NodeView) -> void:
	var panel := view.sound_panel
	var why_not := SoundPanel.MUTED if _model.is_muted(id) else ""
	match _model.node_type(id):
		"AudioFile":
			var is_on := _recording.has(id)
			panel.show_recording(is_on, runner.call("recorded_s", id) if is_on else 0.0, why_not)
			if is_on:
				why_not = SoundPanel.RECORDING
			if why_not == "" and _files.get(id, "") == "":
				why_not = SoundPanel.NO_FILE
			panel.show_file(
				runner.call("is_playing_file", id), runner.call("file_position", id),
				_lengths.get(id, 0.0), why_not
			)
		"AudioPreview":
			if why_not == "" and not _linked.has(id):
				why_not = SoundPanel.NO_INPUT
			var is_on: bool = id in runner.get("listening")
			panel.show_listening(is_on, why_not)
			panel.wave.show_wave(runner.call("waveform", id))
			var note := HEADPHONES if is_on and _with_microphone.has(id) else ""
			if view.note_text() != note:
				view.show_note(note)
		"AudioRecorder":
			if why_not == "" and not _linked.has(id):
				why_not = SoundPanel.NO_INPUT
			var is_on := _recording.has(id)
			panel.show_recording(is_on, runner.call("recorded_s", id) if is_on else 0.0, why_not)
			panel.show_taken(_takes.get(id, ""), _played_take == id)
