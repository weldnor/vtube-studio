class_name KeyNames
extends RefCounted
## Key combinations as texts: "Ctrl+Alt+1", "F2". The same names are in `vtube_hotkeys/keys.py`.

const MODIFIERS: Array[String] = ["Ctrl", "Alt", "Shift", "Cmd"]
const NAMED: Dictionary = {
	KEY_SPACE: "Space", KEY_HOME: "Home", KEY_END: "End", KEY_INSERT: "Insert",
	KEY_PAGEUP: "PageUp", KEY_PAGEDOWN: "PageDown", KEY_LEFT: "Left", KEY_RIGHT: "Right",
	KEY_UP: "Up", KEY_DOWN: "Down",
}
## What the application itself does with a combination. Cmd is the same as Ctrl here.
const RESERVED: Dictionary = {
	"Ctrl+S": "saves the project",
	"Ctrl+Z": "undoes the last change",
	"Ctrl+Shift+Z": "redoes a change",
	"F3": "shows the performance",
}


## The combination that the event completes, or an empty text for a modifier alone and for keys that
## cannot be used.
static func from_event(event: InputEventKey) -> String:
	var name := _key_name(event.keycode)
	if name == "":
		name = _key_name(event.physical_keycode)  # another keyboard layout
	if name == "":
		return ""
	var parts: PackedStringArray = []
	var pressed := [event.ctrl_pressed, event.alt_pressed, event.shift_pressed, event.meta_pressed]
	for i in MODIFIERS.size():
		if pressed[i]:
			parts.append(MODIFIERS[i])
	parts.append(name)
	return "+".join(parts)


## Returns an error text, or an empty string when the text is a combination that an event may have.
static func check(text: Variant, is_global: bool) -> String:
	if not text is String or text == "":
		return "has no key"
	var parts := (text as String).split("+")
	var key := parts[-1]
	var modifiers := Array(parts.slice(0, -1))
	var ordered := MODIFIERS.filter(func(name: String) -> bool: return name in modifiers)
	if not _is_key(key) or modifiers != Array(ordered):
		return "has an unknown key '%s', it must look like Ctrl+Alt+1" % text
	var use: String = RESERVED.get((text as String).replace("Cmd", "Ctrl"), "")
	if use != "":
		return "cannot use %s: it %s" % [text, use]
	if is_global and not _is_function(key):
		if not ("Ctrl" in modifiers or "Alt" in modifiers or "Cmd" in modifiers):
			return "needs Ctrl, Alt or Cmd with %s to work in any app" % text
	return ""


static func _is_key(name: String) -> bool:
	if name.length() == 1:
		return name >= "A" and name <= "Z" or name >= "0" and name <= "9"
	return name in NAMED.values() or _is_function(name)


static func _is_function(name: String) -> bool:
	var number := name.trim_prefix("F")
	return (
		name.begins_with("F") and number.is_valid_int() and str(int(number)) == number
		and int(number) >= 1 and int(number) <= 24
	)


static func _key_name(code: Key) -> String:
	if code >= KEY_A and code <= KEY_Z or code >= KEY_0 and code <= KEY_9:
		return char(code)
	if code >= KEY_F1 and code <= KEY_F24:
		return "F%d" % (code - KEY_F1 + 1)
	return NAMED.get(code, "")
