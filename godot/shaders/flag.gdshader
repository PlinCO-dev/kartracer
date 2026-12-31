shader_type spatial;
render_mode cull_disabled;
// A signal flag. The cloth is worked out on a coarse net (world/signal_flag.gd); this draws a smooth
// surface through it. Patterns are drawn, not painted, so they stay sharp at any distance.
// UV: x from the stick to the free edge, y from the top down.
const int NX = 10;
const int NY = 7;
uniform vec3 net[108];          // NX by NY, and one more all round where it goes on straight past the edge
uniform int kind = 0;           // MarshalFlags: 1 green 2 yellow 3 red 4 passing 5 black 6 mechanical 7 white 8 chequered
uniform float aspect = 1.333;
// Taken from the reference picture.
uniform vec3 green_c : source_color = vec3(0.02, 0.68, 0.22);
uniform vec3 yellow_c : source_color = vec3(1.0, 0.88, 0.03);
uniform vec3 red_c : source_color = vec3(0.89, 0.02, 0.02);
uniform vec3 blue_c : source_color = vec3(0.02, 0.21, 0.78);
uniform vec3 black_c : source_color = vec3(0.045, 0.045, 0.05);
uniform vec3 orange_c : source_color = vec3(0.99, 0.43, 0.01);
uniform vec3 white_c : source_color = vec3(0.95, 0.95, 0.95);
uniform sampler2D weave : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;

void vertex() {
	vec2 g = UV * vec2(float(NX - 1), float(NY - 1));
	ivec2 c = min(ivec2(g), ivec2(NX - 2, NY - 2));
	// How much each knot counts comes with the mesh: worked out here, a browser needs a second to prepare this shader.
	vec4 wx = CUSTOM0, wy = CUSTOM1, sx = CUSTOM2, sy = CUSTOM3;
	vec3 p = vec3(0.0), du = vec3(0.0), dv = vec3(0.0);
	for (int j = 0; j < 4; j++) {
		for (int i = 0; i < 4; i++) {
			vec3 k = net[(c.y + j) * (NX + 2) + c.x + i];
			p += k * wx[i] * wy[j];
			du += k * sx[i] * wy[j];
			dv += k * wx[i] * sy[j];
		}
	}
	VERTEX = p;
	NORMAL = normalize(cross(du, dv) + vec3(1e-6));
	TANGENT = normalize(du + vec3(1e-6));
	BINORMAL = normalize(cross(NORMAL, TANGENT));
}

float inside(float d) { return clamp(0.5 - d / max(fwidth(d), 1e-5), 0.0, 1.0); }

void fragment() {
	vec3 c = black_c;
	if (kind == 1) c = green_c;
	else if (kind == 2) c = yellow_c;
	else if (kind == 3) c = red_c;
	else if (kind == 7) c = white_c;
	else if (kind == 4) {
		// Yellow from the top of the stick to the bottom of the free edge, a fifth of the height wide.
		float d = aspect * abs(UV.x - UV.y) / sqrt(1.0 + aspect * aspect) - 0.10;
		c = mix(blue_c, yellow_c, inside(d));
	} else if (kind == 6) {
		float d = length((UV - 0.5) * vec2(aspect, 1.0)) - 0.37;
		c = mix(c, orange_c, inside(d));
	} else if (kind == 8) {
		// Six across, four down, black in the top corner by the stick.
		vec2 q = UV * vec2(6.0, 4.0);
		vec2 w = max(fwidth(q), vec2(1e-5));
		vec2 e = abs(fract(q * 0.5) - 0.5) * 2.0 - 0.5;          // over 0 on even squares
		vec2 s = clamp(e / w + 0.5, 0.0, 1.0) * 2.0 - 1.0;
		vec2 far = clamp(w * 0.8 - 0.4, 0.0, 1.0);
		c = mix(c, white_c, mix(0.5 - 0.5 * s.x * s.y, 0.5, max(far.x, far.y)));
	}
	// Hem and sleeve.
	vec2 m = min(UV, 1.0 - UV) * vec2(aspect, 1.0);
	float hem = min(m.y, (1.0 - UV.x) * aspect);
	c *= 1.0 - 0.22 * inside(abs(hem - 0.022) - 0.003);
	// Folds: cloth turned away from the lights overhead is darker, more than flat hall light would show.
	vec3 up = normalize((VIEW_MATRIX * vec4(0.35, 0.85, 0.40, 0.0)).xyz);
	c *= 0.70 + 0.42 * abs(dot(normalize(NORMAL), up));
	ALBEDO = c;
	NORMAL_MAP = texture(weave, UV * vec2(aspect, 1.0) * 9.0).rgb;
	NORMAL_MAP_DEPTH = 0.08;
	ROUGHNESS = 0.62;
	SPECULAR = 0.35;
	// Thin nylon: light from behind comes through.
	BACKLIGHT = c * 0.30;
	EMISSION = c * 0.06;
}
