class_name AvatarMotion
extends RefCounted
## A pose or an animation of a character from a VRM Animation file (.vrma). It fits any character: every
## turn is counted from the T pose, in the axes of the character, inside of the bone above.
## A pose is an animation with one moment.

const DAMAGED := "is damaged and cannot be opened"
const NOT_VRMA := "is not a VRM animation"
const EXTENSION := "VRMC_vrm_animation"
## Smooth curves become straight pieces, so many between two moments.
const CURVE_PIECES := 4
const MAX_DEPTH := 1000  # a damaged file may have a circle
## glTF: component type -> [size, the biggest whole number]. Zero is for floats.
const COMPONENTS: Dictionary = {
	5120: [1, 127.0], 5121: [1, 255.0], 5122: [2, 32767.0], 5123: [2, 65535.0], 5126: [4, 0.0],
}


class Track:
	var times: PackedFloat32Array = []
	var values: Array = []  # of Quaternion or Vector3

	func at(time: float) -> Variant:
		var next := times.bsearch(time, false)
		if next == 0:
			return values[0]
		if next == times.size():
			return values[-1]
		var part := (time - times[next - 1]) / (times[next] - times[next - 1])
		if values[next] is Quaternion:
			return (values[next - 1] as Quaternion).slerp(values[next], part)
		return (values[next - 1] as Vector3).lerp(values[next], part)

	func _add(time: float, value: Vector4, is_turn: bool) -> void:
		times.append(time)
		if is_turn:
			var turn := Quaternion(value.x, value.y, value.z, value.w)
			values.append(turn.normalized() if turn.length_squared() > 0.0001 else Quaternion.IDENTITY)
		else:
			values.append(Vector3(value.x, value.y, value.z))


static var _known: Dictionary = {}  # path -> [version of the file, AvatarMotion or null, error]

## In seconds, 0 for a pose.
var length := 0.0
## Name of a bone, as in `SkeletonProfileHumanoid` -> Track of Quaternion.
var turns: Dictionary = {}
## Where the hips are from their rest, in heights of the hips over the floor. May be null.
var hips: Track


## The motion of a file, or null when it cannot be read, see `check`. It is read once.
static func open(path: String) -> AvatarMotion:
	return _look_at(path)[1]


## Returns an error text or an empty string.
static func check(path: String) -> String:
	return _look_at(path)[2]


## The same as `check` for any thread: reads the file and remembers nothing.
static func read_error(path: String) -> String:
	return AvatarMotion.new()._read(path)


## The file was replaced: its time has whole seconds, so the new one may look like the old one.
static func forget(path: String) -> void:
	_known.erase(path)


## A pose from turns of bones: name -> Quaternion. `hips_place` is like in `hips`.
static func from_pose(bones: Dictionary, hips_place := Vector3.ZERO) -> AvatarMotion:
	var result := AvatarMotion.new()
	for name: String in bones:
		result.turns[name] = _still(bones[name])
	result.hips = _still(hips_place)
	return result


## Whether it moves an arm. `side` is "left" or "right".
func has_arm(side: String) -> bool:
	return ["UpperArm", "LowerArm", "Hand"].any(
		func(part: String) -> bool: return turns.has(side.capitalize() + part)
	)


static func _still(value: Variant) -> Track:
	var track := Track.new()
	track.times = [0.0]
	track.values = [value]
	return track


static func _look_at(path: String) -> Array:
	var version := [
		ProjectFiles._size_of(path), FileAccess.get_modified_time(path) if FileAccess.file_exists(path) else 0
	]
	if not _known.has(path) or _known[path][0] != version:
		var motion := AvatarMotion.new()
		var error := motion._read(path)
		_known[path] = [version, motion if error == "" else null, error]
	return _known[path]


# Reading.


