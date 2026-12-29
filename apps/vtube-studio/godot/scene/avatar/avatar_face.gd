class_name AvatarFace
extends RefCounted
## The face of a character: turns channels of the face into its expressions. A character with the
## expressions of ARKit ("Perfect Sync") gets every movement as it is, others get a few common ones.

## So many of the 51 names make "Perfect Sync".
const PERFECT := 40
const EMOTIONS: Array[String] = ["happy", "angry", "sad", "relaxed", "surprised"]
const VISEMES: Array[String] = ["aa", "ih", "ou", "ee", "oh"]
## Expressions of VRM that tracking moves, besides `EMOTIONS` and `VISEMES`. The others are the own ones.
const MOVED: Array[String] = [
	"neutral", "blink", "blinkleft", "blinkright", "lookup", "lookdown", "lookleft", "lookright"
]
## Characters have no common name for raised eyebrows.
const BROWS: Array[String] = ["browinnerup", "browsup", "brow_up", "browup", "eyebrowup", "eyebrow_up"]
## A smile while talking is not the whole joy.
const SMILE := 0.5
const EMOTION_S := 0.25
const FOLLOW_S := 0.03
## Below the first the mouth is closed, above the second its shape is all there.
const TALK := Vector2(0.04, 0.2)
## The vowels of the voice as movements of ARKit. All that speech moves is here, the voice replaces it.
const VOICE_SHAPES: Dictionary = {
	"jawopen": {"aa": 0.7, "ih": 0.15, "ou": 0.15, "ee": 0.35, "oh": 0.45},
	"mouthfunnel": {"oh": 0.6, "ou": 0.2},
	"mouthpucker": {"ou": 0.7},
	"mouthstretchleft": {"ih": 0.4, "ee": 0.3},
	"mouthstretchright": {"ih": 0.4, "ee": 0.3},
	"mouthclose": {},
}


## What an expression changes: a shape of a mesh, or a property of a material.
class Target:
	var mesh: MeshInstance3D
	var shape := -1
	var resource: Resource
	var property := ""
	var base: Variant = 0.0
	var sum: Variant = 0.0
	var shown: Variant = null

	func show() -> void:
		if sum is float:
			sum = maxf(sum, 0.0) if mesh == null else clampf(sum, 0.0, 1.0)
		if is_same(shown, sum) or shown != null and shown == sum:
			return
		shown = sum
		if mesh != null:
			mesh.set_blend_shape_value(shape, sum)
		else:
			resource.set(property, sum)


class Look:
	var parts: Array = []  # [Target, value at full strength, counted from `base`]
	var is_binary := false
	var blocks: Dictionary = {}  # "blink", "look", "mouth" -> "block" or "blend"
	var turns_bones := false


var is_perfect := false

var _expressions: Dictionary = {}  # name in lower case -> Look
var _titles: Dictionary = {}  # name in lower case -> as the file has it
var _own: Dictionary = {}  # name in lower case -> title, see `own`
var _targets: Dictionary = {}  # path -> Target
var _movements: Array = []  # [channel, name in lower case, part of the face], only those that exist
var _weights: Dictionary = {}  # name -> now
var _emotions: Dictionary = {}  # name -> now
var _can_smile := false
var _voice := 0.0  # 0: the mouth follows the camera, 1: the voice


func _init(model: Node3D) -> void:
	for player: AnimationPlayer in model.find_children("*", "AnimationPlayer", true, false):
		player.active = false
		var root := player.get_node(player.root_node)
		for name in player.get_animation_list():
			if name != "RESET":
				_read(name.to_lower(), name, player.get_animation(name), root)
	var known := 0
	for channel in Protocol.FACE_MOVEMENTS:
		var name := channel.to_lower()
		known += int(_expressions.has(name))
		if has(name):
			_movements.append([channel, name, _part_of(name)])
	is_perfect = known >= PERFECT
	var happy: Look = _expressions.get("happy")
	_can_smile = has("happy") and "block" not in [happy.blocks.get("mouth"), happy.blocks.get("blink")]
	var moved := {}
	for name: String in EMOTIONS + VISEMES + MOVED + BROWS:
		moved[name] = true
	for channel in Protocol.FACE_MOVEMENTS:
		moved[channel.to_lower()] = true
	var titles: Array = []
	for name: String in _expressions:
		# The add-on keeps a second copy of the look for characters that look with their bones.
		var is_copy := name.begins_with("look") and name.ends_with("raw")
		if has(name) and not moved.has(name) and not is_copy:
			titles.append([_titles[name].to_lower(), name])
	titles.sort()
	for pair: Array in titles:
		_own[pair[1]] = _titles[pair[1]]


## Expressions of the file that nothing else moves, such as a blush or glasses: name in lower case -> title.
## They are shown like `EMOTIONS`.
func own() -> Dictionary:
	return _own.duplicate()


## Whether the character has the expression and it changes something.
func has(name: String) -> bool:
	return _expressions.has(name) and not (_expressions[name] as Look).parts.is_empty()


## The eyes look by expressions and not by bones.
func looks() -> bool:
	if is_perfect and has("eyelookoutleft") and has("eyelookinleft"):
		return true
	return has("lookleft") and has("lookright")


