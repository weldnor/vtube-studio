extends TestCase
## Passes on a real renderer.

const SIZE := Vector2i(160, 90)


func frame_packet(type: int, size: Vector2i, payload: PackedByteArray) -> Protocol.Packet:
	var packet := Protocol.Packet.new()
	packet.type = type
	packet.width = size.x
	packet.height = size.y
	packet.payload = payload
	return packet


func video_packet(image: Image) -> Protocol.Packet:
	return frame_packet(Protocol.PacketType.VIDEO, image.get_size(), image.get_data())


func mask_packet(image: Image) -> Protocol.Packet:
	return frame_packet(Protocol.PacketType.MASK, image.get_size(), image.get_data())


func start(
	nodes: Array, links: Array, size: Vector2i = SIZE, scenes: Array = []
) -> GraphRunner:
	var loader := ProjectLoader.new()
	var output := {"width": size.x, "height": size.y}
	var data := {
		"format_version": 5, "output": output, "nodes": nodes, "links": links, "scenes": scenes
	}
	var project := loader.load_text(JSON.stringify(data), "res://tests/test.vtube")
	check_eq(loader.errors, PackedStringArray(), "project errors")
	var runner := GraphRunner.new()
	runner.stage = SceneStage.new()
	runner.add_child(runner.stage)
	tree.root.add_child(runner)
	check_eq(runner.build(project), "", "build")
	return runner


func link(from: String, to: String) -> Dictionary:
	return {"from": Array(from.split(".")), "to": Array(to.split("."))}


func draw(runner: GraphRunner, id: String) -> Image:
	runner.render()
	await RenderingServer.frame_post_draw
	return (runner.effects[id] as EffectNode).output.get_image()


## Frame number in, frame number out, through three passes in the same frame.
func test_chain_adds_no_frame_of_latency() -> void:
	var shader := Shader.new()
	shader.code = (
		"shader_type canvas_item; render_mode unshaded, blend_disabled;"
		+ "uniform sampler2D source; void fragment() { COLOR = texture(source, UV); }"
	)
	var texture := ImageTexture.new()
	var image := Image.create_empty(8, 8, false, Image.FORMAT_RGB8)
	texture.set_image(image)
	var passes: Array[SubViewport] = []
	var source: Texture2D = texture
	for i in 3:
		var viewport := EffectNode.shader_pass(Vector2i(8, 8), shader, {"source": source})
		passes.append(viewport)
		source = viewport.get_texture()
	GraphRunner.nest_passes(tree.root, passes)
	await tree.process_frame
	for number in [10, 20, 30, 200, 100]:
		image.fill(Color8(number, 0, 0))
		texture.update(image)
		for viewport in passes:
			viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
		await RenderingServer.frame_post_draw
		check_eq(source.get_image().get_pixel(4, 4).r8, number, "frame number")
	passes[-1].queue_free()


func test_blur_keeps_the_person_and_has_no_halo() -> void:
	var runner := start(
		[
			{"id": "cam", "type": "CameraSource"},
			{"id": "mask", "type": "PersonMask"},
			{"id": "blur", "type": "BackgroundBlur", "params": {"radius": 60}},
		],
		[
			link("cam.video", "mask.video"),
			link("cam.video", "blur.video"),
			link("mask.mask", "blur.mask"),
		]
	)
	# Black and white columns, and a red person in the middle.
	var image := Image.create_empty(SIZE.x, SIZE.y, false, Image.FORMAT_RGB8)
	for x in SIZE.x:
		image.fill_rect(Rect2i(x, 0, 1, SIZE.y), Color.WHITE if x % 2 == 0 else Color.BLACK)
	var person := Rect2i(60, 20, 40, 70)
	image.fill_rect(person, Color.RED)
	var mask := Image.create_empty(SIZE.x, SIZE.y, false, Image.FORMAT_R8)
	mask.fill_rect(person, Color.WHITE)
	runner.update_video(video_packet(image))

	var unmasked := await draw(runner, "blur")
	check(unmasked.get_pixel(62, 50).g > 0.05, "without a mask everything is blurred")

	runner.update_mask(mask_packet(mask))
	var result := await draw(runner, "blur")
	check_eq(result.get_size(), SIZE, "size")
	check(result.get_pixel(80, 50).is_equal_approx(Color.RED), "the person is sharp")
	for x in [20, 21, 57, 103]:
		var color := result.get_pixel(x, 50)
		check(absf(color.r - 0.5) < 0.15, "columns are blurred at %d: %s" % [x, color])
		check(absf(color.r - color.g) < 0.03, "no red halo at %d: %s" % [x, color])
	runner.free()


func test_texture_memory_is_reused() -> void:
	var runner := start([{"id": "cam", "type": "CameraSource"}], [])
	var image := Image.create_empty(SIZE.x, SIZE.y, false, Image.FORMAT_RGB8)
	runner.update_video(video_packet(image))
	await draw(runner, "cam")
	var texture: ImageTexture = runner.effects["cam"].get("_texture")
	var rid := RenderingServer.texture_get_rd_texture(texture.get_rid())
	var objects := Performance.get_monitor(Performance.OBJECT_COUNT)
	var memory := Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED)
	for i in 20:
		runner.update_video(video_packet(image))
		runner.render()
		await RenderingServer.frame_post_draw
	check_eq(RenderingServer.texture_get_rd_texture(texture.get_rid()), rid, "the same texture")
	check(
		Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED) <= memory, "texture memory grew"
	)
	check(Performance.get_monitor(Performance.OBJECT_COUNT) <= objects + 2, "objects leak")
	runner.free()


func test_other_proportions_are_cropped() -> void:
	check_eq(GraphRunner.cover_crop(Vector2(640, 480), Vector2(1280, 720)), Vector2(1, 0.75), "4:3")
	check_eq(GraphRunner.cover_crop(Vector2(200, 100), Vector2(100, 100)), Vector2(0.5, 1), "2:1")
	var runner := start([{"id": "cam", "type": "CameraSource"}], [])
	var image := Image.create_empty(160, 180, false, Image.FORMAT_RGB8)
	image.fill_rect(Rect2i(0, 50, 160, 80), Color.GREEN)
	runner.update_video(video_packet(image))
	var result := await draw(runner, "cam")
	check(result.get_pixel(80, 0).is_equal_approx(Color.BLACK), "top strip")
	check(result.get_pixel(80, 8).is_equal_approx(Color.GREEN), "middle")
	runner.free()


const GRAY := Color8(128, 128, 128)


## A box of one colour as a user file, half a metre in size. Colours are without lighting
## unless `is_lit`. With `clip` the box moves 2 metres to the right in 2 seconds.
func box_model(name: String, color: Color, is_lit := false, clip := "") -> String:
	var path := OS.get_cache_dir().path_join("vtube-%d-%s.glb" % [OS.get_process_id(), name])
	AssetCache.forget(path)  # another test may have had the same name
	var mesh := BoxMesh.new()
	mesh.size = Vector3.ONE * 0.5
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 1.0
	if not is_lit:
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mesh.material = material
	var root := Node3D.new()
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.name = "Box"
	root.add_child(instance)
	instance.owner = root
	if clip != "":
		var animation := Animation.new()
		animation.length = 2.0
		var track := animation.add_track(Animation.TYPE_POSITION_3D)
		animation.track_set_path(track, "Box")
		animation.position_track_insert_key(track, 0.0, Vector3.ZERO)
		animation.position_track_insert_key(track, 2.0, Vector3(2, 0, 0))
		var library := AnimationLibrary.new()
		library.add_animation(clip, animation)
		var player := AnimationPlayer.new()
		player.add_animation_library("", library)
		root.add_child(player)
		player.owner = root
	var document := GLTFDocument.new()
	var state := GLTFState.new()
	document.append_from_scene(root, state)
	check_eq(document.write_to_filesystem(state, path), OK, "write a model")
	root.free()
	return path


## The new scene of the application with more objects, and other values of its own objects.
func scene_with(extra: Array, changes: Dictionary = {}, fields: Dictionary = {}) -> Dictionary:
	var scene := SceneRegistry.new_scene("main", "Main")
	for object: Dictionary in scene["objects"]:
		object.merge(changes.get(object["id"], {}), true)
	scene["objects"].append_array(extra)
	return scene.merged(fields, true)


## cam -> scene, the mask is connected.
func start_scene(scene: Dictionary, video: Image, size: Vector2i = SIZE) -> GraphRunner:
	var runner := start(
		[
			{"id": "cam", "type": "CameraSource"},
			{"id": "mask", "type": "PersonMask"},
			{"id": "scene", "type": "SceneRender", "params": {"scene": "main"}},
		],
		[
			link("cam.video", "mask.video"),
			link("cam.video", "scene.video"),
			link("mask.mask", "scene.mask"),
		],
		size,
		[scene]
	)
	runner.update_video(video_packet(video))
	return runner


func update_scene(runner: GraphRunner, scene: Dictionary) -> void:
	var checker := SceneChecker.new()
	runner.project.scenes = checker.check([scene], "res://tests")
	check_eq(checker.problems.size(), 0, "problems %s" % [checker.problems])
	check_eq(runner.update_params(runner.project), "", "update")


func runtime_of(runner: GraphRunner) -> SceneRuntime:
	return runner.stage.runtimes["main"]


## Draws after every fade has ended.
func settle(runner: GraphRunner, seconds := 1.0) -> Image:
	runtime_of(runner).advance(seconds)
	return await draw(runner, "scene")


func solid(color: Color, size: Vector2i = SIZE) -> Image:
	var image := Image.create_empty(size.x, size.y, false, Image.FORMAT_RGB8)
	image.fill(color)
	return image


## Many colours and sharp edges.
func pattern(size: Vector2i) -> Image:
	var image := Image.create_empty(size.x, size.y, false, Image.FORMAT_RGB8)
	for y in size.y:
		for x in size.x:
			image.set_pixel(x, y, Color8(x * 255 / size.x, y * 255 / size.y, (x * 7 + y * 13) % 256))
	return image


## Everything inside of the area is the person.
func person_mask(area: Rect2i, size: Vector2i = SIZE) -> Image:
	var mask := Image.create_empty(size.x, size.y, false, Image.FORMAT_R8)
	mask.fill_rect(area, Color.WHITE)
	return mask


func largest_difference(a: Image, b: Image) -> int:
	a.convert(Image.FORMAT_RGB8)
	var first := a.get_data()
	var second := b.get_data()
	var result := 0
	for i in first.size():
		result = maxi(result, absi(first[i] - second[i]))
	return result


func is_red(color: Color) -> bool:
	return color.r > 0.9 and color.g < 0.1


func is_blue(color: Color) -> bool:
	return color.b > 0.9 and color.r < 0.1


func is_gray(color: Color) -> bool:
	return absi(color.r8 - 128) <= 2 and absi(color.g8 - 128) <= 2 and absi(color.b8 - 128) <= 2


func count_red(image: Image, area: Rect2i) -> int:
	var count := 0
	for y in range(area.position.y, area.end.y):
		for x in range(area.position.x, area.end.x):
			var color := image.get_pixel(x, y)
			count += int(color.r > 0.3 and color.g < 0.2)
	return count


