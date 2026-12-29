extends EffectNode
## Exposure, white balance, contrast, gamma, saturation and hue of the video, whole or where the
## mask selects.

const NAMES: Array[String] = [
	"exposure", "contrast", "saturation", "gamma", "hue", "temperature", "tint", "feather"
]


func setup(_params: Dictionary, inputs: Dictionary, context: Context) -> String:
	var uniforms := {
		"video": inputs["video"], "mask": inputs.get("mask"), "has_mask": inputs.has("mask")
	}
	var shader := preload("res://shaders/color_correction.gdshader")
	passes = [shader_pass(context.size, shader, uniforms)]
	output = passes[0].get_texture()
	return ""


func apply_params(params: Dictionary, _context: Context) -> String:
	var material := pass_material(passes[0])
	for name in NAMES:
		material.set_shader_parameter(name, params[name])
	return ""


func update_video(_image: Image, crop: Vector2) -> void:
	pass_material(passes[0]).set_shader_parameter("crop", crop)
