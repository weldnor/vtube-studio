extends SceneTree
## Renders masks over a solid background, see scripts/check_mask.py:
## godot --path godot --script res://tests/check_mask.gd -- <folder>
## For every <name>.frame.png and <name>.<variant>.mask.png writes <name>.<variant>.png.


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var folder := OS.get_cmdline_user_args()[0]
	var shader: Shader = load("res://tests/solid_background.gdshader")
	for file in DirAccess.get_files_at(folder):
		if not file.ends_with(".mask.png"):
			continue
		var frame := Image.load_from_file(folder.path_join(file.get_slice(".", 0) + ".frame.png"))
		var mask := Image.load_from_file(folder.path_join(file))
		mask.convert(Image.FORMAT_R8)
		var uniforms := {
			"video": ImageTexture.create_from_image(frame),
			"mask": ImageTexture.create_from_image(mask),
		}
		var viewport := EffectNode.shader_pass(frame.get_size(), shader, uniforms)
		root.add_child(viewport)
		viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
		await RenderingServer.frame_post_draw
		var result := viewport.get_texture().get_image()
		result.save_png(folder.path_join(file.replace(".mask.png", ".png")))
		viewport.free()
	quit()
