class_name Project
extends RefCounted
## A checked project file. Made by `ProjectLoader`.


class GraphNodeData:
	var id: String
	var type: String
	## Every parameter of the type, with defaults filled in and model paths resolved.
	var params: Dictionary
	## Input port name -> [source node id, source port name].
	var inputs: Dictionary = {}
	## What the numbers follow, see `NodeLinks`. Only sound nodes have links.
	var links: Array = []
	var muted := false


## Two nodes with one scene, see `scene_conflicts`.
const CONFLICT := (
	"scene '%s' is shown by several nodes, so all of them need the same 'video' and the same 'mask'"
)

var path: String
var name: String
var size := Vector2i(1280, 720)
var fps := 30.0
## Node id -> GraphNodeData, sorted so that sources come before their consumers.
var nodes: Dictionary = {}
## Scene id -> complete scene, see `SceneChecker.check`.
var scenes: Dictionary = {}
## Complete events without mistakes, see `EventChecker.check`.
var events: Array = []
## Analyses that go on although this graph does not need them, see `changed`.
var kept_analyses: PackedStringArray = []


func find_type(type: String) -> GraphNodeData:
	for node: GraphNodeData in nodes.values():
		if node.type == type:
			return node
	return null


## The node whose image comes to the input: muted nodes on the way let it through.
func source_of(node: GraphNodeData, port: String) -> GraphNodeData:
	var source: GraphNodeData = nodes[node.inputs[port][0]]
	while source.muted:
		source = nodes[source.inputs[NodeRegistry.pass_port(source.type)][0]]
	return source


## Like `source_of`, also for nodes that are not checked yet: an empty text when nothing comes.
static func source_id(all: Dictionary, node: GraphNodeData, port: String) -> String:
	var seen := {}
	while node != null and node.inputs.has(port) and not seen.has(node.id):
		seen[node.id] = true
		node = all.get(node.inputs[port][0])
		if node == null or not node.muted:
			return node.id if node != null else ""
		port = NodeRegistry.pass_port(node.type)
	return ""


## A scene is one world with one person and one backdrop, so all nodes that show it must get the same
## pictures. Returns the scenes with different ones: scene id -> ids of the nodes. Inputs without a link
## do not count.
static func scene_conflicts(all: Dictionary, all_scenes: Dictionary) -> Dictionary:
	var shown := {}  # scene id -> node ids
	for node: GraphNodeData in all.values():
		if node.type == "SceneRender" and not node.muted and node.params.has("scene"):
			shown.get_or_add(node.params["scene"], PackedStringArray()).append(node.id)
	var result := {}
	for scene: String in shown:
		if shown[scene].size() < 2:
			continue
		var ports: Array[String] = ["video"]
		for object: Dictionary in all_scenes.get(scene, {}).get("objects", []):
			if object["type"] == "webcam" and "mask" not in ports:
				ports.append("mask")  # nothing else uses it
		for port in ports:
			var sources := {}
			for id: String in shown[scene]:
				sources[source_id(all, all[id], port)] = true
			sources.erase("")
			if sources.size() > 1:
				result[scene] = shown[scene]
	return result


## Whether the scene has a camera with this id. An empty one is the active camera.
static func has_camera(scene: Dictionary, id: String) -> bool:
	return id == "" or scene["objects"].any(
		func(object: Dictionary) -> bool: return object["id"] == id and object["type"] == "camera"
	)


## Whether a node of the type gives its result to the node, directly or through other nodes.
func depends_on(node: GraphNodeData, type: String) -> bool:
	var queue: Array[GraphNodeData] = [node]
	var seen := {}
	while not queue.is_empty():
		var current: GraphNodeData = queue.pop_back()
		if seen.has(current.id):
			continue
		seen[current.id] = true
		for port: String in current.inputs:
			var source := source_of(current, port)
			if source.type == type:
				return true
			queue.append(source)
	return false


## Ids of the nodes that work: their result reaches `Output` or a picture on a node. Without
## `with_views` the pictures do not count.
func used_nodes(with_views := true) -> Dictionary:
	var used := {}
	var queue: Array[GraphNodeData] = []
	var output := find_type("Output")
	if output != null:
		queue.append(output)
	for node: GraphNodeData in nodes.values():
		if with_views and NodeRegistry.has_view(node.type) and not node.muted:
			queue.append(node)
	while not queue.is_empty():
		var node: GraphNodeData = queue.pop_back()
		if used.has(node.id):
			continue
		used[node.id] = true
		for port: String in node.inputs:
			queue.append(source_of(node, port))
	return used


## The same project without the node and without everything that gets its result.
func without(id: String) -> Project:
	var result := Project.new()
	result.path = path
	result.name = name
	result.size = size
	result.fps = fps
	result.scenes = scenes
	result.events = events
	result.kept_analyses = kept_analyses
	for node: GraphNodeData in nodes.values():
		var is_kept := node.id != id
		for port: String in node.inputs:
			# A muted node lets one input through and does not use the others.
			if not node.muted or port == NodeRegistry.pass_port(node.type):
				is_kept = is_kept and result.nodes.has(node.inputs[port][0])
		if is_kept:
			result.nodes[node.id] = node
	return result


## The same project with other parameters: node id -> {parameter -> value}, an empty parameter mutes.
## The tracker goes on with everything, so that a node which comes back has its mask at once.
func changed(values: Dictionary) -> Project:
	var result := Project.new()
	result.path = path
	result.name = name
	result.size = size
	result.fps = fps
	result.scenes = scenes
	result.events = events
	result.kept_analyses = analyses()
	for node: GraphNodeData in nodes.values():
		if values.has(node.id):
			var copy := GraphNodeData.new()
			copy.id = node.id
			copy.type = node.type
			copy.inputs = node.inputs
			copy.links = node.links
			copy.params = node.params.merged(values[node.id], true)
			copy.params.erase("")
			copy.muted = values[node.id].get("", node.muted)
			node = copy
		result.nodes[node.id] = node
	return result


