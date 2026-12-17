shader_type spatial;
render_mode unshaded;

uniform float sweep_deg = 120.0;
uniform float redline_start : hint_range(0.0, 1.0) = 0.8;
uniform int tick_count = 10;
uniform vec4 face_color : source_color = vec4(0.06, 0.07, 0.06, 1.0);
uniform vec4 tick_color : source_color = vec4(0.85, 0.85, 0.8, 1.0);
uniform vec4 redline_color : source_color = vec4(0.9, 0.1, 0.08, 1.0);

void fragment() {
	vec2 p = vec2(UV.x - 0.5, 0.5 - UV.y);
	float r = length(p);
	float ang = degrees(atan(p.x, p.y));      // 0 = straight up, clockwise positive
	float half_sweep = sweep_deg * 0.5;
	float t = (ang + half_sweep) / sweep_deg; // 0..1 across the sweep
	bool in_sweep = abs(ang) <= half_sweep + 1.2;

	vec3 col = face_color.rgb;

	// outer arc line
	if (in_sweep && r > 0.36 && r < 0.40) {
		col = t >= redline_start ? redline_color.rgb : tick_color.rgb;
	}
	// tick marks
	if (in_sweep && r > 0.30 && r < 0.40) {
		float k = t * float(tick_count);
		float d = abs(fract(k + 0.5) - 0.5) * (sweep_deg / float(tick_count));
		if (d < 1.2) {
			col = t >= redline_start - 0.001 ? redline_color.rgb : tick_color.rgb;
		}
	}
	ALBEDO = col;
}
