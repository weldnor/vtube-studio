shader_type canvas_item;
render_mode unshaded, blend_disabled;

uniform sampler2D video : filter_linear, repeat_disable;
// The visible central part of the frame.
uniform vec2 crop = vec2(1.0);

void fragment() {
	COLOR = vec4(texture(video, (UV - 0.5) * crop + 0.5).rgb, 1.0);
}
