shader_type canvas_item;

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;

// ---- Visor shape / glass (unchanged) ----
uniform vec4 frame_color : source_color = vec4(0.04, 0.04, 0.06, 1.0);
uniform vec4 glass_tint : source_color = vec4(0.4, 0.7, 1.0, 0.06);
uniform float frame_top = -0.4;     // negative = pushed off screen (no border)
uniform float frame_side = -0.4;
uniform float frame_bottom = -0.4;  // thickness of the bottom border
uniform float corner_radius = 0.18;   // roundness of the visor opening
uniform float edge_softness = 0.004;
uniform float vignette = 0.35;        // darkening toward the edges
uniform vec2 frame_slam = vec2(0.0);   // how far the left / right edge is pushed inward (screen heights)
uniform float cheek_center = 0.22;   // pad centre, in screen heights below the middle of the screen
uniform float cheek_radius = 0.30;   // half the pad's height
uniform float cheek_boost = 0.35;    // how much further the pad pushes in than the straight bar
uniform float cheek_rest = -1.0;     // -1 = hidden until a slam; try 0.03 to 0.08 for a permanent peek

// ---- Wear: general ----
group_uniforms wear;
uniform float wear_seed = 1.0;        // change to get a different random pattern
group_uniforms;

// ---- Scratches ----
group_uniforms scratches;
uniform float scratch_amount : hint_range(0.0, 1.0) = 0.0;
uniform float scratch_opacity : hint_range(0.0, 1.0) = 0.6;
uniform float scratch_scale = 1.0;       // >1 = more, smaller scratches
uniform float scratch_thickness = 1.0;   // in pixels
uniform vec4 scratch_color : source_color = vec4(0.85, 0.93, 1.0, 1.0);
uniform float scratch_base_visibility : hint_range(0.0, 1.0) = 0.25; // visibility away from the glint
uniform vec2 glint_pos = vec2(0.5, 0.3); // screen UV (0..1) of the light that makes scratches flare
uniform float glint_strength : hint_range(0.0, 1.0) = 0.8;
uniform float glint_radius = 0.35;
group_uniforms;

// ---- Stumble jolt (set from script) ----
uniform vec2 shake_offset = vec2(0.0);   // visor slide, in screen-height units
uniform float shake_roll = 0.0;          // radians

// ---- Cracks ----
group_uniforms cracks;
uniform vec3 crack_points[8];            // x,y = impact position (screen UV), z = severity 0..1
uniform sampler2D crack_tex : hint_default_black, filter_linear_mipmap, repeat_disable;
uniform sampler2D crack_tex_1 : hint_default_black, filter_linear_mipmap, repeat_disable;
uniform sampler2D crack_tex_2 : hint_default_black, filter_linear_mipmap, repeat_disable;
uniform sampler2D crack_tex_3 : hint_default_black, filter_linear_mipmap, repeat_disable;
uniform float crack_size = 1.0;          // how big the photo is on screen (height units)
uniform float crack_lod = 1.0;           // blur/mip level, raise if cracks look noisy
uniform float crack_opacity : hint_range(0.0, 1.0) = 0.85;
uniform float crack_base_visibility : hint_range(0.0, 1.0) = 0.55;
uniform float crack_refraction : hint_range(0.0, 0.1) = 0.02;
uniform float crack_edge_light = 3.0;    // bright edge on one side of each crack
uniform float crack_reach_min = 0.10;    // radius of a fresh crack (height units)
uniform float crack_reach_grow = 0.50;   // extra radius at full severity
uniform vec4 crack_color : source_color = vec4(0.92, 0.97, 1.0, 1.0);
uniform int crack_types[8];              // which texture each slot uses: 0 web, 1 puncture, 2 stress, 3 satellite
group_uniforms;

// ---- Brink of shattering ----
group_uniforms brink;
uniform sampler2D crazing_tex : hint_default_black, filter_linear_mipmap, repeat_enable;
uniform float crazing_size = 1.2;        // screen heights covered by one tile
uniform float crazing_opacity : hint_range(0.0, 1.0) = 0.45;
uniform float crazing_amount = 0.0;      // set from script
uniform float crack_open = 0.0;          // set from script, 0..1
uniform float flex = 0.0;                // set from script
uniform vec2 flex_center = vec2(0.5);    // set from script (screen UV)
group_uniforms;

