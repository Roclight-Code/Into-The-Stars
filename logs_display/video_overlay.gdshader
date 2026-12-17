shader_type canvas_item;
render_mode blend_add;

// Draws the hack video (or procedural static when there is no video) on top of the terminal UI.
// Added on top of the picture, so black parts of the video are invisible.

uniform float strength : hint_range(0.0, 1.0) = 0.0;   // overall visibility, set by hack_overlay.gd
uniform vec4 tint : source_color = vec4(0.4, 1.0, 0.6, 1.0);
uniform float slice_amount : hint_range(0.0, 0.2) = 0.04;  // sideways slicing of the picture
uniform float procedural : hint_range(0.0, 1.0) = 0.0;     // 1 = fake static instead of a video

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

void fragment() {
	vec2 uv = UV;

	// Slice the picture into bands that slide sideways a bit.
	float slot = floor(TIME * 8.0);
	float band = floor(uv.y * 24.0);
	uv.x += (hash21(vec2(band, slot)) - 0.5) * slice_amount;

	vec3 col;
	if (procedural > 0.5) {
		float n = hash21(floor(uv * vec2(96.0, 72.0)) + floor(TIME * 12.0));
		float lines = 0.6 + 0.4 * sin(uv.y * 400.0);
		col = vec3(n * n * lines);
	} else {
		col = texture(TEXTURE, uv).rgb;
	}

	// Slow breathing instead of a hard flicker.
	float breathe = 0.75 + 0.25 * sin(TIME * 1.7);
	float luma = dot(col, vec3(0.299, 0.587, 0.114));
	COLOR = vec4(mix(vec3(luma), col, 0.35) * tint.rgb * breathe * strength, 1.0);
}