func test_new_scene_is_the_video_itself() -> void:
	var size := Vector2i(640, 360)
	var video := pattern(size)
	# Without the cutout only the backdrop is there.
	for changes: Dictionary in [{}, {"you": {"visible": false}}]:
		var runner := start_scene(scene_with([], changes), video, size)
		# The person has a soft edge, which must not be visible either.
		var mask := person_mask(Rect2i(60, 30, 80, 60), Vector2i(256, 144))
		runner.update_mask(mask_packet(mask))
		var difference := largest_difference(await settle(runner), video)
		print("  new scene %s: %d levels" % [changes, difference])
		check(difference <= 2, "%s differs by %d" % [changes, difference])
		runner.free()


func test_objects_are_split_by_the_person() -> void:
	var red := box_model("red", Color.RED)
	var blue := box_model("blue", Color.BLUE)
	var far := {"id": "far", "type": "model", "model": blue, "position": [0, 0, -120], "scale": 2}
	var near := {"id": "near", "type": "model", "model": red, "position": [0, 0, -40], "scale": 0.4}
	# The person is the right half of the picture.
	var mask := mask_packet(person_mask(Rect2i(80, 0, 80, 90)))
	for objects: Array in [[far, near], [near, far]]:
		var runner := start_scene(scene_with(objects), solid(GRAY))
		runner.update_mask(mask)
		var result := await settle(runner)
		check(is_red(result.get_pixel(74, 45)), "the near one covers the far one")
		check(is_blue(result.get_pixel(60, 45)), "the far one is around it")
		check(is_gray(result.get_pixel(2, 45)), "the room is around both")
		check(is_gray(result.get_pixel(84, 45)), "the person covers both")
		check(is_gray(result.get_pixel(100, 45)), "everywhere")

		# The same object in front of the person.
		update_scene(runner, scene_with([far, near.merged({"position": [0, 0, 5]}, true)]))
		result = await settle(runner)
		check(is_red(result.get_pixel(74, 45)), "in front of the room")
		check(is_red(result.get_pixel(84, 45)), "and of the person")
		check(is_blue(result.get_pixel(57, 45)), "the other one is still behind")
		check(is_gray(result.get_pixel(110, 45)), "the person covers it")
		runner.free()
	DirAccess.remove_absolute(red)
	DirAccess.remove_absolute(blue)


func test_backdrop_fills_the_frame_from_any_camera() -> void:
	var red := box_model("red", Color.RED)
	var far := {"id": "far", "type": "model", "model": red, "position": [0, 0, -1000], "scale": 3}
	var side := {"camera": {"position": [40, 5, 60], "rotation": [3, 15, 0]}}
	for background: String in ["video", "#0000ff"]:
		var scene := scene_with([far], side, {"background": background})
		var runner := start_scene(scene, solid(GRAY))
		var result := await settle(runner)
		check(count_red(result, Rect2i(Vector2i.ZERO, SIZE)) > 20, "ten metres away is visible")
		for y in SIZE.y:
			for x in SIZE.x:
				var color := result.get_pixel(x, y)
				var is_background := is_gray(color) if background == "video" else is_blue(color)
				if not is_background and count_red(result, Rect2i(x, y, 1, 1).grow(1).intersection(
						Rect2i(Vector2i.ZERO, SIZE))) == 0:
					check(false, "%s: %s at %d, %d" % [background, color, x, y])
					runner.free()
					return
		runner.free()
	DirAccess.remove_absolute(red)


func test_color_hides_the_second_copy() -> void:
	var video := solid(GRAY)
	var person := Rect2i(60, 20, 40, 70)
	video.fill_rect(person, Color.RED)
	var moved := {"you": {"position": [-40, 0, 0]}}
	var runner := start_scene(scene_with([], moved), video)
	runner.update_mask(mask_packet(person_mask(person)))
	var center := Rect2i(70, 40, 20, 20)
	check(count_red(await settle(runner), center) > 300, "the video shows the person again")
	update_scene(runner, scene_with([], moved, {"background": "#0000ff"}))
	var result := await settle(runner)
	check_eq(count_red(result, center), 0, "no second copy")
	check(count_red(result, Rect2i(0, 0, 60, 90)) > 1000, "the person has moved")
	runner.free()


func pose(x: float, y: float, z: float) -> PackedFloat32Array:
	return PackedFloat32Array([1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, x, y, z, 1])


func test_hat_follows_the_head_and_fades() -> void:
	var red := box_model("red", Color.RED)
	var hat := {"id": "hat", "type": "model", "model": red, "parent": "head", "scale": 0.3}
	var gift := {
		"id": "gift", "type": "model", "model": red, "position": [0, -30, 0], "scale": 0.1
	}
	var runner := start_scene(scene_with([hat, gift]), solid(GRAY))
	var everything := Rect2i(0, 0, SIZE.x, 60)
	var room := Rect2i(60, 65, 40, 25)
	var result := await settle(runner)
	check_eq(count_red(result, everything), 0, "no face, no hat")
	var gift_size := count_red(result, room)
	check(gift_size > 10, "the room does not wait for a face")
	for side: float in [-1, 1]:
		runner.stage.set_pose(pose(side * 25.0, 5, -60), true)
		result = await settle(runner)
		check(count_red(result, Rect2i(80 if side > 0 else 0, 0, 80, 60)) > 50, "the hat at %s" % side)
		check_eq(count_red(result, Rect2i(0 if side > 0 else 80, 0, 80, 60)), 0, "only there")
		check_eq(count_red(result, room), gift_size, "the gift does not move")

	var runtime := runtime_of(runner)
	var head: SceneObject = runtime.objects["head"]
	runner.stage.set_pose(pose(25, 5, -60), false)
	runtime.advance(0.4)
	check_eq(head.tracked.opacity, 1.0, "visible for half a second")
	runtime.advance(0.12)
	check(head.tracked.opacity > 0.0 and head.tracked.opacity < 1.0, "not at once")
	result = await settle(runner)
	check_eq(count_red(result, everything), 0, "hidden later")
	check_eq(count_red(result, room), gift_size, "the gift stays")
	runner.free()
	DirAccess.remove_absolute(red)


## The centre of everything red.
func red_center(image: Image) -> Vector2:
	var sum := Vector2.ZERO
	var count := 0
	for y in image.get_height():
		for x in image.get_width():
			if is_red(image.get_pixel(x, y)):
				sum += Vector2(x, y)
				count += 1
	check(count > 5, "something red")
	return sum / maxi(count, 1)


## Where the video shows the head, there the hat must be: the person has a red face, and a small
## white box is on it.
func test_hat_stays_on_the_face_of_any_camera() -> void:
	var white := box_model("white", Color.WHITE)
	var size := Vector2i(640, 360)
	var hat := {"id": "hat", "type": "model", "model": white, "parent": "head", "scale": 0.05}
	var at := Vector3(-14, 8, -70)
	var focus := size.y / 2.0 / tan(deg_to_rad(63.0) / 2.0)
	var face := Vector2(size) / 2.0 + Vector2(at.x, -at.y) / -at.z * focus
	var video := solid(GRAY, size)
	var area := Rect2i(Vector2i(face) - Vector2i(30, 30), Vector2i(60, 60))
	video.fill_rect(area, Color.RED)
	for changes: Dictionary in [
		{},
		{"camera": {"position": [30, 5, 60], "rotation": [0, 20, 0], "fov": 45}},
		{"you": {"position": [-30, 20, -10], "scale": 0.5}},
		{"you": {"rotation": [0, 30, 10], "height": 90}},
	]:
		var runner := start_scene(scene_with([hat], changes, {"background": "#0000ff"}), video, size)
		runner.update_mask(mask_packet(person_mask(area, size)))
		runner.stage.set_pose(pose(at.x, at.y, at.z), true)
		var result := await settle(runner)
		var hat_sum := Vector2.ZERO
		var count := 0
		for y in size.y:
			for x in size.x:
				var color := result.get_pixel(x, y)
				if color.r > 0.9 and color.g > 0.9:
					hat_sum += Vector2(x, y)
					count += 1
		check(count > 5, "%s: the hat is visible" % changes)
		var distance := (hat_sum / maxi(count, 1)).distance_to(red_center(result))
		check(distance < 6, "%s: the hat is %.1f px away" % [changes, distance])
		runner.free()
	DirAccess.remove_absolute(white)


func test_children_move_and_hide_with_the_parent() -> void:
	var red := box_model("red", Color.RED)
	var stand := {
		"id": "stand", "type": "light", "energy": 0, "position": [-30, 0, 5], "rotation": [0, 0, 90],
		"scale": 0.5,
	}
	var gift := {
		"id": "gift", "type": "model", "model": red, "parent": "stand", "position": [40, 0, 0],
		"scale": 0.2,
	}
	var runner := start_scene(scene_with([stand, gift]), solid(GRAY))
	var pivot: Node3D = runtime_of(runner).objects["gift"].pivot
	check(pivot.global_position.is_equal_approx(Vector3(-0.3, 0.2, 0.05)), "%s" % pivot.global_position)
	check(is_equal_approx(pivot.global_basis.get_scale().x, 0.1), "scale")
	check(count_red(await settle(runner), Rect2i(Vector2i.ZERO, SIZE)) > 3, "visible")
	update_scene(runner, scene_with([stand.merged({"visible": false}), gift]))
	runtime_of(runner).advance(0.05)
	var opacity: float = runtime_of(runner).objects["gift"].drawn_opacity
	check(opacity > 0.5 and opacity < 1.0, "fades with the parent: %s" % opacity)
	check_eq(count_red(await settle(runner), Rect2i(Vector2i.ZERO, SIZE)), 0, "hidden")

	# The parent becomes the child of its child.
	gift.erase("parent")
	update_scene(runner, scene_with([stand.merged({"parent": "gift"}), gift]))
	check(is_equal_approx(pivot.global_position.x, 0.4), "the gift is free")
	check(runtime_of(runner).objects["gift"].pivot == pivot, "the same node")
	runner.free()
	DirAccess.remove_absolute(red)


func test_light_leaves_the_video() -> void:
	var white := box_model("white", Color(0.8, 0.8, 0.8), true)
	var box := {"id": "box", "type": "model", "model": white, "position": [0, 0, 10], "scale": 0.4}
	var lamp := {
		"id": "lamp", "type": "light", "kind": "point", "color": "#ffa040", "energy": 2,
		"position": [-60, 0, 40],
	}
	var runner := start_scene(scene_with([box], {}, {"ambient": 0.2}), solid(GRAY))
	runner.update_mask(mask_packet(person_mask(Rect2i(0, 0, 160, 90))))
	var dark := await settle(runner)
	update_scene(runner, scene_with([box, lamp], {}, {"ambient": 0.2}))
	var lit := await settle(runner)
	var left := lit.get_pixel(66, 45)
	var right := lit.get_pixel(94, 45)
	check(left.r > dark.get_pixel(66, 45).r + 0.1, "the lamp works: %s" % left)
	check(left.r > left.b + 0.1, "it is warm")
	check(left.r > right.r + 0.02, "the near side is brighter: %s, %s" % [left, right])
	for at: Vector2i in [Vector2i(5, 45), Vector2i(150, 10)]:
		check(is_gray(lit.get_pixelv(at)), "the video is the same")
	for kind: String in ["spot", "directional"]:
		var other := lamp.merged({"kind": kind, "position": [0, 0, 80]}, true)
		update_scene(runner, scene_with([box, other], {}, {"ambient": 0.2}))
		check((await settle(runner)).get_pixel(80, 45).r > dark.get_pixel(80, 45).r + 0.1, kind)
	update_scene(runner, scene_with([box], {}, {"ambient": 1.0}))
	check((await settle(runner)).get_pixel(80, 45).b > dark.get_pixel(80, 45).b + 0.1, "ambient")
	runner.free()
	DirAccess.remove_absolute(white)


