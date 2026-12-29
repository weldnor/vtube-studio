class_name LatencyStats
extends RefCounted
## Collects durations and gives the mean and the 95th percentile in milliseconds.

var _values: PackedFloat64Array = []


func add_us(value: float) -> void:
	_values.append(value / 1000.0)


## Same shape as the `stats` messages of the Python processes. Starts a new period.
func take() -> Dictionary:
	if _values.is_empty():
		return {}
	var sorted := _values.duplicate()
	sorted.sort()
	_values.clear()
	var sum := 0.0
	for value in sorted:
		sum += value
	var p95 := sorted[mini(sorted.size() - 1, int(sorted.size() * 0.95))]
	return {"mean": sum / sorted.size(), "p95": p95}


static func text(stats: Dictionary) -> String:
	return "%.1f/%.1fms" % [stats["mean"], stats["p95"]] if stats.has("mean") else "-"