func _read(path: String) -> String:
	var file := FileAccess.open(path, FileAccess.READ)
	var json := AvatarLoader._read_json(file)
	if json.is_empty():
		return DAMAGED
	var about: Variant = _dictionary(json.get("extensions")).get(EXTENSION)
	if not about is Dictionary:
		return NOT_VRMA
	file.seek(file.get_position() + 8)  # the header of the binary part
	var binary := file.get_buffer(file.get_length() - file.get_position())
	var nodes: Array = json["nodes"] if json.get("nodes") is Array else []
	var bones := {}  # number of a node -> name of the bone
	var humanoid := _dictionary(_dictionary(about.get("humanoid")).get("humanBones"))
	for name: String in humanoid:
		var node := AvatarLoader._index(_dictionary(humanoid[name]).get("node"))
		if node >= 0 and node < nodes.size():
			bones[node] = name.left(1).to_upper() + name.substr(1)
	var animation := AvatarLoader._item(json.get("animations"), 0)
	if bones.is_empty() or animation.is_empty():
		return NOT_VRMA

	var parents := {}
	for i in nodes.size():
		var children: Variant = _dictionary(nodes[i]).get("children")
		for child: Variant in children if children is Array else []:
			parents[AvatarLoader._index(child)] = i
	var channels: Variant = animation.get("channels")
	for channel: Variant in channels if channels is Array else []:
		var target := _dictionary(_dictionary(channel).get("target"))
		var node := AvatarLoader._index(target.get("node"))
		var what := str(target.get("path"))
		if not bones.has(node) or what != "rotation" and (what != "translation" or bones[node] != "Hips"):
			continue
		var sampler := AvatarLoader._item(
			animation.get("samplers"), AvatarLoader._index(channel.get("sampler"))
		)
		var track := _read_track(json, binary, sampler, what == "rotation")
		if track == null:
			return DAMAGED
		var above := _rest_of(nodes, parents, parents.get(node, -1))
		var rest := _rest_of(nodes, parents, node)
		if what == "rotation":
			var before := above.basis.get_rotation_quaternion()
			var after := rest.basis.get_rotation_quaternion().inverse()
			for i in track.values.size():
				track.values[i] = (before * track.values[i] * after).normalized()
			turns[bones[node]] = track
		elif rest.origin.y > 0.001:
			for i in track.values.size():
				track.values[i] = (above * track.values[i] - rest.origin) / rest.origin.y
			hips = track
		length = maxf(length, track.times[-1])
	return "" if not turns.is_empty() or hips != null else NOT_VRMA


## The place of a node in the T pose. -1 is the scene.
static func _rest_of(nodes: Array, parents: Dictionary, index: int) -> Transform3D:
	var result := Transform3D.IDENTITY
	for step in MAX_DEPTH:
		if index < 0:
			break
		result = _place_of(_dictionary(nodes[index])) * result
		index = parents.get(index, -1)
	return result


static func _place_of(node: Dictionary) -> Transform3D:
	var at := _numbers(node.get("translation"), [0, 0, 0])
	var turn := _numbers(node.get("rotation"), [0, 0, 0, 1])
	var size := _numbers(node.get("scale"), [1, 1, 1])
	var rotation := Quaternion(turn[0], turn[1], turn[2], turn[3])
	if rotation.length_squared() < 0.0001:
		rotation = Quaternion.IDENTITY
	return Transform3D(
		Basis(rotation.normalized()) * Basis.from_scale(Vector3(size[0], size[1], size[2])),
		Vector3(at[0], at[1], at[2])
	)


static func _numbers(value: Variant, usual: Array) -> Array:
	return value if value is Array and value.size() == usual.size() and value.all(ParamSpec.is_number) else usual


