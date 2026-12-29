extends "res://tests/test_scene_editor.gd"
## The tab "Assets" with real mouse events.

const SANTA_HAT := "builtin:hats/santa_hat.glb"

var panel: AssetsPanel


func open() -> void:
	await super()
	panel = editor.assets
	model.files.thumbnails.folder = base.path_join("thumbnails")
	var files := {"gift.glb": TREE_FILE, "sub/hero.vrm": "res://tests/avatars/simple.vrm"}
	for name: String in files:
		copy_of(files[name], at("assets").path_join(name))
	picture(at("assets/Logo.png"))
	picture(at("assets/flag.png"))
	write(at("scripts/wave.lua"), "local flag = \"assets/FLAG.png\"")
	write(at("scripts/login.lua"), "")
	write(at("assets/warm.cube"), "LUT_3D_SIZE 2")
	editor.bottom.open("Assets")
	await frames(6)


func write(path: String, text: String) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()


func own() -> Array:
	return Array(panel.shown()).filter(func(path: String) -> bool: return not path.begins_with("builtin:"))


func tile_at(file: String) -> Vector2:
	var tile: Control = panel.tiles[file]
	var scroll := panel.project_group.get_parent().get_parent().get_parent() as ScrollContainer
	scroll.ensure_control_visible(tile)
	await frames()
	return tile.get_global_rect().get_center()


func test_list_filter_and_search() -> void:
	await open()
	var all := ["assets/Logo.png", "assets/flag.png", "assets/gift.glb", "assets/warm.cube", "assets/sub/hero.vrm",
		"scripts/login.lua", "scripts/wave.lua"]
	check_eq(own(), all, "files of the project")
	check(SANTA_HAT in panel.shown() and "builtin:avatars/godette.vrm" in panel.shown(), "built-in files")
	for filter: Array in [
		["model", ["assets/gift.glb"]], ["avatar", ["assets/sub/hero.vrm"]],
		["image", ["assets/Logo.png", "assets/flag.png"]], ["script", ["scripts/login.lua", "scripts/wave.lua"]],
		["unused", ["assets/Logo.png", "assets/gift.glb", "assets/warm.cube", "assets/sub/hero.vrm", "scripts/login.lua", "scripts/wave.lua"]],
	]:
		panel.filters[filter[0]].pressed.emit()
		check_eq(own(), filter[1], filter[0])
	check(not panel.built_in_group.visible, "nothing built-in is unused")
	panel.show_filter("image")
	panel.search.text = "log"
	panel.search.text_changed.emit("log")
	check_eq(Array(panel.shown()), ["assets/Logo.png"], "images with 'log'")
	panel.search.text = "nothing like that"
	panel.search.text_changed.emit("")
	check_eq(panel.project_group.empty.text, AssetsPanel.NOTHING_FOUND, "nothing is found")
	panel.search.clear()
	panel.show_filter("all")
	check(await until(func() -> bool: return not model.files.thumbnails.is_busy()), "the pictures are made")
	check(panel.tiles["assets/gift.glb"].picture.texture != Thumbnails.icon("model"), "the picture of a model")
	close()


func test_a_sound() -> void:
	await open()
	preload("res://tests/test_project_files.gd").tone(at("assets/bell.wav"))
	panel.notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_IN)
	await frames()
	panel.filters["sound"].pressed.emit()
	check_eq(own(), ["assets/bell.wav"], "the filter")
	panel.select("assets/bell.wav")
	panel.add_button.pressed.emit()
	await frames(4)
	var added := model.scenes.object(editor.edit.scene, editor.edit.selected)
	check_eq([added.get("type"), added.get("file")], ["sound", "assets/bell.wav"], "an object of the scene")
	close()


func test_empty_project() -> void:
	await super.open()
	panel = editor.assets
	model.files.thumbnails.folder = base.path_join("thumbnails")
	editor.bottom.open("Assets")
	await frames(6)
	check_eq(panel.project_group.empty.text, AssetsPanel.NOTHING_YET, "what to do")
	check(panel.project_group.empty.is_visible_in_tree(), "it is seen")
	check(panel.built_in_group.visible, "with the built-in files")
	close()


