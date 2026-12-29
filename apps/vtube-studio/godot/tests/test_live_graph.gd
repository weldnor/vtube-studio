extends TestCase
## Editing a project while it runs, on a real renderer.

const SIZE := Vector2i(64, 36)

var model: ProjectModel
var live: LiveGraph


func link(from: String, to: String) -> Dictionary:
	return {"from": Array(from.split(".")), "to": Array(to.split("."))}


## cam -> blur -> view, the mask is connected too.
func start() -> void:
	var data := {
		"format_version": 5,
		"output": {"width": SIZE.x, "height": SIZE.y},
		"nodes":
		[
			{"id": "cam", "type": "CameraSource"},
			{"id": "mask", "type": "PersonMask"},
			{"id": "blur", "type": "BackgroundBlur", "params": {"radius": 60}},
			{"id": "view", "type": "Output"},
		],
		"links":
		[
			link("cam.video", "mask.video"),
			link("cam.video", "blur.video"),
			link("mask.mask", "blur.mask"),
			link("blur.video", "view.video"),
		],
	}
	model = ProjectModel.new()
	check_eq(model.load_text(JSON.stringify(data), "res://t.vtube"), PackedStringArray(), "open")
	live = LiveGraph.new()
	tree.root.add_child(live)
	check_eq(live.apply(model.project), "", "apply")


func stop() -> void:
	live.free()
	model.free()


func frame_of(image: Image) -> Protocol.Packet:
	var packet := Protocol.Packet.new()
	packet.width = image.get_width()
	packet.height = image.get_height()
	packet.payload = image.get_data()
	return packet


func solid(color: Color) -> Protocol.Packet:
	var image := Image.create_empty(SIZE.x, SIZE.y, false, Image.FORMAT_RGB8)
	image.fill(color)
	return frame_of(image)


## A new scene after the blur, with objects. Returns its running objects.
func add_scene(extra: Array = []) -> void:
	model.add_node("SceneRender", Vector2.ZERO)
	for link: Array in [
		["blur", "video", "scene_render", "video"],
		["mask", "mask", "scene_render", "mask"],
		["scene_render", "video", "view", "video"],
	]:
		check_eq(model.connect_ports(link[0], link[1], link[2], link[3]), "", str(link))
	for item: Array in extra:
		check(model.scenes.add_object("scene", item[1], item[2], item[0]) != "", item[0])


func objects() -> Dictionary:
	return live.stage.runtimes["scene"].objects


## Black on the left, white on the right.
func edge() -> Protocol.Packet:
	var image := Image.create_empty(SIZE.x, SIZE.y, false, Image.FORMAT_RGB8)
	image.fill_rect(Rect2i(SIZE.x / 2, 0, SIZE.x / 2, SIZE.y), Color.WHITE)
	return frame_of(image)


## One turn of the main loop with a camera frame. Returns what the preview shows after it.
func step(video: Protocol.Packet = null) -> Image:
	if video != null:
		live.update_video(video)
		live.render()
	await RenderingServer.frame_post_draw
	live.finish_frame()
	return live.runner.input_texture(live.runner.project.find_type("Output")).get_image()


func is_blurred(image: Image) -> bool:
	return image.get_pixel(SIZE.x / 2 - 2, 18).r > 0.05


func test_parameters_keep_the_passes() -> void:
	start()
	check(is_blurred(await step(edge())), "blurred at first")
	var runner := live.runner
	var passes := runner.passes.duplicate()
	model.set_param("blur", "radius", 0)
	check_eq(live.apply(model.project), "", "apply")
	var image := await step()  # even without a new camera frame
	check(not is_blurred(image), "the new radius is visible")
	check(live.runner == runner and live.runner.passes == passes, "the same passes")
	stop()


func test_new_links_never_show_an_empty_frame() -> void:
	start()
	await step(solid(Color.RED))
	var old := live.runner
	var edits: Array[Callable] = [
		func() -> void: model.connect_ports("cam", "video", "view", "video"),
		func() -> void: model.connect_ports("blur", "video", "view", "video"),
		func() -> void: model.set_muted(["blur"], true),
		func() -> void: model.undo(),
		func() -> void: add_scene(),
	]
	for i in edits.size():
		edits[i].call()
		check_eq(live.apply(model.project), "", "apply %d" % i)
		check(live.runner == old, "the old passes stay until the new ones are drawn")
		var texture := old.input_texture(old.project.find_type("Output"))
		check(texture.get_image().get_pixel(5, 5).is_equal_approx(Color.RED), "old picture %d" % i)
		for frame in 3:
			var image := await step(solid(Color.RED) if frame > 0 else null)
			check(
				image.get_pixel(5, 5).is_equal_approx(Color.RED),
				"edit %d, frame %d: %s" % [i, frame, image.get_pixel(5, 5)]
			)
		check(live.runner != old, "replaced")
		check(not is_instance_valid(old), "old passes are freed")
		old = live.runner
	stop()


