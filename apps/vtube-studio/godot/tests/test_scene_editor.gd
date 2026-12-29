extends TestCase
## The scene editor with real mouse and keyboard events.

const TREE := "builtin:models/christmas_tree.glb"

const Files := preload("res://tests/test_project_files.gd")

var model := ProjectModel.new()
var editor: SceneEditor
var screen := SubViewport.new()
## The project is in its folder "p".
var base := OS.get_cache_dir().path_join("vtube-scene-editor-%d" % OS.get_process_id())


## "main" has a tree with a gift, a lamp, a second camera and a text; "other" is not shown.
func open() -> void:
	var main := SceneRegistry.new_scene("main", "Main")
	main["objects"].append_array(
		[
			{"id": "hat", "type": "model", "model": "builtin:hats/santa_hat.glb", "parent": "head"},
			{"id": "tree", "type": "model", "model": TREE, "position": [60, -40, 0], "scale": 0.4},
			{
				"id": "gift", "type": "model", "model": TREE, "parent": "tree", "scale": 0.2,
				"position": [50, 0, 0],
			},
			{"id": "lamp", "type": "light", "position": [-60, 40, 0]},
			{"id": "side", "type": "camera", "name": "Side", "position": [80, 0, 80]},
			{"id": "snow", "type": "particles", "position": [0, 0, -45]},
			{"id": "title", "type": "text", "text": "Hello", "size": 20, "position": [-20, 10]},
		]
	)
	var data := {
		"format_version": 5,
		"output": {"width": 640, "height": 360, "fps": 30},
		"nodes":
		[
			{"id": "cam", "type": "CameraSource"},
			{"id": "mask", "type": "PersonMask"},
			{"id": "show", "type": "SceneRender", "params": {"scene": "main"}},
		],
		"links":
		[
			{"from": ["cam", "video"], "to": ["mask", "video"]},
			{"from": ["cam", "video"], "to": ["show", "video"]},
			{"from": ["mask", "mask"], "to": ["show", "mask"]},
		],
		"scenes": [main, SceneRegistry.new_scene("other", "Other")],
	}
	AppCase._remove(base)
	DirAccess.make_dir_recursive_absolute(base.path_join("p"))
	check_eq(model.load_text(JSON.stringify(data), at("a.vtube")), PackedStringArray(), "open")
	check_eq(model.errors, PackedStringArray(), "errors")
	tree.root.unfocusable = true
	screen.size = Vector2i(1280, 720)
	screen.gui_embed_subwindows = true
	screen.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	tree.root.add_child(screen)
	editor = SceneEditor.new(model)
	var row := HBoxContainer.new()
	row.theme = AppTheme.get_theme()
	row.size = Vector2(screen.size)
	screen.add_child(row)
	editor.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(editor)
	editor.inspector.custom_minimum_size.x = 360
	row.add_child(editor.inspector)
	await frames(8)


func close() -> void:
	screen.free()
	model.free()
	AppCase._remove(base)


func at(path: String) -> String:
	return base.path_join("p").path_join(path)


func picture(path: String) -> String:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	Image.create_empty(8, 4, false, Image.FORMAT_RGB8).save_png(path)
	return path


## A copy of the built-in tree, or of a character.
func copy_of(source: String, path: String) -> String:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	DirAccess.copy_absolute(ProjectSettings.globalize_path(source), path)
	return path


func is_ready() -> bool:
	return not model.files.is_busy()


func key(code: Key, shift := false, control := false, unicode := 0) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.physical_keycode = code
		event.shift_pressed = shift
		event.ctrl_pressed = control
		event.pressed = pressed
		if unicode > 0 or code < 128 and not control:
			event.unicode = unicode if unicode > 0 else String.chr(code).to_lower().unicode_at(0)
		screen.push_input(event)
	await frames()


func button(at: Vector2, index: MouseButton, pressed: bool, control := false) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = index
	event.button_mask = (1 << (index - 1)) as MouseButtonMask if pressed else 0 as MouseButtonMask
	event.position = at
	event.global_position = at
	event.pressed = pressed
	event.ctrl_pressed = control
	screen.push_input(event)
	await frames()


func move(from: Vector2, to: Vector2, index := MOUSE_BUTTON_LEFT, control := false) -> void:
	for i in range(1, 9):
		var event := InputEventMouseMotion.new()
		event.button_mask = (1 << (index - 1)) as MouseButtonMask
		event.position = from.lerp(to, i / 8.0)
		event.global_position = event.position
		event.relative = (to - from) / 8.0
		event.ctrl_pressed = control
		screen.push_input(event)
		await tree.process_frame


func drag(from: Vector2, to: Vector2, control := false) -> void:
	await button(from, MOUSE_BUTTON_LEFT, true, control)
	await move(from, to, MOUSE_BUTTON_LEFT, control)
	await button(to, MOUSE_BUTTON_LEFT, false, control)


func click(at: Vector2) -> void:
	await button(at, MOUSE_BUTTON_LEFT, true)
	await button(at, MOUSE_BUTTON_LEFT, false)


func value(id: String, field: String) -> Variant:
	return model.scenes.object_value("main", id, field)


## A place of the tree panel, `part` is 0..1 from the top of the row. Not in the indent on the left,
## where the tree offers only the places between the rows.
func row_at(id: String, part := 0.5) -> Vector2:
	var area := editor.panel.tree.get_item_area_rect(editor.panel.items[id], 0)
	return editor.panel.tree.global_position + area.position + Vector2(100, area.size.y * part)


## A place in the 3D view for a point of the scene in metres.
func seen(at: Vector3) -> Vector2:
	return editor.view_3d.global_position + editor.view_3d.camera.unproject_position(at)


func handle(index: int) -> Vector2:
	return editor.view_3d.global_position + editor.view_3d.gizmo.grab_point(index)


## The look straight along -Z from two metres, slightly from the side for depth.
func look(yaw := 0.0, pitch := 0.0) -> void:
	editor.view_3d._yaw = deg_to_rad(yaw)
	editor.view_3d._pitch = deg_to_rad(pitch)
	editor.view_3d._target = Vector3.ZERO
	editor.view_3d._distance = 2.0
	editor._next_frame_ms = 0
	await frames()


func test_tree_with_mouse_and_keys() -> void:
	await open()
	var panel := editor.panel
	check_eq(panel.items.size(), 10, "objects")
	check_eq(panel.items["gift"].get_parent(), panel.items["tree"], "nested")
	check_eq(panel.items["camera"].get_text(1), "Shown", "the active camera")
	await click(row_at("tree"))
	check_eq(editor.edit.selected, "tree", "a click selects")
	check(editor.inspector.fields.has("model"), "the inspector shows it")

	var before := model.to_text()
	await key(KEY_D, true)
	check_eq(editor.edit.selected, "tree_2", "Shift+D")
	check(panel.items.has("gift_2"), "with the branch")
	await key(KEY_X)
	check(not panel.items.has("tree_2") and not panel.items.has("gift_2"), "X")
	check_eq(editor.edit.selected, "", "nothing is selected")
	await key(KEY_Z, false, true)
	await key(KEY_Z, false, true)
	check_eq(model.to_text(), before, "Ctrl+Z")

	# Deleting a branch and bringing it back.
	await click(row_at("tree"))
	await key(KEY_DELETE)
	check(not panel.items.has("gift"), "Delete")
	await key(KEY_Z, false, true)
	check_eq(model.to_text(), before, "both are back")

	# Renaming; letters must not work as shortcuts.
	await click(row_at("tree"))
	await key(KEY_F2)
	for letter: Key in [KEY_X, KEY_E, KEY_R]:
		await key(letter)
	await key(KEY_ENTER)
	await frames()
	check_eq(value("tree", "name"), "xer", "F2")
	check_eq(panel.items["tree"].get_text(0), "xer", "in the tree")
	check_eq(editor.view_3d.gizmo.tool, Gizmo.Tool.MOVE, "the tool is the same")
	model.undo()

	# The eye.
	var area := panel.tree.get_item_area_rect(panel.items["tree"], 2, 0)
	await click(panel.tree.global_position + area.get_center())
	check_eq(value("tree", "visible"), false, "hidden")
	check_eq(value("gift", "visible"), true, "the child has its own switch")
	model.undo()
	check_eq(model.to_text(), before, "undone")
	close()