func test_animation_does_not_depend_on_the_frame_rate() -> void:
	var red := box_model("red", Color.RED, false, "slide")
	var box := {"id": "box", "type": "model", "model": red, "animation": "slide"}
	var runner := start_scene(scene_with([box]), solid(GRAY))
	var runtime := runtime_of(runner)
	var object: SceneObject = runtime.objects["box"]
	var moved: Node3D = object.content.find_child("Box", true, false)
	var positions: Array[float] = []
	for steps: int in [15, 100]:
		update_scene(runner, scene_with([box.merged({"animation": ""}, true)]))
		check(is_zero_approx(moved.position.x), "stopped at the start")
		update_scene(runner, scene_with([box]))
		for i in steps:
			runtime.advance(2.5 / steps)  # more than one round
		positions.append(moved.position.x)
	check(absf(positions[0] - 0.5) < 0.05, "it plays in a loop: %s" % [positions])
	check(absf(positions[0] - positions[1]) < 0.01, "the same place: %s" % [positions])
	runner.free()
	DirAccess.remove_absolute(red)


func advance(runtime: SceneRuntime, seconds: float, steps: int) -> void:
	for i in steps:
		runtime.advance(seconds / steps)


func test_clip_of_an_event_gives_way_to_the_usual_one() -> void:
	var red := box_model("red", Color.RED, false, "slide")
	var box := {"id": "box", "type": "model", "model": red, "animation": "slide"}
	var runner := start_scene(scene_with([box]), solid(GRAY))
	var runtime := runtime_of(runner)
	var object: SceneObject = runtime.objects["box"]
	var moved: Node3D = object.content.find_child("Box", true, false)
	# A second clip, half a second up.
	var open := Animation.new()
	open.length = 0.5
	var track := open.add_track(Animation.TYPE_POSITION_3D)
	open.track_set_path(track, "Box")
	open.position_track_insert_key(track, 0.0, Vector3.ZERO)
	open.position_track_insert_key(track, 0.5, Vector3(0, 1, 0))
	object._player.get_animation_library("").add_animation("open", open)
	for steps: int in [4, 60]:
		object.restart(true)
		advance(runtime, 0.6, steps)
		check(absf(moved.position.x - 0.6) < 0.01, "the usual clip: %s" % moved.position)
		check_eq(runner.stage.play_once("main", "box", "open"), "", "play")
		advance(runtime, 0.25, steps)
		check(moved.position.distance_to(Vector3(0, 0.5, 0)) < 0.01, "open: %s" % moved.position)
		advance(runtime, 0.5, steps)
		check(moved.position.distance_to(Vector3(0.85, 0, 0)) < 0.01, "goes on: %s" % moved.position)
	check("no clip 'close'" in runner.stage.play_once("main", "box", "close"), "unknown clip")

	update_scene(runner, scene_with([box.merged({"speed": 2.0})]))
	object.restart(true)
	advance(runtime, 0.5, 7)
	check(absf(moved.position.x - 1.0) < 0.01, "twice as fast: %s" % moved.position)

	update_scene(runner, scene_with([box.merged({"play": "event"})]))
	advance(runtime, 0.5, 7)
	check(moved.position.is_zero_approx(), "waits for an event: %s" % moved.position)
	runner.stage.play_once("main", "box", "slide")
	advance(runtime, 5.0, 7)
	check(absf(moved.position.x - 2.0) < 0.01, "stays at the end: %s" % moved.position)

	var once := box.merged({"play": "once"})
	update_scene(runner, scene_with([once.merged({"visible": false})]))
	advance(runtime, 1.0, 7)
	check(moved.position.is_zero_approx(), "hidden: %s" % moved.position)
	for i in 2:
		update_scene(runner, scene_with([once]))
		advance(runtime, 0.5, 7)
		check(absf(moved.position.x - 0.5) < 0.01, "plays when it is shown: %s" % moved.position)
		advance(runtime, 5.0, 7)
		check(absf(moved.position.x - 2.0) < 0.01, "only once: %s" % moved.position)
		update_scene(runner, scene_with([once.merged({"visible": false})]))
		advance(runtime, 1.0, 7)
	runner.free()
	DirAccess.remove_absolute(red)


func test_motions_move_children_and_not_the_fields() -> void:
	var red := box_model("red", Color.RED)
	var ball := {
		"id": "ball", "type": "model", "model": red, "position": [10, 20, 0], "motion": "sway",
		"motion_amount": 30, "motion_period": 2,
	}
	var bow := {"id": "bow", "type": "model", "model": red, "parent": "ball", "position": [0, 10, 0]}
	var title := {
		"id": "title", "type": "text", "text": "Hi", "motion": "bob", "motion_amount": 10,
		"motion_period": 2,
	}
	var scene := scene_with([ball, bow, title])
	var runner := start_scene(scene, solid(GRAY))
	var runtime := runtime_of(runner)
	await settle(runner)  # the size of the frame is known now
	update_scene(runner, scene)
	var saved := runtime.data.duplicate(true)
	var pivot: Node3D = runtime.objects["ball"].pivot
	var child: Node3D = runtime.objects["bow"].pivot
	var flat: Node2D = runtime.objects["title"].pivot
	var rest := flat.position
	for steps: int in [3, 50]:
		runtime.objects["ball"].restart(true)
		runtime.objects["title"].restart(true)
		advance(runtime, 0.5, steps)  # a quarter of the period
		check(absf(pivot.rotation_degrees.z - 30.0) < 0.1, "sway: %s" % pivot.rotation_degrees)
		check(pivot.position.is_equal_approx(Vector3(0.1, 0.2, 0)), "the place is the same")
		var expected := Vector3(0.1, 0.2, 0) + Vector3(0, 0.1, 0).rotated(Vector3.BACK, PI / 6.0)
		check(child.global_position.distance_to(expected) < 0.001, "child: %s" % child.global_position)
		check(absf(flat.position.y - rest.y + SIZE.y * 0.1) < 0.1, "bob: %s" % flat.position)
	for motion: String in ["spin", "pulse", "bob"]:
		update_scene(runner, scene_with([ball.merged({"motion": motion}, true), bow, title]))
		runtime.objects["ball"].restart(true)
		advance(runtime, 0.5, 10)
		match motion:
			"spin":
				check(absf(pivot.rotation_degrees.y - 90.0) < 0.1, "spin: %s" % pivot.rotation_degrees)
			"pulse":
				check(absf(pivot.scale.x - 1.3) < 0.001, "pulse: %s" % pivot.scale)
			"bob":
				check(absf(pivot.position.y - 0.5) < 0.001, "bob: %s" % pivot.position)
	update_scene(runner, scene)
	check_eq(runtime.data, saved, "the fields are the same")
	for i: int in saved["objects"].size():
		check_eq(runtime.data["objects"][i], saved["objects"][i], "object %d" % i)
	runner.free()
	DirAccess.remove_absolute(red)


func test_appearing_goes_back_from_where_it_is() -> void:
	var red := box_model("red", Color.RED)
	for way: String in ["pop", "drop", "fade"]:
		var gift := {
			"id": "gift", "type": "model", "model": red, "appear": way, "appear_time": 0.4,
			"visible": false,
		}
		var runner := start_scene(scene_with([gift]), solid(GRAY))
		var runtime := runtime_of(runner)
		var object: SceneObject = runtime.objects["gift"]
		var place := func() -> Array[float]:
			var pivot: Node3D = object.pivot
			return [object.opacity, pivot.scale.x, pivot.position.y]
		advance(runtime, 1.0, 3)
		check_eq(object.opacity, 0.0, way + " is hidden")
		update_scene(runner, scene_with([gift.merged({"visible": true}, true)]))
		advance(runtime, 0.2, 10)
		var middle: Array[float] = place.call()
		check(str(middle) != "[1.0, 1.0, 0.0]", way + " is on its way")
		update_scene(runner, scene_with([gift]))
		check_eq(place.call(), middle, way + " does not jump")
		advance(runtime, 0.01, 1)
		var after: Array[float] = place.call()
		for i in 3:
			check(absf(after[i] - middle[i]) < 0.1, "%s goes back smoothly: %s" % [way, after])
		advance(runtime, 0.2, 10)
		check_eq(object.opacity, 0.0, way + " is hidden again")
		update_scene(runner, scene_with([gift.merged({"visible": true}, true)]))
		advance(runtime, 0.41, 7)
		check((object.pivot as Node3D).transform.is_equal_approx(Transform3D.IDENTITY), way + " ends")
		check_eq(object.opacity, 1.0, way + " is shown")
		runner.free()
	DirAccess.remove_absolute(red)


## Temporary values change every frame, so they must not touch what stays the same.
func test_temporary_values_lie_over_the_scene() -> void:
	var red := box_model("red", Color.RED)
	var gift := {"id": "gift", "type": "model", "model": red, "visible": false}
	var runner := start_scene(scene_with([gift]), solid(GRAY))
	var runtime := runtime_of(runner)
	var content: Node = runtime.objects["gift"].content
	var values := {"gift": {"visible": true, "scale": 2.0}, "": {"ambient": 0.1}}
	check_eq(runner.stage.set_temporary("main", values), "", "set")
	check(count_red(await settle(runner), Rect2i(Vector2i.ZERO, SIZE)) > 100, "visible")
	check(is_equal_approx(runtime.world.environment.ambient_light_energy, 0.1), "ambient")
	update_scene(runner, scene_with([gift.merged({"position": [1, 0, 0]})]))
	check_eq(runtime.objects["gift"].data["scale"], 2.0, "the saved scene does not remove them")
	check_eq(runtime.objects["gift"].data["position"], [1, 0, 0], "other fields are new")
	check(runner.project.scenes["main"]["objects"][-1]["visible"] == false, "the project is the same")
	check("nothing.glb" in runner.stage.set_temporary("main", {"gift": {"model": "C:/nothing.glb"}}), "file")
	check_eq(runtime.objects["gift"].data["scale"], 2.0, "nothing changes after an error")
	runner.stage.set_temporary("main", {})
	check_eq(count_red(await settle(runner), Rect2i(Vector2i.ZERO, SIZE)), 0, "hidden")
	check(runtime.objects["gift"].content == content, "the same model")
	runner.free()
	DirAccess.remove_absolute(red)


## Red squares, so that they can be counted.
func red_particles(fields: Dictionary = {}) -> Dictionary:
	var path := OS.get_cache_dir().path_join("vtube-red-%d.png" % OS.get_process_id())
	AssetCache.forget(path)  # another test may have had the same name
	var picture := Image.create_empty(16, 16, false, Image.FORMAT_RGBA8)
	picture.fill(Color.RED)
	picture.save_png(path)
	var data := {
		"id": "snow", "type": "particles", "image": path, "position": [0, 0, -60],
		"area": [250, 150, 20], "amount": 400, "size": 5, "spin": 0,
	}
	return data.merged(fields, true)