func test_error_holds_the_last_frame() -> void:
	start()
	await step(solid(Color.RED))
	var runner := live.runner
	model.disconnect_input("blur", "video")
	check(model.project == null, "the graph is broken")
	live.apply(model.project)
	check(live.is_held, "held")
	for i in 3:
		var image := await step(solid(Color.GREEN))
		check(image.get_pixel(5, 5).is_equal_approx(Color.RED), "the last good frame")
	model.undo()
	live.apply(model.project)
	var image := await step(solid(Color.GREEN))
	check(image.get_pixel(5, 5).is_equal_approx(Color.GREEN), "it goes on")
	check(live.runner == runner and not live.is_held, "with the same passes")
	stop()


func test_errors_away_from_the_outputs_do_not_hold() -> void:
	start()
	await step(solid(Color.RED))
	model.add_node("BackgroundBlur", Vector2.ZERO)  # nothing is connected
	check(model.project == null and model.working != null, "an error that nobody needs")
	check_eq(live.apply(model.working), "", "apply")
	check(not live.is_held, "not held")
	await step(solid(Color.GREEN))
	var image := await step(solid(Color.GREEN))
	check(image.get_pixel(5, 5).is_equal_approx(Color.GREEN), "the picture is live")
	model.disconnect_input("blur", "video")
	check(model.working == null, "now the preview is cut off")
	stop()


func test_broken_file_away_from_the_outputs_does_not_hold() -> void:
	start()
	var path := OS.get_cache_dir().path_join("vtube-live-unused-%d.png" % OS.get_process_id())
	ProjectStore.write(path, "not a picture")
	await step(solid(Color.RED))
	model.add_node("ImageSource", Vector2.ZERO)
	model.set_param("image_source", "image", path)
	model.add_node("VideoPreview", Vector2.ZERO)
	model.connect_ports("image_source", "video", "video_preview", "video")
	check(model.project != null, "the file is only opened later: %s" % model.errors)
	check_eq(live.apply(model.working), "", "apply")
	check_eq(live.skipped.keys(), ["image_source"], "the error is known")
	await step(solid(Color.GREEN))
	var image := await step(solid(Color.GREEN))
	check(image.get_pixel(5, 5).is_equal_approx(Color.GREEN), "the picture is live")
	model.connect_ports("image_source", "video", "view", "video")
	check("cannot load" in live.apply(model.working), "on the way to the preview")
	check(live.is_held, "held")
	DirAccess.remove_absolute(path)
	stop()


func test_broken_model_file_holds_too() -> void:
	start()
	var path := OS.get_cache_dir().path_join("vtube-studio-broken-%d.glb" % OS.get_process_id())
	ProjectStore.write(path, "not a model")
	add_scene([["hat", "model", {"model": HAT, "position": [0, 0, -5000]}]])
	live.apply(model.project)
	await step(solid(Color.RED))
	var hat: Node = objects()["hat"].content
	model.scenes.set_object_value("scene", "hat", "model", path)
	var error := live.apply(model.project)
	check("object 'hat'" in error and "cannot load" in error, error)
	check_eq(live.failed_node, "scene_render", "its node")
	var image := await step(solid(Color.GREEN))
	check(image.get_pixel(5, 5).is_equal_approx(Color.RED), "held")
	model.undo()
	check_eq(live.apply(model.project), "", "repaired")
	check(objects()["hat"].content == hat, "the hat was not lost")
	image = await step(solid(Color.GREEN))
	check(image.get_pixel(5, 5).is_equal_approx(Color.GREEN), "it goes on")
	DirAccess.remove_absolute(path)
	stop()


