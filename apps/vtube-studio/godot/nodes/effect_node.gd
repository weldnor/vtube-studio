class_name EffectNode
extends RefCounted
## Base of the graph nodes that produce a texture.


class Context:
	var size: Vector2i
	var fov := 63.0
	## Where the scenes of the project live.
	var stage: SceneStage
	var images: ImageCache
	## Complete scenes by id.
	var scenes: Dictionary = {}


## In drawing order.
var passes: Array[SubViewport] = []
var output: Texture2D
## What the node shows on the canvas of the editor, only for types with `has_view`.
var view: Texture2D
## Whether a mask of the tracker comes to the node, directly or through other nodes. Set before
## `setup`. Without one, the masks of the node do not wait for the tracker.
var uses_tracker_mask := true


## `inputs` maps port names to textures. Returns an error text, or an empty string.
func setup(_params: Dictionary, _inputs: Dictionary, _context: Context) -> String:
	return ""


## Called after `setup` and when parameters change; must not create passes.
## Returns an error text, or an empty string.
func apply_params(_params: Dictionary, _context: Context) -> String:
	return ""


## The file was replaced, `apply_params` must read it again. A broken one changes nothing.
func forget_file(_path: String) -> void:
	pass


## Continue where the same node of the previous graph stopped, so that nothing blinks.
func take_over(_previous: EffectNode) -> void:
	pass


## `crop` is the visible part of the camera frame, see `GraphRunner.cover_crop`.
func update_video(_image: Image, _crop: Vector2) -> void:
	pass


func update_mask(_image: Image) -> void:
	pass


## There is no fresh mask any more. Masks must be empty until the next one: consumers hide what is
## outside of the mask, so nothing private can appear.
func forget_mask() -> void:
	pass


func before_render() -> void:
	pass


## Called after `before_render`. A pass that is not needed keeps its old image.
func needs_pass(_viewport: SubViewport) -> bool:
	return true


## A viewport that runs a canvas shader over the whole image.
static func shader_pass(size: Vector2i, shader: Shader, uniforms: Dictionary) -> SubViewport:
	var viewport := SubViewport.new()
	viewport.size = size
	viewport.disable_3d = true
	# Shaders may keep data in alpha, so the background must not be opaque.
	viewport.transparent_bg = true
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	var material := ShaderMaterial.new()
	material.shader = shader
	for name: String in uniforms:
		material.set_shader_parameter(name, uniforms[name])
	var rect := ColorRect.new()
	rect.size = size
	rect.material = material
	viewport.add_child(rect)
	return viewport


static func pass_material(viewport: SubViewport) -> ShaderMaterial:
	return (viewport.get_child(0) as ColorRect).material


## Reuses the texture memory while the size stays the same.
static func update_texture(texture: ImageTexture, image: Image) -> void:
	if Vector2i(texture.get_size()) == image.get_size() and texture.get_format() == image.get_format():
		texture.update(image)
	else:
		texture.set_image(image)
