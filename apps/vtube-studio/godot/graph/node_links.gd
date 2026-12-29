class_name NodeLinks
extends RefCounted
## The links of a sound node: its numbers that follow channels of `Tracking`. In a project they are a
## list in the field `links` of the node, with items like those of `ObjectLinks`:
##
## {"field": "semitones", "channel": "smile", "from": [0, 1], "to": [0, 4]} adds a number to the saved one.
## Nodes of the picture have no links.


## Whether the parameter can follow a channel.
static func can_link(type: String, key: String) -> bool:
	if not NodeRegistry.is_audio(type):
		return false
	return NodeRegistry.TYPES[type]["params"].get(key, {}).get("kind", "") == "float"


## Every mistake in the list, one text each.
static func check(type: String, value: Variant) -> PackedStringArray:
	if not value is Array:
		return ["'links' must be a list of links"]
	var errors: PackedStringArray = []
	if not value.is_empty() and not NodeRegistry.is_audio(type):
		return ["only sound nodes can follow channels, not %s" % type]
	var seen := {}
	for i: int in value.size():
		var link: Variant = value[i]
		if not link is Dictionary or not link.get("field") is String:
			errors.append("link number %d has no text 'field'" % (i + 1))
			continue
		var key: String = link["field"]
		for problem in _check_link(type, link):
			errors.append("link of '%s': %s" % [key, problem])
		if seen.has(key):
			errors.append("link of '%s': there is another link of it already" % key)
		seen[key] = true
	return errors


static func _check_link(type: String, link: Dictionary) -> PackedStringArray:
	var key: String = link["field"]
	if not NodeRegistry.TYPES[type]["params"].has(key):
		return ["there is no such parameter"]
	if not can_link(type, key):
		return ["this parameter cannot be linked"]
	var errors: PackedStringArray = []
	var channel: Variant = link.get("channel")
	var why := Tracking.why_not(channel) if channel is String else "'channel' must be a text"
	if why != "":
		errors.append(why)
	for name: Variant in link:
		if name not in ["field", "channel", "from", "to"]:
			errors.append("unknown setting '%s'" % name)
	for name: String in ["from", "to"]:
		var pair: Variant = link.get(name)
		if not pair is Array or pair.size() != 2 or not pair.all(_is_finite):
			errors.append("'%s' must be a list of 2 numbers" % name)
		elif name == "from" and pair[0] >= pair[1]:
			errors.append("'from' must begin with the smaller number")
	return errors


static func _is_finite(value: Variant) -> bool:
	return ParamSpec.is_number(value) and is_finite(value)


## A link with sensible settings: the whole channel moves the number by a quarter of its range.
static func suggest(type: String, key: String, channel: String) -> Dictionary:
	var spec: Dictionary = NodeRegistry.TYPES[type]["params"][key]
	var span: Array = Tracking.describe(channel)["span"]
	var size: float = snappedf((spec["max"] - spec["min"]) / 4.0, 0.01)
	return {
		"field": key, "channel": channel,
		"from": span.duplicate(), "to": [-size if span[0] < 0.0 else 0.0, size],
	}


## The values of the linked parameters now: key -> number. `number` gives the value of a channel by its
## name, for example `Tracking.number`.
static func values(node: Project.GraphNodeData, number: Callable) -> Dictionary:
	var result := {}
	for link: Dictionary in node.links:
		var spec: Dictionary = NodeRegistry.TYPES[node.type]["params"][link["field"]]
		var from: Array = link["from"]
		var to: Array = link["to"]
		var way := clampf((number.call(link["channel"]) - from[0]) / (from[1] - from[0]), 0.0, 1.0)
		result[link["field"]] = clampf(
			node.params[link["field"]] + lerpf(to[0], to[1], way), spec["min"], spec["max"]
		)
	return result


## The channels that these links follow.
static func channels(links: Array) -> PackedStringArray:
	var result: PackedStringArray = []
	for link: Dictionary in links:
		if link["channel"] not in result:
			result.append(link["channel"])
	return result
