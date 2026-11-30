shader_type spatial;

// Screen shader for the data terminal.
//  - Bulges the middle of the glass toward the player (needs a subdivided QuadMesh).
//  - Adds the "hacked" look: tearing, ghosting, color split, static, color flash, signal dropout.
// Everything hack-related is driven by the uniforms below from logs_monitor.gd.

uniform sampler2D screen_tex : source_color, filter_linear;
uniform float emission_energy = 1.0;

// --- Glass shape ---
uniform vec2 quad_half_size = vec2(0.5, 0.375);  // half the QuadMesh size, set from the script
uniform float bulge_depth = 0.04;                // how far the center pushes out (metres)
uniform float vignette : hint_range(0.0, 1.0) = 0.25;  // darkens the corners a little

// --- Hack look ---
uniform float glitch : hint_range(0.0, 1.0) = 0.0;     // overall strength, 0 = clean
uniform vec4 flash_color : source_color = vec4(1.0, 0.0, 0.0, 1.0);
uniform float flash_amount : hint_range(0.0, 1.0) = 0.0;
uniform float dropout : hint_range(0.0, 1.0) = 0.0;    // 1 = "no signal" screen
uniform vec4 dropout_color : source_color = vec4(0.0, 0.1, 0.9, 1.0);
uniform float tear_bands = 40.0;
uniform float ghost_offset = 0.012;
uniform float aberration = 0.006;
uniform float static_amount : hint_range(0.0, 1.0) = 0.5;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

// Same formula as _bulge_at() in logs_monitor.gd, so clicks land where the player sees them.
float bulge_at(vec2 p) {
	vec2 n = p / quad_half_size;
	return bulge_depth * max(1.0 - n.x * n.x, 0.0) * max(1.0 - n.y * n.y, 0.0);
}

void vertex() {
	vec2 p = VERTEX.xy;
	float e = 0.001;
	float dx = bulge_at(p + vec2(e, 0.0)) - bulge_at(p - vec2(e, 0.0));
	float dy = bulge_at(p + vec2(0.0, e)) - bulge_at(p - vec2(0.0, e));
	VERTEX.z += bulge_at(p);
	NORMAL = normalize(vec3(-dx, -dy, 2.0 * e));
}

void fragment() {
	vec2 uv = UV;
	float g = glitch;
	float t = TIME;

	// Screen tearing: some horizontal bands slide sideways, re-rolled 12 times a second.
	float slot = floor(t * 12.0);
	float band = floor(uv.y * tear_bands);
	float torn = step(1.0 - 0.25 * g, hash21(vec2(band, slot)));
	uv.x += torn * (hash21(vec2(band + 7.0, slot)) - 0.5) * 0.15 * g;

	// Rolling bar: a soft band that drifts down the screen and bends the picture.
	float d = (uv.y - fract(t * 0.2)) * 18.0;
	float bar = exp(-d * d);
	uv.x += bar * 0.02 * g;

	// Color split (chromatic aberration).
	float ab = aberration * g;
	vec3 col;
	col.r = texture(screen_tex, uv + vec2(ab, 0.0)).r;
	col.g = texture(screen_tex, uv).g;
	col.b = texture(screen_tex, uv - vec2(ab, 0.0)).b;

	// Ghost: a faint shifted copy of the picture.
	vec3 ghost = texture(screen_tex, uv + vec2(ghost_offset, ghost_offset * 0.3) * g).rgb;
	col = max(col, ghost * 0.45 * g);

	// Static speckle, kept mostly for higher intensities.
	float n = hash21(floor(UV * vec2(256.0, 192.0)) + floor(t * 30.0));
	col = mix(col, vec3(n), g * g * static_amount * 0.4);

	// Color flash: tints the picture and washes the dark background with the flash color.
	float luma = dot(col, vec3(0.299, 0.587, 0.114));
	col = mix(col, flash_color.rgb * (0.4 + luma), flash_amount);

	// Signal dropout: replaced by a noisy solid color (the "bluescreen").
	float n2 = hash21(floor(UV * vec2(160.0, 120.0)) + floor(t * 24.0));
	col = mix(col, dropout_color.rgb * (0.7 + 0.3 * n2), dropout);

	// Corner darkening.
	vec2 c = UV * 2.0 - 1.0;
	col *= 1.0 - vignette * dot(c, c) * 0.5;

	ALBEDO = vec3(0.0);
	EMISSION = col * emission_energy;
	ROUGHNESS = 0.5;
}
