extends EffectNode
## The camera frame, cropped to the output proportions.

var _texture := ImageTexture.new()


func setup(_params: Dictionary, _inputs: Dictionary, context: Context) -> String:
	var image := Image.create_empty(16, 16, false, Image.FORMAT_RGB8)
	_texture.set_image(image)
	var viewport := shader_pass(
		context.size, preload("res://shaders/camera.gdshader"), {"video": _texture}
	)
	passes = [viewport]
	output = viewport.get_texture()
	return ""


func update_video(image: Image, crop: Vector2) -> void:
	update_texture(_texture, image)
	pass_material(passes[0]).set_shader_parameter("crop", crop)
