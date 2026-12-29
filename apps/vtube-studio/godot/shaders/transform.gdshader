shader_type canvas_item;
render_mode unshaded, blend_disabled;
// Moves, turns, scales and crops the video. The colors are already multiplied by alpha, and there is
// nothing around the video.

const int MAX_TAPS = 8;

uniform sampler2D video : filter_linear, repeat_disable;
uniform vec2 center = vec2(0.5);  // where the middle of what is left goes, in parts of the frame
uniform float scale = 1.0;
uniform float angle = 0.0;  // degrees, clockwise
uniform vec4 crop = vec4(0.0);  // left, right, top, bottom, in parts of the video
uniform float aspect = 1.7778;

void fragment() {
	vec2 low = crop.xz;
	vec2 high = 1.0 - crop.yw;
	vec2 to_heights = vec2(aspect, 1.0);
	vec2 half_size = max(high - low, vec2(0.0)) * 0.5 * to_heights;
	float c = cos(radians(angle));
	float s = sin(radians(angle));
	float pixel = SCREEN_PIXEL_SIZE.y / scale;  // of the frame, in heights of the video
	vec2 point = (UV - center) * to_heights;
	point = vec2(c * point.x + s * point.y, c * point.y - s * point.x) / scale;

	// The edge is as soft as one pixel, or a turned one would have steps.
	vec2 inside = half_size - abs(point);
	float edge = min(half_size.x, half_size.y) > 0.0
		? clamp(min(inside.x, inside.y) / pixel + 0.5, 0.0, 1.0) : 0.0;

	// One pixel of a small copy covers many of the video: without all of them it would shimmer.
	int taps = edge > 0.0 ? clamp(int(ceil(1.0 / scale)), 1, MAX_TAPS) : 0;
	vec2 middle = (low + high) * 0.5;
	vec2 margin = min(SCREEN_PIXEL_SIZE * 0.5, max(high - low, vec2(0.0)) * 0.5);
	vec4 sum = vec4(0.0);
	for (int y = 0; y < taps; y++) {
		for (int x = 0; x < taps; x++) {
			vec2 shift = ((vec2(float(x), float(y)) + 0.5) / float(taps) - 0.5) * pixel;
			shift = vec2(c * shift.x + s * shift.y, c * shift.y - s * shift.x);
			vec2 uv = middle + (point + shift) / to_heights;
			sum += textureLod(video, clamp(uv, low + margin, high - margin), 0.0);
		}
	}
	COLOR = taps > 0 ? sum / float(taps * taps) * edge : vec4(0.0);
}
