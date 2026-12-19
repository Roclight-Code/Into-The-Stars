shader_type spatial;
render_mode unshaded; 
#include "res://shaders/broken_glass.gdshaderinc"

uniform sampler2D feed : source_color, filter_linear, repeat_disable;

uniform float scan_progress : hint_range(0.0, 1.0) = 0.0;
uniform int scan_rows = 24;
uniform float laser_width = 0.015;
uniform float laser_intensity = 2.0;
uniform vec4 laser_color : source_color = vec4(0.4, 0.9, 1.0, 1.0);
uniform float flash_decay = 2.0;
uniform float flash_strength = 1.5;

void fragment() {
	GlassHit gh = bg_sample(UV);
	float rows = float(scan_rows);
	float head = scan_progress * rows;
	float row = floor(UV.y * rows);
	float behind = head - (row + UV.x);

	float revealed = step(0.0, behind);
	float flash = revealed * exp(-max(behind, 0.0) * flash_decay);

	vec3 col = texture(feed, UV + gh.shift).rgb * revealed * (1.0 + flash_strength * flash);
	col = bg_shade(col, gh);

	if (scan_progress > 0.0 && scan_progress < 1.0) {
		float cur_row = floor(head);
		float x = fract(head);
		float bar_x = exp(-abs(UV.x - x) / laser_width);
		float bar_y = smoothstep(1.5, 0.5, abs(UV.y * rows - (cur_row + 0.5)));
		col += laser_color.rgb * bar_x * bar_y * laser_intensity;
	}
	ALBEDO = col;
}
