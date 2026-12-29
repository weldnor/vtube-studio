class_name LiveGraph
extends Node
## Keeps the picture going while the project is being edited.
##
## New parameters go to the running passes. A new structure gets its own passes, which replace
## the old ones only after they have drawn a frame. While the project has errors, nothing is
## drawn and the last good frame stays in the textures.

## An older mask is not used: the person may have moved, and the background would be sharp there.
const MASK_MAX_AGE_US := 500_000

## The passes that are shown now, or null before the first frame.
var runner: GraphRunner
## The scenes, which go on while the passes are replaced.
var stage := SceneStage.new()
## Pictures from files, they are kept in the same way.
var images := ImageCache.new()
## The last good frame is on hold because of an error in the project.
var is_held := false
## The node that the last error of `apply` is about.
var failed_node := ""
## What the last `apply` left out because it does not work and no output needs it: node id -> error.
var skipped := {}
## The project of the last successful `apply`, without the skipped nodes.
var shown: Project

var _next: GraphRunner
var _next_drawn := false
var _analyses: PackedStringArray = []
# The latest data, to fill new passes before their first frame.
var _video: Protocol.Packet
var _mask: Protocol.Packet
var _pose: Protocol.Packet
var _hands: Protocol.Packet


func _init() -> void:
	add_child(stage)


## Shows this project, or holds the last frame when it is null.
## Nodes that fail are left out when no output needs them, see `skipped`.
## Returns an error text, or an empty string.
func apply(project: Project) -> String:
	failed_node = ""
	skipped = {}
	if project == null:
		_hold()
		return ""
	var error := _show(project)
	while error != "" and not project.used_nodes(false).has(failed_node):
		skipped[failed_node] = error
		project = project.without(failed_node)
		failed_node = ""
		error = _show(project)
	stage.keep(project.scenes.keys())
	images.keep(project.images())
	if _pose != null:
		_send_pose()  # another scene may be shown now, and it has not seen the head yet
	if _hands != null:
		_send_hands()
	if error != "":
		_hold()
		return error
	shown = project
	if _can_draw(project):
		render()  # do not wait for the camera, it may be off
	return ""


## Gives the project to the passes that fit, or to new ones.
func _show(project: Project) -> String:
	_analyses = project.analyses()
	# Old results may be about a place where the person is not any more.
	if "mask" not in _analyses:
		_mask = null
	if "pose" not in _analyses:
		_pose = null
		stage.forget_pose()
	if "hands" not in _analyses:
		_hands = null
		stage.forget_hands()

	if not project.follows_camera():
		_video = null  # when the camera is back, an old frame must not show up

	var error := ""
	var structure := project.structure()
	if _next != null and _next.project.structure() == structure:
		error = _update(_next, project)
	elif runner != null and runner.project.structure() == structure:
		_drop_next()
		error = _update(runner, project)
		is_held = error != ""
	else:
		_drop_next()
		error = _build(project)
	return error


## The file was replaced. The scenes show the new content at once, the nodes after the next `apply`,
## and the passes stay. A broken file changes nothing.
func forget_file(path: String) -> void:
	stage.reload(path)
	images.forget(path)
	for target in _targets():
		for effect: EffectNode in target.effects.values():
			effect.forget_file(path)


## Whether the picture needs this analysis now.
func needs(analysis: String) -> bool:
	return analysis in _analyses


func clear() -> void:
	_drop_next()
	if runner != null:
		runner.queue_free()
	runner = null
	shown = null
	skipped = {}
	stage.keep([])
	images.keep([])
	is_held = false
	_analyses = []
	_video = null
	_mask = null
	_pose = null
	_hands = null


func update_video(packet: Protocol.Packet) -> void:
	_video = packet
	# abs: the clock of the computer may be set back.
	if _mask != null and absi(packet.timestamp_us - _mask.timestamp_us) > MASK_MAX_AGE_US:
		_forget_mask()
	for target in _targets():
		target.update_video(packet)


func update_mask(packet: Protocol.Packet) -> void:
	if "mask" not in _analyses:
		return  # sent before the tracker got the new settings
	_mask = packet
	for target in _targets():
		target.update_mask(packet)


func update_pose(packet: Protocol.Packet) -> void:
	if "pose" not in _analyses:
		return
	_pose = packet
	_send_pose()


func update_hands(packet: Protocol.Packet) -> void:
	if "hands" not in _analyses:
		return
	_hands = packet
	_send_hands()


## Draw in the next frame. New passes are drawn alone: both graphs may show the same scene, and the
## old picture stays until they are ready.
func render() -> void:
	if _next != null and _can_draw(_next.project):
		_next.render()
		_next_drawn = true
	elif runner != null and not is_held:
		runner.render()


## Call right after a frame is drawn, before the textures are read.
## Returns true when `runner` was replaced.
func finish_frame() -> bool:
	if not _next_drawn:
		return false
	var old := runner
	runner = _next
	_next = null
	_next_drawn = false
	is_held = false
	if old != null:
		old.queue_free()
	return true


## A graph with the camera has nothing to show before the first frame.
func _can_draw(project: Project) -> bool:
	return _video != null or not project.follows_camera()


func _forget_mask() -> void:
	_mask = null
	for target in _targets():
		target.forget_mask()


func _targets() -> Array[GraphRunner]:
	var result: Array[GraphRunner] = []
	# Held passes keep their inputs too, but nothing is drawn from them.
	for target: GraphRunner in [runner, _next]:
		if target != null:
			result.append(target)
	return result


func _update(target: GraphRunner, project: Project) -> String:
	var error := target.update_params(project)
	failed_node = target.failed_node if error != "" else ""
	return error


func _build(project: Project) -> String:
	var built := GraphRunner.new()
	built.stage = stage
	built.images = images
	var error := built.build(project)
	if error != "":
		failed_node = built.failed_node
		built.free()
		return error
	add_child(built)
	if runner != null:
		built.take_over(runner)
	if _video != null:
		built.update_video(_video)
	if _mask != null:
		built.update_mask(_mask)
	if _pose != null:
		_send_pose()
	if _hands != null:
		_send_hands()
	_next = built
	return ""


func _send_pose() -> void:
	stage.set_pose(
		Protocol.unpack_pose_matrix(_pose.payload), Protocol.unpack_pose_found(_pose.payload)
	)


func _send_hands() -> void:
	var hands := Protocol.unpack_hands(_hands.payload)
	for side: String in hands:
		stage.set_hand(side, hands[side].matrix, hands[side].is_found)


func _hold() -> void:
	is_held = true
	_drop_next()


func _drop_next() -> void:
	if _next != null:
		_next.queue_free()
	_next = null
	_next_drawn = false
