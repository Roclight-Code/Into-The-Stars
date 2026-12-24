shader_type canvas_item;

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap, repeat_disable;
uniform float edge_distortion : hint_range(0.0, 0.6) = 0.3;
uniform float edge_power : hint_range(1.0, 4.0) = 2.5;
uniform float edge_squareness : hint_range(0.0, 1.0) = 0.6;
uniform float edge_smear : hint_range(0.0, 1.0) = 0.0;
uniform float edge_chroma : hint_range(0.0, 0.05) = 0.0;
uniform float ghost_amount : hint_range(0.0, 1.0) = 0.0;   // strength of the echo image
uniform vec2 ghost_offset = vec2(0.0);                     // where the echo sits (screen UV)

vec2 curve_uv(vec2 uv, float aspect, float k) {
	vec2 c = (uv - 0.5) * vec2(aspect, 1.0);
	float r2_corner = 0.25 * (aspect * aspect + 1.0);
	float round_t = dot(c, c) / r2_corner;
	vec2 n = (uv - 0.5) * 2.0;
	float box_t = sqrt(n.x * n.x * n.x * n.x + n.y * n.y * n.y * n.y) * 0.70711;
	float t = mix(round_t, box_t, edge_squareness);
	float fit = mix(1.0 + k, 1.0, edge_smear);
	c *= (1.0 + k * pow(t, edge_power)) / fit;
	return vec2(c.x / aspect, c.y) + 0.5;
}

void fragment() {
	float aspect = SCREEN_PIXEL_SIZE.y / SCREEN_PIXEL_SIZE.x;
	vec3 world = vec3(
		texture(screen_tex, curve_uv(SCREEN_UV, aspect, edge_distortion + edge_chroma * 5.0)).r,
		texture(screen_tex, curve_uv(SCREEN_UV, aspect, edge_distortion)).g,
		texture(screen_tex, curve_uv(SCREEN_UV, aspect, edge_distortion - edge_chroma * 5.0)).b);
		if (ghost_amount > 0.001) {
		vec3 e1 = texture(screen_tex, curve_uv(SCREEN_UV - ghost_offset, aspect, edge_distortion)).rgb;
		vec3 e2 = texture(screen_tex, curve_uv(SCREEN_UV - ghost_offset * 2.0, aspect, edge_distortion)).rgb;
		world = mix(world, e1, 0.4 * ghost_amount);
		world = mix(world, e2, 0.2 * ghost_amount);
	}
	COLOR = vec4(world, 1.0);
}
