shader_type canvas_item;
render_mode unshaded, blend_disabled;
// A mask in shades of gray, cut like the video.

uniform sampler2D mask : filter_linear, repeat_disable;
// The visible central part of the camera frame.
uniform vec2 crop = vec2(1.0);

void fragment() {
	COLOR = vec4(vec3(texture(mask, (UV - 0.5) * crop + 0.5).r), 1.0);
}
