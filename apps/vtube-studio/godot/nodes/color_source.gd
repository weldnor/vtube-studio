extends EffectNode
## A solid color or a gradient as video. It is drawn only after a change.

const FILLS: Array[String] = ["solid", "linear", "radial"]  # the numbers in the shader

var _is_drawn := false


func setup(_params: Dictionary, _inputs: Dictionary, context: Context) -> String:
	var uniforms := {"aspect": Vector2(context.size).aspect()}
	passes = [shader_pass(context.size, preload("res://shaders/color_source.gdshader"), uniforms)]
	output = passes[0].get_texture()
	return ""


func apply_params(params: Dictionary, _context: Context) -> String:
	var material := pass_material(passes[0])
	material.set_shader_parameter("fill", FILLS.find(params["fill"]))
	material.set_shader_parameter("color", to_vector(params["color"]))
	material.set_shader_parameter("color_2", to_vector(params["color_2"]))
	material.set_shader_parameter("angle", params["angle"])
	material.set_shader_parameter("center", Vector2(params["center"][0], params["center"][1]))
	material.set_shader_parameter("radius", params["radius"])
	_is_drawn = false
	return ""


## The pass may be asked for several times before the frame is really drawn.
func needs_pass(_viewport: SubViewport) -> bool:
	if not _is_drawn and not RenderingServer.frame_post_draw.is_connected(_on_drawn):
		RenderingServer.frame_post_draw.connect(_on_drawn, CONNECT_ONE_SHOT)
	return not _is_drawn


func _on_drawn() -> void:
	_is_drawn = true


## "#rrggbb" as the sRGB numbers that a shader gets.
static func to_vector(hex: String) -> Vector3:
	var color := Color(hex)
	return Vector3(color.r, color.g, color.b)
