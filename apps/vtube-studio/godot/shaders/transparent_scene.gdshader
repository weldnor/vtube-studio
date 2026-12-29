shader_type canvas_item;
render_mode unshaded, blend_disabled;
// The engine multiplies colors by alpha in linear space and then turns the product into sRGB, so
// soft edges are too bright. This makes colors that are multiplied in sRGB, as in all video.

uniform sampler2D scene : filter_nearest, repeat_disable;

vec3 to_linear(vec3 color) {
	return mix(
		pow((color + 0.055) / 1.055, vec3(2.4)), color / 12.92, lessThan(color, vec3(0.04045))
	);
}

vec3 to_srgb(vec3 color) {
	return mix(
		1.055 * pow(color, vec3(1.0 / 2.4)) - 0.055, color * 12.92, lessThan(color, vec3(0.0031308))
	);
}

void fragment() {
	vec4 color = texture(scene, UV);
	if (color.a > 0.0 && color.a < 1.0) {
		color.rgb = to_srgb(min(to_linear(color.rgb) / color.a, vec3(1.0))) * color.a;
	}
	COLOR = color;
}
