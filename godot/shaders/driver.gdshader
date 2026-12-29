shader_type spatial;
render_mode cull_disabled;
// Suit, gloves, helmet, collar and boots. The mesh carries distances to each panel edge, in
// centimetres, so seams and stripes stay sharp close up without a texture.
uniform int part = 0;
uniform sampler2D print_t : filter_linear_mipmap, repeat_disable;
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
void fragment() {
	vec3 c = base;
	float r = 0.82;
	float m = 0.0;
	if (part == 0) {
		c = mix(c, main_c, on(f.x));
		c = mix(c, line_c, band(f.x + 0.35, 0.22));
		c = mix(c, light_c, on(f.y));
		c = mix(c, base, band(f.y, 0.16));
		c = mix(c, base * 1.6, on(f.z));
		c = mix(c, line_c, band(f.z, 0.10) * 0.0);
		c = mix(c, base * 1.7, on(f.w));
		// Quilting on the dark panels and a double stitch beside each seam.
		c *= 1.0 - 0.22 * on(-f.w - 0.2) * band(f.x - 0.75, 0.05) * step(0.5, fract(op.y * 90.0));
		r = 0.74;
	} else if (part == 1) {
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
		c = mix(c, white, texture(print_t, vec2(clamp(a.x, 0.0, 1.0) * 0.5, a.y)).r * in_a * on(f.y - 0.5));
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
		c = base * 1.3;
		r = 0.93;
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
