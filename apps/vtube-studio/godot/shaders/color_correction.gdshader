shader_type canvas_item;
render_mode unshaded, blend_disabled;
// Exposure, white balance, contrast, gamma, saturation and hue, in this order.
// With a mask only the selected part changes.

#include "res://shaders/person.gdshaderinc"
#include "res://shaders/color.gdshaderinc"

uniform sampler2D video : filter_linear, repeat_disable;
uniform bool has_mask = false;
uniform float exposure = 0.0;
uniform float contrast = 1.0;
uniform float saturation = 1.0;
uniform float gamma = 1.0;
uniform float hue = 0.0;  // degrees
uniform float temperature = 0.0;  // -1 is cold, 1 is warm
uniform float tint = 0.0;  // -1 is green, 1 is magenta

// Turns the color around the gray axis, which keeps gray gray.
vec3 rotate_hue(vec3 color, float degrees) {
	float angle = radians(degrees);
	vec3 axis = vec3(0.57735);
	float c = cos(angle);
	return color * c + cross(axis, color) * sin(angle) + axis * dot(axis, color) * (1.0 - c);
}

vec3 corrected(vec3 srgb) {
	vec3 light = to_linear(srgb) * exp2(exposure);
	vec3 balance = vec3(1.0 + 0.3 * temperature, 1.0 - 0.3 * tint, 1.0 - 0.3 * temperature);
	// The same brightness, only another color of the light.
	light *= balance / dot(balance, vec3(0.2126, 0.7152, 0.0722));
	vec3 color = clamp(to_srgb(light), 0.0, 1.0);
	color = clamp((color - 0.5) * contrast + 0.5, 0.0, 1.0);
	color = pow(color, vec3(1.0 / gamma));
	color = mix(vec3(luma(color)), color, saturation);
	return clamp(rotate_hue(color, hue), 0.0, 1.0);
}

void fragment() {
	vec4 pixel = texture(video, UV);
	vec3 color = unpremultiplied(pixel);
	float amount = has_mask ? person(UV) : 1.0;
	COLOR = vec4(mix(color, corrected(color), amount) * pixel.a, pixel.a);
}
