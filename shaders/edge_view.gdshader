shader_type spatial;
render_mode unshaded, fog_disabled, cull_disabled;

uniform sampler2D screen_tex : hint_screen_texture, filter_nearest, repeat_disable;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;
uniform sampler2D normal_tex : hint_normal_roughness_texture, filter_nearest, repeat_disable;

uniform vec3 base_tint : source_color = vec3(0.6, 0.8, 0.75);
uniform vec3 glow_color : source_color = vec3(0.4, 1.0, 0.85);
uniform float desaturate : hint_range(0.0, 1.0) = 0.85;
uniform float base_brightness = 0.4;
uniform float edge_width = 1.0;          // pixels
uniform float depth_sensitivity = 6.0;
uniform float normal_sensitivity = 1.5;
uniform float glow_strength = 2.5;
uniform float near_range = 20.0;         // distance at which glow has faded to ~37%

const vec2 OFFS[4] = vec2[4](vec2(1.0, 0.0), vec2(-1.0, 0.0), vec2(0.0, 1.0), vec2(0.0, -1.0));

float lin_depth(vec2 uv, mat4 inv_proj) {
	float d = textureLod(depth_tex, uv, 0.0).x;
	vec4 v = inv_proj * vec4(uv * 2.0 - 1.0, d, 1.0);
	v.xyz /= v.w;
	return -v.z;
}

float edge_at(vec2 uv, vec2 step_px, float d0, vec3 n0, mat4 inv_proj) {
	float e = 0.0;
	for (int i = 0; i < 4; i++) {
		vec2 u = uv + OFFS[i] * step_px;
		float d = lin_depth(u, inv_proj);
		vec3 n = texture(normal_tex, u).xyz * 2.0 - 1.0;
		float dd = abs(d - d0) / max(d0, 0.1);               // relative depth jump
		float nd = 1.0 - clamp(dot(n, n0), 0.0, 1.0);        // change in surface angle
		e = max(e, max(dd * depth_sensitivity, nd * normal_sensitivity));
	}
	return clamp(e, 0.0, 1.0);
}

void vertex() {
	POSITION = vec4(VERTEX.xy, 1.0, 1.0);
}

void fragment() {
	vec2 px = 1.0 / VIEWPORT_SIZE;
	float d0 = lin_depth(SCREEN_UV, INV_PROJECTION_MATRIX);
	vec3 n0 = texture(normal_tex, SCREEN_UV).xyz * 2.0 - 1.0;

	float core = edge_at(SCREEN_UV, px * edge_width, d0, n0, INV_PROJECTION_MATRIX);
	float halo = edge_at(SCREEN_UV, px * edge_width * 3.0, d0, n0, INV_PROJECTION_MATRIX);
	float edge = max(core, halo * 0.45);                      // sharp line + soft glow around it

	float near = exp(-d0 / near_range);                       // 1 close, fading with distance

	vec3 scene = texture(screen_tex, SCREEN_UV).rgb;
	float lum = dot(scene, vec3(0.299, 0.587, 0.114));
	vec3 grey = mix(scene, vec3(lum), desaturate);            // "black and white, but not exactly"
	vec3 base = grey * base_tint * base_brightness * mix(0.4, 1.0, near);

	ALBEDO = base + glow_color * edge * near * glow_strength;
}
