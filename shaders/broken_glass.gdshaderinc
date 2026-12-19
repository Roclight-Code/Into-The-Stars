// Reusable broken-glass effect. One impact per surface.
// Needs: a crack image (grey lines) and a shard map (see notes in the chat).
uniform sampler2D bg_crack_tex : hint_default_black, filter_linear_mipmap, repeat_disable;
uniform sampler2D bg_shard_tex : hint_default_black, filter_nearest, repeat_disable;
uniform float bg_damage : hint_range(0.0, 1.0) = 0.0;     // 0 = intact, 1 = every panel loose
uniform vec2 bg_impact = vec2(0.5, 0.5);                   // where it was hit (surface UV)
uniform float bg_aspect = 1.7778;                          // width / height of the surface
uniform float bg_crack_size : hint_range(0.2, 2.0) = 1.0;  // size of the crack art, in surface heights
uniform float bg_panel_shift : hint_range(0.0, 0.2) = 0.03;
uniform float bg_line_shift : hint_range(0.0, 0.05) = 0.006;
uniform float bg_panel_tint : hint_range(0.0, 0.5) = 0.12;
uniform float bg_line_light : hint_range(0.0, 2.0) = 0.5;
uniform vec4 bg_line_color : source_color = vec4(0.85, 0.92, 1.0, 1.0);

struct GlassHit {
	vec2 shift;   // add to the UV you use to sample the screen or feed
	float tint;   // brightness change for this panel
	float line;   // 0..1, how much of a crack line is here
};

vec2 bg_art_uv(vec2 uv) {
	vec2 v = (uv - bg_impact) * vec2(bg_aspect, 1.0);
	return v / bg_crack_size + 0.5;
}

// the earliest rank of any panel touching this spot, so lines appear when their first panel breaks
float bg_rank_near(vec2 a) {
	vec2 px = 2.5 / vec2(textureSize(bg_shard_tex, 0));
	vec2 o[5] = vec2[5](vec2(0.0), vec2(px.x, 0.0), vec2(-px.x, 0.0), vec2(0.0, px.y), vec2(0.0, -px.y));
	float r = 2.0;
	for (int i = 0; i < 5; i++) {
		float v = textureLod(bg_shard_tex, a + o[i], 0.0).b;
		if (v > 0.001) {
			r = min(r, v);
		}
	}
	return r;
}

GlassHit bg_sample(vec2 uv) {
	GlassHit h;
	h.shift = vec2(0.0);
	h.tint = 0.0;
	h.line = 0.0;
	if (bg_damage <= 0.001) {
		return h;
	}
	vec2 a = bg_art_uv(uv);
	if (a.x < 0.0 || a.x > 1.0 || a.y < 0.0 || a.y > 1.0) {
		return h;
	}
	float dmg = bg_damage * 1.12;

	// panels: each one tilts when its turn comes
	vec4 s = textureLod(bg_shard_tex, a, 0.0);
	if (s.b > 0.001) {
		float loose = smoothstep(s.b, s.b + 0.12, dmg);
		vec2 tilt = s.rg * 2.0 - 1.0;
		h.shift = tilt * bg_panel_shift * loose * vec2(1.0 / bg_aspect, 1.0);
		h.tint = (tilt.x * 0.6 + tilt.y * 0.4) * loose;
	}

	// crack lines: bend the view a little and catch the light
	float rk = bg_rank_near(a);
	float vis = smoothstep(rk, rk + 0.08, dmg);
	float line = textureLod(bg_crack_tex, a, 0.0).r;
	vec2 px = 1.0 / vec2(textureSize(bg_crack_tex, 0));
	vec2 g = vec2(
		textureLod(bg_crack_tex, a + vec2(px.x, 0.0), 0.0).r - textureLod(bg_crack_tex, a - vec2(px.x, 0.0), 0.0).r,
		textureLod(bg_crack_tex, a + vec2(0.0, px.y), 0.0).r - textureLod(bg_crack_tex, a - vec2(0.0, px.y), 0.0).r);
	h.shift += g * bg_line_shift * vis;
	h.line = line * vis;
	return h;
}

vec3 bg_shade(vec3 col, GlassHit h) {
	col *= 1.0 + h.tint * bg_panel_tint;
	col += bg_line_color.rgb * bg_line_light * clamp(h.line, 0.0, 1.0);
	return col;
}