func test_muted_blur_is_sharp_and_old_masks_are_forgotten() -> void:
	start()
	var person := Image.create_empty(SIZE.x, SIZE.y, false, Image.FORMAT_R8)
	person.fill(Color.WHITE)
	live.update_mask(frame_of(person))
	check(not is_blurred(await step(edge())), "the person is everywhere")
	model.set_muted(["blur"], true)
	live.apply(model.project)
	check(not is_blurred(await step(edge())), "muted")
	live.update_mask(frame_of(person))  # was on its way
	model.set_muted(["blur"], false)
	live.apply(model.project)
	check(is_blurred(await step(edge())), "everything is background until a new mask")
	stop()


func test_old_mask_is_not_used() -> void:
	start()
	var person := Image.create_empty(SIZE.x, SIZE.y, false, Image.FORMAT_R8)
	person.fill(Color.WHITE)
	var mask := frame_of(person)
	mask.timestamp_us = 10_000_000
	live.update_mask(mask)
	var video := edge()
	video.timestamp_us = 10_400_000
	check(not is_blurred(await step(video)), "a late mask is still used")
	video = edge()
	video.timestamp_us = 10_600_000
	check(is_blurred(await step(video)), "everything is background when masks stop")
	mask.timestamp_us = 10_600_000
	live.update_mask(mask)
	check(not is_blurred(await step(video)), "a new mask works again")
	stop()


const HAT := "builtin:hats/santa_hat.glb"
const TREE := "builtin:models/christmas_tree.glb"


func pose_packet() -> Protocol.Packet:
	var packet := Protocol.Packet.new()
	var matrix := PackedFloat32Array([1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 5, 0, -60, 1])
	packet.payload = matrix.to_byte_array()
	packet.payload.append(1)
	return packet


## The scene does not notice that the graph around it is another one.
func test_scene_goes_on_when_the_graph_changes() -> void:
	start()
	add_scene([
		["hat", "model", {"model": HAT, "parent": "head"}],
		["tree", "model", {"model": TREE, "position": [0, 0, -100]}],
	])
	live.apply(model.project)
	live.update_pose(pose_packet())
	await step(solid(Color.RED))
	var runtime: SceneRuntime = live.stage.runtimes["scene"]
	runtime.advance(1.0)
	var hat: Node = objects()["hat"].content
	var head: SceneObject = objects()["head"]
	check_eq(head.tracked.opacity, 1.0, "the head is visible")
	var edits: Array[Callable] = [
		func() -> void: model.set_muted(["blur"], true),
		func() -> void: model.disconnect_input("scene_render", "video"),
		func() -> void: model.undo(),
		func() -> void: model.set_muted(["scene_render"], true),
		func() -> void: model.set_muted(["scene_render"], false),
	]
	for i in edits.size():
		edits[i].call()
		live.apply(model.project)
		await step(solid(Color.RED))
		check(live.stage.runtimes["scene"] == runtime, "the same scene after edit %d" % i)
		check(objects()["hat"].content == hat, "the same hat")
		if i < 3:
			check_eq(head.tracked.opacity, 1.0, "the head does not blink after edit %d" % i)
	check(head.tracked.opacity < 1.0, "the pose of a muted scene is forgotten")
	stop()


func test_animation_goes_on_when_the_graph_changes() -> void:
	start()
	add_scene([["tree", "model", {"model": TREE, "animation": "blink"}]])
	live.apply(model.project)
	await step(solid(Color.RED))
	# The built-in models have no clips, so the tree gets one.
	var object: SceneObject = objects()["tree"]
	var animation := Animation.new()
	animation.length = 100.0
	var library := AnimationLibrary.new()
	library.add_animation("blink", animation)
	var player := AnimationPlayer.new()
	player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	player.add_animation_library("", library)
	object.content.add_child(player)
	object._player = player
	object._start_clip()
	live.stage.runtimes["scene"].advance(5.0)
	model.set_muted(["blur"], true)
	live.apply(model.project)
	await step(solid(Color.RED))
	var at := objects()["tree"].animation_position() as float
	check(at >= 5.0 and at < 6.0, "it was not started again: %s" % at)
	stop()