## Parts of the face that the character cannot show, for the user.
func missing(has_eye_bones: bool) -> PackedStringArray:
	var result: PackedStringArray = []
	var has_blink := has("eyeblinkleft") and has("eyeblinkright") if is_perfect else false
	var has_sides := has_blink or has("blinkleft") and has("blinkright")
	if not has_sides:
		result.append("separate eyes" if has("blink") else "blinking")
	if is_perfect and has("jawopen"):
		pass
	elif not VISEMES.any(has):
		result.append("mouth")
	elif not VISEMES.all(has):
		result.append("some shapes of the mouth")
	if not looks() and not has_eye_bones:
		result.append("look of the eyes")
	if not (is_perfect and has("mouthsmileleft")) and not _can_smile:
		result.append("smile")
	if _brows() == "" and not (is_perfect and has("browinnerup")):
		result.append("eyebrows")
	for emotion in EMOTIONS:
		if not has(emotion):
			result.append("emotion “%s”" % emotion.capitalize())
	return result


## `number` gives a channel by its name, see `Tracking`. `strength` is for everything but the eyelids
## and the look. `own_blink` is what the character does by itself. `emotion` is "none",
## one of `EMOTIONS` or of `own`, in any case; another name shows nothing. `mouth` is what moves the mouth:
## "camera", "voice" or "both".
func follow(
	delta: float, number: Callable, strength: float, own_blink: float, emotion: String,
	mouth := "camera"
) -> void:
	_voice = _share(number, mouth)
	var free := {"blink": 1.0, "look": 1.0, "mouth": 1.0, "": 1.0}
	emotion = emotion.to_lower()
	var is_known := emotion in EMOTIONS or _own.has(emotion)
	var names: Array = EMOTIONS.duplicate()
	names.append_array(_own.keys())
	for name: String in names:
		var now: float = move_toward(
			_emotions.get(name, 0.0), 1.0 if name == emotion and is_known and has(name) else 0.0,
			delta / EMOTION_S
		)
		_emotions[name] = now
		if name == "happy" and _can_smile:
			now = maxf(now, _weights.get("happy", 0.0))
		if now > 0.0:
			var blocks: Dictionary = (_expressions[name] as Look).blocks
			for part: String in blocks:
				# "block" is for any strength, but a face that jumps looks broken.
				var amount := minf(now * 4.0, 1.0) if blocks[part] == "block" else now
				free[part] = minf(free[part], 1.0 - amount)
	var wanted := (
		_detailed(number, strength, own_blink, free) if is_perfect
		else _common(number, strength, own_blink, free)
	)
	var way := 1.0 - exp(-delta / FOLLOW_S)
	var next := {}
	for name: String in _weights.merged(wanted):
		var now: float = lerpf(_weights.get(name, 0.0), wanted.get(name, 0.0), way)
		if now > 0.001 or wanted.has(name):
			next[name] = now
	_weights = next
	_show()


## The strength of an expression now.
func weight(name: String) -> float:
	return maxf(_weights.get(name, 0.0), _emotions.get(name, 0.0))


static func _part_of(name: String) -> String:
	if name.begins_with("eyelook"):
		return "look"
	if name.begins_with("eye"):
		return "blink"
	return "mouth" if name.begins_with("jaw") or name.begins_with("mouth") else ""


## How much of the mouth belongs to the voice. With both, the stronger one leads: a hand in front of the
## mouth does not stop the speech, and lips that the camera sees keep their shape.
static func _share(number: Callable, mouth: String) -> float:
	if mouth != "both":
		return 1.0 if mouth == "voice" else 0.0
	var voice: float = number.call("voice")
	return voice / maxf(voice + number.call("mouth_open"), 0.001)


func _brows() -> String:
	for name in BROWS:
		if has(name):
			return name
	return ""


func _detailed(
	number: Callable, strength: float, own_blink: float, free: Dictionary
) -> Dictionary:
	var result := {}
	for item: Array in _movements:
		var value: float = number.call(item[0])
		if _voice > 0.0 and VOICE_SHAPES.has(item[1]):
			var said := 0.0
			for vowel: String in VOICE_SHAPES[item[1]]:
				said += number.call("voice_" + vowel) * VOICE_SHAPES[item[1]][vowel]
			value = lerpf(value, said, _voice)
		if item[2] in ["mouth", ""]:
			value = minf(value * strength, 1.0)
		elif item[1].begins_with("eyeblink"):
			value = maxf(value, own_blink)
		result[item[1]] = value * free[item[2]]
	if not has("eyelookoutleft"):
		_look(result, number, free["look"])
	return result


func _common(number: Callable, strength: float, own_blink: float, free: Dictionary) -> Dictionary:
	var result := {}
	if has("blinkleft") and has("blinkright"):
		result["blinkleft"] = maxf(number.call("blink_left"), own_blink) * free["blink"]
		result["blinkright"] = maxf(number.call("blink_right"), own_blink) * free["blink"]
	elif has("blink"):
		result["blink"] = maxf(number.call("blink"), own_blink) * free["blink"]
	var smile := minf(number.call("smile") * strength, 1.0)
	_talk(result, number, strength, free["mouth"])
	_look(result, number, free["look"])
	if _can_smile:
		result["happy"] = smile * SMILE
	if _brows() != "":
		result[_brows()] = minf(number.call("brows") * strength, 1.0)
	return result


