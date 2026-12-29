// Marks karts have left on one barrier (world/barrier_wear.gd). The small picture says how much rubber and
// how much scraping there is; the fine streaks come from noise drawn out along the wall, so that a light
// rub shows a few thin lines and repeated ones close up into a smear.
uniform sampler2D wear_tex : filter_linear_mipmap, repeat_disable, hint_default_black;
uniform float wear_face = 0.0;    // which long side faces the track, 0 for a barrier without marks
uniform float wear_turn = 1.0;    // whether the picture runs the way the mesh does
const vec2 WEAR_SIZE = vec2(2.6, 0.48);

// Metres along, height, how squarely it faces the track. Before the dent, so the marks go in with the plastic.
vec3 wear_point(mat4 model, vec3 v, vec3 n) {
	return vec3(dot(v - model[3].xyz, normalize(model[0].xyz)) * wear_turn, v.y, dot(n, normalize(model[2].xyz)) * wear_face);
}

float wear_hash(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * 0.1031);
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

float wear_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(wear_hash(i), wear_hash(i + vec2(1.0, 0.0)), f.x),
			mix(wear_hash(i + vec2(0.0, 1.0)), wear_hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

// x: rubber on the plastic, y: scraped plastic, both 0 to 1. seed keeps two barriers from looking alike.
vec2 wear(vec3 wear_at, float seed) {
	if (wear_face == 0.0 || wear_at.z < 0.05) return vec2(0.0);
	vec2 m = texture(wear_tex, vec2(wear_at.x / WEAR_SIZE.x + 0.5, wear_at.y / WEAR_SIZE.y)).rg;
	if (m.x + m.y < 0.004) return vec2(0.0);
	m *= smoothstep(0.05, 0.5, wear_at.z);
	vec2 p = vec2(wear_at.x + seed, wear_at.y);
	// Lines thinner than a pixel would only flicker.
	float near = clamp(1.6 - fwidth(wear_at.y) * 130.0, 0.0, 1.0);
	float smear = mix(0.5, wear_noise(p * vec2(3.0, 60.0)) * 0.55 + wear_noise(p * vec2(9.0, 190.0)) * 0.45, near);
	float cut = mix(0.5, wear_noise(p * vec2(2.2, 260.0) + 7.0) * 0.7 + wear_noise(p * vec2(14.0, 420.0)) * 0.3, near);
	float rubber = sqrt(m.x) * smoothstep(0.78 - m.x, 1.12 - m.x, smear);
	float scrape = smoothstep(0.95 - 0.6 * m.y, 1.10 - 0.6 * m.y, cut) * smoothstep(0.02, 0.12, m.y);
	return vec2(rubber * 0.92, scrape);
}

// Rubber is nearly black, greyer on black plastic or it would not show. Scraped plastic turns pale.
vec3 worn_colour(vec3 c, vec2 w) {
	float dark = 1.0 - smoothstep(0.10, 0.30, max(c.r, max(c.g, c.b)));
	c = mix(c, mix(c, vec3(0.75), 0.45), w.y * mix(0.8, 0.35, dark));
	return mix(c, mix(vec3(0.014), vec3(0.27), dark), w.x);
}
