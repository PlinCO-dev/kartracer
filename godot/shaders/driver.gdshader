shader_type spatial;
render_mode cull_disabled;
// Gloves, helmet, collar, boots and balaclava; the suit has driver_suit.gdshader. The mesh carries distances to each panel edge, in
// centimetres, so seams and stripes stay sharp close up without a texture.
uniform int part = 1;
uniform sampler2D print_t : filter_linear_mipmap, repeat_disable;
uniform sampler2D digits : filter_linear_mipmap, repeat_disable;
uniform int number = 51;                  // on the back of the hand
uniform float hand = 1.0;                 // 1 right, -1 left
uniform sampler2D cloth_n : hint_normal, filter_linear_mipmap, repeat_enable;
uniform vec3 base : source_color = vec3(0.02, 0.021, 0.025);
uniform vec3 main_c : source_color = vec3(0.05, 0.22, 0.62);
uniform vec3 light_c : source_color = vec3(0.80, 0.80, 0.77);
uniform vec3 line_c : source_color = vec3(0.86, 0.80, 0.05);
varying vec4 f;
varying vec3 op;
void vertex() { f = vec4(UV, UV2); op = VERTEX; }
float on(float d) { float w = max(fwidth(d), 0.012); return smoothstep(-w, w, d); }
float band(float d, float h) { return on(h - abs(d)); }
// Relief in centimetres, from the slope of `h` across the screen. Fades out before it can shimmer.
vec3 raised(vec3 n, vec3 v, float h) {
	vec3 px = dFdx(v);
	vec3 py = dFdy(v);
	vec3 r1 = cross(py, n);
	float d = dot(px, r1);
	vec3 g = sign(d) * (dFdx(h) * r1 + dFdy(h) * cross(n, px)) * 0.01;
	return normalize(abs(d) * n - g);
}
// One of the ten cells of `digits`, by its middle.
float digit(vec2 a, float mid, int n) {
	float x = (a.x - mid) * 2.0 + 0.5;
	return texture(digits, vec2((float(n) + clamp(x, 0.02, 0.98)) * 0.1, a.y)).r * step(0.0, x) * step(x, 1.0);
}
float fine(float size, float across) { return 1.0 - smoothstep(0.25, 0.6, across / size); }
void fragment() {
	vec3 c = base;
	float r = 0.82;
	float m = 0.0;
	if (part == 1) {
		// Navy back, pale inner cuff, striped web, white piping on the thumb-edge seam, red hem.
		vec3 navy = vec3(0.016, 0.030, 0.115);
		vec3 pale = vec3(0.60, 0.60, 0.70);
		vec3 white = vec3(0.80);
		vec3 red = vec3(0.56, 0.012, 0.018);
		float cuff = on(f.x - 1.9);
		float inner = on(-f.y);
		c = navy;
		c = mix(c, mix(red, white, on(abs(fract(f.y * 1.75) - 0.5) - 0.27)), inner * on(f.z) * (1.0 - on(f.x + 0.4)));
		c = mix(c, vec3(0.42, 0.42, 0.44) * (0.8 + 0.2 * sin(f.x * 17.0)), on(f.x + 0.4) * (1.0 - cuff) * inner);
		c = mix(c, pale, cuff * inner);
		c = mix(c, white, band(f.y, 0.13) * on(f.x + 8.5) * on(f.w * step(f.x, 0.5) + 2.0 * step(0.5, f.x)));
		c = mix(c, red, on(f.x - 10.15) * inner);
		// Number on the back of the hand, monogram on the inner cuff.
		vec2 a = vec2(0.5 - hand * (f.w - 0.35) / 4.6, 0.5 + (f.x + 4.1) / 4.6);
		vec2 k = vec2(0.5 + hand * (f.y + 2.0) / 3.4, 0.5 + (f.x - 6.2) / 3.4);
		float in_a = step(0.0, a.x) * step(a.x, 1.0) * step(0.0, a.y) * step(a.y, 1.0);
		float in_k = step(0.0, k.x) * step(k.x, 1.0) * step(0.0, k.y) * step(k.y, 1.0);
		c = mix(c, white, (number > 9 ? max(digit(a, 0.285, number / 10), digit(a, 0.715, number % 10)) : digit(a, 0.5, number)) * in_a * on(f.y - 0.5));
		c = mix(c, navy, texture(print_t, vec2(0.5 + clamp(k.x, 0.0, 1.0) * 0.5, k.y)).r * in_k * cuff * inner);
		r = 0.78;
	} else if (part == 2) {
		c = light_c;
		c = mix(c, main_c, on(f.y));
		c = mix(c, line_c, band(f.y + 0.35, 0.2) * on(-f.x - 1.2));
		c = mix(c, base, on(f.w));
		c = mix(c, main_c, on(f.z) * on(-f.x - 1.2));
		c = mix(c, vec3(0.008), on(f.x + 0.75));
		r = 0.16;
		float v = on(f.x);
		c = mix(c, vec3(0.012, 0.014, 0.022), v);
		m = 0.85 * v;
		r = mix(mix(r, 0.6, on(f.x + 0.75)), 0.05, v);
	} else if (part == 3) {
		// Suit collar. x: round from the throat, y: up from the seam, z: down from the top edge, less than 0 inside.
		float outside = on(f.z);
		float near = fine(0.12, fwidth(f.x));
		c = mix(base * 1.15, main_c, outside);
		c = mix(c, line_c, band(f.z - 0.12, 0.16));
		float tab = min(1.9 - abs(f.x - 0.9), min(f.y - 0.7, f.z - 0.75));          // the flap over the zip
		c = mix(c, base * 1.5, on(tab) * outside);
		float rows = band(f.y - 0.45, 0.045) + band(f.z - 0.55, 0.045) * (1.0 - on(tab + 0.1)) + band(tab - 0.22, 0.045);
		float stitch = rows * step(0.35, fract((abs(tab - 0.22) < 0.1 ? f.x + f.y : f.x) * 2.2)) * outside * near;
		c = mix(c, light_c * 0.75, stitch * 0.7);
		float h = 0.10 * on(tab) - 0.05 * exp(-pow((f.y - 0.08) / 0.10, 2.0)) - 0.03 * exp(-pow((f.z - 0.36) / 0.07, 2.0)) + 0.02 * stitch;
		h += 0.006 * sin(f.x * 52.0) * sin(f.y * 52.0) * near;
		NORMAL = raised(NORMAL, VERTEX, h);
		r = 0.86;
	} else if (part == 5) {
		// Balaclava: a fine ribbed knit. x: round the neck, y: up it.
		float near = fine(0.26, fwidth(f.x));
		float rib = pow(abs(sin(f.x * 3.14159 / 0.26)), 0.6);
		c = base * mix(1.2, 0.85 + 0.55 * rib, near);
		NORMAL = raised(NORMAL, VERTEX, 0.045 * rib * near + 0.012 * sin(f.y * 34.0) * near);
		r = 0.94;
	} else {
		c = base * 1.2;
		c = mix(c, main_c, on(f.y) * step(-3.0, f.x * -1.0 + 0.0));
		c = mix(c, light_c, on(f.x));
		c = mix(c, light_c * 0.8, on(f.w));
		r = 0.6;
	}
	ALBEDO = c;
	ROUGHNESS = r;
	METALLIC = m;
	SPECULAR = 0.5;
}