// ---- Shatter (set from script) ----
group_uniforms shatter_fx;
uniform float shatter = -1.0;            // -1 = intact, 0..1 = breaking apart
uniform vec2 shatter_center = vec2(0.5);
uniform float fog = 0.0;
group_uniforms;

// ---- Oil / smears ----
group_uniforms oil;
uniform float oil_amount : hint_range(0.0, 1.0) = 0.0;
uniform float oil_opacity : hint_range(0.0, 1.0) = 0.15;
uniform float oil_scale = 2.5;            // bigger = smaller smears
uniform float oil_streak : hint_range(0.0, 1.0) = 0.4; // stretches smears sideways, wiped look
uniform float oil_blur : hint_range(0.0, 6.0) = 2.5;   // how much the view is blurred under oil
uniform float oil_distortion : hint_range(0.0, 0.1) = 0.02; // how much it warps the view
uniform float oil_iridescence : hint_range(0.0, 1.0) = 0.25; // rainbow sheen
uniform vec4 oil_color : source_color = vec4(0.10, 0.08, 0.04, 1.0);
group_uniforms;

// ---- Dirt / dust / grime ----
group_uniforms dirt;
uniform float dirt_amount : hint_range(0.0, 1.0) = 0.0;
uniform float dirt_opacity : hint_range(0.0, 1.0) = 0.5;
uniform vec4 dirt_color : source_color = vec4(0.09, 0.07, 0.05, 1.0);
group_uniforms;

// ---------------- helpers ----------------
float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

vec2 hash22(vec2 p) {
	return vec2(hash21(p), hash21(p + 41.37));
}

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

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 4; i++) {
		v += a * vnoise(p);
		p = p * 2.03 + 17.3;
		a *= 0.5;
	}
	return v / 0.9375;
}

// non-premultiplied "top over bottom"
vec4 over(vec4 top, vec4 bottom) {
	float a = top.a + bottom.a * (1.0 - top.a);
	vec3 c = (top.rgb * top.a + bottom.rgb * bottom.a * (1.0 - top.a)) / max(a, 0.00001);
	return vec4(c, a);
}

// One layer of random straight scratches, one per grid cell at most.
float scratch_layer(vec2 p, float cells, float chance, float width, float salt) {
	vec2 g = p * cells;
	vec2 id = floor(g);
	float result = 0.0;
	for (int y = -1; y <= 1; y++) {
		for (int x = -1; x <= 1; x++) {
			vec2 cell = id + vec2(float(x), float(y));
			if (hash21(cell + salt) > chance) continue;

			vec2 center = cell + hash22(cell + salt + 3.1);
			float ang = hash21(cell + salt + 9.7) * 6.28318;
			vec2 dir = vec2(cos(ang), sin(ang));
			float hl = mix(0.2, 0.9, hash21(cell + salt + 5.3)); // half length, in cells

			vec2 dv = g - center;
			float t = clamp(dot(dv, dir), -hl, hl);
			float dist = length(dv - dir * t) / cells;

			float line = 1.0 - smoothstep(0.0, width, dist);
			float taper = 1.0 - pow(abs(t) / hl, 3.0);   // fade out at the ends
			float bright = mix(0.3, 1.0, hash21(cell + salt + 1.9));
			result = max(result, line * taper * bright);
		}
	}
	return result;
}

// Tiny dust specks
float dust_layer(vec2 p, float amount) {
	vec2 g = p * 90.0;
	vec2 id = floor(g);
	vec2 f = fract(g);
	if (hash21(id + 91.7) > amount * 0.12) return 0.0;
	vec2 c = hash22(id + 13.1) * 0.6 + 0.2;
	float r = mix(0.08, 0.3, hash21(id + 5.5));
	return smoothstep(r, r * 0.4, length(f - c));
}

float sample_crack(int i, vec2 uv) {
	if (i == 0) return textureLod(crack_tex,   uv, crack_lod).r;
	if (i == 1) return textureLod(crack_tex_1, uv, crack_lod).r;
	if (i == 2) return textureLod(crack_tex_2, uv, crack_lod).r;
	return textureLod(crack_tex_3, uv, crack_lod).r;
}

