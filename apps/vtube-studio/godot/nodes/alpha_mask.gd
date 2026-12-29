extends EffectNode
## A mask of the places where the video is not transparent. Unlike the mask of the tracker, it is
## always known.


func setup(_params: Dictionary, inputs: Dictionary, context: Context) -> String:
	var uniforms := {"video": inputs["video"]}
	passes = [shader_pass(context.size, preload("res://shaders/alpha_mask.gdshader"), uniforms)]
	output = passes[0].get_texture()
	return ""


func apply_params(params: Dictionary, _context: Context) -> String:
	pass_material(passes[0]).set_shader_parameter("invert", params["invert"])
	return ""


## The mask must cover the whole camera frame, like the one of the tracker.
func update_video(_image: Image, crop: Vector2) -> void:
	pass_material(passes[0]).set_shader_parameter("crop", crop)
