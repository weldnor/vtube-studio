class_name KeyField
extends Button
## Shows a key combination. After a click it takes the next one that is pressed; Esc cancels.

signal key_chosen(key: String)

const WAITING := "Press a key..."
const NOTHING := "Choose a key"

var is_listening := false

var _key := ""


func _init() -> void:
	theme_type_variation = "DarkButton"
	custom_minimum_size = Vector2(150, 32)
	tooltip_text = "Click, then press the keys"
	pressed.connect(_listen.bind(true))
	focus_exited.connect(_listen.bind(false))


func show_value(key: Variant) -> void:
	_key = str(key)
	_show_text()


## While it listens, the events of the project must not hear the keys, see `LiveShow`.
func _listen(is_on: bool) -> void:
	is_listening = is_on
	if is_on:
		add_to_group(LiveShow.TAKES_KEYS)
	elif is_in_group(LiveShow.TAKES_KEYS):
		remove_from_group(LiveShow.TAKES_KEYS)
	_show_text()


func _show_text() -> void:
	text = WAITING if is_listening else (_key if _key != "" else NOTHING)


func _gui_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not is_listening:
		return
	accept_event()  # also Tab and Enter: they must not leave the field
	if not key.pressed or key.echo:
		return
	if key.keycode == KEY_ESCAPE:
		_listen(false)
		return
	var name := KeyNames.from_event(key)
	if name != "":  # a modifier alone waits for the rest
		_listen(false)
		key_chosen.emit(name)