## Vowels from the form of the lips. While the mouth is closed they are all zero: the tracker sees
## some form of the lips always.
func _talk(result: Dictionary, number: Callable, strength: float, free: float) -> void:
	var open := minf(number.call("mouth_open") * strength, 1.0)
	var talk := smoothstep(TALK.x, TALK.y, open)
	var round_lips := minf((number.call("mouthFunnel") + number.call("mouthPucker")) / 0.8, 1.0)
	var stretch: float = (number.call("mouthStretchLeft") + number.call("mouthStretchRight")) / 2.0
	var wide := minf((stretch + number.call("smile")) / 1.2, 1.0) * (1.0 - round_lips)
	open *= talk
	var values := {
		"aa": open * (1.0 - round_lips) * (1.0 - 0.6 * wide),
		"oh": open * round_lips,
		"ee": open * wide * 0.6,
		"ou": talk * round_lips * (1.0 - open),
		"ih": talk * wide * (1.0 - open) * 0.6,
	}
	var lost := 0.0
	if _voice > 0.0:
		for name in VISEMES:
			var said := minf(number.call("voice_" + name) * strength, 1.0) * _voice
			values[name] = values[name] * (1.0 - _voice) + said
			if name in ["ih", "ou"] and not has(name):
				lost += said * 0.4  # a narrow mouth, but not a closed one
	for name: String in values:
		if has(name):
			result[name] = values[name] * free
		elif name in ["oh", "ee"]:  # the mouth is open anyway
			lost += values[name]
	if has("aa"):
		result["aa"] = minf(result["aa"] + lost * free, 1.0)


func _look(result: Dictionary, number: Callable, free: float) -> void:
	if not has("lookleft"):
		return
	# The character looks at the viewer, so its left is the right of the picture.
	var x: float = number.call("look_x")
	var y: float = number.call("look_y")
	result["lookleft"] = maxf(x, 0.0) * free
	result["lookright"] = maxf(-x, 0.0) * free
	result["lookup"] = maxf(y, 0.0) * free
	result["lookdown"] = maxf(-y, 0.0) * free


func _show() -> void:
	for target: Target in _targets.values():
		target.sum = target.base
	for name: String in _weights.merged(_emotions):
		if not _expressions.has(name):
			continue
		var expression: Look = _expressions[name]
		var amount := weight(name)
		if expression.is_binary:
			amount = 1.0 if amount > 0.5 else 0.0
		if amount > 0.0:
			for part: Array in expression.parts:
				(part[0] as Target).sum += part[1] * amount
	for target: Target in _targets.values():
		target.show()


func _read(name: String, title: String, animation: Animation, root: Node) -> void:
	if _expressions.has(name):
		return
	var expression := Look.new()
	_expressions[name] = expression
	_titles[name] = title
	expression.is_binary = animation.get_meta("vrm_is_binary", false)
	for pair: Array in [["blink", "blink"], ["look", "look_at"], ["mouth", "mouth"]]:
		var rule: Variant = animation.get_meta("vrm_override_" + pair[1], "")
		if rule is String and rule in ["block", "blend"]:
			expression.blocks[pair[0]] = rule
	for track in animation.get_track_count():
		if animation.track_get_key_count(track) == 0:
			continue
		var type := animation.track_get_type(track)
		if type == Animation.TYPE_ROTATION_3D:
			expression.turns_bones = true
			continue
		var target := _target(animation.track_get_path(track), type, root)
		if target == null:
			continue
		var value: Variant = animation.track_get_key_value(track, 0)
		if typeof(value) == typeof(target.base):
			expression.parts.append([target, value - target.base])


func _target(path: NodePath, type: Animation.TrackType, root: Node) -> Target:
	var key := str(path)
	if _targets.has(key):
		return _targets[key]
	var target := Target.new()
	if type == Animation.TYPE_BLEND_SHAPE:
		target.mesh = root.get_node_or_null(NodePath(path.get_concatenated_names())) as MeshInstance3D
		if target.mesh == null:
			return null
		target.shape = target.mesh.find_blend_shape_by_name(path.get_concatenated_subnames())
		if target.shape < 0:
			return null
	else:
		# For example "Head:mesh:surface_1/material:shader_parameter/_Color".
		var owner: Object = root.get_node_or_null(NodePath(path.get_concatenated_names()))
		for i in path.get_subname_count() - 1:
			owner = owner.get(path.get_subname(i)) as Object if owner != null else null
		target.resource = owner as Resource
		if target.resource == null:
			return null
		target.property = path.get_subname(path.get_subname_count() - 1)
		target.base = target.resource.get(target.property)
		if typeof(target.base) not in [TYPE_FLOAT, TYPE_COLOR, TYPE_VECTOR3, TYPE_VECTOR4]:
			return null
	_targets[key] = target
	return target
