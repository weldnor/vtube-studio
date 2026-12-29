class_name AppTheme
extends RefCounted
## Colors, fonts and control styles of the whole application.

const WINDOW := Color("1b1b1c")
const CANVAS := Color("1f1f20")
const CANVAS_DOT := Color("343437")
const PANEL := Color("2b2b2d")
const PANEL_DARK := Color("222223")
const EDGE := Color("111112")
const LINE := Color("434347")
const NODE := Color("38383b")
const BUTTON := Color("3b3b3e")
const BUTTON_HOVER := Color("48484c")
const FILL := Color("55555c")
const TRACK := Color("6b6b70")
const TEXT := Color("ececec")
const TEXT_DIM := Color("b9b9be")
const TEXT_OFF := Color("a0a0a5")
const LIGHT := Color("f2f2f2")
const RED := Color("c9343a")
const BRAND := Color("a8242b")
const BRAND_DARK := Color("8a1c22")
const LIVE_TEXT := Color("ff9a94")
## Of a sound, and of a sound that is almost too loud.
const METER := Color("6cc46a")
const METER_LOUD := Color("f0c75e")
const ERROR_LINE := Color("ff8078")
const ERROR_FILL := Color("ffd9d6")
const ERROR_TEXT := Color("5c1210")
const ERROR_TEXT_DARK := Color("3d0b0a")

const CATEGORY_COLORS: Dictionary = {
	"Sources": Color("8c4a3c"),
	"Analysis": Color("5b4a80"),
	"Masks": Color("7a4a6b"),
	"Effects": Color("33617f"),
	"Color": Color("7f5a2e"),
	"3D": Color("2f6a5b"),
	"Sound": Color("3b6b3a"),
	"Previews": Color("6b6334"),
	"Outputs": Color("5c5c61"),
}

## Colors of the frames around nodes, the first one is the default.
const FRAME_COLORS: Dictionary = {
	"gray": Color("6b6b70"),
	"red": Color("a8484d"),
	"orange": Color("a8743a"),
	"green": Color("4f8a45"),
	"blue": Color("3f78a0"),
	"purple": Color("7a62ab"),
}

## Colors of the types of scene objects.
const OBJECT_COLORS: Dictionary = {
	"model": Color("5fae97"),
	"avatar": Color("d98bb5"),
	"light": Color("f0c75e"),
	"camera": Color("b9b9be"),
	"webcam": Color("c9705c"),
	"head": Color("c9705c"),
	"hand": Color("c9705c"),
	"particles": Color("a9d3ee"),
	"image": Color("6fa5c8"),
	"text": Color("6fa5c8"),
	"timer": Color("b08ad6"),
	"sound": Color("e39a5c"),
}
## Colors of the kinds of files, see `Assets.kind_of`.
const FILE_COLORS: Dictionary = {
	"model": Color("5fae97"),
	"avatar": Color("d98bb5"),
	"image": Color("6fa5c8"),
	"lut": Color("f0c75e"),
	"script": Color("a5d08a"),
	"sound": Color("e39a5c"),
	"pose": Color("b08ad6"),
}
## Colors of the code of scripts.
const CODE_KEYWORD := Color("e58aa0")
const CODE_NAME := Color("7fb2ff")
const CODE_STRING := Color("a5d08a")
const CODE_NUMBER := Color("f0c75e")
const CODE_COMMENT := Color("8d8d94")
const CODE_ERROR := Color("c9343a66")
const AXIS_COLORS: Array[Color] = [Color("ff7a7d"), Color("7fd48a"), Color("7fb2ff")]

const FONT_FILE := "res://assets/fonts/golos_text.ttf"
## JetBrains Mono without ligatures.
const CODE_FONT_FILE := "res://assets/fonts/jetbrains_mono.ttf"


