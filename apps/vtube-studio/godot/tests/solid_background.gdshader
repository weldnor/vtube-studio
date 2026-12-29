shader_type canvas_item;
render_mode unshaded, blend_disabled;
// A solid colour instead of the background, to judge the edge of the mask by eye.
// The edge is computed as in blur.gdshader.

uniform sampler2D video : filter_linear, repeat_disable;
uniform sampler2D mask : filter_linear, repeat_disable;
uniform float feather = 0.08;
uniform vec3 background : source_color = vec3(0.0, 0.7, 0.2);

void fragment() {
	float value = texture(mask, UV).r;
	float person = smoothstep(0.5 - feather, 0.5 + feather, value);
	COLOR = vec4(mix(background, texture(video, UV).rgb, person), 1.0);
}
