shader_type canvas_item;
render_mode unshaded, blend_disabled;
// Lays `overlay` over `video`. Colors of both are already multiplied by alpha, and so is the result.

#include "res://shaders/person.gdshaderinc"

const int ADD = 1;
const int MULTIPLY = 2;
const int SCREEN = 3;

uniform sampler2D video : filter_linear, repeat_disable;
uniform sampler2D overlay : filter_linear, repeat_disable;
uniform bool has_mask = false;
uniform int mode = 0;
uniform float opacity = 1.0;

vec3 color_of(vec4 pixel) {
	return pixel.a > 0.0 ? min(pixel.rgb / pixel.a, vec3(1.0)) : vec3(0.0);
}

void fragment() {
	vec4 below = texture(video, UV);
	vec4 above = texture(overlay, UV) * opacity * (has_mask ? person(UV) : 1.0);
	vec3 a = color_of(below);
	vec3 b = color_of(above);
	vec3 mixed = b;
	if (mode == ADD) {
		mixed = min(a + b, vec3(1.0));
	} else if (mode == MULTIPLY) {
		mixed = a * b;
	} else if (mode == SCREEN) {
		mixed = a + b - a * b;
	}
	COLOR.rgb = above.rgb * (1.0 - below.a) + below.rgb * (1.0 - above.a) + mixed * above.a * below.a;
	COLOR.a = above.a + below.a * (1.0 - above.a);
}
