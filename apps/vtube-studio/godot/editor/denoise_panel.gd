class_name DenoisePanel
extends ProcessPanel
## What the "Noise removal" node says about its model.

const NOT_REMOVED := "The noise is not removed."


func _notes_of(state: String, _about: Dictionary) -> PackedStringArray:
	return [] if state in [ProcessLink.OFF, ProcessLink.WORKING] else [NOT_REMOVED]
