class_name ObjectLinks
extends RefCounted
## The links of an object: its fields that follow channels of `Tracking`. In a project they are a list
## in the field `links` of the object:
##
## {"field": "rotation", "channel": "head_tilt", "from": [-30, 30], "to": [15, -15]} adds a number to
## the saved one, {"field": "position", "axis": "y", ...} does it with one axis, and
## {"field": "visible", "channel": "mouth_open", "above": 0.3} (or "below") replaces a switch.

const NUMBER_KINDS: Array[String] = ["float", "int"]
const AXES := "xyz"


## The axes of a field that can be linked: [""] for a number and a switch, letters for a list, and
## nothing for other fields.
static func axes(type: String, field: String) -> PackedStringArray:
	if SceneRegistry.is_logic(type):
		return []
	match SceneRegistry.fields(type).get(field, {}).get("kind", ""):
		"float", "int", "bool":
			return [""]
		"vector2":
			return ["x", "y"]
		"vector3":
			return ["x", "y", "z"]
	return []


## "position.y"
static func title(link: Dictionary) -> String:
	var axis := str(link.get("axis", ""))
	return str(link.get("field", "")) + ("." + axis if axis != "" else "")


## Every mistake in the list, one text each.
static func check(type: String, value: Variant) -> PackedStringArray:
	if not value is Array:
		return ["must be a list of links"]
	var errors: PackedStringArray = []
	var seen := {}
	for i: int in value.size():
		var link: Variant = value[i]
		if not link is Dictionary or not link.get("field") is String:
			errors.append("link number %d has no text 'field'" % (i + 1))
			continue
		var place := title(link)
		for problem in _check_link(type, link):
			errors.append("link of '%s': %s" % [place, problem])
		if seen.has(place):
			errors.append("link of '%s': there is another link of it already" % place)
		seen[place] = true
	return errors


static func _check_link(type: String, link: Dictionary) -> PackedStringArray:
	var field: String = link["field"]
	var possible := axes(type, field)
	if not SceneRegistry.fields(type).has(field):
		return ["there is no such field"]
	if possible.is_empty():
		return ["this field cannot be linked"]
	var errors: PackedStringArray = []
	var axis: Variant = link.get("axis", "")
	if axis is not String or axis not in possible:
		errors.append(
			"the field has no axes" if possible == PackedStringArray([""])
			else "'axis' must be one of: %s" % ", ".join(possible)
		)
	var channel: Variant = link.get("channel")
	var why := Tracking.why_not(channel) if channel is String else "'channel' must be a text"
	if why != "":
		errors.append(why)
	var is_switch: bool = SceneRegistry.fields(type)[field]["kind"] == "bool"
	var wanted: Array = ["above", "below"] if is_switch else ["from", "to"]
	for key: Variant in link:
		if key not in ["field", "axis", "channel"] and key not in wanted:
			errors.append("unknown setting '%s'" % key)
	if is_switch:
		if link.has("above") == link.has("below"):
			errors.append("needs either 'above' or 'below'")
		elif not _is_finite(link.get("above", link.get("below"))):
			errors.append("the threshold must be a number")
		return errors
	for key: String in wanted:
		var pair: Variant = link.get(key)
		if not pair is Array or pair.size() != 2 or not pair.all(_is_finite):
			errors.append("'%s' must be a list of 2 numbers" % key)
		elif key == "from" and pair[0] >= pair[1]:
			errors.append("'from' must begin with the smaller number")
	return errors


static func _is_finite(value: Variant) -> bool:
	return ParamSpec.is_number(value) and is_finite(value)


static func find(links: Array, field: String, axis: String) -> Dictionary:
	for link: Variant in links:
		if link is Dictionary and link.get("field") == field and str(link.get("axis", "")) == axis:
			return link
	return {}


## The list with this link in the place of the old one of its field; an empty link only takes it away.
static func with(links: Array, field: String, axis: String, link: Dictionary) -> Array:
	var old := find(links, field, axis)
	var result: Array = []
	for item: Variant in links:
		if not is_same(item, old):
			result.append(item)
		elif not link.is_empty():
			result.append(link)
	if old.is_empty() and not link.is_empty():
		result.append(link)
	return result


## A link with sensible settings, so that the object moves the same way as the person.
static func suggest(type: String, field: String, axis: String, channel: String) -> Dictionary:
	var spec: Dictionary = SceneRegistry.fields(type)[field]
	var about := Tracking.describe(channel)
	var span: Array = about["span"]
	var link := {"field": field, "channel": channel}
	if axis != "":
		link["axis"] = axis
	if spec["kind"] == "bool":
		link["above"] = snappedf(lerpf(maxf(span[0], 0.0), span[1], 0.3), 0.01)
		return link
	var is_flat := SceneRegistry.is_flat(type)
	var size: float
	match field:
		"rotation":
			size = 15.0
		"position":
			size = 5.0 if is_flat else 10.0
		"scale":
			size = 0.5
		_:
			size = minf((spec["max"] - spec["min"]) / 4.0, maxf(absf(spec["default"]), 1.0)
				if ParamSpec.is_number(spec["default"]) else 10.0)
	var to: Array = [-size if span[0] < 0.0 else 0.0, size]
	# These rotations grow the other way round than their channels.
	var is_tilt := channel in ["head_tilt", "hand_left_tilt", "hand_right_tilt"] and axis in ["", "z"]
	if field == "rotation" and (is_tilt or [channel, axis] == ["head_nod", "x"]):
		to = [size, -size]
	link["from"] = span.duplicate()
	link["to"] = to
	return link


## The channels that the objects of a scene follow.
static func channels(scene: Dictionary) -> PackedStringArray:
	var result: PackedStringArray = []
	for object: Dictionary in scene.get("objects", []):
		for link: Dictionary in object.get("links", []):
			if link["channel"] not in result:
				result.append(link["channel"])
	return result
