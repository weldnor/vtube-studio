class_name AvatarSprings
extends RefCounted
## Hair and clothes of a character. The godot-vrm add-on moves them, but its steps come from here:
## they follow the time of the scene and not that of the main loop.

const Secondary := preload("res://addons/vrm/vrm_secondary.gd")

var _skeleton: Skeleton3D
var _nodes: Array[Secondary] = []
var _steps := 0
var _step_s := 0.0
var _is_on := false
var _must_rest := true


## `model` must be in the tree.
func _init(model: Node3D, skeleton: Skeleton3D) -> void:
	_skeleton = skeleton
	_skeleton.modifier_callback_mode_process = Skeleton3D.MODIFIER_CALLBACK_MODE_PROCESS_MANUAL
	for node in model.find_children("*", "Node3D", true, false):
		if not node is Secondary or (node as Secondary).internal_modifier_node == null:
			continue
		var secondary := node as Secondary
		var processed: Signal = secondary.internal_modifier_node.modification_processed
		processed.disconnect(secondary._on_secondary_process_modification_processed)
		processed.connect(_tick.bind(secondary))
		_nodes.append(secondary)


## Whether the character has anything to move.
func has_any() -> bool:
	return _nodes.any(func(node: Secondary) -> bool: return not node.spring_bones.is_empty())


## Everything goes back to where it hangs without a movement.
func rest() -> void:
	_must_rest = true


## Call it after the bones are placed. Without `is_on` everything hangs as in the file.
func advance(steps: int, step_s: float, is_on: bool) -> void:
	if not is_on:
		_must_rest = true
	_is_on = is_on
	_steps = steps
	_step_s = step_s
	_skeleton.advance(steps * step_s)


## The skeleton asks for it before it is drawn, and forgets the result after that.
func _tick(secondary: Secondary) -> void:
	if not _is_on or secondary.skel == null:
		return
	if _must_rest:
		secondary.update_centers(_skeleton.global_transform)
		for i in secondary.spring_bones_internal.size():
			secondary.spring_bones_internal[i].setup(
				secondary.center_transforms_inv[secondary.springs_centers[i]], true
			)
		(func() -> void: _must_rest = false).call_deferred()
	for i in maxi(_steps, 1):
		secondary.tick_spring_bones(_step_s)
