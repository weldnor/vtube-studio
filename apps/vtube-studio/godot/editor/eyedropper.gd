class_name Eyedropper
extends RefCounted
## Takes a color from a picture of the editor: the preview or a picture on a node.
##
## While it is active, a left click on a picture gives the color under the cursor, and `Esc`,
## a right click or a click elsewhere end it without a color.

## Half of the square that is averaged, so that the noise of the camera does not decide.
const RADIUS := 2

var _on_color: Callable
var _targets: Array[TextureRect] = []


func is_active() -> bool:
	return _on_color.is_valid()


## `on_color` gets an opaque color once, unless the user cancels.
func start(targets: Array[TextureRect], on_color: Callable) -> void:
	_targets = targets
	_on_color = on_color
	Input.set_default_cursor_shape(Input.CURSOR_CROSS)


func cancel() -> void:
	_on_color = Callable()
	_targets.clear()
	Input.set_default_cursor_shape(Input.CURSOR_ARROW)


## Returns whether the event was used. Every click ends the eyedropper.
func handle(event: InputEvent) -> bool:
	if not is_active():
		return false
	var key := event as InputEventKey
	if key != null and key.pressed and key.keycode == KEY_ESCAPE:
		cancel()
		return true
	var click := event as InputEventMouseButton
	if click == null or not click.pressed:
		return false
	var on_color := _on_color
	var color: Variant = null
	if click.button_index == MOUSE_BUTTON_LEFT:
		color = color_at(click.global_position)
	cancel()
	if color != null:
		on_color.call(color)
	return true


## The color under a point of the screen, or null when no picture is there.
func color_at(global_point: Vector2) -> Variant:
	for target in _targets:
		if not is_instance_valid(target) or not target.is_visible_in_tree() or target.texture == null:
			continue
		var pixel := pixel_at(target, global_point)
		if pixel.x >= 0:
			return average(target.texture.get_image(), pixel)
	return null


## The pixel of the texture under a point of the screen, or (-1, -1). Knows the stretch mode
## "keep aspect centered" and the mirroring of the rectangle.
static func pixel_at(target: TextureRect, global_point: Vector2) -> Vector2i:
	var texture_size := Vector2(target.texture.get_size())
	var point := target.get_global_transform().affine_inverse() * global_point
	var scale := minf(target.size.x / texture_size.x, target.size.y / texture_size.y)
	var offset := (target.size - texture_size * scale) / 2.0
	var place := (point - offset) / scale
	if place.x < 0.0 or place.y < 0.0 or place.x >= texture_size.x or place.y >= texture_size.y:
		return Vector2i(-1, -1)
	if target.flip_h:
		place.x = texture_size.x - place.x
	return Vector2i(clampi(int(place.x), 0, int(texture_size.x) - 1), int(place.y))


## The average color around the pixel, without the multiplication by alpha of `video`.
static func average(image: Image, center: Vector2i, radius := RADIUS) -> Color:
	var sum := Color(0, 0, 0, 0)
	var count := 0
	for y in range(center.y - radius, center.y + radius + 1):
		for x in range(center.x - radius, center.x + radius + 1):
			if x < 0 or y < 0 or x >= image.get_width() or y >= image.get_height():
				continue
			var pixel := image.get_pixel(x, y)
			sum += pixel
			count += 1
	if count == 0 or sum.a <= 0.0:
		return Color.BLACK
	return Color(sum.r / sum.a, sum.g / sum.a, sum.b / sum.a, 1.0).clamp()
