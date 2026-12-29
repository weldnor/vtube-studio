// Colors of `video` are multiplied by alpha and encoded in sRGB.

vec3 unpremultiplied(vec4 pixel) {
	return pixel.a > 0.0 ? min(pixel.rgb / pixel.a, vec3(1.0)) : vec3(0.0);
}

vec3 to_linear(vec3 srgb) {
	vec3 low = srgb / 12.92;
	vec3 high = pow((srgb + 0.055) / 1.055, vec3(2.4));
	return mix(high, low, vec3(lessThanEqual(srgb, vec3(0.04045))));
}

vec3 to_srgb(vec3 linear) {
	linear = max(linear, vec3(0.0));
	vec3 low = linear * 12.92;
	vec3 high = 1.055 * pow(linear, vec3(1.0 / 2.4)) - 0.055;
	return mix(high, low, vec3(lessThanEqual(linear, vec3(0.0031308))));
}

float luma(vec3 srgb) {
	return dot(srgb, vec3(0.2126, 0.7152, 0.0722));
}