func test_particles_fall_without_jumps() -> void:
	var size := Vector2i(320, 180)
	var everything := Rect2i(Vector2i.ZERO, size)
	var snow := red_particles()
	var runner := start_scene(scene_with([snow]), solid(GRAY, size), size)
	var runtime := runtime_of(runner)
	var content: SceneParticles = runtime.objects["snow"].content
	var first := await settle(runner)
	check(count_red(first, everything) > 500, "visible: %d" % count_red(first, everything))
	check((await settle(runner)).get_data() != first.get_data(), "they move")

	# Another speed, size or amount changes neither the place nor the picture they are made of.
	var motion: Vector3 = content.get("_motion")
	update_scene(runner, scene_with([snow.merged({"speed": 90, "size": 6, "amount": 300}, true)]))
	check_eq(content.get("_motion"), motion, "no jump")
	check(runtime.objects["snow"].content == content, "the same node")
	runtime.advance(1.0)
	var passed: Vector3 = content.get("_motion") - motion
	check(absf(passed.x - 90.0 / 150.0) < 0.001, "the new speed: %s" % passed)

	# One particle goes down, and up with a negative speed.
	for speed: float in [20.0, -20.0]:
		var one := snow.merged({"amount": 1, "speed": speed, "sway": 0, "size": 30}, true)
		update_scene(runner, scene_with([one]))
		content.set("_motion", Vector3.ZERO)
		runtime.advance(0.0)
		var from := red_center(await draw(runner, "scene"))
		runtime.advance(0.5)
		var way := (red_center(await draw(runner, "scene")) - from).y * signf(speed)
		check(way > 3.0, "speed %s: %s px" % [speed, way])

	# The last round goes on as the first one.
	update_scene(runner, scene_with([snow]))
	var ends: Array[Image] = []
	for round: float in [0.0, SceneParticles.CYCLES]:
		(content.get("_material") as ShaderMaterial).set_shader_parameter("motion", Vector3.ONE * round)
		runner.effects["scene"].passes[1].render_target_update_mode = SubViewport.UPDATE_ONCE
		await RenderingServer.frame_post_draw
		ends.append(runner.effects["scene"].output.get_image())
	var different := 0
	for y in size.y:
		for x in size.x:
			different += int(absf(ends[0].get_pixel(x, y).g - ends[1].get_pixel(x, y).g) > 0.1)
	check(different < 60, "the repeat is seamless: %d" % different)

	for none: Dictionary in [{"amount": 0}, {"visible": false}]:
		update_scene(runner, scene_with([snow.merged(none, true)]))
		check_eq(count_red(await settle(runner), everything), 0, "%s: nothing" % none)
	runner.free()
	DirAccess.remove_absolute(snow["image"])


func test_depth_decides_what_particles_cover() -> void:
	var person := Rect2i(50, 10, 60, 80)
	var inside := person.grow(-4)
	var snow := red_particles()
	var runner := start_scene(scene_with([snow]), solid(GRAY))
	runner.update_mask(mask_packet(person_mask(person)))
	var behind := await settle(runner)
	check_eq(count_red(behind, inside), 0, "behind the person")
	check(count_red(behind, Rect2i(0, 0, 45, 90)) > 50, "in front of the video")
	var near := snow.merged({"position": [0, 0, 20], "area": [150, 90, 10]}, true)
	update_scene(runner, scene_with([near]))
	check(count_red(await settle(runner), inside) > 50, "in front of the person")
	runner.free()
	DirAccess.remove_absolute(snow["image"])


func test_images_and_texts_keep_their_part_of_the_frame() -> void:
	var folder := OS.get_cache_dir()
	var logo := folder.path_join("vtube-logo-%d.png" % OS.get_process_id())
	var picture := Image.create_empty(64, 32, false, Image.FORMAT_RGBA8)
	picture.fill(Color.RED)
	picture.save_png(logo)
	var areas: Array[Rect2] = []
	var white: Array[Rect2] = []
	for size: Vector2i in [Vector2i(1280, 720), Vector2i(1920, 1080)]:
		var scene := scene_with(
			[
				{"id": "text", "type": "text", "text": "Hi", "size": 20, "position": [-40, -30]},
				{"id": "logo", "type": "image", "image": logo, "height": 12, "position": [70, 38]},
				{"id": "small", "type": "image", "image": logo, "parent": "logo", "height": 12,
					"position": [-20, 0], "scale": 0.5},
			]
		)
		var runner := start_scene(scene, solid(Color.BLACK, size), size)
		var result := await settle(runner)
		var red_area := Rect2()
		var white_area := Rect2()
		for y in range(0, size.y, 2):
			for x in range(0, size.x, 2):
				var color := result.get_pixel(x, y)
				var at := Rect2(Vector2(x, y) / size.y, Vector2.ONE * 2.0 / size.y)
				if is_red(color):
					red_area = at if red_area.size == Vector2.ZERO else red_area.merge(at)
				elif color.g > 0.5:
					white_area = at if white_area.size == Vector2.ZERO else white_area.merge(at)
		areas.append(red_area)
		white.append(white_area)
		runner.free()
	# The big one is 24 x 12 with the centre at 70, 38; the small one ends 26 to the left of it.
	var expected := Rect2(1280.0 / 720 / 2 + 0.70 - 0.26, 0.5 - 0.38 - 0.06, 0.26 + 0.12, 0.12)
	for area in areas:
		check(area.position.distance_to(expected.position) < 0.006, "place %s" % area)
		check(area.size.distance_to(expected.size) < 0.006, "size %s" % area)
	check(white[0].position.distance_to(white[1].position) < 0.006, "the text: %s" % [white])
	check(white[0].size.distance_to(white[1].size) < 0.006, "its size: %s" % [white])
	check(white[0].size.y > 0.1 and white[0].get_center().y > 0.7, "it is below: %s" % [white])
	DirAccess.remove_absolute(logo)


## The scene is a pass like the others: it shows the same frame that came from the camera.
func test_scene_adds_no_latency() -> void:
	var runner := start_scene(scene_with([]), solid(GRAY))
	for value: int in [10, 200]:
		runner.update_video(video_packet(solid(Color8(value, value, value))))
		var seen := (await draw(runner, "scene")).get_pixel(5, 5).r8
		check(absi(seen - value) <= 1, "the same frame: %d, %d" % [seen, value])
	runner.free()


func test_scene_does_not_know_the_graph() -> void:
	for file in DirAccess.get_files_at("res://scene"):
		if file.get_extension() != "gd":
			continue
		var text := FileAccess.get_file_as_string("res://scene".path_join(file))
		for word: String in [
			"graph/", "nodes/", "editor/", "Project", "NodeRegistry", "EffectNode", "AppTheme"
		]:
			check(word not in text, "%s mentions %s" % [file, word])


## A red ring around the Y axis as a user file, in metres.
func ring_model(name: String, radius: float, tube: float) -> String:
	var path := OS.get_cache_dir().path_join("vtube-%d-%s.glb" % [OS.get_process_id(), name])
	AssetCache.forget(path)  # another test may have had the same name
	var mesh := TorusMesh.new()
	mesh.inner_radius = radius - tube
	mesh.outer_radius = radius + tube
	var material := StandardMaterial3D.new()
	material.albedo_color = Color.RED
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mesh.material = material
	var root := Node3D.new()
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	root.add_child(instance)
	instance.owner = root
	var document := GLTFDocument.new()
	var state := GLTFState.new()
	document.append_from_scene(root, state)
	check_eq(document.write_to_filesystem(state, path), OK, "write a model")
	root.free()
	return path


## The person is flat, but the plane goes through the middle of the head, so it must hide the same
## parts of a ring around the head as a head with a volume does.
func test_head_hides_the_far_side_of_a_ring() -> void:
	const HEAD := Vector3(0.075, 0.11, 0.09)  # half of its size
	const RADIUS := 0.105
	var size := Vector2i(640, 360)
	var small := size / 2
	var ring := {
		"id": "ring", "type": "model", "model": ring_model("ring", RADIUS, 0.004), "parent": "head",
	}
	var runner := start_scene(scene_with([ring]), solid(GRAY, size), size)
	for angles: Vector3 in [
		Vector3(12, 0, 0), Vector3(-12, 0, 0), Vector3(12, 30, 0), Vector3(12, -60, 0),
		Vector3(30, 75, 0), Vector3(30, 0, 0), Vector3(-25, 40, 0), Vector3(10, 0, 25),
	]:
		var basis := Basis.from_euler(angles * (PI / 180.0))
		var matrix := pose(0, 0, -50)
		for column in 3:
			for row in 3:
				matrix[column * 4 + row] = basis[column][row]
		runner.stage.set_pose(matrix, true)
		await settle(runner)
		var camera: Camera3D = runner.effects["scene"].get("_cameras")[1]
		var place: Transform3D = runtime_of(runner).objects["head"].pivot.global_transform
		# Everything in the space where the head is a ball of size 1.
		var to_ball := Transform3D(Basis.from_scale(HEAD), Vector3.ZERO).affine_inverse()
		to_ball *= place.affine_inverse()
		var eye := to_ball * camera.global_position
		var mask := Image.create_empty(small.x, small.y, false, Image.FORMAT_R8)
		for y in small.y:
			for x in small.x:
				var at := to_ball * camera.project_position((Vector2(x, y) + Vector2.ONE / 2) * 2, 1.0)
				if Geometry3D.segment_intersects_sphere(
					eye, eye + (at - eye) * 3.0, Vector3.ZERO, 1.0
				).size() > 0:
					mask.set_pixel(x, y, Color.WHITE)
		runner.update_mask(mask_packet(mask))
		var result := await settle(runner)
		var seen := 0
		var hidden := 0
		var wrong := 0
		for i in 120:
			var angle := TAU * i / 120.0
			var point := place * (Vector3(sin(angle), 0, cos(angle)) * RADIUS)
			var pixel := Vector2i(camera.unproject_position(point))
			# Not at the soft edge of the person.
			var near := mask.get_region(Rect2i(pixel / 2 - Vector2i(3, 3), Vector2i(7, 7)))
			var levels := near.get_data()
			if levels.count(0) not in [0, levels.size()]:
				continue
			var is_hidden := Geometry3D.segment_intersects_sphere(
				eye, to_ball * point, Vector3.ZERO, 1.0
			).size() > 0
			hidden += int(is_hidden)
			seen += int(not is_hidden)
			wrong += int(is_red(result.get_pixelv(pixel)) == is_hidden)
		print("  ring at %s: %d seen, %d hidden, %d wrong" % [angles, seen, hidden, wrong])
		check(seen > 20 and hidden > 10, "%s: both sides are checked" % angles)
		check_eq(wrong, 0, "%s: points on the wrong side of the head" % angles)
	runner.free()
	DirAccess.remove_absolute(ring["model"])


func test_heads_of_mediapipe_are_in_metres() -> void:
	var transform := TrackedPlace.matrix_to_transform(pose(10, 5, -50))
	check(transform.origin.is_equal_approx(Vector3(0.1, 0.05, -0.5)), "centimetres to metres")


