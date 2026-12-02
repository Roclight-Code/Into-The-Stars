shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;

// Flat ring with banded transparency and one gap. Mesh radii are in planet-radius units.

uniform vec3 ring_color : source_color = vec3(0.85, 0.75, 0.6);
uniform float inner = 1.35;
uniform float outer = 2.3;
uniform float seed_offset = 0.0;
uniform float gap_position = 0.62;

varying float radial;   // 0 at the inner edge, 1 at the outer edge

float hash11(float p) {
	p = fract(p * 0.1031);
	p *= p + 33.33;
	p *= p + p;
	return fract(p);
}

void vertex() {
	radial = (length(VERTEX.xz) - inner) / (outer - inner);
}

void fragment() {
	float stripe = hash11(floor(radial * 60.0) + seed_offset);
	float a = mix(0.15, 0.95, stripe);
	a *= smoothstep(0.0, 0.05, radial) * (1.0 - smoothstep(0.92, 1.0, radial));
	a *= 1.0 - (1.0 - smoothstep(0.0, 0.03, abs(radial - gap_position))) * 0.95;
	ALBEDO = ring_color * (0.7 + 0.5 * stripe);
	ALPHA = a;
}
