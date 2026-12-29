extends EffectNode
## Moves, turns, scales and crops the video. What it leaves empty is transparent.


func setup(_params: Dictionary, inputs: Dictionary, context: Context) -> String:
	var uniforms := {"video": inputs["video"], "aspect": Vector2(context.size).aspect()}
	passes = [shader_pass(context.size, preload("res://shaders/transform.gdshader"), uniforms)]
	output = passes[0].get_texture()
	return ""


func apply_params(params: Dictionary, _context: Context) -> String:
	var material := pass_material(passes[0])
	var x: Array = params["crop_x"]
	var y: Array = params["crop_y"]
	material.set_shader_parameter("center", Vector2(params["center"][0], params["center"][1]))
	material.set_shader_parameter("scale", params["scale"])
	material.set_shader_parameter("angle", params["angle"])
	material.set_shader_parameter("crop", Vector4(x[0], x[1], y[0], y[1]))
	return ""
