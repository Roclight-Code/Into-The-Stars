shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never;

// Tail cone: bright at the head (top of the cone), fading to nothing at the tip,
// and soft at the edges so it reads as a glow instead of a solid cone.

uniform vec3 tail_color : source_color = vec3(0.6, 0.85, 1.0);
uniform float tail_length = 450.0;
uniform float intensity = 1.2;

varying float along;

void vertex() {
	along = clamp(VERTEX.y / tail_length + 0.5, 0.0, 1.0);   // 1 at the head, 0 at the tip
}

void fragment() {
	float edge = pow(abs(dot(normalize(NORMAL), normalize(VIEW))), 1.5);
	ALBEDO = tail_color * intensity;
	ALPHA = pow(along, 2.0) * edge;
}
