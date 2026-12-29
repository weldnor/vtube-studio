extends EffectNode
## Logic on masks: inverts one, or combines two. Masks stay in the space of the whole camera frame,
## the nodes that read them handle the crop.

const MODES: Array[String] = ["and", "or", "subtract", "xor"]  # the numbers in the shader
const INVERT := 4


func setup(_params: Dictionary, inputs: Dictionary, context: Context) -> String:
	# A mask by color is known from the first frame, a mask of the tracker only after it comes.
	var uniforms := {
		"mask": inputs["mask"], "other": inputs.get("other"), "is_known": not uses_tracker_mask
	}
	passes = [shader_pass(context.size, preload("res://shaders/mask_logic.gdshader"), uniforms)]
	output = passes[0].get_texture()
	return ""


func apply_params(params: Dictionary, _context: Context) -> String:
	var mode := MODES.find(params["mode"]) if params.has("mode") else INVERT
	pass_material(passes[0]).set_shader_parameter("mode", mode)
	return ""


func update_mask(_image: Image) -> void:
	if uses_tracker_mask:
		pass_material(passes[0]).set_shader_parameter("is_known", true)


## The opposite of "nobody is here" would be "the person is everywhere", and the room would be seen.
func forget_mask() -> void:
	if uses_tracker_mask:
		pass_material(passes[0]).set_shader_parameter("is_known", false)