func test_objects_are_changed_in_place() -> void:
	start()
	add_scene([
		["hat", "model", {"model": HAT, "parent": "head"}],
		["tree", "model", {"model": TREE, "position": [0, 0, -100]}],
	])
	live.apply(model.project)
	await step(solid(Color.RED))
	var runner := live.runner
	var scenes := model.scenes
	var hat: Node = objects()["hat"].content
	var tree_model: Node = objects()["tree"].content
	var edits: Array[Callable] = [
		func() -> void: scenes.set_object_value("scene", "tree", "scale", 2),
		func() -> void: scenes.move_object("scene", "tree", "head"),
		func() -> void: scenes.duplicate_object("scene", "tree"),
		func() -> void: scenes.remove_object("scene", "tree_2"),
		func() -> void: scenes.move_object("scene", "hat", "tree"),
		func() -> void: scenes.set_value("scene", "background", "#ff0000"),
	]
	for i in edits.size():
		edits[i].call()
		check_eq(live.apply(model.project), "", "apply %d" % i)
		await step()
		check(live.runner == runner, "the same passes after edit %d" % i)
		check(objects()["hat"].content == hat, "the same hat")
		check(objects()["tree"].content == tree_model, "the same tree")
	check(not objects().has("tree_2"), "the copy is gone")
	scenes.set_object_value("scene", "tree", "model", "builtin:hats/santa_beard.glb")
	live.apply(model.project)
	check(objects()["hat"].content == hat, "only one model is loaded")
	check(not is_instance_valid(tree_model), "the old one is freed")
	stop()


func test_another_scene_or_camera_shows_no_empty_frame() -> void:
	start()
	add_scene()
	live.apply(model.project)
	await step(solid(Color.RED))
	var scenes := model.scenes
	var second := scenes.add_scene()
	scenes.add_object(
		"scene", "camera", {"position": [10, 0, 50], "rotation": [0, 10, 0]}, "close"
	)
	var edits: Array[Callable] = [
		func() -> void: scenes.set_value("scene", "camera", "close"),
		func() -> void: model.set_param("scene_render", "scene", second),
		func() -> void: model.set_param("scene_render", "scene", "scene"),
		func() -> void: scenes.remove_scene(second),
	]
	var runner := live.runner
	for i in edits.size():
		edits[i].call()
		check_eq(live.apply(model.project), "", "apply %d" % i)
		for frame in 2:
			var image := await step(solid(Color.RED) if frame > 0 else null)
			for at: Vector2i in [Vector2i(0, 0), Vector2i(32, 18), Vector2i(63, 35)]:
				var color := image.get_pixelv(at)
				check(color.r > 0.98 and color.g < 0.02, "edit %d, frame %d: %s" % [i, frame, color])
	check(live.runner == runner, "the same passes")
	check_eq(live.stage.runtimes.keys(), ["scene"], "the removed scene is freed")
	stop()


func test_editing_a_hidden_scene_does_not_change_the_picture() -> void:
	start()
	add_scene()
	var other := model.scenes.add_scene()
	live.apply(model.project)
	var before := await step(edge())
	model.scenes.add_object(other, "model", {"model": TREE})
	model.scenes.set_value(other, "background", "#00ff00")
	live.apply(model.project)
	check((await step(edge())).get_data() == before.get_data(), "the same picture")
	check_eq(live.stage.runtimes.keys(), ["scene"], "it is not even loaded")
	stop()


func picture(name: String, color: Color, size := SIZE) -> String:
	var image := Image.create_empty(size.x, size.y, false, Image.FORMAT_RGBA8)
	image.fill(color)
	var path := OS.get_cache_dir().path_join("vtube-live-%d-%s.png" % [OS.get_process_id(), name])
	image.save_png(path)
	return path


## The camera over a blue picture in the preview, cut out by the mask.
func start_blend() -> String:
	start()
	var path := picture("blue", Color.BLUE)
	model.add_node("ImageSource", Vector2.ZERO)
	check("path to an image" in str(model.node_errors["image_source"]), "a file must be chosen")
	model.set_param("image_source", "image", path)
	model.add_node("Blend", Vector2.ZERO)
	for link: Array in [
		["image_source", "video", "blend", "video"],
		["cam", "video", "blend", "overlay"],
		["mask", "mask", "blend", "mask"],
		["blend", "video", "view", "video"],
	]:
		check_eq(model.connect_ports(link[0], link[1], link[2], link[3]), "", str(link))
	check_eq(live.apply(model.project), "", "apply")
	return path