static func font(weight: int = 400) -> Font:
	var fonts := _cache()
	if not fonts.has(weight):
		var variation := FontVariation.new()
		variation.base_font = load(FONT_FILE)
		var tag := TextServerManager.get_primary_interface().name_to_tag("wght")
		variation.variation_opentype = {tag: weight}
		fonts[weight] = variation
	return fonts[weight]


static func code_font() -> Font:
	return load(CODE_FONT_FILE)


## Always the same object, it is not meant to be changed.
static func get_theme() -> Theme:
	var cache := _cache()
	if not cache.has("theme"):
		cache["theme"] = _create()
	return cache["theme"]


## Lives as long as the root window: static variables would outlive the servers that own the fonts.
static func _cache() -> Dictionary:
	var root := (Engine.get_main_loop() as SceneTree).root
	if not root.has_meta("app_theme"):
		root.set_meta("app_theme", {})
	return root.get_meta("app_theme")


static func box(color: Color, radius: int = 6, across: float = 14, down: float = 6) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.set_corner_radius_all(radius)
	style.content_margin_left = across
	style.content_margin_right = across
	style.content_margin_top = down
	style.content_margin_bottom = down
	return style


static func label(
	text: String, size: int = 14, weight: int = 400, color: Color = TEXT
) -> Label:
	var result := Label.new()
	result.text = text
	result.add_theme_font_size_override("font_size", size)
	result.add_theme_font_override("font", font(weight))
	result.add_theme_color_override("font_color", color)
	return result


## The content with margins, which scrolls when the window is too low.
static func scroll(content: Control, across: int, down: int) -> ScrollContainer:
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var margins := MarginContainer.new()
	margins.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for side: String in ["left", "right"]:
		margins.add_theme_constant_override("margin_" + side, across)
	for side: String in ["top", "bottom"]:
		margins.add_theme_constant_override("margin_" + side, down)
	margins.add_child(content)
	scroll.add_child(margins)
	return scroll


## A picture from SVG elements, sharp also on a zoomed canvas.
static func icon(width: int, height: int, elements: String) -> Texture2D:
	const DETAIL := 3.0
	var image := Image.new()
	image.load_svg_from_string(
		'<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="%d">%s</svg>'
		% [width, height, elements],
		DETAIL
	)
	image.generate_mipmaps()
	var texture := ImageTexture.create_from_image(image)
	texture.set_size_override(Vector2i(width, height))
	return texture


## The settings icon (Feather, MIT).
static func gear_icon() -> Texture2D:
	return icon(18, 18, (
		'<g transform="scale(.75)" fill="none" stroke="#ececec" stroke-width="2" '
		+ 'stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="3"/>'
		+ '<path d="M19.4 15a1.65 1.65 0 0 0 .33 1.82l.06.06a2 2 0 0 1 0 2.83 2 2 0 0 1-2.83 0'
		+ 'l-.06-.06a1.65 1.65 0 0 0-1.82-.33 1.65 1.65 0 0 0-1 1.51V21a2 2 0 0 1-4 0v-.09'
		+ 'A1.65 1.65 0 0 0 9 19.4a1.65 1.65 0 0 0-1.82.33l-.06.06a2 2 0 0 1-2.83-2.83l.06-.06'
		+ 'a1.65 1.65 0 0 0 .33-1.82 1.65 1.65 0 0 0-1.51-1H3a2 2 0 0 1 0-4h.09A1.65 1.65 0 0 0 4.6 9'
		+ 'a1.65 1.65 0 0 0-.33-1.82l-.06-.06a2 2 0 0 1 2.83-2.83l.06.06a1.65 1.65 0 0 0 1.82.33H9'
		+ 'a1.65 1.65 0 0 0 1-1.51V3a2 2 0 0 1 4 0v.09a1.65 1.65 0 0 0 1 1.51 1.65 1.65 0 0 0 1.82-.33'
		+ 'l.06-.06a2 2 0 0 1 2.83 2.83l-.06.06a1.65 1.65 0 0 0-.33 1.82V9a1.65 1.65 0 0 0 1.51 1H21'
		+ 'a2 2 0 0 1 0 4h-.09a1.65 1.65 0 0 0-1.51 1z"/></g>'
	))


