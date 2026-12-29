shader_type canvas_item;
render_mode unshaded;
// Shows the video like an output does: transparent places are black, not see-through.

void fragment() {
	COLOR = vec4(texture(TEXTURE, UV).rgb, 1.0);
}