func test_beard_leaves_the_eyes_and_the_mouth_open() -> void:
	var size := Vector2i(640, 360)
	var beard := {
		"id": "beard", "type": "model", "model": "builtin:hats/santa_beard.glb", "parent": "head"
	}
	var runner := start_scene(scene_with([beard], {}, {"ambient": 1}), solid(Color.BLACK, size), size)
	runner.stage.set_pose(pose(0, 0, -50), true)
	var result := await settle(runner)
	var camera: Camera3D = runner.effects["scene"].get("_cameras")[1]
	var head: Node3D = runtime_of(runner).objects["head"].pivot
	# Points of the canonical face of MediaPipe, in centimetres.
	var points := {
		"chin": [Vector3(0, -9.4, 4.3), true],
		"left jaw": [Vector3(-5.9, -6.2, -0.6), true],
		"right jaw": [Vector3(5.9, -6.2, -0.6), true],
		"left moustache": [Vector3(-2, -3.2, 6), true],
		"right moustache": [Vector3(2, -3.2, 6), true],
		"mouth": [Vector3(0, -4.6, 5.4), false],
		"nose": [Vector3(0, -1.1, 7.5), false],
		"left eye": [Vector3(-3, 2.5, 3.5), false],
		"right eye": [Vector3(3, 2.5, 3.5), false],
	}
	for name: String in points:
		var at := camera.unproject_position(head.global_transform * (points[name][0] / 100.0))
		check_eq(result.get_pixelv(Vector2i(at)).g > 0.3, points[name][1], "%s is covered" % name)
	runner.free()


## A picture file for an Image node. The caller removes it.
func image_file(name: String, image: Image) -> String:
	var path := OS.get_cache_dir().path_join("vtube-%d-%s.png" % [OS.get_process_id(), name])
	AssetCache.forget(path)  # another test may have had the same name
	check_eq(image.save_png(path), OK, "write a picture")
	return path


func image_node(id: String, path: String, fit := "cover") -> Dictionary:
	return {"id": id, "type": "ImageSource", "params": {"image": path, "fit": fit}}


func filled(color: Color, size: Vector2i = SIZE) -> Image:
	var image := Image.create_empty(size.x, size.y, false, Image.FORMAT_RGBA8)
	image.fill(color)
	return image


func is_near(a: Color, b: Color, levels := 2) -> bool:
	for i in 4:
		if absf(a[i] - b[i]) * 255.0 > levels + 0.5:
			return false
	return true


## What the W3C calls "compositing and blending", the result is multiplied by alpha.
static func blended(below: Color, above: Color, mode: String, opacity: float) -> Color:
	var a := above.a * opacity
	var result := Color(0, 0, 0, a + below.a * (1.0 - a))
	for i in 3:
		var mixed: float = {
			"normal": above[i],
			"add": minf(1.0, below[i] + above[i]),
			"multiply": below[i] * above[i],
			"screen": below[i] + above[i] - below[i] * above[i],
		}[mode]
		result[i] = (
			above[i] * a * (1.0 - below.a) + below[i] * below.a * (1.0 - a) + mixed * a * below.a
		)
	return result


func test_blend_modes() -> void:
	for pair: Array in [
		[Color8(200, 100, 50), Color8(50, 150, 250)],
		[Color8(200, 100, 50), Color8(50, 150, 250, 102)],
		[Color8(200, 100, 50, 102), Color8(50, 150, 250)],
		[Color8(200, 100, 50, 153), Color8(50, 150, 250, 102)],
		[Color8(200, 100, 50), Color(0, 0, 0, 0)],
		[Color(0, 0, 0, 0), Color8(50, 150, 250, 102)],
	]:
		var low := image_file("low", filled(pair[0]))
		var high := image_file("high", filled(pair[1]))
		for mode: String in ["normal", "add", "multiply", "screen"]:
			for opacity: float in [0.0, 0.5, 1.0]:
				var blend := {
					"id": "blend", "type": "Blend", "params": {"mode": mode, "opacity": opacity}
				}
				var runner := start(
					[image_node("low", low), image_node("high", high), blend],
					[link("low.video", "blend.video"), link("high.video", "blend.overlay")]
				)
				var color := (await draw(runner, "blend")).get_pixel(80, 45)
				var expected := blended(pair[0], pair[1], mode, opacity)
				check(is_near(color, expected), "%s %s %s: %s, not %s" % [pair, mode, opacity, color, expected])
				runner.free()
		DirAccess.remove_absolute(low)
		DirAccess.remove_absolute(high)


func test_blend_puts_the_person_over_a_picture() -> void:
	var path := image_file("room", filled(Color.BLUE))
	var nodes := [
		{"id": "cam", "type": "CameraSource"},
		{"id": "mask", "type": "PersonMask"},
		image_node("image", path),
		{"id": "blend", "type": "Blend", "params": {"feather": 0.3}},
		{"id": "view", "type": "Output"},
	]
	var links := [
		link("cam.video", "mask.video"),
		link("image.video", "blend.video"),
		link("cam.video", "blend.overlay"),
		link("mask.mask", "blend.mask"),
		link("blend.video", "view.video"),
	]
	var runner := start(nodes, links)
	runner.update_video(video_packet(solid(Color.RED)))
	check(is_blue((await draw(runner, "blend")).get_pixel(80, 45)), "no mask yet, no room")
	# From 0 on the left to 255 on the right.
	var mask := Image.create_empty(SIZE.x, SIZE.y, false, Image.FORMAT_R8)
	for x in SIZE.x:
		mask.fill_rect(Rect2i(x, 0, 1, SIZE.y), Color(x / 159.0, 0, 0))
	runner.update_mask(mask_packet(mask))
	var result := await draw(runner, "blend")
	check(is_blue(result.get_pixel(20, 45)), "the picture")
	check(is_red(result.get_pixel(140, 45)), "the person")
	check(is_near(result.get_pixel(80, 45), Color(0.5, 0, 0.5), 4), "a soft edge")
	check_eq(result.get_pixel(80, 45).a8, 255, "opaque")
	var soft := smoothstep(0.2, 0.8, 60 / 159.0)
	check(is_near(result.get_pixel(60, 45), Color(soft, 0, 1.0 - soft), 4), "its width is `feather`")
	runner.free()

	runner = start(nodes, links.filter(func(it: Dictionary) -> bool: return it["to"][1] != "mask"))
	runner.update_video(video_packet(solid(Color.RED)))
	check(is_red((await draw(runner, "blend")).get_pixel(20, 45)), "without a mask all of it")
	runner.free()

	nodes[3]["muted"] = true
	runner = start(nodes, links)
	runner.update_video(video_packet(solid(Color.RED)))
	runner.render()
	await RenderingServer.frame_post_draw
	var shown := runner.input_texture(runner.project.nodes["view"]).get_image()
	check(is_blue(shown.get_pixel(80, 45)), "muted: only the lower layer")
	runner.free()
	DirAccess.remove_absolute(path)


## Quarters of different colours, so that every crop and margin can be seen.
func test_image_fits_the_frame() -> void:
	for size: Vector2i in [Vector2i(90, 180), Vector2i(360, 90)]:
		var picture := filled(Color.RED, size)
		picture.fill_rect(Rect2i(size / 4, size / 2), Color.GREEN)
		var path := image_file("fit", picture)
		for fit: String in ["cover", "contain"]:
			var runner := start([image_node("image", path, fit)], [])
			var result := await draw(runner, "image")
			var scales := Vector2(SIZE) / Vector2(size)
			var scale := maxf(scales.x, scales.y) if fit == "cover" else minf(scales.x, scales.y)
			var wrong := 0
			for y in SIZE.y:
				for x in SIZE.x:
					var at := (Vector2(x, y) + Vector2.ONE / 2 - Vector2(SIZE) / 2) / scale / Vector2(size)
					var expected := Color.RED
					if maxf(absf(at.x), absf(at.y)) > 0.5:
						expected = Color(0, 0, 0, 0)
					elif maxf(absf(at.x), absf(at.y)) < 0.25:
						expected = Color.GREEN
					# The borders themselves are soft.
					var from_border := INF
					for part: float in [absf(at.x), absf(at.y)]:
						from_border = minf(from_border, minf(absf(part - 0.25), absf(part - 0.5)))
					if from_border > 0.04 and not is_near(result.get_pixel(x, y), expected):
						wrong += 1
			check_eq(wrong, 0, "%s %s" % [size, fit])
			runner.free()
		DirAccess.remove_absolute(path)


func test_image_keeps_transparency_without_a_fringe() -> void:
	# The empty place has a hidden colour, as pictures from editors often do.
	var picture := filled(Color(0, 1, 0, 0), Vector2i(1000, 563))
	picture.fill_rect(Rect2i(0, 0, 503, 563), Color.WHITE)
	picture.fill_rect(Rect2i(0, 0, 200, 563), Color(1, 1, 1, 0.5))
	var path := image_file("fringe", picture)
	var runner := start([image_node("image", path)], [])
	var result := await draw(runner, "image")
	check(is_near(result.get_pixel(10, 45), Color(0.5, 0.5, 0.5, 0.5)), "half transparent")
	check(is_near(result.get_pixel(150, 45), Color(0, 0, 0, 0)), "empty: %s" % result.get_pixel(150, 45))
	for x in SIZE.x:
		var color := result.get_pixel(x, 45)
		check(absi(color.g8 - color.a8) <= 1 and absi(color.r8 - color.a8) <= 1, "white at %d: %s" % [x, color])
	runner.free()
	DirAccess.remove_absolute(path)


## A soft person, tilted edges of models, a half transparent picture and a text over nothing.
func test_transparent_scene_keeps_its_colors() -> void:
	var size := Vector2i(320, 180)
	var red := box_model("red", Color.RED)
	var gray := box_model("gray", Color(0.6, 0.6, 0.6))
	var logo := image_file("half", filled(Color(0.2, 0.6, 0.9, 0.5), Vector2i(32, 32)))
	var solid_objects := [
		{"id": "a", "type": "model", "model": red, "position": [50, 0, -40], "rotation": [20, 30, 10]},
		{"id": "b", "type": "model", "model": gray, "position": [-60, 0, -40], "rotation": [20, 30, 10]},
	]
	var flat_objects := [
		{"id": "text", "type": "text", "text": "Hello", "size": 20, "position": [-40, -30]},
		{"id": "logo", "type": "image", "image": logo, "height": 20, "position": [50, 30]},
	]
	var mask := Image.create_empty(64, 36, false, Image.FORMAT_R8)
	for x in 64:
		mask.fill_rect(Rect2i(x, 0, 1, 36), Color(1.0 - absf(x - 32) / 20.0, 0, 0))
	for is_flat: bool in [false, true]:
		for background: String in ["#000000", "#808080", "#ffffff", "#2060c0"]:
			var objects := flat_objects if is_flat else solid_objects
			var changes := {"you": {"visible": not is_flat}}
			var runner := start_scene(
				scene_with(objects, changes, {"background": background}), pattern(size), size
			)
			runner.update_mask(mask_packet(mask))
			var expected := await settle(runner)
			check_eq(expected.get_pixel(0, 0).a8, 255, "a color is opaque")
			update_scene(runner, scene_with(objects, changes, {"background": "transparent"}))
			var layer := await settle(runner)
			check(is_near(layer.get_pixel(0, 0), Color(0, 0, 0, 0), 0), "nothing in the corner")
			# The engine mixes 3D objects in linear space, images and texts in sRGB.
			var soft := 0
			var worst := 0
			for y in size.y:
				for x in size.x:
					var color := layer.get_pixel(x, y)
					soft += int(color.a8 > 0 and color.a8 < 255)
					var wanted := expected.get_pixel(x, y)
					var mixed := over(color, Color(background), not is_flat)
					# Fainter pixels have too few levels to tell their color.
					if color.a > 0.0 and color.a < 0.1:
						continue
					for i in 3:
						worst = maxi(worst, absi(roundi(mixed[i] * 255.0) - roundi(wanted[i] * 255.0)))
			check(soft > 200, "soft edges: %d" % soft)
			check(worst <= 4, "flat %s on %s: %d levels" % [is_flat, background, worst])
			runner.free()
	for path: String in [red, gray, logo]:
		DirAccess.remove_absolute(path)


