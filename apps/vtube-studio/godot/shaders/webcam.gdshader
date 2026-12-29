shader_type spatial;
// The person writes depth, so that transparent objects behind them stay behind.
render_mode unshaded, cull_disabled, shadows_disabled, fog_disabled, depth_prepass_alpha;
// The person cut out of the video.

#include "res://shaders/person.gdshaderinc"

uniform sampler2D video : source_color, filter_linear, repeat_disable;
uniform float opacity = 1.0;

void fragment() {
	ALBEDO = texture(video, UV).rgb;
	ALPHA = person(UV) * opacity;
}
