class_name EditorAction
extends RefCounted
## Something that the user can do, or a place in the project to go to. A button, a key and a line of
## `CommandPalette` that do the same take it from here.

var title := ""
## What tells it from others with the same title, for example the scene of an object.
var note := ""
## As in `KeyNames`, only for reading: "Ctrl+S".
var keys := ""
## Other words to find it by.
var words := ""
var icon: Texture2D
## The viewers see it at once.
var is_live := false
var run: Callable
## Whether it makes sense now. Without it, always.
var can_run: Callable


func _init(new_title: String, new_run: Callable, new_keys := "") -> void:
	title = new_title
	run = new_run
	keys = new_keys


func when(condition: Callable) -> EditorAction:
	can_run = condition
	return self


func live() -> EditorAction:
	is_live = true
	return self


func described(new_note: String, new_icon: Texture2D = null) -> EditorAction:
	note = new_note
	icon = new_icon
	return self


func found_by(new_words: String) -> EditorAction:
	words = new_words
	return self


func is_available() -> bool:
	return not can_run.is_valid() or can_run.call()


## How well it fits the text: 0 is the best, -1 does not fit. Every word of the text must be somewhere.
func distance(text: String) -> int:
	var result := 0
	for word in text.to_lower().split(" ", false):
		var found := _distance_of(word)
		if found < 0:
			return -1
		result += found
	return result


func _distance_of(word: String) -> int:
	var name := title.to_lower()
	var at := name.find(word)
	if at == 0:
		return 0
	while at > 0:
		if name[at - 1] in " _-./(":
			return 1
		at = name.find(word, at + 1)
	if word in name:
		return 2
	if word in note.to_lower() or word in words.to_lower():
		return 3
	# Letters in the same order, "bblr" finds "Background blur".
	return 6 if word.length() > 1 and word.is_subsequence_of(name) else -1


## The keys as they are on this computer.
static func keys_text(names: String) -> String:
	return names.replace("Ctrl", "Cmd") if OS.get_name() == "macOS" else names
