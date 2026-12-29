shader_type canvas_item;
render_mode unshaded, blend_disabled;
// One direction of a Gaussian blur. Samples are weighted by "how much background they are":
// the person does not bleed into the background, so there is no halo around the silhouette.

#include "res://shaders/person.gdshaderinc"

const int SAMPLES = 16;

// The camera image in the first pass, the result of the first pass in the second one.
uniform sampler2D source : filter_linear, repeat_disable;
uniform sampler2D video : filter_linear, repeat_disable;
// Blur radius in pixels along one axis.
uniform vec2 direction;
uniform bool is_final = false;

void fragment() {
	vec4 center = texture(source, UV);
	vec3 sum = vec3(0.0);
	float weights = 0.0;
	float background = 0.0;
	for (int i = -SAMPLES; i <= SAMPLES; i++) {
		float t = float(i) / float(SAMPLES);
		vec2 uv = UV + direction * t * SCREEN_PIXEL_SIZE;
		vec4 color = texture(source, uv);
		float gauss = exp(-4.5 * t * t);
		// The first pass leaves the amount of background in alpha.
		float amount = is_final ? color.a : 1.0 - person(uv);
		sum += color.rgb * gauss * amount;
		background += gauss * amount;
		weights += gauss;
	}
	vec3 blurred = background > 0.001 ? sum / background : center.rgb;
	if (is_final) {
		COLOR = vec4(mix(blurred, texture(video, UV).rgb, person(UV)), 1.0);
	} else {
		COLOR = vec4(blurred, background / weights);
	}
}
