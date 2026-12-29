shader_type canvas_item;
render_mode unshaded, blend_disabled;
// Logic on soft masks: 1.0 is selected, 0.0 is not. The middle, 0.5, stays the edge.

const int AND = 0;
const int OR = 1;
const int SUBTRACT = 2;
const int XOR = 3;

uniform sampler2D mask : filter_linear, repeat_disable;
uniform sampler2D other : filter_linear, repeat_disable;
uniform int mode = 0;
// Without a fresh mask nothing is selected, whatever the logic is.
uniform bool is_known = false;

void fragment() {
	float a = texture(mask, UV).r;
	float b = texture(other, UV).r;
	float result = 1.0 - a;
	if (mode == AND) {
		result = min(a, b);
	} else if (mode == OR) {
		result = max(a, b);
	} else if (mode == SUBTRACT) {
		result = min(a, 1.0 - b);
	} else if (mode == XOR) {
		result = max(min(a, 1.0 - b), min(b, 1.0 - a));
	}
	COLOR = vec4(vec3(is_known ? result : 0.0), 1.0);
}
