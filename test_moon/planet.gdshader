shader_type spatial;
render_mode unshaded;

// Banded planet, lit by a fixed "sun direction" so it shows a day/night terminator.
// Unshaded because it sits in the sky rig (no_psx group) far away from the scene lights.

uniform vec3 color_a : source_color = vec3(0.86, 0.68, 0.45);
uniform vec3 color_b : source_color = vec3(0.55, 0.36, 0.25);
uniform vec3 atmo_color : source_color = vec3(1.0, 0.75, 0.5);
uniform float band_freq = 14.0;
uniform float swirl = 0.35;
uniform float seed_offset = 0.0;
uniform vec3 light_dir = vec3(0.0, 1.0, 0.0);   // toward the sun, world space
uniform float night_light : hint_range(0.0, 1.0) = 0.06;

varying vec3 lpos;
varying vec3 wnormal;

float hash13(vec3 p3) {
	p3 = fract(p3 * 0.1031);
	p3 += dot(p3, p3.zyx + 31.32);
	return fract((p3.x + p3.y) * p3.z);
}

float vnoise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash13(i), hash13(i + vec3(1, 0, 0)), f.x),
			mix(hash13(i + vec3(0, 1, 0)), hash13(i + vec3(1, 1, 0)), f.x), f.y),
			mix(mix(hash13(i + vec3(0, 0, 1)), hash13(i + vec3(1, 0, 1)), f.x),
			mix(hash13(i + vec3(0, 1, 1)), hash13(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}

void vertex() {
	lpos = VERTEX;
	wnormal = normalize(MODEL_NORMAL_MATRIX * NORMAL);
}

void fragment() {
	float n = vnoise(lpos * 3.0 + seed_offset);
	float bands = sin((lpos.y + swirl * (n - 0.5)) * band_freq) * 0.5 + 0.5;
	vec3 col = mix(color_a, color_b, bands);
	col *= 0.85 + 0.3 * vnoise(lpos * 9.0 + seed_offset);

	float lit = clamp(dot(normalize(wnormal), normalize(light_dir)), 0.0, 1.0);
	lit = smoothstep(0.0, 0.35, lit);

	float rim = pow(1.0 - clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0), 3.0);
	ALBEDO = col * mix(night_light, 1.0, lit) + atmo_color * rim * (0.25 + 0.75 * lit);
}