## An arrow in a circle.
static func refresh_icon() -> Texture2D:
	return icon(18, 18, (
		'<g fill="none" stroke="#ececec" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round">'
		+ '<path d="M15 9a6 6 0 1 1-1.8-4.3L15 6.5"/><path d="M15 2.8v3.7h-3.7"/></g>'
	))


## An arrow back, or forward for "Redo".
static func undo_icon(is_redo: bool) -> Texture2D:
	return icon(18, 18, (
		'<g transform="%s" fill="none" stroke="#ececec" stroke-width="1.6" ' % (
			"translate(18 0) scale(-1 1)" if is_redo else ""
		)
		+ 'stroke-linecap="round" stroke-linejoin="round"><path d="M6.5 3.5L3 7l3.5 3.5"/>'
		+ '<path d="M3 7h7.5a4 4 0 0 1 0 8H7"/></g>'
	))


## A page with lines of code.
## Two links of a chain.
static func link_icon(color: Color) -> Texture2D:
	return icon(16, 16, (
		'<g transform="scale(.667)" fill="none" stroke="#%s" stroke-width="2.4" ' % color.to_html(false)
		+ 'stroke-linecap="round"><path d="M10 13a5 5 0 0 0 7.5.5l3-3a5 5 0 0 0-7-7l-1.7 1.7"/>'
		+ '<path d="M14 11a5 5 0 0 0-7.5-.5l-3 3a5 5 0 0 0 7 7l1.7-1.7"/></g>'
	))


static func script_icon(color: Color) -> Texture2D:
	return icon(14, 14, (
		'<path d="M3 1.5h5.5L11 4v8.5H3z M5 6.5h4 M5 9h4" fill="none" stroke="#%s" stroke-width="1.3"/>'
		% color.to_html(false)
	))


static func swatch(category: String) -> Texture2D:
	return color_swatch(CATEGORY_COLORS[category])


static func color_swatch(color: Color) -> Texture2D:
	return icon(12, 12, '<rect x=".5" y=".5" width="11" height="11" rx="3" fill="#%s" stroke="#8a8a90"/>'
		% color.to_html(false))


static func _create() -> Theme:
	var theme := Theme.new()
	theme.default_font = font()
	theme.default_font_size = 14
	_add_buttons(theme)
	_add_fields(theme)
	_add_windows(theme)
	_add_graph(theme)
	return theme