// Reveals the crack photo around each impact. Returns 0..1 crack height.
float crack_height(vec2 p, float aspect) {
	float h = 0.0;
	if (crazing_amount > 0.001) {
		float cz = textureLod(crazing_tex, p / crazing_size + 0.5, crack_lod).r;
		cz = max(cz - (1.0 - crazing_amount) * 0.6, 0.0) * crazing_amount;   // brightest lines first
		h = clamp(cz * crazing_opacity * 2.0, 0.0, 1.0);
	}
	for (int i = 0; i < 8; i++) {
		vec3 c = crack_points[i];
		float sv = c.z;
		if (sv <= 0.001) continue;

		vec2 v = p - (c.xy - 0.5) * vec2(aspect, 1.0);
		float sd = float(i) + wear_seed * 3.0;

		bool stress = crack_types[i] == 2;

		// growing reveal with a ragged edge (the scuffs get a tall oval)
		float reach = crack_reach_min + crack_reach_grow * sv;
		vec2 shape = stress ? vec2(1.0, 0.3) : vec2(1.0);
		float edge_r = length(v * shape) + (vnoise(v * 14.0 + sd) - 0.5) * 0.08;
		float reveal = 1.0 - smoothstep(reach * 0.75, reach, edge_r);
		if (reveal <= 0.0) continue;

		// random rotation (only a slight tilt for the scuffs) and mirror
		float rnd = hash21(vec2(sd, 3.7));
		float ang = stress ? (rnd - 0.5) * 0.3 : rnd * 6.28318;
		vec2 rv = vec2(cos(ang) * v.x + sin(ang) * v.y,
				-sin(ang) * v.x + cos(ang) * v.y);
		if (hash21(vec2(sd, 8.1)) > 0.5) rv.x = -rv.x;

		vec2 uv = rv / (stress ? vec2(0.8, 1.4) : vec2(crack_size)) + 0.5;
		if (uv.x < 0.0 || uv.x > 1.0 || uv.y < 0.0 || uv.y > 1.0) continue;

		h = max(h, sample_crack(crack_types[i], uv) * reveal);
	}
	return h;
}

uniform vec3 leak_points[3];             // set from script: xy = screen UV, z = strength
uniform float leak_opacity = 0.7;
uniform float leak_length = 0.22;

float leak_mist(vec2 p, float aspect) {
	float m = 0.0;
	for (int i = 0; i < 3; i++) {
		float s = leak_points[i].z;
		if (s <= 0.001) continue;
		vec2 c = (leak_points[i].xy - 0.5) * vec2(aspect, 1.0);
		vec2 v = p - c;
		vec2 dir = normalize(c + vec2(0.001, -0.15));      // sprays away from the middle
		float along = dot(v, dir);
		float side = dot(v, vec2(-dir.y, dir.x));
		float len = leak_length * (0.5 + s);
		float frost = (1.0 - smoothstep(0.005, 0.035, length(v))) * 0.6;
		float jet = 0.0;
		if (along > 0.0 && along < len) {
			float width = 0.006 + along * 0.35;
			float n = vnoise(vec2(side / width * 2.0 + float(i) * 7.0, along * 28.0 - TIME * 15.0));
			jet = exp(-pow(side / width, 2.0)) * (1.0 - along / len) * smoothstep(0.2, 0.8, n);
		}
		m = max(m, frost * s);
	}
	return clamp(m, 0.0, 1.0);
}

// Shard cells in (angle, log distance) space: small at the impact, large further out.
const float SHARD_SPOKES = 13.0;

// xy = cell id, z = distance to the nearest shard edge (cell units)
vec3 shard_cell(vec2 v) {
	float r = length(v);
	vec2 g = vec2((atan(v.y, v.x) / 6.28318 + 0.5) * SHARD_SPOKES, log(r + 0.04) * 3.2);
	vec2 base = floor(g);
	float d1 = 8.0;
	float d2 = 8.0;
	vec2 id = vec2(0.0);
	for (int y = -1; y <= 1; y++) {
		for (int x = -1; x <= 1; x++) {
			vec2 c = base + vec2(float(x), float(y));
			vec2 wrapped = vec2(mod(c.x, SHARD_SPOKES), c.y);
			float dist = length(g - (c + 0.15 + 0.7 * hash22(wrapped + 7.7)));
			if (dist < d1) {
				d2 = d1;
				d1 = dist;
				id = wrapped;
			} else if (dist < d2) {
				d2 = dist;
			}
		}
	}
	return vec3(id, d2 - d1);
}