## Null when something is wrong with it.
static func _read_track(
	json: Dictionary, binary: PackedByteArray, sampler: Dictionary, is_turn: bool
) -> Track:
	var times := _read_numbers(json, binary, sampler.get("input"), "SCALAR")
	var width := 4 if is_turn else 3
	var numbers := _read_numbers(json, binary, sampler.get("output"), "VEC%d" % width)
	var is_curve: bool = sampler.get("interpolation") == "CUBICSPLINE"
	var is_step: bool = sampler.get("interpolation") == "STEP"
	if times.is_empty() or numbers.size() != times.size() * width * (3 if is_curve else 1):
		return null
	for i in range(1, times.size()):
		if not times[i] > times[i - 1]:
			return null
	for number in numbers:
		if not is_finite(number):
			return null
	if times[0] < 0.0 or not is_finite(times[-1]):
		return null
	var points: Array[Vector4] = []
	for i in range(0, numbers.size(), width):
		points.append(Vector4(numbers[i], numbers[i + 1], numbers[i + 2], numbers[i + 3] if is_turn else 0.0))
	var result := Track.new()
	for i in times.size():
		if is_curve:
			if i > 0:
				_add_curve(result, times[i - 1], times[i], points.slice(i * 3 - 2, i * 3 + 2), is_turn)
			result._add(times[i], points[i * 3 + 1], is_turn)
			continue
		if is_step and i > 0:
			# The old value stays until the very end.
			result._add(lerpf(times[i - 1], times[i], 0.999), points[i - 1], is_turn)
		result._add(times[i], points[i], is_turn)
	return result


## `points` are the value and the way out of the first moment, the way into the second one and its value.
static func _add_curve(
	track: Track, from: float, to: float, points: Array[Vector4], is_turn: bool
) -> void:
	for piece in range(1, CURVE_PIECES):
		var t := float(piece) / CURVE_PIECES
		var t2 := t * t
		var t3 := t2 * t
		var value := (
			points[0] * (2.0 * t3 - 3.0 * t2 + 1.0) + points[1] * ((t3 - 2.0 * t2 + t) * (to - from))
			+ points[2] * ((t3 - t2) * (to - from)) + points[3] * (3.0 * t2 - 2.0 * t3)
		)
		track._add(lerpf(from, to, t), value, is_turn)


## All numbers of an accessor one after another, or nothing when it is wrong.
static func _read_numbers(
	json: Dictionary, binary: PackedByteArray, index: Variant, type: String
) -> PackedFloat32Array:
	var accessor := AvatarLoader._item(json.get("accessors"), AvatarLoader._index(index))
	var view := AvatarLoader._item(
		json.get("bufferViews"), AvatarLoader._index(accessor.get("bufferView"))
	)
	var kind := AvatarLoader._index(accessor.get("componentType"))
	var count := AvatarLoader._index(accessor.get("count"))
	if view.is_empty() or accessor.get("type") != type or count <= 0 or accessor.has("sparse"):
		return []
	if not COMPONENTS.has(kind):
		return []
	var width := 1 if type == "SCALAR" else type.right(1).to_int()
	var size: int = COMPONENTS[kind][0]
	var start := (
		maxi(AvatarLoader._index(view.get("byteOffset")), 0)
		+ maxi(AvatarLoader._index(accessor.get("byteOffset")), 0)
	)
	var stride := AvatarLoader._index(view.get("byteStride"))
	if stride <= 0:
		stride = width * size
	if count > binary.size() or start + stride * (count - 1) + width * size > binary.size():
		return []
	if kind == 5126 and stride == width * size:
		return binary.slice(start, start + stride * count).to_float32_array()
	var result: PackedFloat32Array = []
	for i in count:
		for part in width:
			var at := start + stride * i + size * part
			var number := 0.0
			match kind:
				5120:
					number = binary.decode_s8(at)
				5121:
					number = binary.decode_u8(at)
				5122:
					number = binary.decode_s16(at)
				5123:
					number = binary.decode_u16(at)
				5126:
					number = binary.decode_float(at)
			result.append(number if kind == 5126 else maxf(number / COMPONENTS[kind][1], -1.0))
	return result


static func _dictionary(value: Variant) -> Dictionary:
	return value if value is Dictionary else {}


# Writing.


