shader_type canvas_item;
render_mode unshaded, blend_disabled;
// A rectangle, an ellipse or a gradient. Masks are in the space of the whole camera frame, while the
// shape is placed in the output: `crop` is the visible part of the camera frame.

const int RECTANGLE = 0;
const int ELLIPSE = 1;

uniform int shape = 1;
uniform vec2 center = vec2(0.5);
uniform vec2 size = vec2(0.5, 0.8);  // in parts of the frame
uniform float angle = 0.0;  // degrees, clockwise
uniform float softness = 0.05;  // in heights of the frame, the edge is in the middle of it
uniform bool invert = false;
uniform float aspect = 1.7778;
uniform vec2 crop = vec2(1.0);

// Distances are in heights of the frame, negative inside.
float distance_to_shape(vec2 point, vec2 half_size) {
	if (shape == RECTANGLE) {
		vec2 away = abs(point) - half_size;
		return length(max(away, vec2(0.0))) + min(max(away.x, away.y), 0.0);
	}
	if (shape == ELLIPSE) {
		vec2 radius = max(half_size, vec2(0.0001));
		float scaled = length(point / radius);
		float slope = length(point / (radius * radius));
		return slope > 0.0001 ? scaled * (scaled - 1.0) / slope : -min(radius.x, radius.y);
	}
	// Selected above the line through the center.
	return point.y;
}

void fragment() {
	vec2 point = ((UV - 0.5) / crop + 0.5 - center) * vec2(aspect, 1.0);
	float c = cos(radians(angle));
	float s = sin(radians(angle));
	point = vec2(c * point.x + s * point.y, c * point.y - s * point.x);
	float away = distance_to_shape(point, size * vec2(aspect, 1.0) * 0.5);
	// Never sharper than a pixel, or the edge would have steps.
	float width = max(softness, SCREEN_PIXEL_SIZE.y);
	float value = clamp(0.5 - away / width, 0.0, 1.0);
	COLOR = vec4(vec3(invert ? 1.0 - value : value), 1.0);
}