// The broken glass flying apart. Everything between the shards is fully clear.
vec4 shards(vec2 p, vec2 screen_uv, float aspect) {
	float t = shatter;
	vec2 c = (shatter_center - 0.5) * vec2(aspect, 1.0);
	vec2 q = (p - c) / (1.0 + 2.5 * t * t);              // shards rush outward and grow (toward you)
	vec3 first = shard_cell(q);
	vec2 rnd = hash22(first.xy + 2.3);
	vec2 moved = q - (rnd - 0.5) * 0.25 * t - vec2(0.0, 0.2 * t * t);   // own drift + falling
	vec3 cell = shard_cell(moved);
	if (distance(cell.xy, first.xy) > 0.5) return vec4(0.0);
	float gap = t * 0.35;
	if (cell.z < gap) return vec4(0.0);

	vec2 bend = (rnd - 0.5) * 0.05 * (0.4 + t);
	vec3 seen = textureLod(screen_tex, screen_uv + bend, t * 2.0).rgb;
	float edge = 1.0 - smoothstep(gap, gap + 0.07, cell.z);
	vec3 rgb = mix(seen, crack_color.rgb, clamp(edge * 0.8 + rnd.x * 0.15, 0.0, 1.0));
	return vec4(rgb, 1.0 - smoothstep(0.65, 1.0, t));
}

// ---- Breath fog (breath_fog is set from script) ----
uniform vec3 fog_light_vec = vec3(-0.4, 0.5, 0.75);       // set from script
uniform vec4 fog_light_color : source_color = vec4(0.0, 0.0, 0.0, 1.0); // set from script
uniform float fog_ambient : hint_range(0.0, 1.0) = 0.65;  // brightness with no light on it
uniform float fog_lit : hint_range(0.0, 2.0) = 0.8;       // how strongly lights show in the fog
group_uniforms breath;
uniform float breath_fog = 0.0;
uniform vec2 breath_pos = vec2(0.5, 0.86);    // screen UV of the patch centre
uniform vec2 breath_size = vec2(0.45, 0.32);  // half width / height, in screen heights
uniform float breath_blur = 3.0;
uniform float breath_opacity : hint_range(0.0, 1.0) = 0.4;
uniform vec4 breath_color : source_color = vec4(0.78, 0.84, 0.9, 1.0);
group_uniforms;

