shader_type canvas_item;

// Draws only the black helmet bars, on top of the bottom frame.
// Same shape math as HelmetOverlay.gdshader; helmet_overlay.gd copies the values across every frame.

uniform vec4 frame_color : source_color = vec4(0.04, 0.04, 0.06, 1.0);
uniform float frame_top = -0.4;
uniform float frame_side = -0.4;
uniform float frame_bottom = -0.4;
uniform float corner_radius = 0.18;
uniform float edge_softness = 0.004;
uniform vec2 frame_slam = vec2(0.0);
uniform float cheek_center = 0.22;
uniform float cheek_radius = 0.30;
uniform float cheek_boost = 0.35;
uniform float cheek_rest = -1.0;
uniform vec2 shake_offset = vec2(0.0);
uniform float shake_roll = 0.0;

void fragment() {
	vec2 res = 1.0 / SCREEN_PIXEL_SIZE;
	float aspect = res.x / res.y;
	vec2 p = (UV - 0.5) * vec2(aspect, 1.0) - shake_offset;
	float cr = cos(shake_roll);
	float sr = sin(shake_roll);
	p = vec2(cr * p.x + sr * p.y, -sr * p.x + cr * p.y);

	float top_edge = -0.5 + frame_top;
	float bottom_edge = 0.5 - frame_bottom;
	float cy = clamp((p.y - cheek_center) / cheek_radius, -1.0, 1.0);
	float bump = 0.5 + 0.5 * cos(cy * 3.14159265);   // rounded hill that flattens into the straight bar
	float slam_l = frame_slam.x * (1.0 + cheek_boost * bump);
	float slam_r = frame_slam.y * (1.0 + cheek_boost * bump);
	float rest = bump * (cheek_rest - frame_side);
	float left_edge = -0.5 * aspect + frame_side + max(slam_l, rest);
	float right_edge = 0.5 * aspect - frame_side - max(slam_r, rest);
	vec2 half_size = vec2((right_edge - left_edge) * 0.5, (bottom_edge - top_edge) * 0.5);
	vec2 center = vec2((right_edge + left_edge) * 0.5, (bottom_edge + top_edge) * 0.5);
	vec2 q0 = abs(p - center) - (half_size - vec2(corner_radius));
	float d = length(max(q0, 0.0)) + min(max(q0.x, q0.y), 0.0) - corner_radius;

	float bar = smoothstep(-edge_softness, edge_softness, d);
	COLOR = vec4(frame_color.rgb, frame_color.a * bar);
}
