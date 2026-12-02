shader_type sky;

// Star field + dusty band + sun disc. Fully procedural, no textures.

uniform vec3 band_normal = vec3(0.0, 1.0, 0.0);      // plane of the dust band (set from script)
uniform vec3 band_color : source_color = vec3(0.35, 0.28, 0.55);
uniform float band_width = 0.18;
uniform float band_strength = 0.35;

uniform float star_cells = 64.0;      // higher = more, smaller stars
uniform float star_size = 0.12;       // bigger = chunkier stars (they need to survive the low-res PSX pass)
uniform float star_density = 0.35;

uniform float sun_size = 0.012;       // angular radius in radians

float hash13(vec3 p3) {
	p3 = fract(p3 * 0.1031);
	p3 += dot(p3, p3.zyx + 31.32);
	return fract((p3.x + p3.y) * p3.z);
}

float vnoise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float n000 = hash13(i);
	float n100 = hash13(i + vec3(1.0, 0.0, 0.0));
	float n010 = hash13(i + vec3(0.0, 1.0, 0.0));
	float n110 = hash13(i + vec3(1.0, 1.0, 0.0));
	float n001 = hash13(i + vec3(0.0, 0.0, 1.0));
	float n101 = hash13(i + vec3(1.0, 0.0, 1.0));
	float n011 = hash13(i + vec3(0.0, 1.0, 1.0));
	float n111 = hash13(i + vec3(1.0, 1.0, 1.0));
	return mix(mix(mix(n000, n100, f.x), mix(n010, n110, f.x), f.y),
			mix(mix(n001, n101, f.x), mix(n011, n111, f.x), f.y), f.z);
}

void sky() {
	vec3 dir = normalize(EYEDIR);
	vec3 col = vec3(0.004, 0.004, 0.012);

	// dusty band
	float lat = dot(dir, normalize(band_normal));
	float band = exp(-(lat * lat) / (band_width * band_width));
	float cloud = vnoise(dir * 5.0) * 0.6 + vnoise(dir * 11.0) * 0.4;
	col += band_color * band * (0.25 + 0.75 * cloud) * band_strength;

	// stars (denser inside the band)
	vec3 p = dir * star_cells;
	vec3 id = floor(p);
	float density = star_density * (1.0 + 2.0 * band);
	if (hash13(id) < density) {
		vec3 jitter = vec3(hash13(id + 11.7), hash13(id + 23.1), hash13(id + 37.9)) - 0.5;
		vec3 c = id + 0.5 + jitter * 0.6;
		float d = length(p - c);
		float mag = hash13(id + 5.3);
		float s = (1.0 - smoothstep(star_size * 0.4, star_size, d)) * mix(0.35, 1.0, mag * mag);
		vec3 tint = mix(vec3(0.7, 0.8, 1.0), vec3(1.0, 0.85, 0.7), hash13(id + 71.0));
		col += tint * s;
	}

	// sun disc
	if (LIGHT0_ENABLED) {
		float a = acos(clamp(dot(dir, LIGHT0_DIRECTION), -1.0, 1.0));
		col += vec3(1.0, 0.95, 0.85) * (1.0 - smoothstep(sun_size * 0.8, sun_size, a)) * 4.0;
	}

	COLOR = col;
}
