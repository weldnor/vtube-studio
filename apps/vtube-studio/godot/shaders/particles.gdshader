shader_type spatial;
// Pictures that fall through a box and always face the camera. Everything about a particle comes
// from its number, so there is no state: any two views of a scene show the same.
render_mode unshaded, cull_disabled, shadows_disabled, fog_disabled;

// Full circles of `motion`, see CYCLES in scene_particles.gd.
const float CYCLES = 16.0;
// The part of the way at both ends where particles appear and disappear.
const float FADE = 0.04;

uniform sampler2D image : source_color, filter_linear_mipmap, repeat_disable;
// Metres.
uniform vec3 area = vec3(1.0);
uniform vec2 size = vec2(0.02);
uniform float sway = 0.0;
// Way through the box, turns of the picture and swings, each 0..CYCLES.
uniform vec3 motion = vec3(0.0);
uniform float opacity = 1.0;

varying float fade;

vec3 random(uvec3 v) {
	v = v * 1664525u + 1013904223u;
	v.x += v.y * v.z;
	v.y += v.z * v.x;
	v.z += v.x * v.y;
	v ^= v >> 16u;
	v.x += v.y * v.z;
	v.y += v.z * v.x;
	v.z += v.x * v.y;
	return vec3(v >> 8u) / 16777216.0;
}

// Whole numbers of rounds in CYCLES: nothing jumps when `motion` starts again.
float rate(float value) {
	return (12.0 + floor(value * 9.0)) / CYCLES;
}

void vertex() {
	uint number = uint(INSTANCE_ID);
	vec3 place = random(uvec3(number, 1u, 7u));
	vec3 look = random(uvec3(number, 2u, 7u));
	vec3 start = random(uvec3(number, 3u, 7u));
	float way = fract(place.y + motion.x * rate(look.x));
	fade = smoothstep(0.0, FADE, way) * smoothstep(0.0, FADE, 1.0 - way);
	vec3 center = (vec3(place.x, 1.0 - way, place.z) - 0.5) * area;
	float swing = TAU * (motion.z * rate(look.z) + start.x);
	center.xz += vec2(sin(swing), cos(swing)) * sway;
	float turn = TAU * (motion.y * rate(look.y) * (start.y > 0.5 ? 1.0 : -1.0) + start.z);
	vec2 corner = VERTEX.xy * size * mix(0.7, 1.3, look.y) * length(MODEL_MATRIX[1].xyz);
	corner = mat2(vec2(cos(turn), sin(turn)), vec2(-sin(turn), cos(turn))) * corner;
	VERTEX = (MODELVIEW_MATRIX * vec4(center, 1.0)).xyz + vec3(corner, 0.0);
	POSITION = PROJECTION_MATRIX * vec4(VERTEX, 1.0);
}

void fragment() {
	vec4 color = texture(image, UV);
	ALBEDO = color.rgb;
	ALPHA = color.a * fade * opacity;
}