func test_dragging_in_the_tree() -> void:
	await open()
	var global := func() -> Transform3D:
		return (editor.runtime.objects["gift"].pivot as Node3D).global_transform
	var before: Transform3D = global.call()
	await drag(row_at("gift"), row_at("lamp"))
	check_eq(value("gift", "parent"), "lamp", "into the lamp")
	check((global.call() as Transform3D).is_equal_approx(before), "it stays in place")
	await drag(row_at("gift"), row_at("hat"))
	check_eq(value("gift", "parent"), "hat", "to the head, which is placed by the tracker")
	var after: Transform3D = global.call()
	check(after.origin.distance_to(before.origin) < 0.001, "in place: %s, %s" % [before, after])
	model.undo()
	model.undo()
	check_eq(value("gift", "parent"), "tree", "undone")
	var text := model.to_text()
	await drag(row_at("tree"), row_at("gift"))
	check_eq(model.to_text(), text, "not into its own child")
	await drag(row_at("title"), row_at("tree"))
	check_eq(model.to_text(), text, "a text is not a 3D object")
	await drag(row_at("lamp"), row_at("tree", 0.05))
	var ids := model.scenes.objects("main").map(func(o: Dictionary) -> String: return o["id"])
	check(ids.find("lamp") < ids.find("tree"), "another order: %s" % [ids])
	check_eq(value("lamp", "parent"), "", "the same parent")
	await drag(row_at("lamp"), row_at("tree", 0.95))
	check_eq(value("lamp", "parent"), "tree", "under an open branch is inside of it")
	check_eq(editor.panel.items["lamp"].get_next(), editor.panel.items["gift"], "the first one")
	close()


func test_adding_objects() -> void:
	await open()
	var popup := editor.panel.add_button.get_popup()
	for case: Array in [
		["Christmas Tree", "christmas_tree", "model"], ["Santa Hat", "santa_hat", "model"],
		["Light", "light", "light"], ["Camera", "camera_2", "camera"], ["Webcam", "webcam", "webcam"],
		["Head", "head_2", "head"], ["Particles", "particles", "particles"], ["Text", "text", "text"],
		["Timer", "timer", "timer"],
	]:
		editor.panel.add_button.about_to_popup.emit()
		var found := -1
		for i in popup.item_count:
			if popup.get_item_text(i) == case[0]:
				found = i
		check(found >= 0, "%s is in the menu" % case[0])
		popup.index_pressed.emit(found)
		check_eq(editor.edit.selected, case[1], "selected")
		check_eq(editor.edit.type(), case[2], "type")
		check(model.project != null, "%s: %s" % [case[0], model.errors])
		await frames()
	check_eq(value("santa_hat", "parent"), "head", "a hat goes to the head")
	check_eq(value("head_2", "parent"), "webcam", "a head to the selected webcam")
	check_eq(value("camera_2", "position"), value("camera", "position"), "the same view")
	editor.edit.add("image", picture(base.path_join("logo.png")))
	check(await until(is_ready), "copied")
	check_eq(value("logo", "image"), "assets/logo.png", "a relative path")
	check_eq(editor.edit.type(), "image", "an image")
	await frames()
	check(editor.runtime.objects.has(editor.edit.selected), "it is in the view")
	close()


## Opens the list of a field with the mouse and clicks the item.
func choose_item(list: OptionButton, text: String) -> void:
	await click(list.get_global_rect().get_center())
	await click_item(list.get_popup(), text)


func click_item(popup: PopupMenu, text: String) -> void:
	await frames()
	check(popup.visible, "the list with '%s' is open" % text)
	var found := range(popup.item_count).filter(
		func(i: int) -> bool: return popup.get_item_text(i) == text
	)
	check_eq(found.size(), 1, "'%s' is in the list" % text)
	if found.is_empty():
		return
	# The menu has no way to ask where an item is, the keys go to it one by one.
	popup.set_focused_item(found[0])
	await key(KEY_ENTER)
	await frames()


func test_an_avatar_with_the_mouse() -> void:
	await open()
	var inspector := editor.inspector
	# All fields must be on the screen.
	screen.size.y = 1500
	(editor.get_parent() as Control).size.y = 1500
	await frames()
	editor.panel.add_button.show_popup()
	AvatarLoader.is_held = true  # it must not come before the check
	await click_item(editor.panel.add_button.get_popup(), "Godette")
	check_eq([editor.edit.selected, editor.edit.type()], ["godette", "avatar"], "added")
	check(value("godette", "position")[1] < -50.0, "the face is in front of the camera")
	var height := AvatarLoader.head_height("res://assets/avatars/godette.vrm") * 100.0
	check(absf(value("godette", "position")[1] + height) < 0.1, "exactly: %s" % height)
	check_eq(model.errors, PackedStringArray(), "errors")
	check("Loading" in inspector.avatar_note.text, "it is loading: %s" % inspector.avatar_note.text)
	AvatarLoader.is_held = false
	check(
		await until(func() -> bool: return "triangles" in inspector.avatar_note.text, 20000), "loaded"
	)
	check(SceneInspector.VIDEO_NOTE in inspector.avatar_warning.text, "the video shows the user")
	check(SceneInspector.NO_CAMERA_NOTE not in inspector.avatar_warning.text, "there is a camera")

	# Fields.
	var before := model.to_text()
	await choose_item(inspector.fields["expression"].find_children("*", "OptionButton", true, false)[0], "Happy")
	check_eq(value("godette", "expression"), "happy", "the emotion")
	model.undo()
	check_eq(model.to_text(), before, "one step")
	var physics: Control = inspector.fields["physics"].find_children("*", "BaseButton", true, false)[0]
	await click(physics.get_global_rect().get_center())
	check_eq(value("godette", "physics"), false, "the hair")

	# Another file, by the path that the dialog gives.
	inspector.fields["avatar"].value_edited.emit(copy_of("res://tests/avatars/simple.vrm", base.path_join("simple.vrm")))
	check(
		await until(func() -> bool: return "separate eyes" in inspector.avatar_note.text, 20000),
		"parts of the face: %s" % inspector.avatar_note.text
	)
	for part: String in ["separate eyes", "smile", "eyebrows"]:
		check(part in inspector.avatar_note.text, "misses " + part)
	model.undo()

	# A head goes into the character and has nothing to hide after.
	await click(row_at("godette"))
	editor.panel.add_button.show_popup()
	await click_item(editor.panel.add_button.get_popup(), "Head")
	check_eq(value(editor.edit.selected, "parent"), "godette", "the head of the character")
	check(not inspector.fields.has("hide_after"), "it is always seen")

	model.scenes.set_value("main", "background", "#203040")
	model.remove_nodes(["cam"])
	await click(row_at("godette"))
	check_eq(inspector.avatar_warning.text, SceneInspector.NO_CAMERA_NOTE, "only the camera is missing")
	close()


func test_a_timer_has_no_picture() -> void:
	await open()
	var edit := editor.edit
	edit.select("title")
	check(editor.view_2d.visible, "a text is in 2D")
	edit.add("timer")
	await frames()
	check(editor.view_2d.visible, "the view stays")
	check(not editor.runtime.objects.has("timer"), "nothing in the view")
	var item: TreeItem = editor.panel.items["timer"]
	check_eq(item.get_button_by_id(2, SceneTreePanel.EYE_BUTTON), -1, "no eye")
	check(item.get_custom_color(0) != AppTheme.TEXT_OFF, "it does not look hidden")
	editor.inspector.fields["wait_time"].value_edited.emit(2.5)
	check_eq(value("timer", "wait_time"), 2.5, "the inspector changes it")
	edit.move("timer", "tree", "")
	check_eq(value("timer", "parent"), "tree", "inside of a model")
	check(not model.scenes.object("main", "timer").has("position"), "it got no place")
	edit.move("timer", "title", "")
	check_eq(value("timer", "parent"), "title", "inside of a text")
	edit.move("lamp", "timer", "")
	check_eq(value("lamp", "parent"), "", "nothing goes into a timer")
	check(model.project != null, "%s" % [model.errors])
	editor.show_mode(false)
	edit.select("timer")
	for code: Key in [KEY_F, KEY_G, KEY_X]:
		await key(code)
	check(model.scenes.object("main", "timer").is_empty(), "deleted with a key")
	close()


