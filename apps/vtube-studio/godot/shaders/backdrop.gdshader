shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, fog_disabled;
// Fills the whole picture behind everything else, whatever the camera looks at.

uniform sampler2D video : source_color, filter_linear, repeat_disable;
uniform vec4 color : source_color = vec4(0.0, 0.0, 0.0, 1.0);
uniform bool has_video = true;

void vertex() {
	// Depth is reversed in Godot: 0 is the farthest point.
	POSITION = vec4(VERTEX.xy * 2.0, 0.0, 1.0);
}

void fragment() {
	ALBEDO = has_video ? texture(video, SCREEN_UV).rgb : color.rgb;
}