func test_room_is_hidden_without_a_fresh_mask() -> void:
	var path := start_blend()
	var video := solid(Color.RED)
	video.timestamp_us = 10_000_000
	check((await step(video)).get_pixel(5, 5).is_equal_approx(Color.BLUE), "before the first mask")
	var person := Image.create_empty(SIZE.x, SIZE.y, false, Image.FORMAT_R8)
	person.fill(Color.WHITE)
	var mask := frame_of(person)
	mask.timestamp_us = 10_000_000
	live.update_mask(mask)
	video.timestamp_us = 10_400_000
	check((await step(video)).get_pixel(5, 5).is_equal_approx(Color.RED), "the person")
	video.timestamp_us = 10_600_000
	check((await step(video)).get_pixel(5, 5).is_equal_approx(Color.BLUE), "masks have stopped")
	DirAccess.remove_absolute(path)
	stop()


func test_picture_is_read_once() -> void:
	var path := start_blend()
	await step(solid(Color.RED))
	var texture := live.images.load_image(path)
	model.set_muted(["blur"], true)
	check_eq(live.apply(model.project), "", "another structure")
	await step(solid(Color.RED))
	check(live.images.load_image(path) == texture, "the file is not read again")

	await tree.create_timer(1.1).timeout  # the time of a file has whole seconds
	picture("blue", Color.GREEN)
	model.set_muted(["blur"], false)
	live.apply(model.project)
	check((await step(solid(Color.RED))).get_pixel(5, 5).is_equal_approx(Color.GREEN), "a changed file is")

	var cache: Dictionary = live.images.get("_textures")
	check_eq(cache.keys(), [path], "in the cache")
	model.connect_ports("cam", "video", "view", "video")
	model.remove_nodes(["image_source", "blend"])
	live.apply(model.project)
	check(cache.is_empty(), "forgotten with the node")
	DirAccess.remove_absolute(path)
	stop()


func test_broken_picture_is_an_error_of_its_node() -> void:
	var path := start_blend()
	await step(solid(Color.RED))
	var broken := OS.get_cache_dir().path_join("vtube-live-broken-%d.png" % OS.get_process_id())
	ProjectStore.write(broken, "not a picture")
	model.set_param("image_source", "image", broken)
	check("cannot load" in live.apply(model.project), "an error")
	check_eq(live.failed_node, "image_source", "its node")
	check((await step(solid(Color.RED))).get_pixel(5, 5).is_equal_approx(Color.BLUE), "held")
	model.set_param("image_source", "image", "nowhere.png")
	check(model.project == null, "no file")
	check("not found" in str(model.node_errors["image_source"]), "the error is on the node")
	DirAccess.remove_absolute(broken)
	DirAccess.remove_absolute(path)
	stop()


func test_picture_needs_no_camera_frame() -> void:
	var path := start_blend()
	model.connect_ports("image_source", "video", "view", "video")
	check(not model.project.follows_camera(), "the camera is not used")
	live.apply(model.project)
	var shown := func(image: Image) -> Color: return image.get_pixel(5, 5)
	check(shown.call(await step()).is_equal_approx(Color.BLUE), "without any frame")

	# With the camera again the picture stays until its first frame, an old one is not shown.
	model.connect_ports("cam", "video", "view", "video")
	live.apply(model.project)
	for i in 3:
		live.render()
		check(shown.call(await step()).is_equal_approx(Color.BLUE), "the picture stays")
	check(shown.call(await step(solid(Color.RED))).is_equal_approx(Color.RED), "the first frame")
	model.connect_ports("image_source", "video", "view", "video")
	live.apply(model.project)
	check(shown.call(await step()).is_equal_approx(Color.BLUE), "the picture at once")
	model.connect_ports("cam", "video", "view", "video")
	live.apply(model.project)
	check(shown.call(await step()).is_equal_approx(Color.BLUE), "not the old frame of the camera")
	DirAccess.remove_absolute(path)
	stop()


## Asked for more than once before the frame, it must still be drawn, and then no more.
func test_picture_is_drawn_only_after_a_change() -> void:
	var path := start_blend()
	live.update_video(solid(Color.RED))
	for i in 3:
		live.render()
	check((await step()).get_pixel(5, 5).is_equal_approx(Color.BLUE), "drawn")
	var node: EffectNode = live.runner.effects["image_source"]
	check(not node.needs_pass(node.passes[0]), "nothing to draw")
	model.set_param("image_source", "fit", "contain")
	live.apply(model.project)
	check(node.needs_pass(node.passes[0]), "after a change")
	DirAccess.remove_absolute(path)
	stop()


