shader_type canvas_item;
render_mode unshaded, blend_disabled;
// A mask of the pixels that are near the key color. Masks are in the space of the whole camera
// frame, while the video fills the output: `crop` is the visible part of the camera frame.

#include "res://shaders/color.gdshaderinc"

uniform sampler2D video : filter_linear, repeat_disable;
uniform vec2 crop = vec2(1.0);
uniform vec3 key = vec3(0.0, 0.69, 0.25);
uniform float similarity = 0.2;
uniform float smoothness = 0.08;
// Selects everything but the key color: on a green screen that is the person.
uniform bool invert = true;

// Color without brightness, so that shadows on the screen have the color of the screen.
vec2 chroma(vec3 srgb) {
	float y = dot(srgb, vec3(0.299, 0.587, 0.114));
	float cb = dot(srgb, vec3(-0.168736, -0.331264, 0.5));
	float cr = dot(srgb, vec3(0.5, -0.418688, -0.081312));
	return vec2(cb, cr) * 0.5 / max(y, 0.05);
}

void fragment() {
	vec2 uv = (UV - 0.5) / crop + 0.5;
	bool is_inside = all(greaterThanEqual(uv, vec2(0.0))) && all(lessThanEqual(uv, vec2(1.0)));
	vec4 pixel = texture(video, uv);
	float keyed = 0.0;
	if (is_inside && pixel.a > 0.0) {
		float distance_to_key = distance(chroma(unpremultiplied(pixel)), chroma(key));
		keyed = 1.0 - smoothstep(similarity, similarity + max(smoothness, 0.001), distance_to_key);
	}
	COLOR = vec4(vec3(invert ? 1.0 - keyed : keyed), 1.0);
}
