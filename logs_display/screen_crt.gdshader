shader_type spatial;

// Screen shader for the data terminal.
//  - Bulges the middle of the glass toward the player (needs a subdivided QuadMesh).
//  - Adds the "hacked" look: tearing, ghosting, color split, static, color flash, signal dropout.
// Everything hack-related is driven by the uniforms below from logs_monitor.gd.

uniform sampler2D screen_tex : source_color, filter_linear, repeat_disable;
uniform float emission_energy = 1.0;

// --- Glass shape ---
uniform vec2 quad_half_size = vec2(0.5, 0.375);  // half the QuadMesh size, set from the script
uniform float bulge_depth = 0.04;                // how far the center pushes out (metres)
uniform float vignette : hint_range(0.0, 1.0) = 0.25;  // darkens the corners a little
// How much the backlight (and other lights) reflect off the glass. 0 = none, so a bright light
// can't wash out the picture. A little (0.05 to 0.15) gives a subtle glass shine.
uniform float glass_shine : hint_range(0.0, 1.0) = 0.0;

// --- Hack look ---
uniform float glitch : hint_range(0.0, 1.0) = 0.0;     // overall strength, 0 = clean
uniform vec4 flash_color : source_color = vec4(1.0, 0.0, 0.0, 1.0);
uniform float flash_amount : hint_range(0.0, 1.0) = 0.0;
uniform float dropout : hint_range(0.0, 1.0) = 0.0;    // 1 = "no signal" screen
uniform vec4 dropout_color : source_color = vec4(0.0, 0.1, 0.9, 1.0);
// --- Degauss (screensaver to logs) ---
uniform float degauss : hint_range(0.0, 1.0) = 0.0;    // 1 = just started, 0 = settled
uniform float degauss_strength = 1.0;                  // how hard the picture crumples (try 0.5 to 2.0)
uniform float degauss_shrink = 0.10;                   // the picture starts this much smaller, leaving room to bend
// The values below are set from the "Degauss look" group on LogsMonitor in the editor.
uniform float degauss_style = 0.0;   // 0 = crumple, 1 = the original traveling waves
uniform float wrinkle_big_amount = 0.14;
uniform float wrinkle_fine_amount = 0.06;
uniform float wrinkle_big_count = 3.0;
uniform float wrinkle_fine_count = 8.0;
uniform float flex_speed_big = 23.0;
uniform float flex_speed_fine = 37.0;
uniform float rainbow_strength = 1.0;
uniform float color_fringe = 1.0;

uniform float tear_bands = 40.0;
uniform float ghost_offset = 0.012;
uniform float aberration = 0.006;
uniform float static_amount : hint_range(0.0, 1.0) = 0.5;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

// Smooth random value between 0 and 1 that changes gradually across the screen.
float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

