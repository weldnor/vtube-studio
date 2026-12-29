extends EffectNode
## Two-pass Gaussian blur of the background.

const SHADER := preload("res://shaders/blur.gdshader")


func setup(_params: Dictionary, inputs: Dictionary, context: Context) -> String:
	var uniforms := {
		"source": inputs["video"],
		"video": inputs["video"],
		"mask": inputs["mask"],
		"is_final": false,
	}
	var horizontal := shader_pass(context.size, SHADER, uniforms)
	uniforms["source"] = horizontal.get_texture()
	uniforms["is_final"] = true
	var vertical := shader_pass(context.size, SHADER, uniforms)
	passes = [horizontal, vertical]
	output = vertical.get_texture()
	return ""


func apply_params(params: Dictionary, context: Context) -> String:
	# The radius is given for 720p, so a project looks the same at any resolution.
	var radius: float = params["radius"] * context.size.y / 720.0
	pass_material(passes[0]).set_shader_parameter("direction", Vector2(radius, 0.0))
	pass_material(passes[1]).set_shader_parameter("direction", Vector2(0.0, radius))
	for viewport in passes:
		pass_material(viewport).set_shader_parameter("feather", params["feather"])
	return ""


func update_video(_image: Image, crop: Vector2) -> void:
	for viewport in passes:
		pass_material(viewport).set_shader_parameter("crop", crop)