func test_scene_list() -> void:
	await open()
	var panel := editor.panel
	var before := model.to_text()
	panel.new_scene.pressed.emit()
	check_eq(editor.edit.scene, "scene", "a new scene is open")
	check_eq(panel.scenes.item_count, 3, "in the list")
	check_eq(editor.inspector.fields.keys(), ["name", "background", "ambient", "camera_time"], "its fields")
	editor.inspector.fields["name"].value_edited.emit("Close")
	check_eq(panel.scenes.text, "Close", "renamed")
	check(not editor.inspector.remove_scene.disabled, "it is not on the air")
	editor.inspector.duplicate_scene.pressed.emit()
	check_eq(editor.edit.scene, "scene_2", "a copy")
	editor.inspector.remove_scene.pressed.emit()
	check_eq(Array(model.scenes.ids()), ["main", "other", "scene"], "deleted")
	check_eq(editor.edit.scene, "main", "another one is open")
	check(editor.inspector.remove_scene.disabled, "the pipeline shows this one")
	while model.can_undo():
		model.undo()
	check_eq(model.to_text(), before, "undone")
	panel.scenes.item_selected.emit(1)
	check_eq(editor.edit.scene, "other", "chosen in the list")
	check_eq(editor.runtime.data["id"], "other", "in the view")
	close()


func test_inspector_of_every_type() -> void:
	await open()
	var objects := {
		"model": "tree", "light": "lamp", "camera": "side", "webcam": "you", "head": "head", "text": "title",
		"particles": "snow", "timer": model.scenes.add_object("main", "timer"),
		"sound": model.scenes.add_object("main", "sound"),
	}
	var file := OS.get_cache_dir().path_join("vtube-inspector-%d.png" % OS.get_process_id())
	Image.create_empty(8, 4, false, Image.FORMAT_RGB8).save_png(file)
	objects["image"] = model.scenes.add_object("main", "image", {"image": file})
	objects["avatar"] = model.scenes.add_object("main", "avatar")
	objects["hand"] = model.scenes.add_object("main", "hand", {"parent": "you"})
	for type: String in SceneRegistry.TYPES:
		editor.edit.select(objects[type])
		await frames()
		var expected := SceneRegistry.fields(type).keys()
		expected.erase("parent")
		expected.erase("script")  # it has a control of its own
		expected.erase("links")  # they are next to the fields
		check(editor.inspector.script_field.is_visible_in_tree(), "%s has a script" % type)
		check_eq(editor.inspector.fields.keys(), expected, type)
		for field: String in editor.inspector.fields:
			var control: ParamControl = editor.inspector.fields[field]
			check(control.get_child(-1) is not Label, "%s.%s has a control" % [type, field])
		check_eq(editor.inspector.show_camera.is_visible_in_tree(), type == "camera", "camera buttons")
	DirAccess.remove_absolute(file)
	close()


func test_a_sound_object() -> void:
	await open()
	editor.edit.add("sound")
	await frames()
	check_eq(model.errors, PackedStringArray(), "without a file it is silent, not wrong")
	check(not editor.runtime.objects.has("sound"), "nothing in the view")
	check("Sounds" in editor.inspector.avatar_warning.text, "nobody hears it")
	model.add_node("AudioSounds", Vector2.ZERO)
	editor.inspector.refresh()
	check(not editor.inspector.avatar_warning.visible, "now somebody may")
	var path := Files.tone(OS.get_cache_dir().path_join("vtube-object-%d.wav" % OS.get_process_id()))
	model.scenes.set_object_value("main", "sound", "file", path)
	check_eq(model.errors, PackedStringArray(), "a file")
	DirAccess.remove_absolute(path)
	model.scenes.set_object_value("main", "sound", "volume", -3)
	check("was not found" in "".join(model.errors), "a missing file: %s" % model.errors)
	close()


func test_inspector_changes_the_project() -> void:
	await open()
	var inspector := editor.inspector
	await click(row_at("tree"))
	var spin: SpinBox = inspector.fields["rotation"].get_child(2)
	var field := spin.get_line_edit()
	await click(field.get_global_rect().get_center())
	field.select_all()
	for letter: Key in [KEY_4, KEY_5]:
		await key(letter)
	await key(KEY_ENTER)
	check_eq(value("tree", "rotation"), [0.0, 45.0, 0.0], "exactly 45 around Y")
	var angle := (editor.runtime.objects["tree"].pivot as Node3D).rotation_degrees
	check(angle.is_equal_approx(Vector3(0, 45, 0)), "in the view: %s" % angle)
	check_eq(value("tree", "scale"), 0.4, "nothing else")

	# A slider of the camera is one step.
	editor.edit.select("side")
	await frames()
	model.scenes.set_object_value("main", "side", "fov", 60)
	var before := model.to_text()
	editor.edit.edit_started.connect(
		func() -> void:
			if not model.is_gesture():
				model.begin_gesture()  # `GraphView.follow_drag` does it in the window
	)
	var slider: NumberField = inspector.fields["fov"].get_child(0)
	var area := slider.get_global_rect()
	await drag(area.position + Vector2(area.size.x * 0.4, 12), area.position + Vector2(area.size.x * 0.6, 12))
	model.end_gesture()
	check(value("side", "fov") > 80, "moved: %s" % value("side", "fov"))
	model.undo()
	check_eq(model.to_text(), before, "one step")
	check_eq(slider.value, 60.0, "the slider is back")

	inspector.show_camera.pressed.emit()
	model.end_gesture()
	check_eq(model.scenes.value("main", "camera"), "side", "Show this camera")
	check(inspector.show_camera.disabled, "Shown now")
	model.scenes.set_object_value("main", "side", "rotation", [10, 20, 30])
	inspector.fit_camera.pressed.emit()
	model.end_gesture()
	var distance := SceneRegistry.fit_distance(75, 60)
	var place := SceneMath.to_vector(value("side", "position"))
	check(place.distance_to(Vector3(0, 0, distance)) < 0.01, "Fit to webcam: %s" % place)
	check_eq(value("side", "rotation"), [0.0, 0.0, 0.0], "it looks straight")

	# Choosing a color is one step, however long the user moves around in the picker.
	editor.edit.select("")
	var background: ParamControl = inspector.fields["background"]
	before = model.to_text()
	background.picking_started.emit()
	for color: String in ["#101010", "#202020", "#303030"]:
		background.value_edited.emit(color)
	background.picking_ended.emit()
	check_eq(model.scenes.value("main", "background"), "#303030", "color")
	model.undo()
	check_eq(model.to_text(), before, "one step")
	close()


func test_text_typed_before_another_selection_is_kept() -> void:
	await open()
	editor.edit.select("title")
	await frames()
	var field: LineEdit = editor.inspector.fields["text"].get_child(1)
	field.grab_focus()
	field.edit()
	field.text = "Typed"
	await click(row_at("tree"))
	check_eq(value("title", "text"), "Typed", "in its own object")
	check_eq(value("tree", "name"), "", "and not in the other one")
	close()


func test_copy_is_separate_from_the_air() -> void:
	await open()
	var stage := SceneStage.new()
	tree.root.add_child(stage)
	check_eq(stage.open(model.checked_scenes["main"]), "", "on the air")
	var air: SceneRuntime = stage.runtimes["main"]
	check(air.world != editor.runtime.world and air.canvas != editor.runtime.canvas, "other worlds")
	var meshes := func(runtime: SceneRuntime) -> int:
		return runtime.find_children("*", "MeshInstance3D", true, false).size()
	check_eq(meshes.call(editor.runtime), meshes.call(air) + 1, "only the copy has the grid")
	var cameras := air.find_children("*", "Camera3D", true, false)
	check_eq(cameras.size(), 0, "no camera of the editor")

	var copy := editor.runtime
	var world: WeakRef = weakref(copy.world)
	editor.visible = false
	copy = null
	await frames()
	check(editor.runtime == null, "the copy is gone with the tab")
	check(world.get_ref() == null, "with its world")
	editor.visible = true
	await frames()
	check(editor.runtime != null and editor.runtime.objects.has("tree"), "and back")
	stage.free()
	close()


