extends EffectNode
## Lays one video over another, whole or only where the person is.

const MODES: Array[String] = ["normal", "add", "multiply", "screen"]  # the numbers in the shader


func setup(_params: Dictionary, inputs: Dictionary, context: Context) -> String:
	var uniforms := {
		"video": inputs["video"],
		"overlay": inputs["overlay"],
		"mask": inputs.get("mask"),
		"has_mask": inputs.has("mask"),
	}
	passes = [shader_pass(context.size, preload("res://shaders/blend.gdshader"), uniforms)]
	output = passes[0].get_texture()
	return ""


func apply_params(params: Dictionary, _context: Context) -> String:
	var material := pass_material(passes[0])
	material.set_shader_parameter("mode", MODES.find(params["mode"]))
	material.set_shader_parameter("opacity", params["opacity"])
	material.set_shader_parameter("feather", params["feather"])
	return ""


func update_video(_image: Image, crop: Vector2) -> void:
	pass_material(passes[0]).set_shader_parameter("crop", crop)