## "accurate" when any mask that is in use asks for it: the tracker makes one mask for all nodes.
func mask_quality() -> String:
	for id: String in used_nodes():
		if nodes[id].type == "PersonMask" and nodes[id].params["quality"] == "accurate":
			return "accurate"
	return "fast"


## Whether frames come at the pace of the camera. A graph that shows nothing needs no other pace.
func follows_camera() -> bool:
	var used := used_nodes()
	return used.is_empty() or used.keys().any(
		func(id: String) -> bool: return nodes[id].type == "CameraSource"
	)


## Paths of the pictures in the parameters of nodes.
func images() -> Array:
	var result: Array = []
	for node: GraphNodeData in nodes.values():
		if node.type == "ImageSource":
			result.append(node.params["image"])
	return result


## Two projects with the same structure differ only in parameters, so they can share passes. Sound does
## not count, see `audio_structure`.
func structure() -> Dictionary:
	var result := {"size": size}
	for node: GraphNodeData in nodes.values():
		if not NodeRegistry.is_audio(node.type):
			result[node.id] = [node.type, node.inputs, node.muted]
	return result


## The same for the sound: only nodes that somebody can hear or record, see `_audio_nodes`.
func audio_structure() -> Dictionary:
	var result := {}
	for id: String in _audio_nodes():
		var node: GraphNodeData = nodes[id]
		result[id] = [node.type, node.inputs, node.muted]
	return result


func has_audio_output() -> bool:
	return find_type("AudioOutput") != null


## Ids of the places where the sound goes and of everything that they hear, also of muted nodes on the
## way. The user can listen at a preview and record at a recorder without `AudioOutput`.
func _audio_nodes() -> Dictionary:
	var result := {}
	var queue: Array[GraphNodeData] = []
	for node: GraphNodeData in nodes.values():
		if node.type in [
			"AudioOutput", "AudioPreview", "AudioRecorder", "AudioVoice", "AudioDenoise"
		]:
			queue.append(node)
	while not queue.is_empty():
		var node: GraphNodeData = queue.pop_back()
		if result.has(node.id):
			continue
		result[node.id] = true
		for port: String in node.inputs:
			queue.append(nodes[node.inputs[port][0]])
	return result


static func _has_avatar(scene: Dictionary) -> bool:
	return scene["objects"].any(
		func(object: Dictionary) -> bool: return object["type"] == "avatar"
	)


## Whether a character is in the picture: it moves also when no frames of the camera come.
func shows_avatar() -> bool:
	return used_nodes().keys().any(
		func(id: String) -> bool:
			var node: GraphNodeData = nodes[id]
			return (
				node.type == "SceneRender" and not node.muted and _has_avatar(scenes[node.params["scene"]])
			)
	)


## A hidden head counts too, so that its objects appear at once when they are shown. Any script may
## ask where the head is.
static func _needs_pose(scene: Dictionary) -> bool:
	return scene["script"] != "" or scene["objects"].any(
		func(object: Dictionary) -> bool:
			return object["type"] in ["head", "avatar"] or object["script"] != ""
	)


## Whether a character speaks by the microphone.
static func _hears(scene: Dictionary) -> bool:
	return scene["objects"].any(
		func(object: Dictionary) -> bool:
			return object["type"] == "avatar" and object["mouth"] != "camera"
	)


## A hidden hand counts too, for the same reason. A character needs hands for its arms, a hand inside of
## it follows its arm.
static func _needs_hands(scene: Dictionary) -> bool:
	var characters := {}
	for object: Dictionary in scene["objects"]:
		if object["type"] == "avatar":
			characters[object["id"]] = true
	return scene["objects"].any(
		func(object: Dictionary) -> bool:
			if object["type"] == "hand":
				return not characters.has(object["parent"])
			return object["type"] == "avatar" and object["hands"]
	)


## What the tracker has to compute for this graph and its events, and "voice" for the microphone.
func analyses() -> PackedStringArray:
	var result := kept_analyses.duplicate()
	# Without a camera there is no tracker, but the microphone hears anyway.
	var has_camera := find_type("CameraSource") != null
	for analysis in EventRegistry.analyses(events):
		if analysis not in result and (has_camera or analysis == "voice"):
			result.append(analysis)
	var used := used_nodes()
	for node: GraphNodeData in nodes.values():
		if not used.has(node.id):
			continue
		var analysis: String = NodeRegistry.TYPES[node.type].get("analysis", "")
		if node.type == "SceneRender":
			var scene: Dictionary = scenes[node.params["scene"]]
			for linked in Tracking.analyses(ObjectLinks.channels(scene)):
				if linked not in result:
					result.append(linked)
			if _has_avatar(scene):
				for needed in ["pose", "expression"]:
					if needed not in result:
						result.append(needed)
			if _hears(scene) and "voice" not in result:
				result.append("voice")
			if _needs_hands(scene) and "hands" not in result:
				result.append("hands")
			if not _needs_pose(scene):
				continue
		if analysis != "" and analysis not in result:
			result.append(analysis)
	for id: String in _audio_nodes():
		if nodes[id].muted:
			continue
		for linked in Tracking.analyses(NodeLinks.channels(nodes[id].links)):
			# The microphone waits until somebody hears the sound, see `AudioGraphRunner.needs_voice`.
			if linked not in result and linked != "voice":
				result.append(linked)
	return result