func packet(type: int, frame_id: int, size: Vector2i, payload: PackedByteArray) -> Protocol.Packet:
	var result := Protocol.Packet.new()
	result.type = type
	result.frame_id = frame_id
	result.width = size.x
	result.height = size.y
	result.payload = payload
	return result


func video(frame_id: int, color: Color) -> Protocol.Packet:
	var image := Image.create_empty(64, 36, false, Image.FORMAT_RGB8)
	image.fill(color)
	return packet(Protocol.PacketType.VIDEO, frame_id, image.get_size(), image.get_data())


func mask(frame_id: int) -> Protocol.Packet:
	var image := Image.create_empty(32, 18, false, Image.FORMAT_R8)
	image.fill_rect(Rect2i(8, 0, 16, 18), Color.WHITE)
	return packet(Protocol.PacketType.MASK, frame_id, image.get_size(), image.get_data())


func pose(frame_id: int, found: bool, x := 0.0) -> Protocol.Packet:
	var data := PackedFloat32Array([1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, x, 0, -60, 1]).to_byte_array()
	data.append(int(found))
	return packet(Protocol.PacketType.POSE, frame_id, Vector2i.ZERO, data)


func test_still_frame() -> void:
	await open()
	var still := editor.still
	editor.show_live(false)
	check(still.is_figure, "a figure without a camera")
	await tree.create_timer(0.4).timeout  # it fades in
	check(editor.runtime.objects["hat"].drawn_opacity > 0.9, "the hat is on it")
	check(still.has_person(Vector2(0.5, 0.45)) and not still.has_person(Vector2(0.05, 0.1)), "its mask")
	editor.receive(video(1, Color.RED))
	editor.receive(mask(1))
	editor.receive(pose(1, false))
	check(still.is_figure, "waits for a face")
	for id: int in [2, 3, 4]:
		editor.receive(video(id, Color.BLUE if id == 3 else Color.RED))
	editor.receive(mask(3))
	editor.receive(pose(3, true, 5))
	check(not still.is_figure, "taken")
	check_eq(still.video.get_image().get_pixel(5, 5), Color.BLUE, "the frame of the pose")
	var place: Transform3D = editor.runtime.tracked_places()["head"]
	await frames()
	var at: Transform3D = editor.runtime.tracked_places()["head"]
	check(at.origin.x > 1.0, "the head of the frame: %s" % at)

	# The head goes on moving on the air, but not here.
	editor.receive(video(9, Color.GREEN))
	editor.receive(mask(9))
	editor.receive(pose(9, true, -20))
	await frames(6)
	check_eq(editor.runtime.tracked_places()["head"], at, "it does not move")
	check_eq(still.video.get_image().get_pixel(5, 5), Color.BLUE, "the same frame")
	editor.refresh_button.pressed.emit()
	for next: Protocol.Packet in [video(12, Color.GREEN), mask(12), pose(12, true, -5)]:
		editor.receive(next)
	check_eq(still.video.get_image().get_pixel(5, 5), Color.GREEN, "Refresh frame")
	await frames(6)
	check(editor.runtime.tracked_places()["head"].origin.x < 0.0, "another place of the head")
	check(place != null, "")

	# Nobody finds a face: the frame is taken anyway.
	editor.refresh_button.pressed.emit()
	still._wanted_since -= StillFrame.PATIENCE_MS + 1
	editor.receive(video(20, Color.WHITE))
	check(not still.is_waiting(), "does not wait forever")
	check(editor.runtime.objects["hat"].drawn_opacity > 0.9, "the hat is still visible")
	close()


func test_selecting_in_the_view() -> void:
	await open()
	await look()
	await click(seen(Vector3(0.6, -0.2, 0)))
	check_eq(editor.edit.selected, "tree", "the tree")
	await click(seen(Vector3(-0.6, 0.4, 0)))
	check_eq(editor.edit.selected, "lamp", "the marker of the lamp")
	await click(seen(Vector3(0, -0.25, 0)))
	check_eq(editor.edit.selected, "you", "the person")
	# The corner of the webcam has no person.
	await click(seen(Vector3(-0.55, 0.3, 0)))
	check_eq(editor.edit.selected, "", "nothing is there")
	model.scenes.set_object_value("main", "tree", "visible", false)
	await frames(30)
	await click(seen(Vector3(0.6, -0.2, 0)))
	check(editor.edit.selected != "tree", "a hidden object is not there")
	close()


func test_moving_the_view() -> void:
	await open()
	var before := model.to_text()
	await look()
	var view := editor.view_3d
	var center := view.get_global_rect().get_center()
	var eye := view.camera.global_position
	await button(center, MOUSE_BUTTON_MIDDLE, true)
	await move(center, center + Vector2(80, 0), MOUSE_BUTTON_MIDDLE)
	await button(center, MOUSE_BUTTON_MIDDLE, false)
	await frames(6)
	check(view.camera.global_position.distance_to(eye) > 0.3, "orbit")
	check(absf(view.camera.global_position.length() - 2.0) < 0.01, "around the middle")

	await look()
	eye = view.camera.global_position
	await button(center, MOUSE_BUTTON_RIGHT, true)
	await move(center, center + Vector2(40, 0), MOUSE_BUTTON_RIGHT)
	await frames(6)
	check(view.camera.global_position.distance_to(eye) < 0.01, "looking around, the eye stays")
	var event := InputEventKey.new()
	event.keycode = KEY_W
	event.pressed = true
	screen.push_input(event)
	await frames(20)
	var flown := view.camera.global_position.distance_to(eye)
	check(flown > 0.02, "W flies: %s" % flown)
	check_eq(view.gizmo.tool, Gizmo.Tool.MOVE, "and is not a shortcut then")
	await button(center, MOUSE_BUTTON_RIGHT, false)
	editor.edit.select("lamp")
	view.grab_focus()
	await key(KEY_F)
	await frames(6)
	var at := view.camera.unproject_position(Vector3(-0.6, 0.4, 0))
	check(at.distance_to(view.size / 2.0) < 2.0, "F shows the selected object: %s" % at)
	check_eq(model.to_text(), before, "the project is the same")
	close()


func test_moving_an_object() -> void:
	await open()
	await look(20, -15)
	editor.edit.select("tree")
	await frames(6)
	var before := model.to_text()
	for axis in 3:
		var from := handle(axis)
		var origin := handle(Gizmo.CENTER)
		await drag(from, from + (from - origin).normalized() * 40)
		var position: Array = value("tree", "position")
		var start := [60.0, -40.0, 0.0]
		for i in 3:
			if i == axis:
				check(position[i] > start[i] + 3.0, "axis %d: %s" % [axis, position])
			else:
				check_eq(position[i], start[i], "only axis %d" % axis)
		var shown: SpinBox = editor.inspector.fields["position"].get_child(1 + axis)
		check(absf(shown.value - position[axis]) < 0.051, "the inspector shows it")
		model.undo()
		check_eq(model.to_text(), before, "one step")
		await frames(6)

	# In round steps.
	var from := handle(0)
	await drag(from, from + Vector2(47, 0), true)
	var x: float = value("tree", "position")[0]
	check(x > 60 and is_zero_approx(fposmod(x, 5.0)), "Ctrl: %s" % x)
	model.undo()

	# The axes are those of the parent: the gift moves along the turned tree.
	model.scenes.set_object_value("main", "tree", "rotation", [0, 90, 0])
	editor.edit.select("gift")
	await frames(6)
	from = handle(0)
	var origin := handle(Gizmo.CENTER)
	await drag(from, from + (from - origin).normalized() * 40)
	var gift: Array = value("gift", "position")
	check(gift[0] > 55 and gift[1] == 0.0 and gift[2] == 0.0, "one number: %s" % [gift])
	close()


## The object follows the cursor, whatever the size of its parent is.
func test_object_stays_under_the_cursor() -> void:
	await open()
	await look()
	for id: String in ["tree", "gift", "hat"]:
		editor.edit.select(id)
		await frames(6)
		var from := handle(Gizmo.CENTER)
		await drag(from, from + Vector2(-50, -30))
		await frames(6)
		var now := handle(Gizmo.CENTER)
		check(now.distance_to(from + Vector2(-50, -30)) < 2.0, "%s: %s" % [id, now - from])
		model.undo()
		await frames(6)
	close()


