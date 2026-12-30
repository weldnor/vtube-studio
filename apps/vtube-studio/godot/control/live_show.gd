class_name LiveShow
extends Node
## Changes the picture while the project runs: hears keys, the face and the clock, lets the events and
## the scripts work and shows what they did in the next frame.

## Events gave another project to the picture.
signal shown_changed
## The global keys began or ceased to work, see `HotkeysLink`.
signal hotkeys_changed
## `sound_error` appeared or disappeared.
signal sound_error_changed

## A text input, or a control that reads keys itself: events do not start while it has the focus.
const TAKES_KEYS := "takes_keys"
## Events work also when no frames come.
const IDLE_S := 0.1

## What is known about the face and the hands, for everybody here.
var tracking := Tracking.new()
var links := LinkHost.new(tracking)
var commands: Commands
var events: EventHost
var scripts: ScriptHost
var hotkeys := HotkeysLink.new()
## Somebody looks at all channels, see `TrackingPanel`.
var is_watched := false
## The same for the channels of the hands: their model is slow, so it does not work for nothing.
var are_hands_watched := false
## The same for the voice: the microphone does not open for nothing.
var is_voice_watched := false
var microphone := Microphone.new()
## Changes the voice for the sound nodes, see `use_voice`.
var voice := VoiceLink.new()
## Removes the noise for them, see `use_noise`.
var noise := DenoiseLink.new()
## The sound nodes. They work only while the sound goes somewhere.
var sound := AudioGraphRunner.new()
## The "sound" objects of the scenes. They play into the "Sounds" node.
var sounds: SceneSounds
## Why the sound nodes do not work, for the user.
var sound_error := ""

var _session: Session
var _ticked_at := 0.0
var _load_errors: PackedStringArray = []  # those that were told
var _sounding: Project  # the project that `sound` got, before the links
var _linked := {}  # node id -> values of its links that `sound` got
var _is_heard := false  # there is a "Sounds" node that somebody gets
var _is_held := false  # errors in the project hold the last picture


func _init(session: Session) -> void:
	_session = session
	session.live.stage.tracking = tracking
	commands = Commands.new(session.live.stage)
	events = EventHost.new(commands, tracking)
	scripts = ScriptHost.new(commands, session.live.stage, tracking)
	sounds = SceneSounds.new(commands)
	events.sounds = sounds
	scripts.sounds = sounds
	hotkeys.state_changed.connect(_on_hotkeys_state)
	sound.microphone = microphone
	sound.changer = voice
	sound.denoiser = noise
	sound.block_captured.connect(session.send_sound)
	commands.sound_out = sound.play_sound
	add_child(sound)


func _ready() -> void:
	_session.frame_due.connect(tick)
	_session.packet_received.connect(_on_packet)
	_session.project_closed.connect(clear)


func _exit_tree() -> void:
	microphone.stop()
	hotkeys.stop()
	voice.stop()
	noise.stop()


## See `HotkeysLink`.
func use_hotkeys(port: int, request: String) -> void:
	hotkeys = HotkeysLink.new(port, request)
	hotkeys.key_changed.connect(_on_global_key)
	hotkeys.state_changed.connect(_on_hotkeys_state)
	hotkeys.set_keys(events.global_keys())


## See `VoiceLink`. Call it before the editor is ready.
func use_voice(port: int, request: String) -> void:
	voice.connect_to(port, request)


## See `DenoiseLink`. Call it before the editor is ready.
func use_noise(port: int, request: String) -> void:
	noise.connect_to(port, request)


## Shows the edited project, null when errors hold the picture. Returns an error text.
func apply(project: Project) -> String:
	_is_held = project == null
	if project == null:
		return _session.apply(null)
	_rebase(project)
	var error := _session.apply(commands.effective())
	if error != "" and commands.effective() != project:
		commands.reset()  # the project itself may be good
		error = _session.apply(project)
	_is_held = error != ""
	return error


## Only the events were edited, so the outputs are not touched.
func apply_events(project: Project) -> void:
	if project != null and not _is_held:
		_rebase(project)
		_session.update(commands.effective())


