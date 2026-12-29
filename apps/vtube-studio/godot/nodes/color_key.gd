extends EffectNode
## A mask of the pixels near a color: a green screen. Unlike the mask of the tracker, it is always
## known.


func setup(_params: Dictionary, inputs: Dictionary, context: Context) -> String:
	var uniforms := {"video": inputs["video"]}
	passes = [shader_pass(context.size, preload("res://shaders/color_key.gdshader"), uniforms)]
	output = passes[0].get_texture()
	return ""


func apply_params(params: Dictionary, _context: Context) -> String:
	var material := pass_material(passes[0])
	var color := Color(params["color"] as String)
	material.set_shader_parameter("key", Vector3(color.r, color.g, color.b))
	material.set_shader_parameter("similarity", params["similarity"])
	material.set_shader_parameter("smoothness", params["smoothness"])
	material.set_shader_parameter("invert", params["invert"])
	return ""


## The mask must cover the whole camera frame, like the one of the tracker.
func update_video(_image: Image, crop: Vector2) -> void:
	pass_material(passes[0]).set_shader_parameter("crop", crop)