static func over(layer: Color, below: Color, is_linear: bool) -> Color:
	if layer.a == 0.0:
		return below
	var own := Color(layer.r / layer.a, layer.g / layer.a, layer.b / layer.a).clamp()
	if is_linear:
		return below.srgb_to_linear().lerp(own.srgb_to_linear(), layer.a).linear_to_srgb()
	return below.lerp(own, layer.a)


## A gray thing over the same gray must disappear, whatever its edges are.
func test_transparent_scene_has_no_halo_after_blend() -> void:
	var size := Vector2i(320, 180)
	var red := box_model("red", Color.RED)
	var mask := Image.create_empty(64, 36, false, Image.FORMAT_R8)
	for x in 64:
		mask.fill_rect(Rect2i(x, 0, 1, 36), Color(1.0 - absf(x - 32) / 20.0, 0, 0))
	var box := {"id": "a", "type": "model", "model": red, "position": [0, 0, 5], "rotation": [20, 30, 10], "scale": 0.4}
	for color: Color in [GRAY, Color.RED, Color.WHITE]:
		var path := image_file("below", filled(color, size))
		var runner := start(
			[
				{"id": "cam", "type": "CameraSource"},
				{"id": "mask", "type": "PersonMask"},
				{"id": "scene", "type": "SceneRender", "params": {"scene": "main"}},
				image_node("image", path),
				{"id": "blend", "type": "Blend"},
			],
			[
				link("cam.video", "mask.video"),
				link("cam.video", "scene.video"),
				link("mask.mask", "scene.mask"),
				link("image.video", "blend.video"),
				link("scene.video", "blend.overlay"),
			],
			size,
			[scene_with([box] if color == Color.RED else [], {}, {"background": "transparent"})]
		)
		var opaque := Image.create_empty(size.x, size.y, false, Image.FORMAT_RGB8)
		opaque.fill(color)
		runner.update_video(video_packet(opaque))
		runner.update_mask(mask_packet(mask))
		await settle(runner)
		var result := await draw(runner, "blend")
		check_eq(result.get_pixel(80, 45).a8, 255, "opaque")
		var difference := largest_difference(result, opaque)
		check(difference <= 2, "%s: %d levels" % [color, difference])
		runner.free()
		DirAccess.remove_absolute(path)
	DirAccess.remove_absolute(red)


## The background is a parameter: the passes and the animations stay.
func test_background_changes_in_place() -> void:
	var snow := red_particles()
	var runner := start_scene(scene_with([snow]), solid(GRAY))
	var output := (runner.effects["scene"] as EffectNode).output
	var content: SceneParticles = runtime_of(runner).objects["snow"].content
	await settle(runner)
	for background: String in ["transparent", "video", "transparent", "#0000ff"]:
		var motion: Vector3 = content.get("_motion")
		update_scene(runner, scene_with([snow], {}, {"background": background}))
		var corner := (await draw(runner, "scene")).get_pixel(0, 0)
		var expected: Color = {"transparent": Color(0, 0, 0, 0), "video": GRAY}.get(background, Color.BLUE)
		check(is_near(corner, expected) or corner.r > 0.3 and corner.g < 0.5, "%s: %s" % [background, corner])
		check(runner.effects["scene"].output == output, "the same texture")
		check(runtime_of(runner).objects["snow"].content == content, "the same objects")
		var passed: Vector3 = content.get("_motion") - motion
		check(passed.x >= 0.0 and passed.x < 0.5, "the snow goes on: %s" % passed)
		var is_used: bool = runner.effects["scene"].needs_pass(runner.effects["scene"].passes[0])
		check_eq(is_used, background == "transparent", "an extra pass only when it is needed")
	runner.free()
	DirAccess.remove_absolute(snow["image"])


func test_blur_of_transparent_video_is_opaque() -> void:
	var path := image_file("tall", filled(Color.WHITE, Vector2i(30, 90)))
	var runner := start(
		[
			{"id": "cam", "type": "CameraSource"},
			{"id": "mask", "type": "PersonMask"},
			image_node("image", path, "contain"),
			{"id": "blur", "type": "BackgroundBlur"},
		],
		[
			link("cam.video", "mask.video"),
			link("image.video", "blur.video"),
			link("mask.mask", "blur.mask"),
		]
	)
	var result := await draw(runner, "blur")
	check(is_near(result.get_pixel(5, 45), Color.BLACK), "black where nothing is")
	check(is_near(result.get_pixel(80, 45), Color.WHITE), "white: %s" % result.get_pixel(80, 45))
	runner.free()
	DirAccess.remove_absolute(path)


## Gray levels of a mask that a logic node makes from two masks: a is the left half and b is the top.
func logic_levels(nodes: Array, links: Array, id: String) -> Array:
	var all := [{"id": "cam", "type": "CameraSource"}, {"id": "a", "type": "PersonMask"}]
	var runner := start(all + nodes, [link("cam.video", "a.video")] + links)
	runner.update_mask(mask_packet(person_mask(Rect2i(0, 0, 80, 90))))
	var image := await draw(runner, id)
	runner.free()
	return [image.get_pixel(20, 45).r8, image.get_pixel(140, 45).r8]


func test_mask_logic() -> void:
	var invert := {"id": "not", "type": "MaskInvert"}
	var to_invert := link("a.mask", "not.mask")
	check_eq(await logic_levels([invert], [to_invert], "not"), [0, 255], "inverted")
	# With the opposite mask as the second one: the left half, then the right one.
	var expected := {"and": [0, 0], "or": [255, 255], "subtract": [255, 0], "xor": [255, 255]}
	for mode: String in expected:
		var both := {"id": "both", "type": "MaskCombine", "params": {"mode": mode}}
		var links := [to_invert, link("a.mask", "both.mask"), link("not.mask", "both.other")]
		check_eq(await logic_levels([invert, both], links, "both"), expected[mode], mode)
	# With itself.
	expected = {"and": [255, 0], "or": [255, 0], "subtract": [0, 0], "xor": [0, 0]}
	for mode: String in expected:
		var both := {"id": "both", "type": "MaskCombine", "params": {"mode": mode}}
		var links := [link("a.mask", "both.mask"), link("a.mask", "both.other")]
		check_eq(await logic_levels([both], links, "both"), expected[mode], mode + " with itself")


func test_previews_pass_everything_on() -> void:
	var runner := start(
		[
			{"id": "cam", "type": "CameraSource"},
			{"id": "mask", "type": "PersonMask"},
			{"id": "seen", "type": "VideoPreview"},
			{"id": "seen_mask", "type": "MaskPreview"},
		],
		[
			link("cam.video", "mask.video"),
			link("cam.video", "seen.video"),
			link("mask.mask", "seen_mask.mask"),
		]
	)
	check_eq(Array(runner.project.analyses()), ["mask"], "a preview alone needs the mask")
	# The top and the bottom quarters of a square camera frame are cut off.
	var size := Vector2i(160, 180)
	runner.update_video(video_packet(solid(Color.GREEN, size)))
	runner.update_mask(mask_packet(person_mask(Rect2i(0, 0, 160, 60), size)))
	check((await draw(runner, "seen")).get_pixel(5, 5).is_equal_approx(Color.GREEN), "the video")
	check_eq(runner.effects["seen"].output, runner.effects["cam"].output, "without a copy")
	check_eq(runner.effects["seen_mask"].output, runner.effects["mask"].output, "the same mask")
	var view: Image = runner.effects["seen_mask"].view.get_image()
	check_eq([view.get_pixel(80, 8).r8, view.get_pixel(80, 22).r8], [255, 0], "cut like the video")
	runner.free()


func color_node(params: Dictionary) -> Dictionary:
	return {"id": "fill", "type": "ColorSource", "params": params}


func test_color_source() -> void:
	var runner := start([color_node({"color": "#336699"})], [])
	var image := await draw(runner, "fill")
	for point: Vector2i in [Vector2i(0, 0), Vector2i(80, 45), Vector2i(159, 89)]:
		check_eq(image.get_pixel(point.x, point.y).to_html(false), "336699", "solid at %s" % point)
	runner.free()
	# From black on the left to white on the right: no step larger than two levels.
	var params := {"fill": "linear", "color": "#000000", "color_2": "#ffffff", "angle": 0.0}
	runner = start([color_node(params)], [], Vector2i(512, 16))
	image = await draw(runner, "fill")
	var worst := 0
	for x in range(1, 512):
		var step := image.get_pixel(x, 8).r8 - image.get_pixel(x - 1, 8).r8
		check(step >= -1, "the gradient goes one way, at %d" % x)
		worst = maxi(worst, absi(step))
	check(worst <= 2, "steps of %d levels" % worst)
	check(image.get_pixel(0, 8).r8 <= 2 and image.get_pixel(511, 8).r8 >= 253, "end to end")
	runner.free()
	params = {"fill": "radial", "color": "#ffffff", "color_2": "#000000", "radius": 0.5}
	runner = start([color_node(params)], [])
	image = await draw(runner, "fill")
	check(image.get_pixel(80, 45).r8 >= 250, "white in the center")
	check(image.get_pixel(0, 0).r8 <= 3, "black in the corners")
	runner.free()


func correction(params: Dictionary, picture: Image) -> Image:
	var path := image_file("correction", picture)
	var node := {"id": "fix", "type": "ColorCorrection", "params": params}
	var runner := start([image_node("image", path), node], [link("image.video", "fix.video")])
	var result := await draw(runner, "fix")
	runner.free()
	DirAccess.remove_absolute(path)
	return result


func test_color_correction_defaults_keep_the_picture() -> void:
	var picture := pattern(SIZE)
	var result := await correction({}, picture)
	check(largest_difference(result, picture) <= 1, "defaults change the picture")