func clear() -> void:
	sound.set_running(false, false)
	sound.clear()
	voice.use_nothing()
	noise.use_nothing()
	_sounding = null
	_linked = {}
	_set_sound_error("")
	microphone.stop()
	tracking.voice_error = ""
	tracking.clear()
	links.clear()
	events.clear()
	scripts.clear()
	sounds.clear()
	commands.clear()
	hotkeys.set_keys([])
	_is_held = false


## "Reset": everything as it is saved.
func reset() -> void:
	sound.stop_sounds()
	events.reset()
	scripts.reset()
	sounds.reset()


func tick() -> void:
	if commands.base == null:
		return
	var step := clampf(_now() - _ticked_at, 0.0, 1.0) if _ticked_at > 0.0 else 0.0
	_ticked_at = _now()
	_listen()
	tracking.advance(_ticked_at)
	_session.set_extra_analyses(_extra_analyses())
	sounds.advance(step)
	if _is_held:
		run_sound()  # the sound goes on, and its output may be turned off
		return
	var signals := commands.take_signals()
	links.tick(commands)
	events.tick(_ticked_at, signals)
	scripts.tick(_ticked_at, signals)
	sounds.follow()
	for error in commands.flush(_show):
		printerr("events: ", error)
		events.note("Error", error)
	run_sound()
	_tell_about_sounds()
	_tell_load_errors()


## The sound follows the project, its links and the switches of the virtual microphone and "Monitor".
## Also called before a button of a sound node works: its node may be newer than the last tick.
func run_sound() -> void:
	if commands.base == null:
		return
	var project := commands.effective()
	var output := project.find_type("AudioOutput")
	var is_monitored: bool = output != null and output.params["monitor"]
	var is_sent := output != null and _session.is_sending_sound()
	var linked := {}
	# The buttons of the nodes need the project also when nothing runs, the links do not.
	if is_sent or is_monitored or sound.is_running():
		for node: Project.GraphNodeData in project.nodes.values():
			if not node.links.is_empty():
				linked[node.id] = NodeLinks.values(node, tracking.number)
	if not is_same(project, _sounding) or linked != _linked:
		_sounding = project
		_linked = linked
		var changed := project if linked.is_empty() else project.changed(linked)
		_set_sound_error(sound.apply(changed))
		_ask_for_voice(changed)
		_ask_for_noise_removal(changed)
	sound.set_running(is_sent, is_monitored)
	_is_heard = sound.play_scenes(sounds.voices())


func _tell_about_sounds() -> void:
	var errors := sounds.take_errors()
	if sounds.take_asked():
		var error := commands.note_sound(_is_heard)
		if error != "":
			errors.append(error)
	for error in errors:
		printerr("sound: ", error)
		events.note("Error", error)


func _ask_for_voice(project: Project) -> void:
	var node := project.find_type(AudioGraphRunner.CHANGER)
	if node == null or node.muted:
		voice.use_nothing()
		return
	var path := ""
	if node.inputs.has("sample"):
		var source: Project.GraphNodeData = project.nodes.get(node.inputs["sample"][0])
		if source != null and source.type == AudioGraphRunner.FILE:
			path = ProjectSettings.globalize_path(str(source.params["file"]))
	voice.use(node.params["model"], path, node.params["strength"])


func _ask_for_noise_removal(project: Project) -> void:
	var node := project.find_type(AudioGraphRunner.DENOISER)
	if node == null or node.muted:
		noise.use_nothing()
	else:
		noise.use(node.params["amount"])


func _set_sound_error(text: String) -> void:
	if text == sound_error:
		return
	sound_error = text
	if text != "":
		printerr("sound: ", text)
		events.note("Error", text)
	sound_error_changed.emit()


func _listen() -> void:
	var is_wanted := (
		is_voice_watched or _session.live.needs("voice") or scripts.reads_voice()
		or sound.needs_voice()
	)
	var heard := microphone.poll(_ticked_at, is_wanted)
	if not heard.is_empty():
		tracking.receive_voice(heard)
	if microphone.error != tracking.voice_error:
		tracking.voice_error = microphone.error
		if microphone.error != "":
			printerr("microphone: ", microphone.error)
			events.note("Error", microphone.error)


## Characters load in the background, so nobody waits for the result.
func _tell_load_errors() -> void:
	var found := _session.live.stage.load_errors()
	for error in found:
		if error not in _load_errors:
			printerr(error)
			events.note("Error", error)
	_load_errors = found


