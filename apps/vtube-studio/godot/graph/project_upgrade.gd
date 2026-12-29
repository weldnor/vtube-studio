class_name ProjectUpgrade
extends RefCounted
## Turns the data of older project files into the current format. Mistakes in the data stay there:
## the usual checks report them.

const OLDEST_VERSION := 4


## Changes `data` in place. Its version must be at least `OLDEST_VERSION`.
static func run(data: Dictionary) -> void:
	if data["format_version"] < 5:
		_merge_outputs(data)
	data["format_version"] = ProjectLoader.FORMAT_VERSION


## Version 4 had a node for the preview and another one for the virtual camera. What goes to the
## camera must not change, so its node wins.
static func _merge_outputs(data: Dictionary) -> void:
	var cameras := _nodes_of(data, "VirtualCameraOutput")
	var previews := _nodes_of(data, "Preview")
	for camera in cameras:
		camera["type"] = "Output"
		camera.erase("muted")
		_rename_param(camera, "mirror", "mirror_output")
	if not previews.is_empty():
		var preview: Dictionary = previews.pop_front()
		if cameras.is_empty():
			preview["type"] = "Output"
			_rename_param(preview, "mirror", "mirror_preview")
		else:
			_merge_preview(data, preview, cameras[0])
	for preview in previews:
		preview["type"] = "VideoPreview"


static func _merge_preview(data: Dictionary, preview: Dictionary, output: Dictionary) -> void:
	if preview.get("params") is Dictionary and preview["params"].has("mirror"):
		if not output.has("params"):
			output["params"] = {}
		if output["params"] is Dictionary:
			output["params"]["mirror_preview"] = preview["params"]["mirror"]
	var seen := _video_link(data, preview["id"])
	var sent := _video_link(data, output["id"])
	if not seen.is_empty() and not sent.is_empty() and seen["from"] != sent["from"]:
		preview["type"] = "VideoPreview"  # it shows something else, so it stays
		return
	if sent.is_empty() and not seen.is_empty():
		seen["to"] = [output["id"], "video"]
	_remove_node(data, preview)


static func _nodes_of(data: Dictionary, type: String) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for item: Variant in data["nodes"]:
		if item is Dictionary and item.get("id") is String and is_same(item.get("type"), type):
			result.append(item)
	return result


static func _rename_param(node: Dictionary, from: String, to: String) -> void:
	var params: Variant = node.get("params")
	if params is Dictionary and params.has(from):
		params[to] = params[from]
		params.erase(from)


## The link itself, or an empty dictionary.
static func _video_link(data: Dictionary, id: String) -> Dictionary:
	for link: Variant in data.get("links", []):
		if ProjectLoader.is_link(link) and link["to"] == [id, "video"]:
			return link
	return {}


static func _remove_node(data: Dictionary, node: Dictionary) -> void:
	var id: String = node["id"]
	data["nodes"].erase(node)
	if data.has("links"):
		data["links"] = data["links"].filter(
			func(link: Variant) -> bool: return not ProjectLoader.is_link(link) or link["to"][0] != id
		)
	if not data.get("frames") is Array:
		return
	for frame: Variant in data["frames"].duplicate():
		if frame is Dictionary and frame.get("nodes") is Array and id in frame["nodes"]:
			frame["nodes"].erase(id)
			if frame["nodes"].is_empty():
				data["frames"].erase(frame)