func test_rotating_and_scaling() -> void:
	await open()
	await look(45, -35)
	editor.edit.select("tree")
	editor.view_3d.grab_focus()
	await key(KEY_E)
	check_eq(editor.view_3d.gizmo.tool, Gizmo.Tool.ROTATE, "E")
	await frames(6)
	var before := model.to_text()
	for axis in 3:
		var from := handle(axis)
		var center := editor.view_3d.global_position + editor.view_3d.camera.unproject_position(Vector3(0.6, -0.4, 0))
		await drag(from, center + (from - center).rotated(0.5))
		var rotation: Array = value("tree", "rotation")
		for i in 3:
			check((absf(rotation[i]) > 5.0) == (i == axis), "axis %d: %s" % [axis, rotation])
		model.undo()
		check_eq(model.to_text(), before, "one step")
		await frames(6)
		await drag(from, center + (from - center).rotated(0.9), true)
		var angle: float = value("tree", "rotation")[axis]
		check(angle != 0.0 and is_zero_approx(fposmod(absf(angle), 15.0)), "Ctrl: %s" % angle)
		model.undo()
		await frames(6)

	# From the side a circle is a line: its near side follows the cursor.
	await look()
	await frames(6)
	var middle := handle(1)
	await drag(middle, middle + Vector2(45, 0))
	check(value("tree", "rotation")[1] > 10.0, "to the right: %s" % [value("tree", "rotation")])
	model.undo()
	await look(45, -35)

	await key(KEY_R)
	check_eq(editor.view_3d.gizmo.tool, Gizmo.Tool.SCALE, "R")
	await frames(6)
	var from := handle(1)
	var origin := handle(Gizmo.CENTER)
	await drag(from, origin + (from - origin) * 2.0)
	check(absf(value("tree", "scale") - 0.8) < 0.02, "twice as large: %s" % value("tree", "scale"))
	check_eq(value("tree", "position"), [60.0, -40.0, 0.0], "in place")
	model.undo()
	await frames(6)
	await drag(from, origin + (from - origin) * 2.1, true)
	var scale: float = value("tree", "scale")
	check(absf(scale * 10 - roundf(scale * 10)) < 0.001, "Ctrl: %s" % scale)
	model.undo()
	await key(KEY_W)
	check_eq(editor.view_3d.gizmo.tool, Gizmo.Tool.MOVE, "W")

	editor.edit.select("head")
	await frames(6)
	check(not editor.view_3d._has_gizmo(), "the tracker places the head")
	close()


func test_keys_do_nothing_in_fields() -> void:
	await open()
	editor.edit.select("tree")
	await frames()
	var before := model.to_text()
	var field: LineEdit = editor.inspector.fields["name"].get_child(1)
	for is_editing: bool in [true, false]:
		field.grab_focus()
		if is_editing:
			field.edit()
		else:
			field.unedit()
		for code: Key in [KEY_E, KEY_R, KEY_X, KEY_DELETE]:
			await key(code)
		await key(KEY_D, true)
		check_eq(editor.view_3d.gizmo.tool, Gizmo.Tool.MOVE, "the tool, editing=%s" % is_editing)
		check(editor.edit.selected == "tree" and model.scenes.objects("main").size() == 10, "objects")
	field.text = ""
	editor.view_3d.grab_focus()
	await frames()
	check_eq(model.to_text(), before, "the project")
	close()


func test_drag_ends_without_a_release() -> void:
	await open()
	await look()
	editor.edit.select("tree")
	await frames(6)
	var before := model.to_text()
	var from := handle(0)
	await button(from, MOUSE_BUTTON_LEFT, true)
	await move(from, from + Vector2(40, 0))
	editor.view_3d.notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_OUT)
	var moved := model.to_text()
	check(moved != before and not model.is_gesture(), "the drag is over")
	await move(from, from + Vector2(90, 0))
	check_eq(model.to_text(), moved, "it does not go on")
	model.undo()
	await frames(6)
	await button(from, MOUSE_BUTTON_LEFT, true)
	await move(from, from + Vector2(40, 0))
	await key(KEY_ESCAPE)
	check_eq(model.to_text(), before, "Escape cancels")
	check(not model.can_undo(), "without a step")
	close()


func test_2d_view() -> void:
	await open()
	editor.mode_buttons[true].pressed.emit()
	await frames(6)
	check(editor.view_2d.visible and not editor.view_3d.visible, "2D")
	var view := editor.view_2d
	var area := view.frame_rect()
	check(absf(area.size.aspect() - 16.0 / 9.0) < 0.01, "the proportions of the output")
	var percent := area.size.y / 100.0
	var center := view.global_position + area.get_center() + Vector2(-20, -10) * percent
	await click(center)
	check_eq(editor.edit.selected, "title", "a click selects")
	await click(view.global_position + area.get_center() + Vector2(60, 40) * percent)
	check_eq(editor.edit.selected, "", "nothing there")
	await click(center)

	var before := model.to_text()
	await drag(center, center + Vector2(30, 15) * percent)
	var position: Array = value("title", "position")
	check(absf(position[0] - 10.0) < 0.3 and absf(position[1] + 5.0) < 0.3, "moved: %s" % [position])
	model.undo()
	check_eq(model.to_text(), before, "one step")
	await frames(6)

	var corner := view.global_position + view.corners("title")[2]
	await drag(corner, center + (corner - center) * 1.5)
	check(absf(value("title", "scale") - 1.5) < 0.02, "scale: %s" % value("title", "scale"))
	check_eq(value("title", "position"), [-20.0, 10.0], "the middle stays")
	await frames(6)
	var grown := view.global_position + view.corners("title")[2]
	check(grown.distance_to(center + (corner - center) * 1.5) < 3.0, "the corner is under the cursor")
	model.undo()
	await frames(6)

	var top := view.global_position + view.rotate_handle("title")
	await drag(top, center + (top - center).rotated(deg_to_rad(-30)))
	check(absf(value("title", "rotation") - 30.0) < 0.5, "counterclockwise: %s" % value("title", "rotation"))
	model.undo()
	await frames(6)
	await drag(top, center + (top - center).rotated(deg_to_rad(-40)), true)
	check_eq(value("title", "rotation"), 45.0, "Ctrl")
	model.undo()

	# A nested image keeps following the cursor in the space of its parent.
	model.scenes.set_object_values("main", "title", {"rotation": 90, "scale": 0.5})
	var child := model.scenes.add_object("main", "text", {"parent": "title", "position": [40, 0]})
	editor.edit.select(child)
	await frames(6)
	var at := view.global_position + (view.corners(child)[0] + view.corners(child)[2]) / 2.0
	await drag(at, at + Vector2(0, -10) * percent)
	position = value(child, "position")
	check(absf(position[0] - 60.0) < 0.5 and absf(position[1]) < 0.5, "nested: %s" % [position])

	editor.edit.select("tree")
	check(editor.view_3d.visible, "a 3D object opens the 3D view")
	close()


func test_broken_objects_can_be_repaired() -> void:
	await open()
	var state := model.copy_state()
	var objects: Array = state["scenes"][0]["objects"]
	for object: Dictionary in objects:
		if object["id"] == "tree":
			object["model"] = "assets/lost.glb"
	model.commit(state)
	await frames()
	check(model.project == null, "an error")
	check(not editor.runtime.objects.has("tree"), "the wrong object is not in the view")
	check(not editor.runtime.objects.has("gift"), "neither is its child")
	check(editor.runtime.objects.has("lamp"), "others are")
	check(editor.panel.items.has("tree"), "it is in the tree")
	editor.edit.select("tree")
	check("lost.glb" in editor.inspector._problems.text, "with the reason")
	editor.edit.set_values({"model": TREE})
	await frames()
	check(model.project != null and editor.runtime.objects.has("gift"), "repaired")
	close()


func test_last_camera_is_explained() -> void:
	await open()
	editor.edit.select("side")
	editor.edit.remove_selected()
	editor.edit.select("camera")
	editor.view_3d.grab_focus()
	await key(KEY_X)
	check(editor.panel.items.has("camera"), "it stays")
	check(editor._message.visible and "at least one camera" in editor._message.text, "with a reason")
	close()