## The file of a pose, which other programs can open too. The bones stand in the T pose of `skeleton`,
## `place` is where it is in the character.
static func write_pose(
	bones: Dictionary, hips_place: Vector3, skeleton: Skeleton3D, place: Transform3D
) -> PackedByteArray:
	var profile := SkeletonProfileHumanoid.new()
	var names: PackedStringArray = []
	var points := {}  # in the character, metres
	for i in profile.bone_size:
		var name := profile.get_bone_name(i)
		if name not in ["Root", "Jaw", "LeftEye", "RightEye"] and skeleton.find_bone(name) >= 0:
			names.append(name)
			points[name] = (place * skeleton.get_bone_global_rest(skeleton.find_bone(name))).origin
	var nodes: Array = []
	var human := {}
	var binary: PackedByteArray = []
	var views: Array = []
	var accessors: Array = []
	var add := func(numbers: PackedFloat32Array, type: String) -> int:
		var bytes := numbers.to_byte_array()
		views.append({"buffer": 0, "byteOffset": binary.size(), "byteLength": bytes.size()})
		binary.append_array(bytes)
		accessors.append({
			"bufferView": views.size() - 1, "componentType": 5126, "count": 1, "type": type,
			"min": Array(numbers), "max": Array(numbers),
		})
		return accessors.size() - 1
	var time: int = add.call(PackedFloat32Array([0.0]), "SCALAR")
	var channels: Array = []
	var samplers: Array = []
	var move := func(node: int, what: String, numbers: PackedFloat32Array) -> void:
		samplers.append({
			"input": time, "interpolation": "LINEAR",
			"output": add.call(numbers, "VEC%d" % numbers.size()),
		})
		channels.append({"sampler": samplers.size() - 1, "target": {"node": node, "path": what}})
	for i in names.size():
		var name := names[i]
		var parent := profile.get_bone_parent(profile.find_bone(name))
		while parent != "" and parent not in names:
			parent = profile.get_bone_parent(profile.find_bone(parent))
		var at: Vector3 = points[name] - points.get(parent, Vector3.ZERO)
		nodes.append({"name": name, "translation": [at.x, at.y, at.z]})
		if parent != "":
			var above: Dictionary = nodes[names.find(parent)]
			above.get_or_add("children", []).append(i)
		human[name.left(1).to_lower() + name.substr(1)] = {"node": i}
		var turn: Quaternion = bones.get(name, Quaternion.IDENTITY)
		move.call(i, "rotation", PackedFloat32Array([turn.x, turn.y, turn.z, turn.w]))
		if name == "Hips":
			var to := at + hips_place * at.y
			move.call(i, "translation", PackedFloat32Array([to.x, to.y, to.z]))
	var json := {
		"asset": {"version": "2.0", "generator": "vtube-studio"},
		"extensionsUsed": [EXTENSION],
		"extensions": {EXTENSION: {"specVersion": "1.0", "humanoid": {"humanBones": human}}},
		"scene": 0, "scenes": [{"nodes": [names.find("Hips")]}], "nodes": nodes,
		"animations": [{"name": "pose", "channels": channels, "samplers": samplers}],
		"buffers": [{"byteLength": binary.size()}], "bufferViews": views, "accessors": accessors,
	}
	var text := JSON.stringify(json).to_utf8_buffer()
	while text.size() % 4 != 0:
		text.append(0x20)
	var result: PackedByteArray = []
	for part: Array in [["glTF", 2, 28 + text.size() + binary.size()], [text.size(), "JSON"]]:
		for item: Variant in part:
			result.append_array(_word(item))
	result.append_array(text)
	result.append_array(_word(binary.size()))
	result.append_array(PackedByteArray([0x42, 0x49, 0x4E, 0]))  # "BIN" and a zero
	result.append_array(binary)
	return result


static func _word(value: Variant) -> PackedByteArray:
	if value is String:
		return (value as String).to_ascii_buffer()
	return PackedInt32Array([value]).to_byte_array()
