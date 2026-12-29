class_name AppCase
extends TestCase
## Base of the suites with the whole application window, a fake tracker and a fake output.

const Peer := preload("res://tests/test_session.gd").Peer

static var _count := 0

var tracker := Peer.new()
var output := Peer.new()
var app: Main
var folder: String


func start() -> void:
	_count += 1
	folder = OS.get_cache_dir().path_join("vtube-studio-app-%d-%d" % [OS.get_process_id(), _count])
	DirAccess.make_dir_recursive_absolute(folder.path_join("data"))
	await launch()


func launch() -> void:
	app = Main.new()
	app.set_anchors_preset(Control.PRESET_FULL_RECT)
	app.data_dir = folder.path_join("data")
	app.setup(tracker.server.get_local_port(), output.server.get_local_port())
	tree.root.add_child(app)
	check(
		await until(func() -> bool: return tracker.stream != null and output.stream != null),
		"connected"
	)
	tracker.send({"type": "hello"})
	output.send({"type": "hello", "open": []})
	await frames(5)


## The process is gone without any cleanup.
func crash() -> void:
	app.free()
	tracker.stream = null
	output.stream = null


func stop() -> void:
	app.free()
	_remove(folder)


static func _remove(path: String) -> void:
	var folder := DirAccess.open(path)
	if folder == null:
		return
	# On Linux and macOS a leading dot hides a file, and a folder with it cannot be removed.
	folder.include_hidden = true
	for file in folder.get_files():
		DirAccess.remove_absolute(path.path_join(file))
	for child in folder.get_directories():
		_remove(path.path_join(child))
	DirAccess.remove_absolute(path)


func poll() -> void:
	tracker.poll()
	output.poll()


## The visible dialog, or null.
func dialog() -> AcceptDialog:
	for found: Node in app.find_children("*", "AcceptDialog", true, false):
		if found.visible and not found.is_queued_for_deletion() and not found is FileDialog:
			return found
	return null


func answer(text: String) -> void:
	var current := dialog()
	check(current != null, "a dialog with '%s'" % text)
	if current == null:
		return
	for button: Node in current.find_children("*", "Button", true, false):
		if button.text == text:
			button.pressed.emit()
			await frames(5)
			return
	check(false, "no button '%s'" % text)


## Returns the path of the project.
func create(name: String, template: String = "camera-only") -> String:
	app.start.name_field.text = name
	app.start.folder_field.text = folder
	app.start.template = template
	app.start.create_project()
	await frames(5)
	return ProjectLibrary.project_path(folder, name)


func opened() -> void:
	await until(func() -> bool: return not output.of_type("open").is_empty())
	for id in app.session.enabled_outputs():
		output.send({"type": "ack", "of": "open", "output": id, "device": "Fake"})
	await until(
		func() -> bool:
			return Array(app.session.enabled_outputs()).all(
				func(o: String) -> bool: return app.session.output(o).state == Session.OutputState.ON
			)
	)


func key(code: Key, control: bool = false) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.physical_keycode = code
		event.ctrl_pressed = control
		event.pressed = pressed
		if not control and code < 128:
			event.unicode = String.chr(code).to_lower().unicode_at(0)
		tree.root.push_input(event)
	await frames(5)
