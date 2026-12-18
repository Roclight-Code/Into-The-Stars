shader_type canvas_item;

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform sampler2D normal_tex : hint_normal, filter_linear;
uniform bool use_normal_map = false;   // off = derive the bevel from the shape of the art

uniform vec3 light_vec = vec3(-0.4, 0.5, 0.75);  // direction TOWARD the light (x right, y up, z toward the player)
uniform vec4 light_color : source_color = vec4(1.0, 0.95, 0.85, 1.0);
uniform float ambient : hint_range(0.0, 1.0) = 0.45;
uniform float shininess : hint_range(2.0, 128.0) = 28.0;
uniform float spec_strength : hint_range(0.0, 2.0) = 0.7;
uniform float reflect_strength : hint_range(0.0, 1.0) = 0.3;
uniform float bevel_size : hint_range(1.0, 16.0) = 6.0;
uniform float bevel_strength : hint_range(0.0, 4.0) = 1.5;
uniform float wrap_amount : hint_range(0.0, 1.5) = 0.6;   // how much the band turns away toward the sides

void fragment() {
	vec4 base = COLOR;
	vec3 n;
	if (use_normal_map) {
		n = texture(normal_tex, UV).xyz * 2.0 - 1.0;
	} else {
		vec2 px = TEXTURE_PIXEL_SIZE * bevel_size;
		float gx = texture(TEXTURE, UV + vec2(px.x, 0.0)).a - texture(TEXTURE, UV - vec2(px.x, 0.0)).a;
		float gy = texture(TEXTURE, UV + vec2(0.0, px.y)).a - texture(TEXTURE, UV - vec2(0.0, px.y)).a;
		n = vec3(-gx, gy, 1.0 / max(bevel_strength, 0.01));
	}
	// the band curves away from the viewer toward the left and right of the screen
	n.x += (SCREEN_UV.x - 0.5) * 2.0 * wrap_amount;
	n = normalize(n);

	vec3 L = normalize(light_vec);
	vec3 H = normalize(L + vec3(0.0, 0.0, 1.0));
	float diff = max(dot(n, L), 0.0);
	float spec = pow(max(dot(n, H), 0.0), shininess) * spec_strength;

	// a blurry copy of the world, offset by the surface tilt, acts as a cheap reflection
	vec3 refl = textureLod(screen_tex, SCREEN_UV + vec2(n.x, -n.y) * 0.15, 5.0).rgb;
	float fres = 2.0 * (1.0 - n.z);

	vec3 lit = base.rgb * (ambient + (1.0 - ambient) * diff * light_color.rgb);
	lit += light_color.rgb * spec;
	lit += refl * reflect_strength * fres;
	COLOR = vec4(lit, base.a);
}