func test_fresh_list() -> void:
	await open()
	panel.select("assets/gift.glb")
	picture(at("assets/new.png"))
	DirAccess.remove_absolute(at("assets/Logo.png"))
	await frames()
	check(not panel.tiles.has("assets/new.png"), "the folder is not watched")
	panel.notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_IN)
	await frames()
	check("assets/new.png" in own() and "assets/Logo.png" not in own(), "after coming back: %s" % [own()])
	check_eq(panel.selected, "assets/gift.glb", "the choice stays")
	panel.import_file(picture(base.path_join("away/photo.png")))
	check(await until(func() -> bool: return panel.selected == "assets/photo.png"), "imported and chosen")
	check("assets/photo.png" in own() and not model.can_undo(), "the scene is the same")
	editor.bottom.collapse()
	picture(at("assets/later.png"))
	panel.notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_IN)
	await frames()
	check(not panel.tiles.has("assets/later.png"), "a closed tab does nothing")
	close()


func test_usage() -> void:
	await open()
	panel.select("assets/flag.png")
	check("Used by: wave.lua" in panel.details(), "a script: %s" % panel.details())
	panel.select("assets/gift.glb")
	check("Not used" in panel.details(), "not used: %s" % panel.details())
	check_eq(panel.add_button.text, "Add to scene", "the button")
	for i in 2:
		panel.add_button.pressed.emit()
		check(await until(is_ready), "read")
		await frames()
	check("Used by: gift" in panel.details(), "used: %s" % panel.details())
	var gifts := func() -> int:
		return model.scenes.objects("main").filter(
			func(data: Dictionary) -> bool: return data.get("model") == "assets/gift.glb"
		).size()
	check_eq(gifts.call(), 2, "two gifts")
	model.undo()
	check_eq(gifts.call(), 1, "one step")
	check("assets/gift.glb" not in panel.unused, "used")
	model.undo()
	await frames()
	check("assets/gift.glb" in panel.unused, "not used any more")
	check(FileAccess.file_exists(at("assets/gift.glb")), "the file stays")

	editor.edit.select("tree")
	panel.select("scripts/wave.lua")
	check_eq(panel.add_button.text, "Assign to %s" % editor.edit.owner_title(), "a script")
	panel.add_button.pressed.emit()
	await frames()
	check_eq(value("tree", "script"), "scripts/wave.lua", "assigned")
	panel.select("assets/warm.cube")
	check(panel.add_button.disabled and "LUT node" in panel.add_button.tooltip_text, "a color table")
	panel.select("assets/sub/hero.vrm")
	check("assets/sub" in panel.details(), "the folder: %s" % panel.details())
	var shown: Array = []
	model.files.show_in_system = shown.append
	panel.show_button.pressed.emit()
	check_eq(shown, [at("assets/sub/hero.vrm")], "in the folder")
	panel.select(SANTA_HAT)
	check(not panel.show_button.visible and "Built-in model" in panel.details(), "a built-in one")

	# In a node and in an event.
	var node := model.add_node("ImageSource", Vector2.ZERO)
	model.set_param(node, "image", "assets/Logo.png")
	await frames()
	check("Image node" in str(panel._users["assets/Logo.png"]), "a node")
	model.undo()
	var next := model.copy_state()
	next["events"] = [{"id": "e", "name": "Cheer", "trigger": {"type": "key", "key": "F9"},
		"actions": [{"type": "node", "node": node, "values": {"image": "assets/Logo.png"}}]}]
	model.commit(next)
	await frames()
	check_eq(panel._users["assets/Logo.png"], PackedStringArray(["Cheer"]), "an event")
	check("assets/Logo.png" not in panel.unused, "it is used")
	close()


func test_parts_are_one_tile() -> void:
	await open()
	var help = load("res://tests/test_project_files.gd").new()
	help.chair(at("assets/chair"))
	panel.notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_IN)
	await frames()
	var chairs := own().filter(func(path: String) -> bool: return "chair" in path)
	check_eq(chairs, ["assets/chair/chair.gltf"], "one tile")
	check(panel._sizes[chairs[0]] > FileAccess.get_file_as_bytes(at(chairs[0])).size(), "with the size of the parts")
	editor.edit.add_file(chairs[0])
	check(await until(is_ready), "read")
	await frames()
	check(Array(panel.unused).all(func(path: String) -> bool: return "chair" not in path), "nothing of it is unused")
	close()


