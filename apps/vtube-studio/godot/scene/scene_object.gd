class_name SceneObject
extends RefCounted
## One object of a running scene. Children are attached to `pivot`, next to the own `content`.

const LIGHT_RANGE_M := 10.0
const FONT := "res://assets/fonts/golos_text.ttf"
## An object that drops comes from this height.
const DROP_CM := 100.0
const DROP_PERCENT := 60.0
const MIN_SCALE := 0.001

var id := ""
var type := ""
## The complete data of the object, see `SceneChecker`.
var data: Dictionary = {}
## Node3D, or Node2D for images and texts.
var pivot: Node
var content: Node
## Only for a head and a hand. Inside of an avatar nothing uses it.
var tracked: TrackedPlace
## Without the parents. Follows the switch of the user.
var opacity := 1.0
## What is on the screen now, together with the parents.
var drawn_opacity := -1.0

var _meshes: Array[Node] = []
var _lights: Dictionary = {}  # Light3D -> energy
var _player: AnimationPlayer
# How much of the object is here: 0 is hidden, 1 is shown. All ways to appear are functions of it, so
# that one that is interrupted goes back from where it is.
var _presence := 1.0
var _phase := 0.0  # of the motion, in periods
var _rest := Transform3D.IDENTITY  # the place without the motion
var _rest_2d := Transform2D.IDENTITY
var _percent := 1.0  # pixels in one percent of the frame
# The clip of the object, and the one that an event plays over it.
var _clip := ""
var _clip_time := 0.0
var _is_clip_going := false
var _shot := ""
var _shot_time := 0.0
var _assigned := ""  # what `_player` shows


static func create(data: Dictionary) -> SceneObject:
	var object := SceneObject.new()
	object.id = data["id"]
	object.type = data["type"]
	object.pivot = Node2D.new() if SceneRegistry.is_flat(object.type) else Node3D.new()
	object._presence = 1.0 if data["visible"] else 0.0
	object.opacity = object._presence
	if SceneRegistry.is_tracked(object.type):
		object.tracked = TrackedPlace.new()
	return object


## What must be loaded from a file for this data, or null. `is_failed` is a file that is broken.
static func load_content(data: Dictionary) -> Node:
	if data["type"] == "model":
		return Assets.load_model(data["model"])
	var path: String = data["image"]
	var is_built_in := path.begins_with(Assets.BUILTIN_DIR)
	var texture := Assets.load_image(path) if is_built_in else AssetCache.image(path)
	if texture == null:
		return null
	if data["type"] == "particles":
		return SceneParticles.create(texture)
	var sprite := Sprite2D.new()
	sprite.texture = texture
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	return sprite


## The field with the file of the object, or an empty string.
static func file_field(type: String) -> String:
	return {"model": "model", "image": "image", "particles": "image"}.get(type, "")


func needs_loading(new_data: Dictionary) -> bool:
	var field := file_field(type)
	return field != "" and data.get(field) != new_data[field]


## `loaded` is the new content when `needs_loading` asked for it.
func apply(new_data: Dictionary, loaded: Node) -> void:
	var old := data
	data = new_data
	if loaded != null:
		_set_content(loaded)
	match type:
		"light":
			if old.get("kind") != data["kind"]:
				_set_content(_create_light(data["kind"]))
			var light := content as Light3D
			light.light_color = Color(data["color"])
			_lights[light] = data["energy"]
			drawn_opacity = -1.0
		"model":
			var is_new: bool = loaded != null or old.get("animation") != data["animation"]
			is_new = is_new or old.get("play") != data["play"]
			if is_new or data["play"] == "once" and data["visible"] and not old.get("visible", false):
				_start_clip()
		"avatar":
			if content == null:
				var avatar := SceneAvatar.new()
				avatar.model_changed.connect(_on_character_changed)
				_set_content(avatar)
			(content as SceneAvatar).apply(data)
		"particles":
			(content as SceneParticles).apply(data)
		"webcam":
			if content == null:
				_set_content(_create_plane())
		"text":
			if content == null:
				_set_content(_create_label())
		"head":
			tracked.hide_after = data["hide_after"]
		"hand":
			tracked.hide_after = data["hide_after"]
			if old.get("side") != data["side"]:
				tracked.forget()
	if pivot is Node3D and tracked == null:
		_rest = SceneMath.local(data)
		_rest.origin /= 100.0
		_place()


