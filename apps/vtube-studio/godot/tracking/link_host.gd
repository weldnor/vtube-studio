class_name LinkHost
extends RefCounted
## Computes what the links of the objects give now. On the air the results are the lowest layer of
## `Commands`: over the saved values and under those of events and scripts.

## One link with everything that it needs from the scene.
class Rule:
	var object: String
	var field: String
	var axis: int  # -1 for a field with one value
	var channel: String
	var is_switch := false
	var is_on_above := false
	var threshold := 0.0
	var is_int := false
	var list: Array  # the saved value of a field with axes
	var saved := 0.0
	var from := 0.0
	var span := 1.0
	var low := 0.0
	var high := 0.0
	var smallest := 0.0
	var largest := 0.0

	func _init(data: Dictionary, link: Dictionary) -> void:
		object = data["id"]
		field = link["field"]
		channel = link["channel"]
		axis = ObjectLinks.AXES.find(link["axis"]) if link.has("axis") else -1
		var spec := SceneRegistry.field(data["type"], field)
		is_switch = spec["kind"] == "bool"
		if is_switch:
			is_on_above = link.has("above")
			threshold = link["above"] if is_on_above else link["below"]
			return
		is_int = spec["kind"] == "int"
		if axis >= 0:
			list = data[field]
			saved = list[axis]
		else:
			saved = data[field]
		from = link["from"][0]
		span = link["from"][1] - from
		low = link["to"][0]
		high = link["to"][1]
		smallest = spec["min"]
		largest = spec["max"]


var _tracking: Tracking
var _read: Dictionary = {}  # scene id -> [scene, rules]
## [channel, threshold] -> whether the channel is above it. Common for all links, so that "above" and
## "below" with one threshold always give opposite answers.
var _switches: Dictionary = {}


func _init(tracking: Tracking) -> void:
	_tracking = tracking


## Gives the values of the shown scenes to `commands`.
func tick(commands: Commands) -> void:
	var values := {}
	for id in commands.shown_scenes():
		var found := evaluate(commands.base.scenes[id])
		if not found.is_empty():
			values[id] = found
	commands.set_driven(values)


func clear() -> void:
	_switches.clear()
	_read.clear()


## Object id -> field -> value for the links of a complete scene, see `SceneChecker`. `numbers` replaces
## the channels, see `snapshot`.
func evaluate(scene: Dictionary, numbers: Dictionary = {}) -> Dictionary:
	var result := {}
	for rule: Rule in _rules_of(scene):
		var channel := rule.channel
		var number: float = numbers[channel] if numbers.has(channel) else _tracking.number(channel)
		var value: Variant
		if rule.is_switch:
			value = _is_above(channel, number, rule.threshold) == rule.is_on_above
		else:
			var way := clampf((number - rule.from) / rule.span, 0.0, 1.0)
			value = clampf(rule.saved + rule.low + (rule.high - rule.low) * way, rule.smallest, rule.largest)
			if rule.is_int:
				value = roundf(value)
		var values: Dictionary = result.get_or_add(rule.object, {})
		if rule.axis < 0:
			values[rule.field] = value
			continue
		if not values.has(rule.field):
			values[rule.field] = rule.list.duplicate()
		values[rule.field][rule.axis] = value
	return result


## Read once for a scene: this works in every frame.
func _rules_of(scene: Dictionary) -> Array[Rule]:
	var id: String = scene.get("id", "")
	if _read.has(id) and is_same(_read[id][0], scene):
		return _read[id][1]
	var rules: Array[Rule] = []
	for object: Dictionary in scene["objects"]:
		for link: Dictionary in object.get("links", []):
			rules.append(Rule.new(object, link))
	_read[id] = [scene, rules]
	return rules


## The channels that the scene follows as they are now, for `evaluate`.
func snapshot(scene: Dictionary) -> Dictionary:
	var result := {}
	for channel in ObjectLinks.channels(scene):
		result[channel] = _tracking.number(channel)
	return result


func _is_above(channel: String, number: float, threshold: float) -> bool:
	var key := [channel, threshold]
	if not _switches.has(key):
		_switches[key] = number > threshold
		return _switches[key]
	# At the ends of the channel the whole band would never be crossed.
	var about := Tracking.describe(channel)
	var half: float = about["hysteresis"] / 2.0
	if _switches[key]:
		_switches[key] = number > maxf(threshold - half, about["min"])
	else:
		_switches[key] = number >= minf(threshold + half, maxf(about["max"], threshold))
	return _switches[key]