static func _add_buttons(theme: Theme) -> void:
	theme.set_color("font_color", "Label", TEXT)
	_add_button(theme, "Button", BUTTON, TEXT)
	for kind: Array in [
		["PrimaryButton", LIGHT, WINDOW],
		["StopButton", RED, Color.WHITE],
		["DarkButton", WINDOW, Color.WHITE],
		["ErrorButton", ERROR_TEXT_DARK, Color.WHITE],
	]:
		theme.set_type_variation(kind[0], "Button")
		_add_button(theme, kind[0], kind[1], kind[2])
		theme.set_font("font", kind[0], font(600))

	theme.set_type_variation("BrandButton", "Button")
	_add_button(theme, "BrandButton", BRAND, Color.WHITE)
	theme.set_font("font", "BrandButton", font(600))
	for state: String in ["normal", "hover", "pressed"]:
		var outline := box(BRAND if state == "normal" else BRAND_DARK)
		outline.border_color = Color.WHITE
		outline.set_border_width_all(2)
		theme.set_stylebox(state, "BrandButton", outline)

	# Only text, for the name of the application in the header.
	theme.set_type_variation("TextButton", "Button")
	_add_button(theme, "TextButton", Color.TRANSPARENT, TEXT)
	theme.set_stylebox("normal", "TextButton", box(Color.TRANSPARENT, 6, 6))
	theme.set_stylebox("hover", "TextButton", box(BUTTON, 6, 6))
	theme.set_stylebox("pressed", "TextButton", box(BUTTON, 6, 6))
	theme.set_font("font", "TextButton", font(700))
	theme.set_font_size("font_size", "TextButton", 15)

	# A line of a list, the selected one is lighter.
	theme.set_type_variation("RowButton", "Button")
	_add_button(theme, "RowButton", PANEL, TEXT, 5, 8, 4)
	theme.set_stylebox("pressed", "RowButton", box(FILL, 5, 8, 4))
	theme.set_stylebox("hover_pressed", "RowButton", box(FILL, 5, 8, 4))

	# One of several modes, the current one is lighter.
	theme.set_type_variation("ModeButton", "Button")
	_add_button(theme, "ModeButton", PANEL, TEXT_DIM, 6, 14, 6)
	for state: String in ["pressed", "hover_pressed"]:
		theme.set_stylebox(state, "ModeButton", box(FILL, 6, 14, 6))
		theme.set_color("font_%s_color" % state, "ModeButton", Color.WHITE)

	_add_button(theme, "OptionButton", CANVAS, TEXT, 4, 8, 3)
	theme.set_icon("arrow", "OptionButton",
		icon(10, 6, '<path d="M1 1l4 4 4-4" fill="none" stroke="#b9b9be" stroke-width="1.5"/>'))

	for state: String in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		theme.set_stylebox(state, "CheckButton", StyleBoxEmpty.new())
		theme.set_stylebox(state, "CheckBox", StyleBoxEmpty.new())
	for on: bool in [true, false]:
		for enabled: bool in [true, false]:
			var suffix := "" if enabled else "_disabled"
			var alpha := "" if enabled else ' opacity=".45"'
			theme.set_icon(("checked" if on else "unchecked") + suffix, "CheckButton",
				icon(44, 24, (
					'<g%s><rect width="44" height="24" rx="12" fill="#%s"/>'
					+ '<circle cx="%d" cy="12" r="9" fill="#fff"/></g>'
				) % [alpha, (RED if on else TRACK).to_html(false), 32 if on else 12]))
			theme.set_icon(("checked" if on else "unchecked") + suffix, "CheckBox",
				icon(18, 18, '<g%s><rect width="18" height="18" rx="4" fill="#%s"/>%s</g>' % [
					alpha,
					(LIGHT if on else CANVAS).to_html(false),
					'<path d="M4 9l3.5 3.5L14 6" fill="none" stroke="#1b1b1c" stroke-width="2"/>'
					if on else "",
				]))


static func _add_button(
	theme: Theme, type: String, color: Color, text: Color, radius := 6, across := 14.0, down := 6.0
) -> void:
	theme.set_stylebox("normal", type, box(color, radius, across, down))
	var is_light := color.get_luminance() > 0.5
	var hover := color.darkened(0.1) if is_light else color.lightened(0.09)
	theme.set_stylebox("hover", type, box(hover, radius, across, down))
	theme.set_stylebox("pressed", type, box(color.darkened(0.2), radius, across, down))
	theme.set_stylebox("disabled", type, box(Color.TRANSPARENT, radius, across, down))
	theme.set_stylebox("focus", type, _focus(radius))
	for state: String in ["", "_hover", "_pressed", "_focus", "_hover_pressed"]:
		theme.set_color("font%s_color" % state, type, text)
	theme.set_color("font_disabled_color", type, TEXT_OFF)


static func _focus(radius: int) -> StyleBoxFlat:
	var style := box(Color.TRANSPARENT, radius)
	style.draw_center = false
	style.border_color = Color("ffffffa0")
	style.set_border_width_all(1)
	return style