func test_transparent_background() -> void:
	await open()
	editor.edit.select("")
	var before := model.to_text()
	var background: ParamControl = editor.inspector.fields["background"]
	var list: OptionButton = background.get("_list")
	var texts := range(list.item_count).map(func(i: int) -> String: return list.get_item_text(i))
	check_eq(texts, ["Video", "Transparent", "Color"], "choices")
	editor.mode_buttons[true].pressed.emit()
	# Snowflakes fly through any one pixel, so the color of a corner is the one most of its
	# pixels have.
	var picture := func() -> Color:
		var image := (editor.view_2d.get("_viewport") as SubViewport).get_texture().get_image()
		var counts := {}
		for y in 24:
			for x in 24:
				var color := image.get_pixel(x, y)
				counts[color] = counts.get(color, 0) + 1
		var most: Color = counts.keys()[0]
		for color: Color in counts:
			if counts[color] > counts[most]:
				most = color
		return most
	var shows := func(color: Color) -> bool: return picture.call().is_equal_approx(color)
	model.scenes.set_value("main", "background", "#ff0000")
	check(await until(shows.bind(Color.RED)), "a color: %s" % picture.call())
	model.undo()
	list.item_selected.emit(1)
	check_eq(model.scenes.value("main", "background"), "transparent", "chosen")
	check(not (background.get("_color") as Control).visible, "no color")
	var empty: Color = SceneView3D.BACKDROP
	check(await until(shows.bind(empty)), "nothing old is left: %s" % picture.call())
	editor.mode_buttons[false].pressed.emit()
	editor.mode_buttons[true].pressed.emit()
	check(await until(shows.bind(empty)), "also after the 3D view: %s" % picture.call())
	model.undo()
	check_eq(model.to_text(), before, "one step")
	close()


func test_play_moves_only_the_copy() -> void:
	await open()
	model.scenes.set_object_values("main", "tree", {"motion": "spin", "motion_period": 0.5})
	await frames(10)
	var tree_object: SceneObject = editor.runtime.objects["tree"]
	var pivot: Node3D = tree_object.pivot
	var rest := pivot.transform
	await frames(10)
	check_eq(pivot.transform, rest, "it stands still")
	var before := model.state()
	# The scene on the air belongs to somebody else.
	var air := SceneRuntime.new()
	tree.root.add_child(air)
	air.apply(model.project.scenes["main"])
	air.advance(0.1)
	var on_air: Transform3D = air.objects["tree"].pivot.transform
	await click(editor.play_button.get_global_rect().get_center())
	check_eq(editor.play_button.text, "Stop", "the button")
	await frames(10)
	check(not pivot.transform.is_equal_approx(rest), "it turns")
	check(tree_object.rest_position().is_equal_approx(rest.origin), "the arrows stay")
	check_eq(air.objects["tree"].pivot.transform, on_air, "not on the air")
	check(is_same(model.state(), before), "the project is the same")
	await click(editor.play_button.get_global_rect().get_center())
	await frames(3)
	check(pivot.transform.is_equal_approx(rest), "back at its place")
	air.free()
	close()


func test_live_picture() -> void:
	await open()
	var still := editor.still
	check(still.is_live and not editor.refresh_button.visible, "live from the start")
	editor.receive(video(1, Color.RED))
	check(still.is_figure, "the frame waits for its mask")
	editor.receive(mask(1))
	check_eq(still.video.get_image().get_pixel(5, 5), Color.RED, "shown without a face")
	editor.receive(pose(1, true, 5))
	await frames(6)
	check(editor.runtime.tracked_places()["head"].origin.x > 1.0, "the head")
	for next: Protocol.Packet in [video(2, Color.GREEN), mask(2), pose(2, true, -20)]:
		editor.receive(next)
	check_eq(still.video.get_image().get_pixel(5, 5), Color.GREEN, "the next frame")
	await frames(6)
	check(editor.runtime.tracked_places()["head"].origin.x < 0.0, "the head has moved")

	# An object must not run away from the mouse.
	editor.view_3d.gizmo.dragged = 0
	editor.receive(video(3, Color.BLUE))
	editor.receive(mask(3))
	check_eq(still.video.get_image().get_pixel(5, 5), Color.GREEN, "waits for the end of a drag")
	editor.view_3d.gizmo.dragged = -1

	# The graph does not ask for masks any more, while the frames keep coming. Frames that were
	# dropped during the drag do not count, and the frames awaited above may take longer than the
	# patience on a slow renderer, which would look like a break in the stream.
	still._received_ms = Time.get_ticks_msec()
	still._masked_ms = still._received_ms - StillFrame.PATIENCE_MS - 1
	editor.receive(video(4, Color.WHITE))
	check_eq(still.video.get_image().get_pixel(5, 5), Color.WHITE, "whole")
	check(still.mask == null, "without a mask")

	editor.live_button.button_pressed = false
	check(editor.refresh_button.visible, "Refresh frame is for a still frame")
	editor.receive(video(5, Color.RED))
	editor.receive(mask(5))
	check_eq(still.video.get_image().get_pixel(5, 5), Color.WHITE, "still")
	close()


## Picks the item with this value.
func choose(list: OptionButton, metadata: Variant) -> void:
	check(list.is_visible_in_tree(), "the list is on the screen")
	for i in list.item_count:
		if list.get_item_metadata(i) == metadata:
			list.select(i)
			list.item_selected.emit(i)
	await frames()


func scroll_to(control: Control) -> Vector2:
	(editor.inspector.find_children("*", "ScrollContainer", true, false) + [editor.inspector]).map(
		func(node: Node) -> void:
			if node is ScrollContainer:
				node.ensure_control_visible(control)
	)
	await frames()
	return control.get_global_rect().get_center()


func test_links_in_the_inspector() -> void:
	await open()
	await click(row_at("title"))
	check(not editor.inspector.links.has("text") and not editor.inspector.links.has("color"), "numbers only")
	var field: LinkField = editor.inspector.links["rotation"]
	check(not field.visible and not field.is_marked(), "closed at first")
	await click(await scroll_to(field.button))
	check(field.visible, "opened")
	var before := model.to_text()
	var row: LinkField.Row = field.rows[""]
	await choose(row.channel, "head_tilt")
	var link := {"field": "rotation", "channel": "head_tilt", "from": [-30.0, 30.0], "to": [15.0, -15.0]}
	check_eq(value("title", "links"), [link], "linked")
	check(field.is_marked() and row.settings.visible, "marked")
	check_eq(value("title", "rotation"), 0.0, "the saved value stays")
	model.undo()
	await frames()
	check_eq(model.to_text(), before, "one step")
	check(not field.is_marked(), "not linked any more")
	model.redo()
	await frames()

	var spin := row.ranges[3].get_line_edit()
	await click(await scroll_to(spin))
	spin.select_all()
	await key(KEY_9)
	await key(KEY_ENTER)
	check_eq(value("title", "links")[0]["to"], [15.0, 9.0], "another range")
	model.undo()
	await frames()
	check_eq(value("title", "links"), [link], "one step back")
	check_eq(row.ranges[3].value, -15.0, "shown")
	await choose(row.channel, "")
	check_eq(value("title", "links"), [], "not linked")
	model.undo()
	await frames()
	check_eq(value("title", "links"), [link], "and back")

	# A switch has a level, and every axis of a place has a link of its own.
	var switch: LinkField = editor.inspector.links["visible"]
	await click(await scroll_to(switch.button))
	await choose(switch.rows[""].channel, "mouth_open")
	check_eq(value("title", "links")[1], {"field": "visible", "channel": "mouth_open", "above": 0.3}, "level")
	switch.rows[""].side.select(1)
	switch.rows[""].side.item_selected.emit(1)
	check_eq(value("title", "links")[1], {"field": "visible", "channel": "mouth_open", "below": 0.3}, "below")
	var place: LinkField = editor.inspector.links["position"]
	check_eq(place.rows.keys(), ["x", "y"], "axes")
	await click(await scroll_to(place.button))
	await choose(place.rows["y"].channel, "head_nod")
	check_eq(value("title", "links")[2]["axis"], "y", "an axis")
	check_eq(model.errors, PackedStringArray(), "a good project")
	check(not place._note.visible, "there is a camera")
	model.remove_nodes(PackedStringArray(["cam"]))
	await frames()
	check(place._note.visible, "without a camera the user is told")
	close()


