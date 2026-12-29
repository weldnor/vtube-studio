// The mask of the tracker. It covers the whole camera frame, `crop` is the visible part of it.
uniform sampler2D mask : filter_linear, repeat_disable;
uniform vec2 crop = vec2(1.0);
uniform float feather = 0.08;

// 1.0 is the person, 0.0 is the background, with a soft edge.
float person(vec2 uv) {
	float value = texture(mask, (uv - 0.5) * crop + 0.5).r;
	float width = max(feather, 0.001);
	return smoothstep(0.5 - width, 0.5 + width, value);
}
