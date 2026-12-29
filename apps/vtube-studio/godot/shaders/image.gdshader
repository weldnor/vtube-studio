shader_type canvas_item;
render_mode unshaded, blend_disabled;
// A picture in the middle of the frame. Its colors are already multiplied by alpha.

uniform sampler2D image : filter_linear_mipmap, repeat_disable;
// The part of the picture that the frame covers, more than 1.0 leaves transparent margins.
uniform vec2 part = vec2(1.0);

void fragment() {
	vec2 uv = (UV - 0.5) * part + 0.5;
	vec4 color = texture(image, uv);
	bool is_inside = all(greaterThanEqual(uv, vec2(0.0))) && all(lessThanEqual(uv, vec2(1.0)));
	COLOR = is_inside ? color : vec4(0.0);
}
