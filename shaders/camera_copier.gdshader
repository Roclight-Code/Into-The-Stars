shader_type canvas_item;

uniform sampler2D live : filter_linear, repeat_disable;
uniform float aspect = 1.7778;
uniform float bulge : hint_range(0.0, 1.0) = 0.25;
uniform float chroma : hint_range(0.0, 0.1) = 0.012;
uniform float vignette : hint_range(0.0, 1.0) = 0.5;

uniform float rows = 24.0;
uniform float head_prev = -1.0;   // copy window in row units: (head_prev, head]
uniform float head = -1.0;

vec3 sample_live(vec2 uv) {
	vec2 p = (uv - 0.5) * 2.0;
	float a2 = aspect * aspect;
	float corner = a2 + 1.0;
	float r2 = (p.x * p.x * a2 + p.y * p.y) / corner;
	float fit = 1.0 + bulge * (a2 / corner);
	vec2 s = 0.5 + 0.5 * p * (1.0 + bulge * r2) / fit;

	vec2 d = s - 0.5;
	float r = texture(live, 0.5 + d * (1.0 + chroma)).r;
	float g = texture(live, s).g;
	float b = texture(live, 0.5 + d * (1.0 - chroma)).b;
	vec3 c = vec3(r, g, b);

	vec2 inside = step(vec2(0.0), s) * step(s, vec2(1.0));
	c *= inside.x * inside.y;
	c *= 1.0 - vignette * pow(r2, 1.5);
	return c;
}

void fragment() {
	float key = floor(UV.y * rows) + UV.x;      // reading-order position, same as the monitor
	if (key > head || key <= head_prev) {
		discard;                                // keep what's already in memory
	}
	COLOR = vec4(sample_live(UV), 1.0);
}
