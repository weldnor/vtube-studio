extends EffectNode
## A color table from a `.cube` file over the video, whole or where the mask selects.

var _path := ""


func setup(_params: Dictionary, inputs: Dictionary, context: Context) -> String:
	var uniforms := {
		"video": inputs["video"], "mask": inputs.get("mask"), "has_mask": inputs.has("mask")
	}
	passes = [shader_pass(context.size, preload("res://shaders/lut.gdshader"), uniforms)]
	output = passes[0].get_texture()
	return ""


func apply_params(params: Dictionary, _context: Context) -> String:
	var material := pass_material(passes[0])
	if params["lut"] != _path:
		var table := _read(params["lut"])
		if table.texture == null:
			return "cannot load '%s': %s" % [params["lut"], table.error]
		material.set_shader_parameter("table", table.texture)
		material.set_shader_parameter("table_size", float(table.size))
		material.set_shader_parameter("domain_min", table.domain_min)
		material.set_shader_parameter("domain_max", table.domain_max)
		_path = params["lut"]
	material.set_shader_parameter("strength", params["strength"])
	material.set_shader_parameter("feather", params["feather"])
	return ""


func forget_file(path: String) -> void:
	if path == _path and _read(path).texture != null:
		_path = ""


static func _read(path: String) -> CubeLut:
	if path.begins_with(Assets.BUILTIN_DIR):
		return CubeLut.load_file(path)
	return AssetCache.table(path)


func update_video(_image: Image, crop: Vector2) -> void:
	pass_material(passes[0]).set_shader_parameter("crop", crop)