static func _add_fields(theme: Theme) -> void:
	var field := box(WINDOW, 6, 12, 6)
	field.border_color = TRACK
	field.set_border_width_all(1)
	theme.set_stylebox("normal", "LineEdit", field)
	theme.set_stylebox("read_only", "LineEdit", field)
	theme.set_stylebox("focus", "LineEdit", _focus(6))
	theme.set_color("font_color", "LineEdit", TEXT)
	theme.set_color("font_placeholder_color", "LineEdit", TEXT_OFF)
	theme.set_color("caret_color", "LineEdit", TEXT)
	theme.set_color("selection_color", "LineEdit", FILL)

	# White fields of the start screen.
	theme.set_type_variation("LightField", "LineEdit")
	theme.set_stylebox("normal", "LightField", box(Color.WHITE, 6, 12, 6))
	theme.set_color("font_color", "LightField", WINDOW)
	theme.set_color("caret_color", "LightField", WINDOW)
	theme.set_color("selection_color", "LightField", Color("e7b4b6"))
	theme.set_color("font_selected_color", "LightField", WINDOW)

	# A number inside a parameter: the field around it is drawn by the slider.
	theme.set_type_variation("NumberText", "LineEdit")
	theme.set_stylebox("normal", "NumberText", box(Color.TRANSPARENT, 4, 6, 0))
	theme.set_stylebox("focus", "NumberText", box(WINDOW, 4, 6, 0))
	theme.set_constant("minimum_character_width", "NumberText", 0)

	# The slider fills the whole field, without a grabber.
	theme.set_stylebox("slider", "HSlider", box(CANVAS, 4, 0, 12))
	for state: String in ["grabber_area", "grabber_area_highlight"]:
		var color := FILL if state == "grabber_area" else FILL.lightened(0.08)
		theme.set_stylebox(state, "HSlider", box(color, 4, 0, 12))
	var nothing := ImageTexture.create_from_image(Image.create_empty(1, 1, false, Image.FORMAT_RGBA8))
	for name: String in ["grabber", "grabber_highlight", "grabber_disabled"]:
		theme.set_icon(name, "HSlider", nothing)

	theme.set_stylebox("background", "ProgressBar", box(LINE, 2, 0, 0))
	theme.set_stylebox("fill", "ProgressBar", box(Color("d8d8dc"), 2, 0, 0))

	for type: String in ["VScrollBar", "HScrollBar"]:
		theme.set_stylebox("scroll", type, box(Color.TRANSPARENT, 4, 4, 4))
		theme.set_stylebox("grabber", type, box(LINE, 4, 4, 4))
		theme.set_stylebox("grabber_highlight", type, box(FILL, 4, 4, 4))
		theme.set_stylebox("grabber_pressed", type, box(TRACK, 4, 4, 4))