func test_links_move_only_the_live_view() -> void:
	await open()
	var link := {"field": "position", "axis": "x", "channel": "smile", "from": [0, 1], "to": [0, 30]}
	model.scenes.set_object_value("main", "title", "links", [link])
	editor.show_live(true)
	var smile := PackedFloat32Array()
	smile.resize(Protocol.FACE_MOVEMENTS.size())
	for name: String in ["mouthSmileLeft", "mouthSmileRight"]:
		smile[Protocol.FACE_MOVEMENTS.find(name)] = 0.4
	for i in 30:
		editor._tracking.receive_expression(smile, true)
		editor._tracking.advance(i / 30.0)
	await frames(3)
	var x := func() -> float: return editor.runtime.objects["title"].data["position"][0]
	check(absf(x.call() - -5.0) < 0.1, "it follows: %s" % x.call())
	check_eq(value("title", "position"), [-20.0, 10.0], "saved as it was")

	# A drag adds only the way of the mouse to the saved place.
	editor.edit.select("title")
	await frames(3)
	var corners := editor.view_2d.corners("title")
	var from := editor.view_2d.global_position + (corners[0] + corners[2]) / 2.0
	await button(from, MOUSE_BUTTON_LEFT, true)
	await move(from, from + Vector2(40, 0))
	smile.fill(0.0)
	for i in 30:
		editor._tracking.receive_expression(smile, true)
		editor._tracking.advance(2.0 + i / 30.0)
	await frames(3)
	var held: float = x.call() - value("title", "position")[0]
	check(absf(held - 15.0) < 0.1, "the channels wait for the end of the drag: %s" % held)
	await button(from + Vector2(40, 0), MOUSE_BUTTON_LEFT, false)
	await frames(3)
	var moved: float = value("title", "position")[0] - -20.0
	check(moved > 1.0 and moved < 14.0, "without the link: %s" % moved)
	check(absf(x.call() - value("title", "position")[0]) < 0.1, "and it follows again")
	editor.show_live(false)
	for i in 30:
		editor._tracking.advance(4.0 + i / 30.0)
	await frames(3)
	check_eq(x.call(), value("title", "position")[0], "a still frame shows saved places")
	close()


const TREE_FILE := "res://assets/models/christmas_tree.glb"


func menu_titles() -> PackedStringArray:
	editor.panel.add_button.about_to_popup.emit()
	var popup := editor.panel.add_button.get_popup()
	var titles: PackedStringArray = []
	for i in popup.item_count:
		titles.append(popup.get_item_text(i))
	return titles


func press(text: String) -> void:
	editor.panel.add_button.get_popup().index_pressed.emit(menu_titles().find(text))


func list_titles(field: String) -> PackedStringArray:
	var list: OptionButton = editor.inspector.fields[field].find_children("*", "OptionButton", true, false)[0]
	list.get_popup().about_to_popup.emit()
	var titles: PackedStringArray = []
	for i in list.item_count:
		titles.append(list.get_item_text(i))
	return titles


func test_files_of_the_project_in_lists() -> void:
	await open()
	var shown: Array = []
	model.files.show_in_system = shown.append
	var titles := menu_titles()
	check_eq(titles.slice(0, 4), PackedStringArray(["Project", "Import file...", "Show in folder", "Built-in"]), "no files")
	var groups := Array(titles).filter(
		func(text: String) -> bool:
			return text in ["Project", "Built-in", "Scene", "Over the frame", "For scripts"]
	)
	check_eq(groups, ["Project", "Built-in", "Scene", "Over the frame", "For scripts"], "groups")
	check(titles.find("Christmas Tree") < titles.find("Godette"), "models, then characters")
	check(titles.find("Godette") < titles.find("Scene"), "both are built-in")
	press("Show in folder")
	picture(at("assets/logo.png"))
	copy_of(TREE_FILE, at("assets/pine.glb"))
	for path: String in ["chair/chair.bin", "chair/wood.png", "table.cube", "notes.txt"]:
		DirAccess.make_dir_recursive_absolute(at("assets/chair"))
		FileAccess.open(at("assets").path_join(path), FileAccess.WRITE).store_string("x")
	FileAccess.open(at("assets/chair/chair.gltf"), FileAccess.WRITE).store_string(JSON.stringify(
		{"buffers": [{"uri": "chair.bin"}], "images": [{"uri": "wood.png"}]}
	))
	check_eq(
		menu_titles().slice(0, 5),
		PackedStringArray(["Project", "logo.png", "pine.glb", "chair.gltf", "Import file..."]),
		"new files, without parts of a model"
	)
	editor.panel.add_button.show_popup()
	await frames()
	await picture_of("menu")
	editor.panel.add_button.get_popup().hide()
	press("Show in folder")
	check_eq(shown, [at("").trim_suffix("/"), at("assets")], "the folder of the project, then of its files")

	var before := model.to_text()
	press("pine.glb")
	check(await until(is_ready), "read")
	check_eq(value("pine", "model"), "assets/pine.glb", "used where it is")
	check_eq(model.files.list(Assets.MODEL_EXTENSIONS).size(), 2, "no copy")
	await frames()
	titles = list_titles("model")
	check_eq(titles.slice(0, 4), PackedStringArray(["Project", "pine.glb", "chair.gltf", "Built-in"]), "the field")
	check_eq(
		titles.slice(-3), PackedStringArray(["", "Import file...", "Show in folder"]), "and what else can be done"
	)
	model.undo()
	check_eq(model.to_text(), before, "one step")
	close()


func test_a_file_is_read_once() -> void:
	await open()
	var before := model.to_text()
	var source := copy_of(TREE_FILE, base.path_join("my tree.glb"))
	editor.edit.add("model", source)
	check_eq(model.to_text(), before, "nothing changes until it is ready")
	check(await until(is_ready), "ready")
	check_eq(value("my_tree", "model"), "assets/my tree.glb", "a relative path")
	check_eq(editor.edit.selected, "my_tree", "selected")
	check_eq(AssetCache.size(), 1, "one sample")
	DirAccess.remove_absolute(at("assets/my tree.glb"))
	DirAccess.remove_absolute(source)
	await frames()
	var air := SceneRuntime.new()
	tree.root.add_child(air)
	check_eq(air.apply(model.checked_scenes["main"]), "", "the air")
	check(meshes(air) == meshes(editor.runtime) and meshes(air).size() > 0, "both show the same meshes")
	check_eq(Array(Assets.clips(at("assets/my tree.glb"))), Array(Assets.clips(TREE)), "animations")
	air.free()
	model.undo()
	check_eq(model.to_text(), before, "one step")

	# A damaged file.
	var told: PackedStringArray = []
	model.files.failed.connect(func(text: String) -> void: told.append(text))
	before = model.to_text()
	FileAccess.open(base.path_join("bad.glb"), FileAccess.WRITE).store_string("glTF nonsense")
	editor.edit.add("model", base.path_join("bad.glb"))
	check(await until(is_ready), "ready")
	check_eq(told.size(), 1, "it is told")
	check_eq(model.to_text(), before, "the scene stays")

	model.files.close()
	check_eq(AssetCache.size(), 0, "nothing is kept of a closed project")
	close()


func meshes(runtime: SceneRuntime) -> Array:
	var object: SceneObject = runtime.objects["my_tree"]
	return object.content.find_children("*", "MeshInstance3D", true, false).map(
		func(node: MeshInstance3D) -> Mesh: return node.mesh
	)


func test_what_happens_during_an_import() -> void:
	await open()
	var logo := picture(base.path_join("logo.png"))
	var objects := model.scenes.objects("main").size()
	editor.edit.add("image", logo)
	editor.edit.open("other")
	check(await until(is_ready), "ready")
	check_eq(model.scenes.objects("main").size(), objects + 1, "it goes to the scene where it was added")
	check_eq([editor.edit.scene, editor.edit.selected], ["other", ""], "the open scene stays")

	# The object of the field is deleted.
	editor.edit.open("main")
	editor.edit.select("logo")
	await frames()
	editor.inspector.fields["image"].value_edited.emit(picture(base.path_join("second.png")))
	editor.edit.remove_selected()
	var before := model.to_text()
	check(await until(is_ready), "ready")
	check_eq(model.to_text(), before, "nothing changes")

	# Another project.
	editor.edit.add("image", picture(base.path_join("third.png")))
	model.load_text(before, at("b.vtube"))
	before = model.to_text()
	await frames(20)
	check_eq(model.to_text(), before, "nothing comes into the other project")
	check(not FileAccess.file_exists(at("assets/third.png")), "and no file")
	close()


