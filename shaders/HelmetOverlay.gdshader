shader_type canvas_item;

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;

// ---- Visor shape / glass (unchanged) ----
uniform vec4 frame_color : source_color = vec4(0.04, 0.04, 0.06, 1.0);
uniform vec4 glass_tint : source_color = vec4(0.4, 0.7, 1.0, 0.06);
uniform float frame_size = 0.06;      // thickness of the border
uniform float corner_radius = 0.18;   // roundness of the visor opening
uniform float edge_softness = 0.004;
uniform float vignette = 0.35;        // darkening toward the edges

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
uniform vec3 crack_points[4];            // x,y = impact position (screen UV), z = severity 0..1
uniform float crack_opacity : hint_range(0.0, 1.0) = 0.85;
uniform float crack_base_visibility : hint_range(0.0, 1.0) = 0.55;
uniform vec4 crack_color : source_color = vec4(0.92, 0.97, 1.0, 1.0);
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

// Spider-web crack around one impact point: radial cracks + broken rings + a crushed center.
float crack_at(vec2 p, vec3 c, float sd, float px) {
    float sv = c.z;
    if (sv <= 0.001) return 0.0;
    vec2 v = p - c.xy;
    float r = length(v);
    float reach = 0.08 + 0.30 * sv;
    if (r > reach) return 0.0;

    float res = 0.0;

    // radial cracks (more of them appear as severity grows)
    for (int i = 0; i < 9; i++) {
        float fi = float(i);
        if (hash21(vec2(fi, sd) + 41.3) > 0.35 + sv * 0.65) continue;
        float h1 = hash21(vec2(fi, sd) + 7.1);
        float h2 = hash21(vec2(fi, sd) + 23.9);
        float ang = (fi + h1 * 0.7) / 9.0 * 6.28318 + sd;
        vec2 dir = vec2(cos(ang), sin(ang));
        float along = dot(v, dir);
        float len = reach * mix(0.35, 1.0, h2);
        if (along < 0.0 || along > len) continue;
        float across = dot(v, vec2(-dir.y, dir.x));
        across -= (vnoise(vec2(along * 45.0, fi * 3.7 + sd)) - 0.5) * 0.014; // jagged
        float t = along / len;
        float w = px * mix(1.8, 0.6, t);   // thick at the impact, thin at the tip
        float line = 1.0 - smoothstep(0.0, w, abs(across));
        res = max(res, line * (1.0 - smoothstep(0.6, 1.0, t)));
    }

    // concentric web rings, with gaps; more rings as severity grows
    vec2 ad = v / max(r, 0.0001);
    for (int k = 1; k <= 4; k++) {
        float fk = float(k);
        if (sv < fk * 0.2) continue;
        float rk = reach * fk / 4.5;
        float wob = (vnoise(ad * 2.5 + fk * 9.0 + sd) - 0.5) * 0.02;
        float ring = 1.0 - smoothstep(0.0, px * 1.1, abs(r + wob - rk));
        float gaps = smoothstep(0.45, 0.6, vnoise(ad * 1.8 + fk * 11.0 + sd * 2.0));
        res = max(res, ring * gaps * 0.7);
    }

    // crushed center
    res = max(res, 1.0 - smoothstep(0.0, 0.012 + 0.01 * sv, r));
    return res;
}

void fragment() {
    vec2 res = 1.0 / SCREEN_PIXEL_SIZE;
    float aspect = res.x / res.y;

    // centered coords, x scaled so corners are round, not stretched
        vec2 p = (UV - 0.5) * vec2(aspect, 1.0) - shake_offset;
    float cr = cos(shake_roll);
    float sr = sin(shake_roll);
    p = vec2(cr * p.x + sr * p.y, -sr * p.x + cr * p.y);

    // rounded-rectangle distance: negative inside the opening
    vec2 half_size = vec2(0.5 * aspect, 0.5) - vec2(frame_size);
    vec2 q0 = abs(p) - (half_size - vec2(corner_radius));
    float d = length(max(q0, 0.0)) + min(max(q0.x, q0.y), 0.0) - corner_radius;

    float frame = smoothstep(-edge_softness, edge_softness, d);

    vec4 glass = glass_tint;
    glass.a += smoothstep(-0.25, 0.0, d) * vignette;
    glass.rgb = mix(glass.rgb, vec3(0.0), smoothstep(-0.25, 0.0, d));

    vec4 col = glass;
    vec2 q = p + vec2(wear_seed * 13.7, wear_seed * 7.3);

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
    float crack = 0.0;
    for (int i = 0; i < 4; i++) {
        vec3 c = crack_points[i];
        crack = max(crack, crack_at(p, vec3((c.xy - 0.5) * vec2(aspect, 1.0), c.z), float(i) + wear_seed * 3.0, SCREEN_PIXEL_SIZE.y));
    }
    if (crack > 0.001) {
        vec2 gd2 = (UV - glint_pos) * vec2(aspect, 1.0);
        float glint2 = glint_strength * exp(-pow(length(gd2) / max(glint_radius, 0.001), 2.0));
        float vis2 = clamp(crack_base_visibility + glint2, 0.0, 1.0);
        col = over(vec4(crack_color.rgb, crack * crack_opacity * vis2), col);
    }

    COLOR = mix(col, frame_color, frame);
}