static func _add_windows(theme: Theme) -> void:
	var popup := box(PANEL, 8, 10, 10)
	popup.border_color = Color("55555a")
	popup.set_border_width_all(1)
	theme.set_stylebox("panel", "PopupPanel", popup)
	theme.set_stylebox("panel", "PopupMenu", popup)
	theme.set_stylebox("hover", "PopupMenu", box(BUTTON_HOVER, 5, 4, 2))
	theme.set_color("font_color", "PopupMenu", TEXT)
	theme.set_constant("v_separation", "PopupMenu", 8)
	for state: String in ["", "_disabled"]:
		theme.set_icon("radio_checked" + state, "PopupMenu",
			icon(14, 14, '<circle cx="7" cy="7" r="4" fill="#ececec"/>'))
		theme.set_icon("radio_unchecked" + state, "PopupMenu", icon(14, 14, ""))

	theme.set_stylebox("panel", "ItemList", StyleBoxEmpty.new())
	theme.set_stylebox("focus", "ItemList", StyleBoxEmpty.new())
	for state: String in ["selected", "selected_focus", "hovered_selected", "hovered_selected_focus"]:
		theme.set_stylebox(state, "ItemList", box(FILL, 5, 8, 4))
	theme.set_stylebox("hovered", "ItemList", box(BUTTON, 5, 8, 4))
	theme.set_stylebox("cursor", "ItemList", StyleBoxEmpty.new())
	theme.set_stylebox("cursor_unfocused", "ItemList", StyleBoxEmpty.new())
	theme.set_color("font_color", "ItemList", TEXT)
	theme.set_color("guide_color", "ItemList", Color.TRANSPARENT)
	theme.set_constant("v_separation", "ItemList", 10)
	theme.set_constant("icon_margin", "ItemList", 10)

	theme.set_stylebox("panel", "Tree", StyleBoxEmpty.new())
	theme.set_stylebox("focus", "Tree", StyleBoxEmpty.new())
	for state: String in ["selected", "selected_focus", "hovered_selected", "hovered_selected_focus"]:
		theme.set_stylebox(state, "Tree", box(FILL, 5, 4, 4))
	for state: String in ["hovered", "hovered_dimmed"]:
		theme.set_stylebox(state, "Tree", box(BUTTON, 5, 4, 4))
	for state: String in ["cursor", "cursor_unfocused", "button_hover", "button_pressed"]:
		theme.set_stylebox(state, "Tree", StyleBoxEmpty.new())
	for state: String in ["", "_selected", "_hovered", "_hovered_selected"]:
		theme.set_color("font%s_color" % state, "Tree", TEXT)
	theme.set_color("guide_color", "Tree", Color.TRANSPARENT)
	theme.set_color("drop_position_color", "Tree", LIGHT)
	theme.set_constant("v_separation", "Tree", 8)
	theme.set_constant("h_separation", "Tree", 8)
	theme.set_constant("item_margin", "Tree", 18)
	theme.set_constant("draw_guides", "Tree", 0)
	theme.set_icon("arrow", "Tree",
		icon(10, 10, '<path d="M1 3l4 4 4-4" fill="none" stroke="#b9b9be" stroke-width="1.5"/>'))
	theme.set_icon("arrow_collapsed", "Tree",
		icon(10, 10, '<path d="M3 1l4 4-4 4" fill="none" stroke="#b9b9be" stroke-width="1.5"/>'))

	theme.set_stylebox("panel", "AcceptDialog", box(PANEL, 0, 20, 20))
	theme.set_constant("buttons_separation", "AcceptDialog", 10)
	theme.set_constant("buttons_min_height", "AcceptDialog", 40)
	theme.set_constant("buttons_min_width", "AcceptDialog", 96)
	theme.set_stylebox("panel", "TooltipPanel", box(EDGE, 5, 10, 6))
	theme.set_color("font_color", "TooltipLabel", TEXT)


static func _add_graph(theme: Theme) -> void:
	theme.set_stylebox("panel", "GraphEdit", box(CANVAS, 0, 0, 0))
	theme.set_stylebox("panel_focus", "GraphEdit", StyleBoxEmpty.new())
	theme.set_stylebox("menu_panel", "GraphEdit", box(PANEL, 6, 6, 4))
	theme.set_color("grid_major", "GraphEdit", CANVAS_DOT.lightened(0.05))
	theme.set_color("grid_minor", "GraphEdit", CANVAS_DOT)
	theme.set_color("connection_rim_color", "GraphEdit", EDGE)
	# A link that a dragged node would go into.
	theme.set_color("activity", "GraphEdit", LIGHT)
	theme.set_color("selection_fill", "GraphEdit", Color("ffffff18"))
	theme.set_color("selection_stroke", "GraphEdit", Color("ffffff90"))
	# The color of the port comes from its type, the dark rim stays.
	theme.set_icon("port", "GraphNode",
		icon(12, 12, '<circle cx="6" cy="6" r="5" fill="#fff" stroke="#111112" stroke-width="2"/>'))
	theme.set_constant("separation", "GraphNode", 4)
	theme.set_constant("port_h_offset", "GraphNode", 0)
	theme.set_stylebox("slot", "GraphNode", StyleBoxEmpty.new())
	theme.set_stylebox("slot_selected", "GraphNode", StyleBoxEmpty.new())
	theme.set_font("font", "GraphNodeTitleLabel", font(600))
	theme.set_color("font_color", "GraphNodeTitleLabel", Color.WHITE)
