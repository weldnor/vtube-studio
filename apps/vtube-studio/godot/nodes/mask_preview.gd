extends EffectNode
## Shows the mask on the canvas, white is what it selects, and passes it on unchanged.

const VIEW_HEIGHT := 270


func setup(_params: Dictionary, inputs: Dictionary, context: Context) -> String:
	var height := mini(context.size.y, VIEW_HEIGHT)
	var size := Vector2i(maxi(roundi(height * Vector2(context.size).aspect()), 1), height)
	passes = [
		shader_pass(size, preload("res://shaders/mask_view.gdshader"), {"mask": inputs["mask"]})
	]
	output = inputs["mask"]
	view = passes[0].get_texture()
	return ""


func update_video(_image: Image, crop: Vector2) -> void:
	pass_material(passes[0]).set_shader_parameter("crop", crop)