## The person is hidden instead of the background. Without a fresh mask everything must be blurred.
func test_inverted_mask_hides_everything_without_a_mask() -> void:
	start()
	model.add_node("MaskInvert", Vector2.ZERO)
	model.connect_ports("mask", "mask", "mask_invert", "mask")
	model.connect_ports("mask_invert", "mask", "blur", "mask")
	check_eq(live.apply(model.project), "", "apply")
	var video := edge()
	video.timestamp_us = 10_000_000
	check(is_blurred(await step(video)), "before the first mask")
	var mask := frame_of(Image.create_empty(SIZE.x, SIZE.y, false, Image.FORMAT_R8))
	mask.timestamp_us = 10_000_000
	live.update_mask(mask)
	check(not is_blurred(await step(video)), "nobody is there, so the background is sharp")
	video.timestamp_us = 10_600_000
	check(is_blurred(await step(video)), "masks have stopped")

	video.timestamp_us = 10_000_000
	live.update_mask(mask)
	model.set_muted(["mask_invert"], true)
	check(model.project != null, "can be muted: %s" % model.errors)
	check_eq(live.apply(model.project), "", "apply")
	check(is_blurred(await step(video)), "the mask goes through a muted node unchanged")
	stop()

## Puts a file with another content into its place, as an import does.
func replace(path: String, bytes: PackedByteArray) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_buffer(bytes)
	file.close()
	AssetCache.forget(path)
	AvatarLoader.forget(path)
	live.forget_file(path)
	check_eq(live.apply(model.project), "", "apply after a replacement")


func png(color: Color, size := Vector2i(16, 16)) -> PackedByteArray:
	var image := Image.create_empty(size.x, size.y, false, Image.FORMAT_RGBA8)
	image.fill(color)
	return image.save_png_to_buffer()


func glb(size: float) -> PackedByteArray:
	var root := Node3D.new()
	var part := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3.ONE * size
	part.mesh = box
	root.add_child(part)
	part.owner = root
	var document := GLTFDocument.new()
	var state := GLTFState.new()
	document.append_from_scene(root, state)
	root.free()
	return document.generate_buffer(state)


## Every output color is one of the values of the input, multiplied.
func cube(color: Color) -> PackedByteArray:
	var text := "LUT_3D_SIZE 2\n"
	for i in 8:
		text += "%f %f %f\n" % [color.r, color.g, color.b]
	return text.to_utf8_buffer()


func test_replaced_files_of_a_scene() -> void:
	start()
	var base := OS.get_cache_dir().path_join("vtube-replace-%d" % OS.get_process_id())
	var logo := base + ".png"
	var box := base + ".glb"
	var hero := base + ".vrm"
	var simple := FileAccess.get_file_as_bytes("res://tests/avatars/simple.vrm")
	for item: Array in [[logo, png(Color.RED)], [box, glb(1.0)], [hero, simple]]:
		FileAccess.open(item[0], FileAccess.WRITE).store_buffer(item[1])
	add_scene([
		["logo", "image", {"image": logo, "height": 200}], ["flakes", "particles", {"image": logo}],
		["box", "model", {"model": box, "position": [0, 0, -300]}], ["hero", "avatar", {"avatar": hero}],
	])
	check(model.scenes.add_object("scene", "light", {"parent": "box"}, "lamp") != "", "a child")
	check_eq(live.apply(model.project), "", "apply")
	var shown := func() -> Color: return (await step(solid(Color.BLACK))).get_pixel(5, 5)
	check((await shown.call()).is_equal_approx(Color.RED), "the old picture")
	var avatar: SceneAvatar = objects()["hero"].content
	check(await until(func() -> bool: return avatar.model != null, 20000), "the old character")
	var runner := live.runner
	var passes := runner.passes.duplicate()
	var pivot: Node = objects()["box"].pivot
	var flakes := func() -> Color:
		var material: ShaderMaterial = objects()["flakes"].content.multimesh.mesh.material
		return (material.get_shader_parameter("image") as Texture2D).get_image().get_pixel(2, 2)

	replace(logo, png(Color.GREEN, Vector2i(32, 16)))
	check((await shown.call()).is_equal_approx(Color.GREEN), "the new picture")
	check((flakes.call() as Color).is_equal_approx(Color.GREEN), "in the particles")
	check(absf(objects()["box"].bounds().size.x - 1.0) < 0.01, "the old model")
	replace(box, glb(2.0))
	check(absf(objects()["box"].bounds().size.x - 2.0) < 0.01, "the new model")
	check(objects()["box"].pivot == pivot, "at the same place")
	check(objects()["lamp"].pivot.get_parent() == pivot, "with its child")

	var old := avatar.model
	AvatarLoader.is_held = true
	replace(hero, FileAccess.get_file_as_bytes("res://tests/avatars/perfect.vrm"))
	await step(solid(Color.BLACK))
	check(avatar.is_loading() and is_same(avatar.model, old), "the old character stays for now")
	AvatarLoader.is_held = false
	check(await until(func() -> bool: return not avatar.is_loading(), 20000), "read again")
	check(objects()["hero"].content == avatar and avatar.model != null, "the new character")
	check(avatar.error == "" and not is_same(avatar.model, old), "is another one")

	var last := avatar.model
	for path: String in [logo, box]:
		replace(path, "broken".to_utf8_buffer())
	check((await shown.call()).is_equal_approx(Color.GREEN), "a broken picture changes nothing")
	check((flakes.call() as Color).is_equal_approx(Color.GREEN), "nor in the particles")
	check(absf(objects()["box"].bounds().size.x - 2.0) < 0.01, "a broken model changes nothing")
	var error := FileAccess.open(hero, FileAccess.WRITE)
	error.store_buffer(simple.slice(0, 2000))
	error.close()
	live.forget_file(hero)
	check(await until(func() -> bool: return not avatar.is_loading(), 20000), "tried")
	check(avatar.error != "" and is_same(avatar.model, last), "a broken character changes nothing")
	check(live.runner == runner and live.runner.passes == passes, "the graph goes on")
	for path: String in [logo, box, hero]:
		DirAccess.remove_absolute(path)
	stop()


