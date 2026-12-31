shader_type sky;
// Summer sky: pale at the horizon, a high sun, and fair-weather clouds that stand still.
uniform vec3 sun_dir = vec3(0.129, 0.961, 0.243);
float h(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float n(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h(i), h(i + vec2(1, 0)), f.x), mix(h(i + vec2(0, 1)), h(i + vec2(1, 1)), f.x), f.y);
}
float fb(vec2 p) {
	float a = 0.5;
	float s = 0.0;
	for (int i = 0; i < 5; i++) {
		s += a * n(p);
		p = p * 2.07 + vec2(3.1, 1.7);
		a *= 0.5;
	}
	return s;
}
void sky() {
	vec3 v = normalize(EYEDIR);
	float y = max(v.y, 0.0);
	vec3 c = mix(vec3(0.80, 0.89, 0.95), vec3(0.42, 0.66, 0.88), pow(min(y * 2.6, 1.0), 0.6));
	c = mix(c, vec3(0.20, 0.42, 0.72), smoothstep(0.25, 0.95, y));
	vec2 p = v.xz / (y + 0.16) * 1.25;
	float k = smoothstep(0.50, 0.78, fb(p + vec2(4.0, 9.0))) * smoothstep(0.03, 0.2, y) * 0.8;
	c = mix(c, vec3(0.97, 0.98, 1.0), k);
	float s = max(dot(v, sun_dir), 0.0);
	c += vec3(1.0, 0.93, 0.78) * (pow(s, 900.0) * 3.0 + pow(s, 14.0) * 0.16);
	if (v.y < 0.0) c = mix(vec3(0.62, 0.72, 0.70), vec3(0.24, 0.30, 0.14), min(1.0, -v.y * 6.0));
	COLOR = pow(c, vec3(2.2)) * 1.25;
}