func test_color_correction_operations() -> void:
	var warm := Color8(220, 170, 110)
	var cold := (await correction({"temperature": -1.0}, solid(warm))).get_pixel(80, 45)
	check(cold.r - cold.b < warm.r - warm.b - 0.1, "colder: %s" % cold)
	var dark := (await correction({"exposure": -1.0}, solid(warm))).get_pixel(80, 45)
	check(dark.r < warm.r - 0.1 and dark.b < warm.b, "darker: %s" % dark)
	var gray := (await correction({"saturation": 0.0}, solid(warm))).get_pixel(80, 45)
	check(absf(gray.r - gray.b) < 0.01 and absf(gray.r - gray.g) < 0.01, "gray: %s" % gray)
	var turned := (await correction({"hue": 120.0}, solid(Color.RED))).get_pixel(80, 45)
	check(turned.g > 0.9 and turned.r < 0.1 and turned.b < 0.1, "red turns green: %s" % turned)
	var flat := (await correction({"contrast": 0.0}, solid(warm))).get_pixel(80, 45)
	check(is_near(flat, Color(0.5, 0.5, 0.5), 2), "no contrast is middle gray: %s" % flat)
	var light := (await correction({"gamma": 2.0}, solid(Color(0.25, 0.25, 0.25)))).get_pixel(80, 45)
	check(absf(light.r - 0.5) < 0.01, "gamma 2 takes 0.25 to 0.5: %s" % light)


func test_color_correction_follows_the_mask() -> void:
	var path := image_file("room", filled(Color8(200, 200, 200)))
	var nodes := [
		{"id": "cam", "type": "CameraSource"},
		{"id": "mask", "type": "PersonMask"},
		{"id": "not", "type": "MaskInvert"},
		image_node("image", path),
		{"id": "fix", "type": "ColorCorrection", "params": {"exposure": -2.0, "feather": 0.01}},
	]
	var links := [
		link("cam.video", "mask.video"),
		link("mask.mask", "not.mask"),
		link("image.video", "fix.video"),
		link("not.mask", "fix.mask"),
	]
	var runner := start(nodes, links)
	runner.update_video(video_packet(solid(Color.RED)))
	runner.update_mask(mask_packet(person_mask(Rect2i(0, 0, 80, 90))))
	var result := await draw(runner, "fix")
	check_eq(result.get_pixel(20, 45).r8, 200, "the person stays")
	check(result.get_pixel(140, 45).r8 < 120, "the background is darker")
	runner.free()
	DirAccess.remove_absolute(path)


func cube_file(name: String, text: String) -> String:
	var path := OS.get_cache_dir().path_join("vtube-%d-%s.cube" % [OS.get_process_id(), name])
	AssetCache.forget(path)  # another test may have had the same name
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()
	return path


## A table of the given size that gives what `function` makes of each color.
static func cube_text(size: int, function: Callable) -> String:
	var lines := PackedStringArray(["TITLE \"test\"", "LUT_3D_SIZE %d" % size])
	for b in size:
		for g in size:
			for r in size:
				var color: Color = function.call(Color(r, g, b) / (size - 1.0))
				lines.append("%f %f %f" % [color.r, color.g, color.b])
	return "\n".join(lines) + "\n"


func lut_result(text: String, strength: float, picture: Image) -> Image:
	var table := cube_file("table", text)
	var image := image_file("lut", picture)
	var node := {"id": "lut", "type": "ApplyLut", "params": {"lut": table, "strength": strength}}
	var runner := start([image_node("image", image), node], [link("image.video", "lut.video")])
	var result := await draw(runner, "lut")
	runner.free()
	DirAccess.remove_absolute(table)
	DirAccess.remove_absolute(image)
	return result


func test_lut() -> void:
	var picture := pattern(SIZE)
	var same := cube_text(17, func(color: Color) -> Color: return color)
	check(largest_difference(await lut_result(same, 1.0, picture), picture) <= 2, "identity")
	var negative := cube_text(2, func(color: Color) -> Color: return Color.WHITE - color)
	var color := (await lut_result(negative, 1.0, solid(Color8(200, 100, 50)))).get_pixel(80, 45)
	check(is_near(color, Color8(55, 155, 205), 2), "negative: %s" % color)
	color = (await lut_result(negative, 0.5, solid(Color8(200, 100, 50)))).get_pixel(80, 45)
	check(is_near(color, Color8(128, 128, 128), 2), "half way: %s" % color)


func key_levels(params: Dictionary, picture: Image, points: Array[Vector2i]) -> Array:
	var path := image_file("screen", picture)
	var node := {"id": "key", "type": "ColorKey", "params": params}
	var runner := start([image_node("image", path), node], [link("image.video", "key.video")])
	var result := await draw(runner, "key")
	runner.free()
	DirAccess.remove_absolute(path)
	return points.map(func(point: Vector2i) -> int: return result.get_pixel(point.x, point.y).r8)


func test_color_key() -> void:
	# A green screen with its shadow on the left and a person in the middle.
	var picture := solid(Color8(0, 177, 64))
	picture.fill_rect(Rect2i(0, 0, 30, 90), Color8(0, 80, 30))
	picture.fill_rect(Rect2i(60, 20, 40, 70), Color8(224, 172, 138))
	var points: Array[Vector2i] = [Vector2i(140, 45), Vector2i(10, 45), Vector2i(80, 50)]
	check_eq(await key_levels({}, picture, points), [0, 0, 255], "the person is selected")
	check_eq(
		await key_levels({"invert": false}, picture, points), [255, 255, 0], "the screen is selected"
	)


func test_color_key_has_no_wait_for_the_tracker() -> void:
	var path := image_file("screen", solid(Color8(0, 177, 64)))
	var runner := start(
		[image_node("image", path), {"id": "key", "type": "ColorKey"}, {"id": "not", "type": "MaskInvert"}],
		[link("image.video", "key.video"), link("key.mask", "not.mask")]
	)
	runner.forget_mask()
	check_eq((await draw(runner, "not")).get_pixel(80, 45).r8, 255, "inverted at once")
	runner.free()
	DirAccess.remove_absolute(path)


## The template as it is drawn for this face, over a video of one color.
func draw_avatar(tilt: float, face: Dictionary, size := Vector2i(640, 360)) -> Image:
	const Faces := preload("res://tests/test_tracking.gd")
	var data: Dictionary = JSON.parse_string(
		FileAccess.get_file_as_string("res://templates/avatar-2d.vtube")
	)
	var runner := start(data["nodes"], data["links"], size, data["scenes"])
	runner.update_video(video_packet(solid(Color(1, 0, 1), size)))
	var tracking := Tracking.new()
	for i in 30:
		tracking.receive_pose(Faces.matrix(0, 0, tilt), true)
		tracking.receive_expression(Faces.movements(face), true)
		tracking.advance(i / 30.0)
	var links := LinkHost.new(tracking)
	runtime_of(runner).set_temporary(links.evaluate(runner.project.scenes["main"]))
	await settle(runner)
	var image := await draw(runner, "scene")
	runner.free()
	return image


## How many pixels of a part of the frame (in percent of its height from the centre) look like this.
static func count_near(image: Image, area: Rect2, color: Color) -> int:
	var percent := image.get_height() / 100.0
	var found := 0
	var middle := Vector2(image.get_size()) / 2.0
	for y in range(int(middle.y + area.position.y * percent), int(middle.y + area.end.y * percent)):
		for x in range(int(middle.x + area.position.x * percent), int(middle.x + area.end.x * percent)):
			var pixel := image.get_pixel(x, y)
			var away := Vector3(pixel.r - color.r, pixel.g - color.g, pixel.b - color.b)
			if away.length() < 0.12:
				found += 1
	return found


func test_avatar_template() -> void:
	const MOUTH := Rect2(-8, 2, 16, 14)
	const EYES := Rect2(-14, -8, 28, 12)
	var calm := await draw_avatar(0, {})
	var talking := await draw_avatar(0, {"jawOpen": 0.7})
	var blinking := await draw_avatar(0, {"eyeBlinkLeft": 0.7, "eyeBlinkRight": 0.7})
	var leaning := await draw_avatar(25, {})
	var red := Color("#8c2f3f")
	check(count_near(calm, MOUTH, red) == 0, "a closed mouth")
	check(count_near(talking, MOUTH, red) > 20, "an open mouth: %d" % count_near(talking, MOUTH, red))
	var white := count_near(calm, EYES, Color.WHITE)
	check(white > 20 and count_near(blinking, EYES, Color.WHITE) < white / 5.0, "eyes: %d" % white)
	# The hair leans to the right, clockwise.
	var hair := Color("#5a3a5e")
	var right := Rect2(4, -34, 40, 22)
	check(count_near(leaning, right, hair) > count_near(calm, right, hair) * 1.2, "the head leans")
	for image: Image in [calm, talking, blinking, leaning]:
		check_eq(count_near(image, Rect2(-88, -50, 176, 100), Color(1, 0, 1)), 0, "no video is seen")


## Gray levels of a shape mask at points of a frame of 160x90.
func shape_levels(params: Dictionary, points: Array[Vector2i]) -> Array:
	var runner := start([{"id": "shape", "type": "ShapeMask", "params": params}], [])
	var result := await draw(runner, "shape")
	runner.free()
	return points.map(func(point: Vector2i) -> int: return result.get_pixel(point.x, point.y).r8)


func test_shape_mask() -> void:
	# The middle, then a corner of the box around the shape, then a corner of the frame.
	var points: Array[Vector2i] = [Vector2i(80, 45), Vector2i(43, 25), Vector2i(3, 3)]
	var params := {"shape": "rectangle", "size": [0.5, 0.5], "softness": 0.0}
	check_eq(await shape_levels(params, points), [255, 255, 0], "rectangle")
	params["invert"] = true
	check_eq(await shape_levels(params, points), [0, 0, 255], "inverted")
	params = {"shape": "ellipse", "size": [0.5, 0.5], "softness": 0.0}
	check_eq(await shape_levels(params, points), [255, 0, 0], "ellipse")
	params = {"shape": "rectangle", "size": [0.5, 0.1], "softness": 0.0, "angle": 90.0}
	points = [Vector2i(80, 10), Vector2i(110, 45)]
	check_eq(await shape_levels(params, points), [255, 0], "turned without a change of proportions")
	params = {"shape": "rectangle", "center": [0.25, 0.5], "size": [0.2, 0.2], "softness": 0.0}
	points = [Vector2i(40, 45), Vector2i(80, 45)]
	check_eq(await shape_levels(params, points), [255, 0], "moved")
	params = {"shape": "gradient", "softness": 1.0}
	points = [Vector2i(80, 1), Vector2i(80, 45), Vector2i(80, 88)]
	var levels := await shape_levels(params, points)
	check(levels[0] > 245 and absi(levels[1] - 127) < 5 and levels[2] < 10, "gradient: %s" % [levels])


## A camera of other proportions is cropped, and the shape must stay where it is in the output.
func test_shape_mask_is_placed_in_the_output() -> void:
	var shape := {"shape": "rectangle", "center": [0.25, 0.5], "size": [0.5, 1.0], "softness": 0.0}
	var runner := start(
		[
			{"id": "cam", "type": "CameraSource"},
			{"id": "shape", "type": "ShapeMask", "params": shape},
			{"id": "color", "type": "ColorSource", "params": {"color": "#0000ff"}},
			{"id": "blend", "type": "Blend", "params": {"feather": 0.01}},
		],
		[
			link("cam.video", "blend.video"),
			link("color.video", "blend.overlay"),
			link("shape.mask", "blend.mask"),
		]
	)
	runner.update_video(video_packet(solid(Color.RED, Vector2i(400, 90))))
	var result := await draw(runner, "blend")
	for x: int in [5, 74]:
		check(is_near(result.get_pixel(x, 45), Color.BLUE), "the left half at %d" % x)
	for x: int in [86, 155]:
		check(is_near(result.get_pixel(x, 45), Color.RED), "the right half at %d" % x)
	runner.free()