## What nobody can see in the project itself: which channels a script reads, and an open panel.
func _extra_analyses() -> PackedStringArray:
	var result: PackedStringArray = []
	if is_watched or scripts.reads_tracking():
		result.append_array(["pose", "expression"])
	if are_hands_watched or scripts.reads_hands():
		result.append("hands")
	return result


func _show(project: Project) -> String:
	var error := _session.update(project)
	shown_changed.emit()
	return error


func _process(_delta: float) -> void:
	hotkeys.poll()
	voice.poll()
	noise.poll()
	scripts.files.poll(_now())
	if _now() - _ticked_at >= IDLE_S:
		tick()


## Before the controls and the shortcuts of the editor.
func _input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or key.echo or commands.base == null:
		return
	var name := KeyNames.from_event(key)
	if not key.pressed:
		_release(key, name)
	elif name != "" and not _is_typing():
		if not KeyNames.RESERVED.has(name.replace("Cmd", "Ctrl")):
			scripts.press_key(name)
		if _is_mine(name):
			events.press_key(name)
			get_viewport().set_input_as_handled()


func _notification(what: int) -> void:
	# The releases go to another window now. The global keys have their own.
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and events != null:
		for key: String in events.held_keys():
			if _is_mine(key):
				events.release_key(key)


## The combination ends with any of its keys.
func _release(event: InputEventKey, name: String) -> void:
	for held: String in events.held_keys():
		var parts := held.split("+")
		var last := name.get_slice("+", name.get_slice_count("+") - 1)
		var is_over := parts[-1] == last
		is_over = is_over or "Ctrl" in parts and event.keycode == KEY_CTRL
		is_over = is_over or "Alt" in parts and event.keycode == KEY_ALT
		is_over = is_over or "Shift" in parts and event.keycode == KEY_SHIFT
		is_over = is_over or "Cmd" in parts and event.keycode == KEY_META
		if is_over and _is_mine(held):
			events.release_key(held)


## Whether the window has to notice the key itself. Otherwise the event would start twice.
func _is_mine(key: String) -> bool:
	return events.uses_key(key) and not (hotkeys.is_on and key in events.global_keys())


func _on_hotkeys_state() -> void:
	if not hotkeys.is_on:
		events.release_all_keys()
	hotkeys_changed.emit()


func _on_global_key(key: String, is_pressed: bool) -> void:
	if not is_pressed:
		events.release_key(key)
	elif not (get_window().has_focus() and _is_typing()):
		events.press_key(key)


func _is_typing() -> bool:
	var focused := get_viewport().gui_get_focus_owner()
	return focused != null and (
		focused is LineEdit or focused is TextEdit or focused.is_in_group(TAKES_KEYS)
	)


func _on_packet(packet: Protocol.Packet) -> void:
	match packet.type:
		Protocol.PacketType.EXPRESSION:
			tracking.receive_expression(
				Protocol.unpack_expression(packet.payload),
				Protocol.unpack_expression_found(packet.payload)
			)
		Protocol.PacketType.HANDS:
			tracking.receive_hands(Protocol.unpack_hands(packet.payload))
		Protocol.PacketType.POSE:
			tracking.receive_pose(
				Protocol.unpack_pose_matrix(packet.payload), Protocol.unpack_pose_found(packet.payload)
			)
		Protocol.PacketType.VIDEO:
			_read_view(packet)


## How much the camera sees after the frame is cut to the proportions of the project.
func _read_view(packet: Protocol.Packet) -> void:
	var camera := commands.base.find_type("CameraSource") if commands.base != null else null
	if camera == null:
		return
	var frame := Vector2(packet.width, packet.height)
	var crop := GraphRunner.cover_crop(frame, Vector2(commands.base.size))
	tracking.fov = rad_to_deg(2.0 * atan(tan(deg_to_rad(camera.params["fov"]) / 2.0) * crop.y))


func _rebase(project: Project) -> void:
	if commands.base != null and commands.base.path != project.path:
		clear()
	commands.rebase(project)
	events.set_events(project.events)
	scripts.set_project(project)
	sounds.set_project(project)
	hotkeys.set_keys(events.global_keys())


static func _now() -> float:
	return Time.get_ticks_usec() / 1e6
