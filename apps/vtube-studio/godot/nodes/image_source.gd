extends EffectNode
## A picture from a file as video. It is drawn only after a change.

var _is_drawn := false


func setup(_params: Dictionary, _inputs: Dictionary, context: Context) -> String:
	passes = [shader_pass(context.size, preload("res://shaders/image.gdshader"), {})]
	output = passes[0].get_texture()
	return ""


func apply_params(params: Dictionary, context: Context) -> String:
	var image := context.images.load_image(params["image"])
	if image == null:
		return "cannot load '%s'" % params["image"]
	var ratio := image.get_size().aspect() / Vector2(context.size).aspect()
	var part := Vector2(1.0, ratio)
	if (params["fit"] == "cover") == (ratio > 1.0):
		part = Vector2(1.0 / ratio, 1.0)
	pass_material(passes[0]).set_shader_parameter("image", image)
	pass_material(passes[0]).set_shader_parameter("part", part)
	_is_drawn = false
	return ""


## The pass may be asked for several times before the frame is really drawn.
func needs_pass(_viewport: SubViewport) -> bool:
	if not _is_drawn and not RenderingServer.frame_post_draw.is_connected(_on_drawn):
		RenderingServer.frame_post_draw.connect(_on_drawn, CONNECT_ONE_SHOT)
	return not _is_drawn


func _on_drawn() -> void:
	_is_drawn = true