func test_shape_cuts_the_person_and_hides_without_a_mask() -> void:
	var nodes := [
		{
			"id": "shape", "type": "ShapeMask",
			"params": {"shape": "rectangle", "size": [2.0, 2.0], "softness": 0.0},
		},
		{"id": "both", "type": "MaskCombine", "params": {"mode": "and"}},
	]
	var links := [link("a.mask", "both.mask"), link("shape.mask", "both.other")]
	check_eq(await logic_levels(nodes, links, "both"), [255, 0], "the person in the shape")
	var runner := start(
		[{"id": "cam", "type": "CameraSource"}, {"id": "a", "type": "PersonMask"}] + nodes,
		[link("cam.video", "a.video")] + links
	)
	check_eq((await draw(runner, "both")).get_pixel(80, 45).r8, 0, "nothing before the first mask")
	runner.free()


func test_alpha_mask() -> void:
	var picture := Image.create_empty(SIZE.x, SIZE.y, false, Image.FORMAT_RGBA8)
	picture.fill_rect(Rect2i(0, 0, 80, 90), Color.RED)
	picture.fill_rect(Rect2i(80, 0, 40, 90), Color(1, 0, 0, 0.5))
	var path := image_file("cutout", picture)
	for invert: bool in [false, true]:
		var node := {"id": "alpha", "type": "AlphaMask", "params": {"invert": invert}}
		var runner := start([image_node("image", path), node], [link("image.video", "alpha.video")])
		var result := await draw(runner, "alpha")
		var levels := [20, 100, 150].map(func(x: int) -> int: return result.get_pixel(x, 45).r8)
		var expected := [0, 127, 255] if invert else [255, 128, 0]
		for i in 3:
			check(absi(levels[i] - expected[i]) <= 2, "invert %s: %s" % [invert, levels])
		runner.free()
	DirAccess.remove_absolute(path)


## The left half is red, the right one is blue.
func halves() -> Image:
	var video := solid(Color.RED)
	video.fill_rect(Rect2i(80, 0, 80, 90), Color.BLUE)
	return video


func start_transform(params: Dictionary, video: Image) -> GraphRunner:
	var runner := start(
		[{"id": "cam", "type": "CameraSource"}, {"id": "move", "type": "Transform", "params": params}],
		[link("cam.video", "move.video")]
	)
	runner.update_video(video_packet(video))
	return runner


func test_transform_changes_nothing_by_default() -> void:
	var video := pattern(SIZE)
	var runner := start_transform({}, video)
	var result := await draw(runner, "move")
	check_eq(result.get_pixel(0, 0).a8, 255, "the edge is not soft")
	check(largest_difference(result, video) <= 1, "the same video")
	runner.free()


func test_transform_places_the_video() -> void:
	var empty := Color(0, 0, 0, 0)
	for item: Array in [
		# A quarter of the size in the right top corner.
		[{"center": [0.875, 0.125], "scale": 0.25},
			{Vector2i(125, 10): Color.RED, Vector2i(155, 10): Color.BLUE, Vector2i(115, 10): empty,
			Vector2i(140, 30): empty}],
		# Clockwise: the left half goes up.
		[{"angle": 90.0}, {Vector2i(80, 5): Color.RED, Vector2i(80, 85): Color.BLUE, Vector2i(30, 45): empty}],
		# Only the blue half is left, and it is in the middle.
		[{"crop_x": [0.5, 0.0]},
			{Vector2i(45, 45): Color.BLUE, Vector2i(115, 45): Color.BLUE, Vector2i(35, 45): empty,
			Vector2i(125, 45): empty}],
		[{"crop_y": [0.25, 0.25]}, {Vector2i(10, 45): Color.RED, Vector2i(10, 20): empty}],
		[{"crop_x": [0.6, 0.6]}, {Vector2i(80, 45): empty}],
	]:
		var runner := start_transform(item[0], halves())
		var result := await draw(runner, "move")
		for at: Vector2i in item[1]:
			var color := result.get_pixelv(at)
			check(is_near(color, item[1][at]), "%s at %s: %s" % [item[0], at, color])
		runner.free()


## Every pixel of a small copy has all pixels of the video that it covers.
func test_transform_does_not_shimmer() -> void:
	var video := solid(Color.BLACK)
	for x in range(0, SIZE.x, 2):
		video.fill_rect(Rect2i(x, 0, 1, SIZE.y), Color.WHITE)
	var runner := start_transform({"scale": 0.2}, video)
	var result := await draw(runner, "move")
	for x in range(68, 92):
		check(absf(result.get_pixel(x, 45).r - 0.5) < 0.13, "gray at %d: %s" % [x, result.get_pixel(x, 45)])
	runner.free()


## Two boxes, and a camera in front of each of them.
func scene_with_two_cameras(blue: String, green: String, fields: Dictionary = {}) -> Dictionary:
	return scene_with(
		[
			{"id": "blue", "type": "model", "model": blue, "position": [1000, 0, 0]},
			{"id": "green", "type": "model", "model": green, "position": [3000, 0, 0]},
			{"id": "at_blue", "type": "camera", "position": [1000, 0, 100]},
			{"id": "at_green", "type": "camera", "position": [3000, 0, 100]},
			{"id": "sign", "type": "image", "image": "sign.png", "height": 40, "position": [-60, 0]},
		],
		{"you": {"visible": false}},
		{"camera": "at_blue"}.merged(fields)
	)


## Two nodes show one scene: "scene" through the active camera, "other" with these parameters.
func start_two_views(scene: Dictionary, params: Dictionary) -> GraphRunner:
	var runner := start(
		[
			{"id": "cam", "type": "CameraSource"},
			{"id": "mask", "type": "PersonMask"},
			{"id": "scene", "type": "SceneRender", "params": {"scene": "main"}},
			{"id": "other", "type": "SceneRender", "params": {"scene": "main"}.merged(params)},
		],
		[
			link("cam.video", "mask.video"), link("cam.video", "scene.video"),
			link("mask.mask", "scene.mask"), link("cam.video", "other.video"),
			link("mask.mask", "other.mask"),
		],
		SIZE,
		[scene]
	)
	runner.update_video(video_packet(solid(GRAY)))
	return runner


func test_two_views_of_one_scene() -> void:
	var blue := box_model("blue", Color.BLUE)
	var green := box_model("green", Color.GREEN)
	var sign := image_file("sign", filled(Color.RED, Vector2i(20, 20)))
	var scene := scene_with_two_cameras(blue, green)
	scene["objects"].back()["image"] = sign
	var center := Vector2i(80, 45)
	var corner := Vector2i(159, 0)
	var on_sign := Vector2i(26, 45)
	for item: Array in [
		[{"camera": "at_green"}, 1, GRAY, Color.RED],
		[{"camera": "at_green", "overlays": false}, 1, GRAY, null],
		[{"camera": "at_green", "background": "transparent"}, 1, Color(0, 0, 0, 0), Color.RED],
		[{"camera": "at_green", "resolution": "half"}, 2, GRAY, Color.RED],
		[{"camera": "at_green", "resolution": "quarter", "background": "transparent"}, 4,
			Color(0, 0, 0, 0), Color.RED],
	]:
		var runner := start_two_views(scene, item[0])
		await settle(runner)
		var active: Image = (runner.effects["scene"] as EffectNode).output.get_image()
		var other: Image = (runner.effects["other"] as EffectNode).output.get_image()
		var part: int = item[1]
		check_eq(other.get_size(), SIZE / part, "%s: size" % [item[0]])
		check(is_blue(active.get_pixelv(center)), "%s: the active camera" % [item[0]])
		check(is_near(active.get_pixelv(corner), GRAY), "%s: with the video" % [item[0]])
		check(is_red(active.get_pixelv(on_sign)), "%s: with the picture" % [item[0]])
		var color := other.get_pixelv(center / part)
		check(color.g > 0.9 and color.b < 0.1, "%s: the other camera: %s" % [item[0], color])
		color = other.get_pixelv(corner / part)
		check(is_near(color, item[2]), "%s: behind it: %s" % [item[0], color])
		color = other.get_pixelv(on_sign / part)
		check(is_red(color) == (item[3] != null), "%s: over it: %s" % [item[0], color])
		runner.free()
	for path: String in [blue, green, sign]:
		DirAccess.remove_absolute(path)


## Time goes on once in a frame, however many nodes show the scene.
func test_two_views_share_the_time() -> void:
	var runner := start_two_views(scene_with([]), {})
	var runtime := runtime_of(runner)
	await draw(runner, "scene")
	runner.stage.start_frame()
	runner.stage.prepare("main")
	runtime.set("_drawn_at", 1)
	runner.stage.prepare("main")
	check_eq(runtime.get("_drawn_at"), 1, "the second node does not move it")
	runner.stage.start_frame()
	runner.stage.prepare("main")
	check(runtime.get("_drawn_at") > 1, "the next frame does")
	runner.free()


func view_of(runtime: SceneRuntime, id := "") -> Array:
	var camera := Camera3D.new()
	tree.root.add_child(camera)
	runtime.place_camera(camera, id)
	var result := [camera.global_transform.origin.x * 100.0, camera.fov]
	camera.free()
	return result


func check_view(runtime: SceneRuntime, x: float, fov: float, text: String) -> void:
	var view := view_of(runtime)
	check(absf(view[0] - x) < 0.1 and absf(view[1] - fov) < 0.1, "%s: %s" % [text, view])


func test_camera_moves_to_another_one() -> void:
	var cameras := [
		{"id": "a", "type": "camera", "position": [0, 0, 100], "fov": 40},
		{"id": "b", "type": "camera", "position": [100, 0, 100], "fov": 60},
	]
	var scene := func(camera: String, time: float) -> Dictionary:
		return scene_with(cameras, {}, {"camera": camera, "camera_time": time})
	var runner := start_scene(scene.call("a", 2.0), solid(GRAY))
	var runtime := runtime_of(runner)
	runtime.advance(0.1)
	check_view(runtime, 0, 40, "the first camera at once")
	update_scene(runner, scene.call("b", 2.0))
	runtime.advance(0.0)
	check_view(runtime, 0, 40, "no jump")
	runtime.advance(1.0)
	check_view(runtime, 50, 50, "the middle of the way")
	check(absf(view_of(runtime, "b")[0] - 100.0) < 0.1, "a view with a camera of its own does not move")
	update_scene(runner, scene.call("a", 2.0))
	runtime.advance(0.0)
	check_view(runtime, 50, 50, "back from the middle without a jump")
	runtime.advance(1.0)
	check_view(runtime, 25, 45, "on the way back")
	runtime.advance(1.5)
	check_view(runtime, 0, 40, "the end")

	cameras[1]["position"] = [200, 0, 100]
	update_scene(runner, scene.call("b", 2.0))
	runtime.advance(5.0)
	check_view(runtime, 200, 60, "after a break it is there")
	update_scene(runner, scene.call("a", 0.0))
	runtime.advance(0.0)
	check_view(runtime, 0, 40, "without a time it jumps")
	runtime.is_playing = false
	update_scene(runner, scene.call("b", 2.0))
	runtime.advance(0.0)
	check_view(runtime, 200, 60, "the editor shows it at once")
	runner.free()
