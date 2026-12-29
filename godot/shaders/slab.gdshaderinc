// The concrete floor of both halls: slabs poured one at a time, and the rubber the karts have left on it.
uniform sampler2DArray rubber_tex : filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D rubber_map : filter_nearest, repeat_disable;   // which layer lies where, 0 for none
uniform vec4 rubber_grid = vec4(0.0);                            // corner x, z, metres to a tile, margin of a layer
const float SLAB = 4.6;
const vec2 SLAB_AT = vec2(1.1, 2.3);

// See world/tyre_rubber.gd.
float rubber(vec2 p) {
	if (rubber_grid.z <= 0.0) return 0.0;
	vec2 dx = dFdx(p);
	vec2 dy = dFdy(p);
	vec2 q = (p - rubber_grid.xy) / rubber_grid.z;
	ivec2 t = ivec2(floor(q));
	ivec2 n = textureSize(rubber_map, 0);
	if (t.x < 0 || t.y < 0 || t.x >= n.x || t.y >= n.y) return 0.0;
	float layer = floor(texelFetch(rubber_map, t, 0).r * 255.0 + 0.5);
	if (layer < 0.5) return 0.0;
	float k = 1.0 - 2.0 * rubber_grid.w;
	return textureGrad(rubber_tex, vec3(rubber_grid.w + fract(q) * k, layer - 1.0), dx * k / rubber_grid.z, dy * k / rubber_grid.z).r;
}

// Every pour dries to its own shade, and a few have been cut out and filled again.
vec3 slab_shade(vec2 p) {
	vec2 c = floor((p + SLAB_AT) / SLAB - 0.5);
	vec3 h = fract(vec3(c.xyx) * vec3(0.1031, 0.1030, 0.0973));
	h += dot(h, h.yzx + 33.33);
	h = fract((h.xxy + h.yzz) * h.zyx);
	vec3 shade = vec3(0.965 + 0.06 * h.x) + vec3(0.010, 0.0, -0.014) * (h.y * 2.0 - 1.0);
	return h.z > 0.93 ? shade * vec3(0.91, 0.90, 0.885) : shade;
}

// Saw-cut joints between them, 0 to 1.
float slab_joint(vec2 p) {
	vec2 jq = abs(mod(p + SLAB_AT, SLAB) - SLAB * 0.5);
	float jd = min(jq.x, jq.y);
	float jw = max(fwidth(jd), 0.002);
	return smoothstep(0.009 + jw, 0.009 - jw, jd) * min(1.0, 0.018 / jw);
}

// Rubber sits on the high grains first and leaves the pores pale. `grain` is around 0.5.
float rubber_cover(float r, float grain) {
	return clamp(r * (0.72 + 0.62 * grain) - 0.10 * (1.0 - grain) * (1.0 - r), 0.0, 1.0);
}
