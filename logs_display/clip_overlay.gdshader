shader_type canvas_item;

// Draws a clip that floats in the middle of the hacked terminal: fades into black at the edges, can be tinted
// toward the terminal's color, and can make the video's dark parts see-through so the clip
// looks like it floats on the screen instead of being a rectangle.

uniform float strength : hint_range(0.0, 1.0) = 0.0;       // overall visibility, set by hack_overlay.gd
uniform vec4 tint : source_color = vec4(0.7, 1.0, 0.8, 1.0);
uniform float tint_amount : hint_range(0.0, 1.0) = 0.5;    // 0 = natural colors, 1 = fully tinted
uniform float contrast : hint_range(0.5, 2.5) = 1.2;
uniform float dark_key : hint_range(0.0, 1.0) = 0.5;       // 1 = very dark parts become fully see-through
uniform float edge_softness : hint_range(0.01, 1.0) = 0.35; // how far in from the edge the fade starts

void fragment() {
	vec3 col = texture(TEXTURE, UV).rgb;
	float luma = dot(col, vec3(0.299, 0.587, 0.114));

	col = mix(col, vec3(luma) * tint.rgb * 1.4, tint_amount);
	col = max((col - 0.5) * contrast + 0.5, vec3(0.0));

	// Oval fade: fully visible in the middle, gone at the border and corners.
	float r = length((UV - 0.5) * 2.0);
	float mask = 1.0 - smoothstep(1.0 - edge_softness, 1.0, r);

	// Dark pixels become see-through.
	float key = mix(1.0, smoothstep(0.02, 0.3, luma), dark_key);

	COLOR = vec4(col, mask * key * strength);
}
