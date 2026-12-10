shader_type spatial;
render_mode unshaded;

uniform sampler2D feed : source_color, filter_linear, repeat_disable;
uniform float aspect = 1.7778;

// lens
uniform float bulge : hint_range(0.0, 1.0) = 0.25;
uniform float chroma : hint_range(0.0, 0.1) = 0.012;
uniform float vignette : hint_range(0.0, 1.0) = 0.5;

// scan reveal
uniform float scan_progress : hint_range(0.0, 1.0) = 0.0;
uniform int scan_rows = 24;
uniform float laser_width = 0.015;
uniform float laser_intensity = 2.0;
uniform vec4 laser_color : source_color = vec4(0.4, 0.9, 1.0, 1.0);
uniform float flash_decay = 2.0;
uniform float flash_strength = 1.5;

vec3 sample_feed(vec2 uv) {
	vec2 p = (uv - 0.5) * 2.0;
	float a2 = aspect * aspect;
	float corner = a2 + 1.0;
	float r2 = (p.x * p.x * a2 + p.y * p.y) / corner;   // 0 center .. 1 corner
	float fit = 1.0 + bulge * (a2 / corner);            // keeps side edges filled
	vec2 s = 0.5 + 0.5 * p * (1.0 + bulge * r2) / fit;  // barrel distortion

	vec2 d = s - 0.5;
	float r = texture(feed, 0.5 + d * (1.0 + chroma)).r;
	float g = texture(feed, s).g;
	float b = texture(feed, 0.5 + d * (1.0 - chroma)).b;
	vec3 c = vec3(r, g, b);

	vec2 inside = step(vec2(0.0), s) * step(s, vec2(1.0));
	c *= inside.x * inside.y;                            // black outside the lens image
	c *= 1.0 - vignette * pow(r2, 1.5);
	return c;
}

void fragment() {
	float rows = float(scan_rows);
	float head = scan_progress * rows;                   // laser position in "row units"
	float row = floor(UV.y * rows);
	float behind = head - (row + UV.x);                  // >= 0 once the laser has passed

	float revealed = step(0.0, behind);
	float flash = revealed * exp(-max(behind, 0.0) * flash_decay);

	vec3 col = sample_feed(UV) * revealed * (1.0 + flash_strength * flash);

	// laser head: a glowing bar riding along the current row
	if (scan_progress > 0.0 && scan_progress < 1.0) {
		float cur_row = floor(head);
		float x = fract(head);
		float bar_x = exp(-abs(UV.x - x) / laser_width);
		float bar_y = smoothstep(1.5, 0.5, abs(UV.y * rows - (cur_row + 0.5)));
		col += laser_color.rgb * bar_x * bar_y * laser_intensity;
	}
	ALBEDO = col;
}