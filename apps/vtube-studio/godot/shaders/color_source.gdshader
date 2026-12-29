shader_type canvas_item;
render_mode unshaded, blend_disabled;
// A solid color or a gradient of two colors, opaque.

const int LINEAR = 1;
const int RADIAL = 2;

uniform int fill = 0;
uniform vec3 color = vec3(0.0);
uniform vec3 color_2 = vec3(0.0);
uniform float angle = 90.0;  // degrees, 90 goes from the top down
uniform vec2 center = vec2(0.5);
uniform float radius = 0.75;  // in heights of the frame
uniform float aspect = 1.7778;

float noise(vec2 point) {
	return fract(sin(dot(point, vec2(12.9898, 78.233))) * 43758.5453);
}

void fragment() {
	if (fill == 0) {
		COLOR = vec4(color, 1.0);
	} else {
		float t = 0.0;
		if (fill == LINEAR) {
			vec2 direction = vec2(cos(radians(angle)), sin(radians(angle)));
			vec2 point = (UV - 0.5) * vec2(aspect, 1.0);
			// From one corner of the frame to the opposite one along the direction.
			float half_length = 0.5 * (abs(direction.x) * aspect + abs(direction.y));
			t = dot(point, direction) / (2.0 * half_length) + 0.5;
		} else {
			t = length((UV - center) * vec2(aspect, 1.0)) / radius;
		}
		vec3 mixed = mix(color, color_2, clamp(t, 0.0, 1.0));
		// Less than a level of noise hides the steps between levels.
		COLOR = vec4(mixed + (noise(FRAGCOORD.xy) - 0.5) / 255.0, 1.0);
	}
}
