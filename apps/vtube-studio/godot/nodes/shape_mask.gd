extends EffectNode
## A mask of a simple shape in the frame of the output. Unlike the mask of the tracker, it is always
## known.

const SHAPES: Array[String] = ["rectangle", "ellipse", "gradient"]  # the numbers in the shader


func setup(_params: Dictionary, _inputs: Dictionary, context: Context) -> String:
	var uniforms := {"aspect": Vector2(context.size).aspect()}
	passes = [shader_pass(context.size, preload("res://shaders/shape_mask.gdshader"), uniforms)]
	output = passes[0].get_texture()
	return ""


func apply_params(params: Dictionary, _context: Context) -> String:
	var material := pass_material(passes[0])
	material.set_shader_parameter("shape", SHAPES.find(params["shape"]))
	material.set_shader_parameter("center", Vector2(params["center"][0], params["center"][1]))
	material.set_shader_parameter("size", Vector2(params["size"][0], params["size"][1]))
	for name: String in ["angle", "softness", "invert"]:
		material.set_shader_parameter(name, params[name])
	return ""


## The mask must cover the whole camera frame, like the one of the tracker.
func update_video(_image: Image, crop: Vector2) -> void:
	pass_material(passes[0]).set_shader_parameter("crop", crop)
