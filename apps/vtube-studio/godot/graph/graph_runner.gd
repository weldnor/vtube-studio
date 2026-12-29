class_name GraphRunner
extends Node
## Turns a project into a chain of render passes and feeds it with tracker data.
##
## Every pass is a `SubViewport`. Godot draws a nested viewport before its parent, so each pass
## is made a child of the next one: the whole chain is drawn in one frame, without extra latency.

const NODE_CLASSES: Dictionary = {
	"CameraSource": preload("res://nodes/camera_source.gd"),
	"ImageSource": preload("res://nodes/image_source.gd"),
	"PersonMask": preload("res://nodes/person_mask.gd"),
	"ShapeMask": preload("res://nodes/shape_mask.gd"),
	"AlphaMask": preload("res://nodes/alpha_mask.gd"),
	"MaskInvert": preload("res://nodes/mask_logic.gd"),
	"MaskCombine": preload("res://nodes/mask_logic.gd"),
	"BackgroundBlur": preload("res://nodes/background_blur.gd"),
	"Blend": preload("res://nodes/blend.gd"),
	"Transform": preload("res://nodes/transform.gd"),
	"ColorSource": preload("res://nodes/color_source.gd"),
	"ColorCorrection": preload("res://nodes/color_correction.gd"),
	"ApplyLut": preload("res://nodes/apply_lut.gd"),
	"ColorKey": preload("res://nodes/color_key.gd"),
	"SceneRender": preload("res://nodes/scene_render.gd"),
	"VideoPreview": preload("res://nodes/video_preview.gd"),
	"MaskPreview": preload("res://nodes/mask_preview.gd"),
}

## Runs the scenes that the nodes show. It outlives this graph, so the owner sets it.
var stage: SceneStage
## Outlives this graph too.
var images := ImageCache.new()
var project: Project
## Node id -> EffectNode. Muted nodes are not here.
var effects: Dictionary = {}
var passes: Array[SubViewport] = []
## The node that the last error is about.
var failed_node := ""


## Returns an error text, or an empty string.
func build(new_project: Project) -> String:
	project = new_project
	var conflict := _scene_conflict(project)
	if conflict != "":
		return conflict
	var context := _context()
	for node: Project.GraphNodeData in project.nodes.values():
		if node.muted or not NODE_CLASSES.has(node.type):
			continue  # Output only reads a texture.
		var effect: EffectNode = NODE_CLASSES[node.type].new()
		effect.uses_tracker_mask = project.depends_on(node, "PersonMask")
		var inputs := {}
		for port: String in node.inputs:
			inputs[port] = effects[project.source_of(node, port).id].output
		var error := effect.setup(node.params, inputs, context)
		effects[node.id] = effect
		passes.append_array(effect.passes)
		if error == "":
			error = effect.apply_params(node.params, context)
		if error != "":
			for viewport in passes:
				viewport.free()
			passes.clear()
			effects.clear()
			return _failed(node, error)
	nest_passes(self, passes)
	return ""


## Applies a project of the same structure without new passes.
## Returns an error text, or an empty string.
func update_params(new_project: Project) -> String:
	project = new_project
	var conflict := _scene_conflict(project)
	if conflict != "":
		return conflict
	var context := _context()
	for id: String in effects:
		var node: Project.GraphNodeData = project.nodes[id]
		var error: String = effects[id].apply_params(node.params, context)
		if error != "":
			return _failed(node, error)
	return ""


## Keeps the state of the nodes that are also in the previous graph.
func take_over(previous: GraphRunner) -> void:
	for id: String in effects:
		var old: EffectNode = previous.effects.get(id)
		if old != null and old.get_script() == effects[id].get_script():
			effects[id].take_over(old)


func _context() -> EffectNode.Context:
	var context := EffectNode.Context.new()
	context.size = project.size
	context.stage = stage
	context.images = images
	context.scenes = project.scenes
	var camera := project.find_type("CameraSource")
	if camera != null:
		context.fov = camera.params["fov"]
	return context


## `ProjectLoader` has checked the file, but events and scripts may mute other nodes.
func _scene_conflict(checked: Project) -> String:
	var conflicts := Project.scene_conflicts(checked.nodes, checked.scenes)
	for scene: String in conflicts:
		return _failed(checked.nodes[conflicts[scene][-1]], Project.CONFLICT % scene)
	return ""


func _failed(node: Project.GraphNodeData, error: String) -> String:
	failed_node = node.id
	return "node '%s': %s" % [node.id, error]


## Makes the passes draw in the order of the list.
static func nest_passes(parent: Node, list: Array[SubViewport]) -> void:
	for i in range(list.size() - 1, -1, -1):
		parent.add_child(list[i])
		parent = list[i]


## The image that comes to the video input of a node, usually Output.
func input_texture(node: Project.GraphNodeData) -> Texture2D:
	return effects[project.source_of(node, "video").id].output


func update_video(packet: Protocol.Packet) -> void:
	var image := Image.create_from_data(
		packet.width, packet.height, false, Image.FORMAT_RGB8, packet.payload
	)
	var crop := cover_crop(Vector2(image.get_size()), Vector2(project.size))
	for effect: EffectNode in effects.values():
		effect.update_video(image, crop)


func update_mask(packet: Protocol.Packet) -> void:
	var image := Image.create_from_data(
		packet.width, packet.height, false, Image.FORMAT_R8, packet.payload
	)
	for effect: EffectNode in effects.values():
		effect.update_mask(image)


## Nobody knows where the person is until the next mask.
func forget_mask() -> void:
	for effect: EffectNode in effects.values():
		effect.forget_mask()


## Draw every pass that has something to show once in the next frame.
func render() -> void:
	if stage != null:
		stage.start_frame()
	for effect: EffectNode in effects.values():
		effect.before_render()
		for viewport in effect.passes:
			viewport.render_target_update_mode = (
				SubViewport.UPDATE_ONCE if effect.needs_pass(viewport) else SubViewport.UPDATE_DISABLED
			)


## The central part of the camera frame that fills the output without distortion (0..1).
static func cover_crop(source: Vector2, target: Vector2) -> Vector2:
	var ratio := source.aspect() / target.aspect()
	return Vector2(1.0 / ratio, 1.0) if ratio > 1.0 else Vector2(1.0, ratio)
