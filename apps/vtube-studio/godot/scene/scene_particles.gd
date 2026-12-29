class_name SceneParticles
extends MultiMeshInstance3D
## Many copies of a picture that fall through a box: snow, confetti, leaves.

const MAX_AMOUNT := 5000
## After so many rounds the motion repeats, the same number is in the shader.
const CYCLES := 16.0
const SWINGS_PER_SECOND := 0.25

var _material := ShaderMaterial.new()
var _aspect := 1.0
var _rates := Vector3.ZERO  # rounds per second of `_motion`
var _motion := Vector3.ZERO


static func create(image: Texture2D) -> SceneParticles:
	var particles := SceneParticles.new()
	particles._aspect = float(image.get_width()) / image.get_height()
	particles._material.shader = preload("res://shaders/particles.gdshader")
	particles._material.set_shader_parameter("image", image)
	var quad := QuadMesh.new()
	quad.material = particles._material
	var copies := MultiMesh.new()
	copies.transform_format = MultiMesh.TRANSFORM_3D
	copies.mesh = quad
	# All of them exist from the start: another amount does not move those that stay.
	copies.instance_count = MAX_AMOUNT
	for i in MAX_AMOUNT:
		copies.set_instance_transform(i, Transform3D.IDENTITY)
	particles.multimesh = copies
	particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return particles


## `data` is a complete object of the type "particles".
func apply(data: Dictionary) -> void:
	var sides: Array = data["area"]
	var area := Vector3(sides[0], sides[1], sides[2]) / 100.0
	var height: float = data["size"] / 100.0
	multimesh.visible_instance_count = int(data["amount"])
	multimesh.custom_aabb = AABB(-area / 2.0, area)
	_material.set_shader_parameter("area", area)
	_material.set_shader_parameter("size", Vector2(height * _aspect, height))
	_material.set_shader_parameter("sway", data["sway"] / 100.0)
	_rates = Vector3(float(data["speed"]) / sides[1], data["spin"] / 360.0, SWINGS_PER_SECOND)


## The way is summed up, so that particles do not jump when the speed changes.
func advance(delta: float) -> void:
	_motion = (_motion + _rates * delta).posmod(CYCLES)
	_material.set_shader_parameter("motion", _motion)


func set_opacity(opacity: float) -> void:
	_material.set_shader_parameter("opacity", opacity)