## Places an image or a text for a frame of this height. `scale` is the common scale with the
## parents: letters are drawn at their final size, so they are always sharp.
func layout(frame_height: float, scale: float) -> void:
	var percent := frame_height / 100.0
	var position: Array = data["position"]
	_percent = percent
	_rest_2d = Transform2D(
		-deg_to_rad(data["rotation"]),
		Vector2.ONE * float(data["scale"]),
		0.0,
		Vector2(position[0], -position[1]) * percent
	)
	_place()
	if type == "image":
		var texture := (content as Sprite2D).texture
		(content as Sprite2D).scale = Vector2.ONE * (data["height"] * percent / texture.get_height())
		return
	var label := content as Label
	var wanted: float = data["size"] * percent
	var letters := clampi(roundi(wanted * scale), 1, 1024)
	label.text = data["text"]
	label.add_theme_color_override("font_color", Color(data["color"]))
	label.add_theme_font_size_override("font_size", letters)
	label.size = Vector2.ZERO
	label.size = label.get_minimum_size()
	label.scale = Vector2.ONE * (wanted / letters)
	label.position = -label.size * label.scale / 2.0


## The size of an image or a text in the pixels of the frame, without its scale.
func flat_size() -> Vector2:
	if content is Sprite2D:
		return (content as Sprite2D).get_rect().size * (content as Sprite2D).scale
	return (content as Label).size * (content as Label).scale


## Without `is_playing` everything stands still at its place.
func advance(delta: float, is_playing := true) -> void:
	var time: float = data.get("appear_time", TrackedPlace.FADE_S)
	var target := 1.0 if data["visible"] else 0.0
	var is_instant: bool = not is_playing or time <= 0.0 or data.get("appear") == "none"
	var was_moving: bool = _presence != target or data.get("motion", "none") != "none"
	_presence = target if is_instant else move_toward(_presence, target, delta / time)
	opacity = _presence
	match data.get("appear"):
		"pop":
			opacity = 1.0 if _presence > 0.0 else 0.0
		"drop":
			opacity = minf(_presence * 4.0, 1.0)
	if tracked != null:
		tracked.advance(delta)
		return
	if is_playing:
		if data.has("motion"):
			_phase = fposmod(_phase + delta / float(data["motion_period"]), 1.0)
		if _player != null:
			_advance_clip(delta * float(data.get("speed", 1.0)))
		if content is SceneParticles:
			(content as SceneParticles).advance(delta)
	if was_moving:
		_place()
	if content is SceneAvatar:
		(content as SceneAvatar).advance(delta, is_playing)


## Back to the beginning. With `is_playing` the visible objects appear again.
func restart(is_playing: bool) -> void:
	_phase = 0.0
	_presence = 1.0 if data["visible"] and not is_playing else 0.0
	_shot = ""
	_start_clip()
	if content is SceneAvatar:
		(content as SceneAvatar).poses.restart()
	if tracked == null:
		_place()


## Plays the clip once, then the usual one goes on. For an avatar it is the path of a pose or an animation.
## Returns an error text, or an empty string.
func play_once(clip: String) -> String:
	if content is SceneAvatar:
		return (content as SceneAvatar).play_once(clip)
	if _player == null or not _player.has_animation(clip):
		return "object '%s' has no clip '%s'" % [id, clip]
	_shot = clip
	_shot_time = 0.0
	_seek(clip, 0.0)
	return ""


func draw(new_opacity: float) -> void:
	if new_opacity == drawn_opacity:
		return
	drawn_opacity = new_opacity
	if content == null:
		return
	content.set("visible", new_opacity > 0.0)
	if content is CanvasItem:
		(content as CanvasItem).self_modulate.a = new_opacity
	elif content is SceneParticles:
		(content as SceneParticles).set_opacity(new_opacity)
	elif content is SceneAvatar:
		return  # its materials cannot be half transparent
	elif type == "webcam":
		plane_material().set_shader_parameter("opacity", new_opacity)
	else:
		for mesh: GeometryInstance3D in _meshes:
			mesh.transparency = 1.0 - new_opacity
		for light: Light3D in _lights:
			light.light_energy = _lights[light] * new_opacity


## Meshes of a model or the plane of a webcam.
func meshes() -> Array[Node]:
	return _meshes


func plane_material() -> ShaderMaterial:
	return ((content as MeshInstance3D).mesh as PrimitiveMesh).material as ShaderMaterial


func free_nodes() -> void:
	if is_instance_valid(pivot):  # it goes together with the parent
		pivot.free()


## Names of the animations of a model.
func clips() -> PackedStringArray:
	return Assets.clips_of(_player)


## Everything that is visible, in the space of `pivot`. Empty for lights, cameras, heads and hands.
func bounds() -> AABB:
	var result := AABB()
	var back := (pivot as Node3D).global_transform.affine_inverse()
	for mesh: GeometryInstance3D in _meshes:
		var box := back * mesh.global_transform * mesh.get_aabb()
		result = result.merge(box) if result.has_surface() else box
	return result


## How far the current clip has played, in seconds.
func animation_position() -> float:
	if _player == null:
		return 0.0
	return _shot_time if _shot != "" else _clip_time


func _on_character_changed() -> void:
	_meshes = _parts("GeometryInstance3D")


