class_name ParamSpec
extends RefCounted
## Checks values against their descriptions, for parameters of nodes and fields of scenes alike.
##
## Kinds: "float", "int", "bool", "vector3" and "vector2" (lists of numbers), "text", "color"
## ("#rrggbb"), "background" ("video", "transparent" or a color), "model", "avatar", "image", "lut"
## and "sound" (path to a file), "pose" (the same for a pose or an animation of a character; with `optional`
## it may be an empty text),
## "script" (path to a .lua file, or an empty text), "animation" (name of a clip of the model, or an empty text), "device" (camera index or name),
## "scene" (id of a scene of the project), "scene_camera" (id of a camera of the scene that the node shows,
## or an empty text for the active one), "links" (see `ObjectLinks`, `type` is that of the object) and
## "choice" (a key of `options`, which maps the keys to
## names for the user) and "expression" (a key of `options`, or the name of an expression of the character,
## which is known only after its file is loaded).


## Returns an error text, or an empty string when the value fits the description.
static func check(spec: Dictionary, value: Variant) -> String:
	match spec["kind"]:
		"float":
			return _check_number(spec, value)
		"int":
			if not is_integer(value):
				return "must be an integer"
			return _check_number(spec, value)
		"bool":
			return "" if value is bool else "must be true or false"
		"vector3":
			return _check_vector(spec, value, 3)
		"vector2":
			return _check_vector(spec, value, 2)
		"text", "animation":
			return "" if value is String else "must be a text"
		"color":
			return "" if is_color(value) else 'must be a color like "#ffcc00"'
		"background":
			if value is String and value in ["video", "transparent"] or is_color(value):
				return ""
			return 'must be "video", "transparent" or a color like "#ffcc00"'
		"scene":
			return "" if value is String and value != "" else "must be the id of a scene"
		"scene_camera":
			return "" if value is String else 'must be the id of a camera, or "" for the active one'
		"device":
			if value is String and value != "" or is_integer(value) and value >= 0:
				return ""
			return "must be a camera index or name"
		"model":
			return _check_file(value, "a model", Assets.MODEL_EXTENSIONS, ".glb and .gltf models are")
		"avatar":
			return _check_file(value, "a character", Assets.AVATAR_EXTENSIONS, ".vrm characters are")
		"image":
			return _check_file(
				value, "an image", Assets.IMAGE_EXTENSIONS, "PNG, JPEG and WebP images are"
			)
		"lut":
			return _check_file(value, "a LUT", Assets.LUT_EXTENSIONS, ".cube tables are")
		"sound":
			return _check_file(value, "a sound", Assets.SOUND_EXTENSIONS, "WAV, OGG and MP3 sounds are")
		"pose":
			if value is String and value == "" and spec.get("optional", false):
				return ""
			return _check_file(
				value, "a pose", Assets.POSE_EXTENSIONS, ".vrma poses and animations are"
			)
		"script":
			if value is String and value == "":
				return ""
			return _check_file(value, "a script", Assets.SCRIPT_EXTENSIONS, ".lua scripts are")
		"links":
			return "; ".join(ObjectLinks.check(spec["type"], value))
		"expression":
			if value is String and value.strip_edges() != "":
				return ""
			return 'must be "none", an emotion like "happy" or the name of an expression of the character'
		"choice":
			if value is String and spec["options"].has(value):
				return ""
			return "must be one of: %s" % ", ".join(spec["options"].keys())
	return "has an unknown kind"


static func is_number(value: Variant) -> bool:
	return value is int or value is float


## JSON has no integers: Godot reads every number as a float.
static func is_integer(value: Variant) -> bool:
	return value is int or value is float and value == floorf(value)


static func is_color(value: Variant) -> bool:
	return (
		value is String
		and value.length() == 7
		and value.begins_with("#")
		and (value as String).substr(1).is_valid_hex_number()
	)


static func _check_number(spec: Dictionary, value: Variant) -> String:
	if not is_number(value) or is_nan(value):  # scripts can make a NaN
		return "must be a number"
	if value < spec["min"] or value > spec["max"]:
		return "is %s, but must be between %s and %s" % [value, spec["min"], spec["max"]]
	return ""


static func _check_vector(spec: Dictionary, value: Variant, size: int) -> String:
	if not value is Array or (value as Array).size() != size:
		return "must be a list of %d numbers" % size
	for item: Variant in value:
		var error := _check_number(spec, item)
		if error != "":
			return error
	return ""


static func _check_file(
	value: Variant, what: String, extensions: Array[String], supported: String
) -> String:
	if not value is String or value == "":
		return "must be a path to %s file" % what
	if (value as String).get_extension().to_lower() not in extensions:
		return "cannot load '%s': only %s supported" % [value, supported]
	return ""