func test_several_files_are_one_step() -> void:
	await open()
	editor.edit.select("tree")
	var before := model.to_text()
	var files: PackedStringArray = [
		copy_of(TREE_FILE, base.path_join("pine.glb")), base.path_join("lost.png"),
		base.path_join("wave.lua"), picture(base.path_join("logo.png")),
	]
	FileAccess.open(files[2], FileAccess.WRITE).store_string("-- hi")
	var got: Array = []
	editor.edit.add_files(files, got.append_array)
	check(await until(is_ready), "ready")
	check_eq([value("pine", "model"), value("logo", "image")], ["assets/pine.glb", "assets/logo.png"], "added")
	check_eq(value("tree", "script"), "scripts/wave.lua", "the script is for what was selected")
	check_eq(editor.edit.selected, "logo", "the last one is selected")
	check_eq(
		got.map(func(item: ProjectFiles.Item) -> bool: return item.path != ""), [true, false, true, true], "results"
	)
	check(got[1].error != "", "why not")
	model.undo()
	check_eq(model.to_text(), before, "one step")
	close()


func test_a_file_out_of_the_project() -> void:
	await open()
	var shown: Array = []
	model.files.show_in_system = shown.append
	var far := copy_of(TREE_FILE, base.path_join("far.glb"))
	model.scenes.set_object_values("main", "tree", {"model": far, "animation": "Spin"})
	editor.edit.select("lamp")
	editor.edit.select("tree")
	await frames()
	var note: OutsideNote = editor.inspector.outside["model"]
	check(note.is_visible_in_tree() and note.path() == far, "the warning")
	check(not editor.inspector.outside["script"].visible, "only for this file")
	check(editor.runtime.objects.has("tree"), "it is shown all the same")
	await picture_of("outside")
	note.show_file.pressed.emit()
	check_eq(shown, [far], "its folder")
	var before := model.to_text()
	note.copy.pressed.emit()
	check(await until(is_ready), "copied")
	check_eq(value("tree", "model"), "assets/far.glb", "in the project")
	check_eq(value("tree", "animation"), "Spin", "the animation stays")
	check(not note.visible, "no warning")
	model.undo()
	check_eq(model.to_text(), before, "one step")
	check(note.visible, "the warning is back")
	# An image, and a file that is gone.
	var logo := model.scenes.add_object("main", "image", {"image": base.path_join("gone.png")})
	editor.edit.select(logo)
	await frames()
	note = editor.inspector.outside["image"]
	check(note.visible, "an image")
	before = model.to_text()
	note.copy.pressed.emit()
	check(await until(is_ready), "ready")
	check_eq(model.to_text(), before, "nothing to copy")
	close()


## For a look at it: set VTUBE_PICTURES to a folder.
func picture_of(name: String) -> void:
	var folder := OS.get_environment("VTUBE_PICTURES")
	if folder != "":
		await RenderingServer.frame_post_draw
		screen.get_texture().get_image().save_png(folder.path_join(name + ".png"))


func test_a_pose_is_made_with_the_mouse() -> void:
	await open()
	var inspector := editor.inspector
	editor.edit.add("avatar", copy_of("res://tests/avatars/simple.vrm", at("assets/simple.vrm")))
	check(await until(func() -> bool: return editor.edit.selected == "simple"), "added")
	check(await until(func() -> bool: return not inspector.edit_pose.disabled, 20000), "loaded")
	var id := editor.edit.selected
	var before := model.to_text()
	inspector.pose_edit_requested.emit()
	await frames(8)
	check(inspector.pose_panel.visible and not inspector._content.visible, "the panel is open")
	var avatar: SceneAvatar = editor.runtime.objects[id].content
	var view := editor.view_3d
	view.focus_selected()
	await frames(8)

	# A joint, then a circle around it.
	await click(view.global_position + view.joint_point("LeftLowerArm"))
	check_eq(editor.pose.bone, "LeftLowerArm", "chosen")
	check_eq(editor.edit.selected, id, "the avatar stays selected")
	var hand := avatar.rig.bone_place("LeftHand").origin
	var from := view.global_position + view.gizmo.grab_point(1)
	button(from, MOUSE_BUTTON_LEFT, true)
	await frames()
	for i in 4:
		var move := InputEventMouseMotion.new()
		move.position = from + Vector2(12, 0) * (i + 1)
		move.global_position = move.position
		move.relative = Vector2(12, 0)
		screen.push_input(move)
		await frames()
	button(from + Vector2(48, 0), MOUSE_BUTTON_LEFT, false)
	await frames(8)
	var turned: Array = editor.pose.values()["rotation"]
	check(absf(turned[1]) > 5.0, "turned around Y: %s" % [turned])
	check(await until(
		func() -> bool: return avatar.rig.bone_place("LeftHand").origin.distance_to(hand) > 0.01
	), "the hand moves with the forearm")
	check_eq(model.to_text(), before, "the project is the same")
	await key(KEY_Z, false, true)
	check(absf(editor.pose.values()["rotation"][1]) < 0.1, "the drag is one step")
	await key(KEY_Z, true, true)
	check_eq(editor.pose.values()["rotation"], turned, "and back")
	await key(KEY_DELETE)
	check_eq(value(id, "type"), "avatar", "Delete does not remove the avatar")

	# The other arm is a mirror.
	inspector.pose_panel.copy_side.pressed.emit()
	await frames(8)
	var left := avatar.rig.bone_place("LeftHand").origin
	var right := avatar.rig.bone_place("RightHand").origin
	check((left * Vector3(-1, 1, 1)).distance_to(right) < 0.001, "a mirror: %s %s" % [left, right])

	# Another object is selected for a while.
	editor.edit.select("tree")
	await frames(8)
	check(not editor.pose.is_open and inspector._content.visible, "closed")
	editor.edit.select(id)
	editor.edit_pose()
	await frames(8)
	avatar = editor.runtime.objects[id].content
	check(avatar.rig.bone_place("LeftHand").origin.distance_to(left) < 0.001, "it goes on")

	inspector.pose_panel.file_name.text = " "
	inspector.pose_panel.save.pressed.emit()
	check(inspector.pose_panel.error.visible, "a name is needed")
	inspector.pose_panel.file_name.text = "Hello"
	inspector.pose_panel.save.pressed.emit()
	await frames(8)
	check_eq(value(id, "pose"), "assets/Hello.vrma", "given to the avatar")
	check_eq(model.errors, PackedStringArray(), "errors")
	check(not editor.pose.is_open, "closed")
	check(avatar.rig.bone_place("LeftHand").origin.distance_to(left) < 0.001, "stands as it was made")

	# The same file again, and another one with a name that is taken.
	model.files.file_replaced.connect(editor.runtime.reload)  # as `EditorScreen` does
	editor.edit_pose()
	check_eq(inspector.pose_panel.file_name.text, "Hello", "the same name")
	editor.pose.select("Hips")
	editor.pose.set_values({"position": [0.0, -20.0, 0.0]})
	inspector.pose_panel.save.pressed.emit()
	await frames(8)
	check_eq(value(id, "pose"), "assets/Hello.vrma", "written again")
	var hips := avatar.rig.bone_place("Hips").origin.y
	check(absf(avatar.rig.hips_height() - hips - 0.2) < 0.001, "and shown: %s" % hips)
	model.scenes.set_object_value("main", id, "pose", "builtin:poses/sit.vrma")
	await frames(8)
	editor.edit_pose()
	inspector.pose_panel.file_name.text = "Hello"
	inspector.pose_panel.save.pressed.emit()
	check_eq(value(id, "pose"), "assets/Hello_2.vrma", "the old file stays")
	editor.edit_pose()
	editor.pose.reset_all()
	editor.pose.cancel()
	await frames(8)
	check(avatar.posing == null, "forgotten")
	close()
