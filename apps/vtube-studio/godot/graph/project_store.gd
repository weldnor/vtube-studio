class_name ProjectStore
extends RefCounted
## Writes project files and the recovery copies of unsaved changes.

const RECOVERY_DIR := "user://recovery"


## Writes the whole text next to the file first, so that a failure leaves the old file intact.
## Returns an error text, or an empty string.
static func write(path: String, text: String) -> String:
	return write_bytes(path, text.to_utf8_buffer())


## The same for any content.
static func write_bytes(path: String, content: PackedByteArray) -> String:
	var temporary := path + ".tmp"
	var file := FileAccess.open(temporary, FileAccess.WRITE)
	if file == null:
		return "cannot write '%s': %s" % [path, error_string(FileAccess.get_open_error())]
	file.store_buffer(content)
	file.flush()
	var error := file.get_error()
	file.close()
	if error == OK:
		error = DirAccess.rename_absolute(temporary, path)
	if error != OK:
		# After a failed rename the old file may be gone, then the new one is the only copy.
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(temporary)
		return "cannot write '%s': %s" % [path, error_string(error)]
	return ""


## `outputs` maps the ids of the running outputs to their channels in the output process,
## a restart after a crash goes on with them.
static func save_recovery(
	project_path: String, state: Dictionary, outputs: Dictionary, dir := RECOVERY_DIR
) -> String:
	DirAccess.make_dir_recursive_absolute(dir)
	var data := {"path": project_path, "outputs": outputs, "project": state}
	return write(recovery_path(project_path, dir), JSON.stringify(data, "", false, true))


## {"path", "outputs", "project"}, or an empty dictionary when there is nothing to recover.
static func load_recovery(project_path: String, dir := RECOVERY_DIR) -> Dictionary:
	var file := recovery_path(project_path, dir)
	if not FileAccess.file_exists(file):
		return {}
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(file))
	if not data is Dictionary or not data.get("project") is Dictionary:
		return {}
	# The same checks as for a project file.
	var loader := ProjectLoader.new()
	var state := loader.parse(JSON.stringify(data["project"], "", false, true))
	if state.is_empty() or not data.get("outputs") is Dictionary:
		return {}
	data["project"] = state
	return data


static func clear_recovery(project_path: String, dir := RECOVERY_DIR) -> void:
	var file := recovery_path(project_path, dir)
	if FileAccess.file_exists(file):
		DirAccess.remove_absolute(file)


static func recovery_path(project_path: String, dir := RECOVERY_DIR) -> String:
	return dir.path_join(project_path.simplify_path().md5_text() + ".json")


## JSON for people and git: every node, link, frame and object of a scene takes one line.
static func to_text(state: Dictionary) -> String:
	var parts: PackedStringArray = []
	for key: String in state:
		var value: Variant = state[key]
		var text := _inline(value)
		if key in ["nodes", "links", "frames", "scenes"] and value is Array and not value.is_empty():
			text = "[\n    %s\n  ]" % ",\n    ".join(value.map(_inline))
		parts.append("  %s: %s" % [JSON.stringify(key), text])
	return "{\n%s\n}\n" % ",\n".join(parts)


static func _inline(value: Variant) -> String:
	if value is Dictionary:
		var parts: PackedStringArray = []
		for key: String in value:
			var item := _inline(value[key])
			if key == "objects" and value[key] is Array and not value[key].is_empty():
				item = "[\n      %s\n    ]" % ",\n      ".join(value[key].map(_inline))
			parts.append("%s: %s" % [JSON.stringify(key), item])
		return "{%s}" % ", ".join(parts)
	if value is Array:
		return "[%s]" % ", ".join(value.map(_inline))
	# Godot reads every number as a float: 1280 must not become 1280.0.
	if value is float and value == floorf(value) and absf(value) < 1e15:
		return str(int(value))
	return JSON.stringify(value, "", false, true)