func _set_content(node: Node) -> void:
	if content != null:
		content.free()
	content = node
	pivot.add_child(node)
	pivot.move_child(node, 0)
	drawn_opacity = -1.0
	_meshes = _parts("GeometryInstance3D")
	_lights.clear()
	for light: Light3D in _parts("Light3D"):
		_lights[light] = light.light_energy
	_player = null
	_assigned = ""
	_shot = ""
	for player: AnimationPlayer in _parts("AnimationPlayer"):
		_player = player
		# Moves together with the picture, not with the main loop.
		player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
		break


func _parts(type_name: String) -> Array[Node]:
	var result := content.find_children("*", type_name, true, false)
	if content.is_class(type_name):
		result.append(content)
	return result


## Where a 3D object is in the scene without its own motion.
func rest_position() -> Vector3:
	if tracked != null:
		return (pivot as Node3D).global_position
	return (pivot.get_parent() as Node3D).global_transform * _rest.origin


## The place of the object with its motion and with the way it appears.
func _place() -> void:
	var way := 1.0 - (1.0 - _presence) * (1.0 - _presence)  # slower at the end
	var size := maxf(way, MIN_SCALE) if data.get("appear") == "pop" else 1.0
	var is_flat := pivot is Node2D
	var up := 0.0  # centimetres or percent
	if data.get("appear") == "drop":
		up = (1.0 - way) * (DROP_PERCENT if is_flat else DROP_CM)
	var amount: float = data.get("motion_amount", 0.0)
	var wave := sin(TAU * _phase)
	var tilt := 0.0
	var turn := 0.0
	match data.get("motion", "none"):
		"sway":
			tilt = deg_to_rad(amount) * wave
		"bob":
			up += amount * wave
		"spin":
			turn = TAU * _phase
		"pulse":
			size *= maxf(1.0 + amount / 100.0 * wave, MIN_SCALE)
	if is_flat:
		# The frame has +Y down. A picture turns in its own plane.
		var place := _rest_2d * Transform2D(-tilt - turn, Vector2.ONE * size, 0.0, Vector2.ZERO)
		place.origin.y -= up * _percent
		(pivot as Node2D).transform = place
		return
	var basis := _rest.basis * Basis(Vector3.UP, turn) * Basis(Vector3.BACK, tilt)
	(pivot as Node3D).transform = Transform3D(
		basis * Basis.from_scale(Vector3.ONE * size), _rest.origin + Vector3(0, up / 100.0, 0)
	)


## Starts the clip of the object as `play` tells. A clip that the model does not have is not an error:
## the file could change.
func _start_clip() -> void:
	if _player == null:
		return
	if _assigned != "":
		_player.seek(0.0, true)
		_player.stop()
		_assigned = ""
	_clip = data["animation"] if _player.has_animation(data["animation"]) else ""
	_clip_time = 0.0
	_is_clip_going = _clip != "" and data["play"] != "event"
	if data["play"] == "once" and not data["visible"]:
		_is_clip_going = false
	if _is_clip_going and _shot == "":
		_seek(_clip, 0.0)


## The time is counted here, so that nothing is lost where one clip ends and the other goes on.
func _advance_clip(delta: float) -> void:
	if _shot != "":
		var length := _player.get_animation(_shot).length
		_shot_time += delta
		if _shot_time < length:
			_seek(_shot, _shot_time)
			return
		delta = _shot_time - length
		if not _is_clip_going:
			_seek(_shot, length)  # nothing goes on, so the last picture stays
			_shot = ""
			return
		_seek(_shot, 0.0)  # the usual clip may not move everything that this one moved
		_shot = ""
	if not _is_clip_going:
		return
	var length := _player.get_animation(_clip).length
	_clip_time += delta
	if data["play"] == "loop":
		_clip_time = fposmod(_clip_time, length) if length > 0.0 else 0.0
	elif _clip_time >= length:
		_clip_time = length
		_is_clip_going = false
	_seek(_clip, _clip_time)


func _seek(clip: String, time: float) -> void:
	if _assigned != clip:
		_player.play(clip)
		_assigned = clip
	_player.seek(time, true)


static func _create_light(kind: String) -> Light3D:
	match kind:
		"directional":
			return DirectionalLight3D.new()
		"spot":
			var spot := SpotLight3D.new()
			spot.spot_range = LIGHT_RANGE_M
			return spot
	var omni := OmniLight3D.new()
	omni.omni_range = LIGHT_RANGE_M
	return omni


static func _create_plane() -> MeshInstance3D:
	var material := ShaderMaterial.new()
	material.shader = preload("res://shaders/webcam.gdshader")
	# Before other transparent objects: those in front are drawn over the person.
	material.render_priority = -1
	var mesh := QuadMesh.new()
	mesh.material = material
	var plane := MeshInstance3D.new()
	plane.mesh = mesh
	return plane


static func _create_label() -> Label:
	var label := Label.new()
	label.add_theme_font_override("font", load(FONT) as Font)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return label