void fragment() {
	vec2 res = 1.0 / SCREEN_PIXEL_SIZE;
	float aspect = res.x / res.y;

	// centered coords, x scaled so corners are round, not stretched
		vec2 p = (UV - 0.5) * vec2(aspect, 1.0) - shake_offset;
	float cr = cos(shake_roll);
	float sr = sin(shake_roll);
	p = vec2(cr * p.x + sr * p.y, -sr * p.x + cr * p.y);

// visor opening: each side has its own thickness (y grows downward)
	float top_edge = -0.5 + frame_top;
	float bottom_edge = 0.5 - frame_bottom;
	float cy = clamp((p.y - cheek_center) / cheek_radius, -1.0, 1.0);
		float bump = 0.5 + 0.5 * cos(cy * 3.14159265);   // rounded hill that flattens into the straight bar                           // round profile: 1 at the pad's center, 0 at its ends
	float slam_l = frame_slam.x * (1.0 + cheek_boost * bump);
	float slam_r = frame_slam.y * (1.0 + cheek_boost * bump);
	float rest = bump * (cheek_rest - frame_side);              // lifts the pad edge toward cheek_rest when no slam
	float left_edge = -0.5 * aspect + frame_side + max(slam_l, rest);
	float right_edge = 0.5 * aspect - frame_side - max(slam_r, rest);
	vec2 half_size = vec2((right_edge - left_edge) * 0.5, (bottom_edge - top_edge) * 0.5);
	vec2 center = vec2((right_edge + left_edge) * 0.5, (bottom_edge + top_edge) * 0.5);
	vec2 q0 = abs(p - center) - (half_size - vec2(corner_radius));
	float d = length(max(q0, 0.0)) + min(max(q0.x, q0.y), 0.0) - corner_radius;

	float frame = smoothstep(-edge_softness, edge_softness, d);

	if (shatter >= 0.0) {
		vec4 broken = shards(p, SCREEN_UV, aspect);
		broken = over(vec4(vec3(0.92), fog), broken);
		COLOR = mix(broken, frame_color, frame);
	} else {

		vec4 glass = glass_tint;
		glass.a += smoothstep(-0.25, 0.0, d) * vignette;
		glass.rgb = mix(glass.rgb, vec3(0.0), smoothstep(-0.25, 0.0, d));

			// curved glass: sample the world through a bent view, with slight color fringing
		vec4 col = glass;

		// ---------- FLEX (glass bowing around the worst crack) ----------
		if (abs(flex) > 0.00001) {
			vec2 fd = p - (flex_center - 0.5) * vec2(aspect, 1.0);
			float fm = exp(-dot(fd, fd) / 0.08);
			vec3 bowed = textureLod(screen_tex, SCREEN_UV - fd / vec2(aspect, 1.0) * flex * fm, 0.0).rgb;
			col = over(glass, vec4(bowed, 1.0));
		}
		vec2 q = p + vec2(wear_seed * 13.7, wear_seed * 7.3);
		// ---------- BREATH FOG: shape and blur ----------
		float bm = 0.0;
		if (breath_fog > 0.001) {
			vec2 bc = (breath_pos - 0.5) * vec2(aspect, 1.0);
			float bn = fbm(p * 7.0 + 31.0);                      // ragged edge
			float br = length((p - bc) / breath_size) + (bn - 0.5) * 0.6;
			float grow = mix(0.55, 1.0, breath_fog);             // patch spreads as it builds
			bm = (1.0 - smoothstep(grow * 0.3, grow, br)) * breath_fog;

			// escaping air keeps the glass clear around leaks
			for (int i = 0; i < 3; i++) {
				if (leak_points[i].z <= 0.001) continue;
				float ld = distance(p, (leak_points[i].xy - 0.5) * vec2(aspect, 1.0));
				float clear = smoothstep(0.03, 0.18, ld + (bn - 0.5) * 0.08);
				bm *= mix(1.0, clear, clamp(leak_points[i].z * 2.0, 0.0, 1.0));
			}

			vec3 soft = textureLod(screen_tex, SCREEN_UV, bm * breath_blur).rgb;
			col = over(vec4(soft, bm), col);
		}

		// ---------- OIL (blurs + warps what's behind it, plus a faint tint) ----------
		if (oil_amount > 0.001) {
			vec2 wp = q * oil_scale;
			wp.x *= mix(1.0, 0.35, oil_streak);
			vec2 warp = vec2(fbm(wp + 3.1), fbm(wp + 8.7)) - 0.5;
			float n = fbm(wp + warp * 2.5);
			float thresh = mix(0.72, 0.40, oil_amount);
			float mask = smoothstep(thresh, thresh + 0.18, n);

			vec3 seen = textureLod(screen_tex, SCREEN_UV + warp * mask * oil_distortion, mask * oil_blur).rgb;
			col = over(vec4(seen, mask), col);

			vec3 irid = 0.5 + 0.5 * cos(6.28318 * (n * 1.5 + vec3(0.0, 0.33, 0.67)));
			vec3 tint = mix(oil_color.rgb, irid, oil_iridescence);
			col = over(vec4(tint, mask * oil_opacity), col);
		}

		// ---------- DIRT (edge grime, blotches, dust specks) ----------
		if (dirt_amount > 0.001) {
			float edge = smoothstep(-0.3, 0.0, d);
			float blotch = fbm(q * 4.0 + 11.0);
			float grime = smoothstep(0.55 - dirt_amount * 0.25, 0.95, blotch + edge * 0.3) * dirt_amount;
			float dust = dust_layer(q, dirt_amount);
			float da = clamp(grime * 0.6 + dust, 0.0, 1.0) * dirt_opacity;
			col = over(vec4(dirt_color.rgb, da), col);
		}

		// ---------- SCRATCHES (flare up near the glint position) ----------
		if (scratch_amount > 0.001) {
			float w = SCREEN_PIXEL_SIZE.y * scratch_thickness * 0.75;
			float s = 0.0;
			s = max(s, scratch_layer(q, 30.0 * scratch_scale, scratch_amount * 0.30, w, 0.0));  // fine
			s = max(s, scratch_layer(q, 12.0 * scratch_scale, scratch_amount * 0.25, w, 50.0)); // medium
			s = max(s, scratch_layer(q, 4.0 * scratch_scale, scratch_amount * 0.30, w * 1.3, 100.0)); // long

			vec2 gd = (UV - glint_pos) * vec2(aspect, 1.0);
			float glint = glint_strength * exp(-pow(length(gd) / max(glint_radius, 0.001), 2.0));
			float vis = clamp(scratch_base_visibility + glint, 0.0, 1.0);
			col = over(vec4(scratch_color.rgb, s * scratch_opacity * vis), col);

		}

		// ---------- CRACKS ----------
		// fine crazing over the whole visor as the helmet weakens
		if (crazing_amount > 0.001) {
			float cz = textureLod(crazing_tex, p / crazing_size + 0.5, crack_lod).r;
			cz = max(cz - (1.0 - crazing_amount) * 0.6, 0.0) * crazing_amount;   // brightest lines first
			col = over(vec4(crack_color.rgb, clamp(cz * crazing_opacity * 2.0, 0.0, 1.0)), col);
		}

		float ch = crack_height(p, aspect);
		if (ch > 0.001) {
			float e = SCREEN_PIXEL_SIZE.y * 1.5;
			vec2 g = vec2(crack_height(p + vec2(e, 0.0), aspect) - ch,
						  crack_height(p + vec2(0.0, e), aspect) - ch);

			// the glass bends the view behind each crack
			float m = clamp(ch * 2.0, 0.0, 1.0);
			vec2 off = g * crack_refraction * 10.0 * (1.0 + crack_open * 2.0);
			vec2 fringe = g * crack_open * 0.08;              // color split as the cracks separate
			vec3 seen = vec3(
					textureLod(screen_tex, SCREEN_UV + off + fringe, 0.0).r,
					textureLod(screen_tex, SCREEN_UV + off, 0.0).g,
					textureLod(screen_tex, SCREEN_UV + off - fringe, 0.0).b);
			col = over(vec4(seen, m), col);

			// light catching one side of each crack
			vec2 gd2 = (UV - glint_pos) * vec2(aspect, 1.0);
			float glint2 = glint_strength * exp(-pow(length(gd2) / max(glint_radius, 0.001), 2.0));
			float vis2 = clamp(crack_base_visibility + glint2, 0.0, 1.0);
			float edge_lit = max(dot(g, normalize(vec2(-0.6, -0.8))), 0.0) * crack_edge_light;
			float lit = clamp(ch * 0.6 + edge_lit, 0.0, 1.0);
			col = over(vec4(crack_color.rgb, lit * crack_opacity * vis2), col);
		}
		// ---------- BREATH FOG: lit haze ----------
		if (bm > 0.001) {
			vec3 L = normalize(fog_light_vec);
			float energy = clamp(max(fog_light_color.r, max(fog_light_color.g, fog_light_color.b)), 0.0, 1.5);
			vec2 ld = p - vec2(L.x, -L.y) * 0.5;                  // brighter on the light's side
			float toward = exp(-dot(ld, ld) / 0.3);
			float front = smoothstep(-0.2, 0.9, L.z);             // light ahead shines through the fog

			vec3 haze = breath_color.rgb * fog_ambient
					+ fog_light_color.rgb * fog_lit * (0.35 + 0.65 * toward);

			// grey it down over bright views so it still shows
			float bg = dot(textureLod(screen_tex, SCREEN_UV, 5.0).rgb, vec3(0.299, 0.587, 0.114));
			haze = mix(haze, haze * 0.65, smoothstep(0.5, 0.9, bg));

			float grain = 0.8 + 0.4 * vnoise(p * 220.0);
			float a = bm * breath_opacity * grain * (1.0 + energy * (0.25 + 0.6 * toward * front));

			// droplets catching the light
			float spark = smoothstep(0.82, 0.95, vnoise(p * 260.0)) * toward * energy;
			haze += fog_light_color.rgb * spark * 0.6;

			col = over(vec4(haze, clamp(a, 0.0, 0.85)), col);
		}
		col = over(vec4(0.85, 0.9, 0.95, leak_mist(p, aspect) * leak_opacity), col);
		COLOR = mix(col, frame_color, frame);
	}
}
