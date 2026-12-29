class_name MicrophoneList
extends OptionButton
## Chooses the microphone of this computer, which is a setting of the application and not of a project.
## The settings window and the "Microphone" node show the same one.

## `choice` is as in `Microphone.choice`.
signal choice_made(choice: String)

var _choice := ""


func _init() -> void:
	clip_text = true
	fit_to_longest_item = false
	item_selected.connect(
		func(index: int) -> void:
			_choice = get_item_metadata(index)
			choice_made.emit(_choice)
	)
	# Microphones come and go while the list is closed.
	get_popup().about_to_popup.connect(_fill)
	_fill()


## Shows a choice that was made elsewhere, without reporting it back.
func show_choice(choice: String) -> void:
	_choice = choice
	_fill()


## The system one, the connected ones, "Off", and the chosen one if it is not connected.
func _fill() -> void:
	var items: Array = [["System default", ""]]
	for microphone in Microphone.names():
		items.append([microphone, microphone])
	items.append(["Off", Microphone.OFF])
	if not items.any(func(item: Array) -> bool: return item[1] == _choice):
		items.append(["%s (not connected)" % _choice, _choice])
	clear()
	for item: Array in items:
		add_item(item[0])
		set_item_metadata(item_count - 1, item[1])
		if item[1] == _choice:
			select(item_count - 1)