// Degauss warp: the picture crumples like paper. The wrinkle shapes stay where they are
// and flex back and forth, instead of the whole picture sliding toward a corner.
vec2 degauss_warp(vec2 p, float t) {
	vec2 sway = 0.3 * vec2(sin(t * 0.9), cos(t * 0.7));   // wrinkles slowly change shape, without drifting away
	vec2 big = vec2(vnoise(p * wrinkle_big_count + sway), vnoise(p * wrinkle_big_count + vec2(17.3, 4.1) - sway)) - 0.5;
	vec2 fine = vec2(vnoise(p * wrinkle_fine_count + sway.yx + vec2(5.1, 0.0)), vnoise(p * wrinkle_fine_count - sway + vec2(0.0, 9.7))) - 0.5;
	vec2 d = big * sin(t * flex_speed_big) * wrinkle_big_amount + fine * sin(t * flex_speed_fine + 1.7) * wrinkle_fine_amount;
	// Edges and corners get bent harder than the middle, like a real tube.
	float edge = smoothstep(0.0, 1.2, length((p - 0.5) * 2.0));
	return d * mix(0.6, 1.2, edge);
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
	float g = glitch;
	float t = TIME;

	// During a degauss the picture starts slightly smaller and grows back to full size, so the
	// crumpling has black margin to bend into instead of cutting text off at the screen edge.
	float shrink = 1.0 - degauss_shrink * degauss;
	vec2 uv = (UV - 0.5) / shrink + 0.5;

	// Screen tearing: some horizontal bands slide sideways, re-rolled 12 times a second.
	float slot = floor(t * 12.0);
	float band = floor(uv.y * tear_bands);
	float torn = step(1.0 - 0.25 * g, hash21(vec2(band, slot)));
	uv.x += torn * (hash21(vec2(band + 7.0, slot)) - 0.5) * 0.15 * g;

	// Rolling bar: a soft band that drifts down the screen and bends the picture.
	float d = (uv.y - fract(t * 0.2)) * 18.0;
	float bar = exp(-d * d);
	uv.x += bar * 0.02 * g;

	// Degauss: the picture crumples and flexes while it settles. Only the shape moves, no brightness flashing.
	float dg = degauss * degauss;
	vec2 dwarp = vec2(0.0);
	if (degauss_style > 0.5) {
		// Original style: waves travel across the picture and it pulses in size.
		float s = dg * degauss_strength;
		uv.x += sin(uv.y * 14.0 + t * 24.0) * 0.035 * s;
		uv.y += sin(uv.x * 9.0 + t * 19.0) * 0.02 * s;
		uv = 0.5 + (uv - 0.5) * (1.0 + 0.1 * degauss * degauss_strength * sin(t * 15.0));
	} else {
		dwarp = degauss_warp(UV, t) * dg * degauss_strength;
		uv += dwarp;
	}

	// Color split (chromatic aberration).
	float ab = aberration * g + 0.02 * dg * color_fringe;
	vec3 col;
	// During a degauss red and blue are bent a bit differently from green, giving the rainbow fringes.
	col.r = texture(screen_tex, uv + vec2(ab, 0.0) + dwarp * 0.2 * color_fringe).r;
	col.g = texture(screen_tex, uv).g;
	col.b = texture(screen_tex, uv - vec2(ab, 0.0) - dwarp * 0.2 * color_fringe).b;

	// Anything bent past the edge of the picture is black (no smearing, no wrapping around).
	vec2 edge_ok = step(vec2(-0.002), uv) * step(uv, vec2(1.002));
	col *= edge_ok.x * edge_ok.y;

	// Ghost: a faint shifted copy of the picture.
	vec3 ghost = texture(screen_tex, uv + vec2(ghost_offset, ghost_offset * 0.3) * g).rgb;
	col = max(col, ghost * 0.45 * g * edge_ok.x * edge_ok.y);

	// Static speckle, kept mostly for higher intensities.
	float n = hash21(floor(UV * vec2(256.0, 192.0)) + floor(t * 30.0));
	col = mix(col, vec3(n), g * g * static_amount * 0.4);

	// Color flash: tints the picture and washes the dark background with the flash color.
	float luma = dot(col, vec3(0.299, 0.587, 0.114));
	col = mix(col, flash_color.rgb * (0.4 + luma), flash_amount);

	// Degauss colors: soft rainbow patches drift over the picture (the magnet "purity" wash).
	float blotch = sin(UV.x * 7.0 + t * 1.6) * sin(UV.y * 5.0 - t * 1.3);
	vec3 hue = 0.5 + 0.5 * cos(6.28318 * (blotch * 0.7 + vec3(0.0, 0.33, 0.67)));
	col = col * mix(vec3(1.0), 0.4 + 1.2 * hue, 0.7 * dg * rainbow_strength) + hue * 0.06 * dg * rainbow_strength;

	// Signal dropout: replaced by a noisy solid color (the "bluescreen").
	float n2 = hash21(floor(UV * vec2(160.0, 120.0)) + floor(t * 24.0));
	col = mix(col, dropout_color.rgb * (0.7 + 0.3 * n2), dropout);

	// Corner darkening.
	vec2 c = UV * 2.0 - 1.0;
	col *= 1.0 - vignette * dot(c, c) * 0.5;

	ALBEDO = vec3(0.0);
	EMISSION = col * emission_energy;
	ROUGHNESS = 0.5;
	SPECULAR = glass_shine;
}
