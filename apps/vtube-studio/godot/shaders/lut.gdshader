shader_type canvas_item;
render_mode unshaded, blend_disabled;
// A 3D color table. With a mask only the selected part changes.

#include "res://shaders/person.gdshaderinc"
#include "res://shaders/color.gdshaderinc"

uniform sampler2D video : filter_linear, repeat_disable;
uniform sampler3D table : filter_linear, repeat_disable;
uniform float table_size = 2.0;
uniform vec3 domain_min = vec3(0.0);
uniform vec3 domain_max = vec3(1.0);
uniform bool has_mask = false;
uniform float strength = 1.0;

void fragment() {
	vec4 pixel = texture(video, UV);
	vec3 color = unpremultiplied(pixel);
	vec3 place = clamp((color - domain_min) / (domain_max - domain_min), 0.0, 1.0);
	// The centers of the first and the last texels are the ends of the table.
	vec3 uvw = place * (table_size - 1.0) / table_size + 0.5 / table_size;
	vec3 graded = clamp(texture(table, uvw).rgb, 0.0, 1.0);
	float amount = strength * (has_mask ? person(UV) : 1.0);
	COLOR = vec4(mix(color, graded, amount) * pixel.a, pixel.a);
}