func test_replaced_files_of_nodes() -> void:
	var path := start_blend()
	var table := OS.get_cache_dir().path_join("vtube-replace-%d.cube" % OS.get_process_id())
	FileAccess.open(table, FileAccess.WRITE).store_buffer(cube(Color.GREEN))
	model.connect_ports("image_source", "video", "view", "video")
	live.apply(model.project)
	check((await step()).get_pixel(5, 5).is_equal_approx(Color.BLUE), "the old picture")
	var runner := live.runner
	replace(path, png(Color.RED))
	check((await step()).get_pixel(5, 5).is_equal_approx(Color.RED), "the new picture")
	replace(path, "broken".to_utf8_buffer())
	check((await step()).get_pixel(5, 5).is_equal_approx(Color.RED), "a broken one changes nothing")
	check(live.runner == runner, "the graph goes on")

	replace(path, png(Color.RED))
	model.add_node("ApplyLut", Vector2.ZERO)
	check_eq(model.set_param("apply_lut", "lut", table), "", "the table")
	model.connect_ports("image_source", "video", "apply_lut", "video")
	model.connect_ports("apply_lut", "video", "view", "video")
	check_eq(live.apply(model.project), "", "apply")
	check((await step()).get_pixel(5, 5).is_equal_approx(Color.GREEN), "the old table")
	runner = live.runner
	replace(table, cube(Color.BLUE))
	check((await step()).get_pixel(5, 5).is_equal_approx(Color.BLUE), "the new table")
	replace(table, "broken".to_utf8_buffer())
	check((await step()).get_pixel(5, 5).is_equal_approx(Color.BLUE), "a broken one changes nothing")
	check(live.runner == runner, "the graph goes on")
	DirAccess.remove_absolute(table)
	DirAccess.remove_absolute(path)
	stop()


func test_sound_does_not_touch_the_picture() -> void:
	start()
	live.update_video(solid(Color.RED))
	live.render()
	await frames(2)
	live.finish_frame()
	var passes := live.runner
	model.add_node("AudioMicrophone", Vector2.ZERO)
	model.add_node("AudioReverb", Vector2.ZERO)
	model.add_node("AudioOutput", Vector2.ZERO)
	check(model.project == null and model.working != null, "the sound is not ready, the picture is")
	check_eq(live.apply(model.working), "", "apply")
	model.connect_ports("audio_microphone", "audio", "audio_reverb", "audio")
	model.connect_ports("audio_reverb", "audio", "audio_output", "audio")
	check(model.project != null, "ready")
	check_eq(live.apply(model.project), "", "apply")
	live.render()
	check(not live.finish_frame(), "no new passes")
	check(live.runner == passes and not live.is_held, "the same passes")
	check(live.shown.has_audio_output(), "the sound is in the shown project")
	check_eq(live.skipped, {}, "nothing is left out")
	stop()