func test_dragging_into_the_views() -> void:
	await open()
	editor.edit.add_file("assets/gift.glb")  # so that it is in the memory
	check(await until(is_ready), "read")
	model.undo()
	await look(20.0, -10.0)
	var before := model.to_text()
	var target := editor.view_3d.global_position + editor.view_3d.size * Vector2(0.7, 0.4)
	await drag(await tile_at("assets/gift.glb"), target)
	await frames(6)
	check(editor.edit.selected.begins_with("gift"), "it is added: %s" % editor.edit.selected)
	var place := (editor.runtime.objects[editor.edit.selected].pivot as Node3D).global_position
	check(seen(place).distance_to(target) < 3.0, "under the mouse: %s, %s" % [seen(place), target])
	model.undo()
	check_eq(model.to_text(), before, "one step")

	editor.show_mode(true)
	await frames(6)
	var frame := editor.view_2d.frame_rect()
	target = editor.view_2d.global_position + frame.position + frame.size * Vector2(0.75, 0.25)
	await drag(await tile_at("assets/Logo.png"), target)
	check(await until(is_ready), "read")
	await frames()
	var position: Array = value(editor.edit.selected, "position")
	check(absf(position[0] - 25.0 * 16 / 9) < 1.0 and absf(position[1] - 25.0) < 1.0, "in percent: %s" % [position])
	before = model.to_text()
	await drag(await tile_at("scripts/wave.lua"), target)
	await drag(await tile_at("assets/warm.cube"), target)
	check_eq(model.to_text(), before, "a script and a color table do not fit here")
	close()


func test_dragging_onto_rows_and_fields() -> void:
	await open()
	await drag(await tile_at(SANTA_HAT), row_at("head"))
	await frames(6)
	check_eq(value(editor.edit.selected, "parent"), "head", "a hat on the head")
	check_eq(value(editor.edit.selected, "position"), [0.0, 0.0, 0.0], "in its place")
	await drag(await tile_at("scripts/wave.lua"), row_at("lamp"))
	await frames()
	check_eq(value("lamp", "script"), "scripts/wave.lua", "a script")
	var before := model.to_text()
	await drag(await tile_at("assets/Logo.png"), row_at("tree"))
	check(await until(is_ready), "ready")
	check_eq(model.to_text(), before, "an image cannot be in a model")

	editor.edit.select("tree")
	await frames()
	var field: ParamControl = editor.inspector.fields["model"]
	await drag(await tile_at("assets/Logo.png"), field._list.get_global_rect().get_center())
	check_eq(model.to_text(), before, "an image is not a model")
	await drag(await tile_at("assets/gift.glb"), field._list.get_global_rect().get_center())
	check(await until(is_ready), "read")
	await frames()
	check_eq(value("tree", "model"), "assets/gift.glb", "a model")
	model.undo()
	check_eq(model.to_text(), before, "one step")
	await drag(await tile_at("scripts/login.lua"), editor.inspector.script_field.list.get_global_rect().get_center())
	await frames()
	check_eq(value("tree", "script"), "scripts/login.lua", "a script in its field")
	close()


func test_keys_and_pictures_in_menus() -> void:
	await open()
	editor.edit.select("tree")
	await click(await tile_at("assets/gift.glb"))
	check_eq(panel.selected, "assets/gift.glb", "chosen")
	await key(KEY_DELETE)
	check(editor.panel.items.has("tree"), "Delete does not reach the object")
	var popup := editor.panel.add_button.get_popup()
	model.files.thumbnails.clear()
	editor.panel.add_button.show_popup()
	var index := -1
	for i in popup.item_count:
		if popup.get_item_text(i) == "gift.glb":
			index = i
	check(popup.visible and index >= 0, "the menu opens at once")
	check_eq(popup.get_item_icon(index), Thumbnails.icon("model"), "with the icon of the type")
	check(await until(func() -> bool: return popup.get_item_icon(index) != Thumbnails.icon("model")), "then the picture")
	popup.hide()
	close()
