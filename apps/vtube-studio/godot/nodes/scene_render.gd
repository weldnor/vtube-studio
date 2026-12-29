extends EffectNode
## Shows a scene of the project. The only bridge between the graph and `scene/`: the video, the
## mask and the poses go there, the picture comes back. Several nodes may show one scene, each with a
## view of its own; `Project.scene_conflicts` makes sure that they give it the same pictures.

const NEAR_M := 0.05
const FAR_M := 1000.0
const DIVIDERS := {"full": 1, "half": 2, "quarter": 4}
const ALL_LAYERS := 0xFFFFF

var runtime: SceneRuntime

# Without a background the 3D objects have a pass of their own, because their soft edges need a
# correction before the images and the texts are drawn over them.
var _objects: SubViewport
var _main: SubViewport
var _corrected := ColorRect.new()
var _cameras: Array[Camera3D] = []
var _inputs: Dictionary = {}
var _size := Vector2i.ZERO
var _crop := Vector2.ONE
var _fov := 63.0
var _stage: SceneStage
var _scene := ""
var _camera := ""
var _leaves_out_backdrop := false
var _is_transparent := false
var _no_overlays := World2D.new()


func setup(_params: Dictionary, inputs: Dictionary, context: Context) -> String:
	_inputs = inputs
	_size = context.size
	for i in 2:
		var viewport := SubViewport.new()
		viewport.size = context.size
		# With a lower resolution everything keeps its place in the frame.
		viewport.size_2d_override = context.size
		viewport.size_2d_override_stretch = true
		viewport.msaa_3d = Viewport.MSAA_4X
		# With a background the backdrop of the scene fills everything.
		viewport.transparent_bg = true
		viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
		var camera := Camera3D.new()
		camera.near = NEAR_M
		camera.far = FAR_M
		viewport.add_child(camera)
		_cameras.append(camera)
		passes.append(viewport)
	_objects = passes[0]
	_main = passes[1]
	var material := ShaderMaterial.new()
	material.shader = preload("res://shaders/transparent_scene.gdshader")
	material.set_shader_parameter("scene", _objects.get_texture())
	_corrected.material = material
	_corrected.size = context.size
	var layer := CanvasLayer.new()
	layer.layer = -1  # under the images and the texts
	layer.add_child(_corrected)
	_main.add_child(layer)
	output = _main.get_texture()
	return ""


func apply_params(params: Dictionary, context: Context) -> String:
	var error := context.stage.open(context.scenes[params["scene"]])
	if error != "":
		return error
	runtime = context.stage.runtimes[params["scene"]]
	_stage = context.stage
	_scene = params["scene"]
	_camera = params["camera"]
	_leaves_out_backdrop = params["background"] == "transparent"
	for viewport in passes:
		viewport.size = (context.size / int(DIVIDERS[params["resolution"]])).max(Vector2i.ONE)
	runtime.show_in(_main)
	if not params["overlays"]:
		_main.world_2d = _no_overlays
	_objects.world_3d = runtime.world
	_fov = context.fov
	return ""


func update_video(_image: Image, crop: Vector2) -> void:
	_crop = crop


func before_render() -> void:
	# An event may change the background of the scene at any time.
	_is_transparent = _leaves_out_backdrop or runtime.is_transparent()
	_main.disable_3d = _is_transparent
	_corrected.visible = _is_transparent
	runtime.set_input(_inputs["video"], _inputs.get("mask"))
	runtime.set_frame(_size, _crop, _fov)
	_stage.prepare(_scene)
	for camera in _cameras:
		camera.current = true
		camera.cull_mask = ALL_LAYERS & ~SceneRuntime.BACKDROP_LAYER if _is_transparent else ALL_LAYERS
		runtime.place_camera(camera, _camera)  # the active one, if the scene has no such camera


func needs_pass(viewport: SubViewport) -> bool:
	return viewport == _main or _is_transparent
