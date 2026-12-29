shader_type canvas_item;
render_mode unshaded, blend_disabled;
// How opaque the video is. Masks are in the space of the whole camera frame, while the video fills
// the output: `crop` is the visible part of the camera frame.

uniform sampler2D video : filter_linear, repeat_disable;
uniform vec2 crop = vec2(1.0);
uniform bool invert = false;

void fragment() {
	// Outside of the output the edge goes on, so that the border of the frame stays clean.
	float alpha = texture(video, clamp((UV - 0.5) / crop + 0.5, 0.0, 1.0)).a;
	COLOR = vec4(vec3(invert ? 1.0 - alpha : alpha), 1.0);
}
