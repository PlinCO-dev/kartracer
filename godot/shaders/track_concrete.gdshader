shader_type spatial;
// Sealed concrete, lit by the scene. Everything is placed in world space, so it needs no UVs. Rubber comes
// from the karts; the racing line that generate_blender_track.py paints in COLOR.r is not used.
#include "slab.gdshaderinc"

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable, hint_default_white;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D orm_tex : filter_linear_mipmap_anisotropic, repeat_enable, hint_default_white;
uniform sampler2D detail_tex : filter_linear_mipmap_anisotropic, repeat_enable, hint_default_white;
uniform float slabs : hint_range(0.0, 1.0) = 1.0;           // 0 for asphalt, which has none
uniform vec3 tint : source_color = vec3(1.0);
uniform float tile_metres : hint_range(0.25, 16.0) = 4.0;
uniform float normal_strength : hint_range(0.0, 2.0) = 1.0;
uniform float rough_clean : hint_range(0.0, 1.0) = 0.26;   // glossy sealed concrete
uniform float rough_rubber : hint_range(0.0, 1.0) = 0.74;  // matte rubber groove
uniform float rough_detail : hint_range(0.0, 1.0) = 0.25;  // how much the roughness map varies it

varying vec3 world_pos;
varying vec3 world_normal;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize(MODEL_NORMAL_MATRIX * NORMAL);
}

vec3 hash3(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
	q += dot(q, q.yxz + 33.33);
	return fract((q.xxy + q.yzz) * q.zyx);
}

// One copy of the tile, turned and shifted at random for its grid corner. `slope` is the tilt along
// the uv axes: an OpenGL green channel points up the picture, which is against v.
void add_copy(vec2 uv, vec2 dx, vec2 dy, vec2 corner, float w, inout vec3 albedo, inout vec2 slope, inout vec3 orm) {
	vec3 h = hash3(corner);
	float a = h.x * TAU;
	mat2 turn = mat2(vec2(cos(a), sin(a)), vec2(-sin(a), cos(a)));
	vec2 p = turn * uv + h.yz * 17.0;
	vec2 px = turn * dx;
	vec2 py = turn * dy;
	albedo += w * textureGrad(albedo_tex, p, px, py).rgb;
	orm += w * textureGrad(orm_tex, p, px, py).rgb;
	vec2 n = textureGrad(normal_tex, p, px, py).rg * 2.0 - 1.0;
	slope += w * (vec2(n.x, -n.y) * turn);  // times the transpose: turned back
}

// Three copies blended over a triangle grid, so no tile ever repeats.
void stochastic(vec2 uv, vec2 dx, vec2 dy, float w, inout vec3 albedo, inout vec2 slope, inout vec3 orm) {
	vec2 skewed = mat2(vec2(1.0, 0.0), vec2(-0.57735027, 1.15470054)) * uv * 1.6;
	vec2 cell = floor(skewed);
	vec2 f = fract(skewed);
	vec3 b = vec3(1.0 - f.x - f.y, f.x, f.y);
	vec2 c0 = cell;
	vec2 c1 = cell + vec2(1.0, 0.0);
	vec2 c2 = cell + vec2(0.0, 1.0);
	if (b.x < 0.0) {
		b = vec3(-b.x, 1.0 - f.y, 1.0 - f.x);
		c0 = cell + vec2(1.0, 1.0);
	}
	b = b * b * b;  // short seams keep the contrast that averaging would wash out
	b *= w / (b.x + b.y + b.z);
	add_copy(uv, dx, dy, c0, b.x, albedo, slope, orm);
	add_copy(uv, dx, dy, c1, b.y, albedo, slope, orm);
	add_copy(uv, dx, dy, c2, b.z, albedo, slope, orm);
}

void fragment() {
	vec3 n = normalize(world_normal);
	vec3 p = world_pos / tile_metres;
	vec3 dx = dFdx(p);
	vec3 dy = dFdy(p);
	vec3 w = pow(abs(n), vec3(6.0));
	w /= w.x + w.y + w.z;

	vec3 albedo = vec3(0.0);
	vec3 orm = vec3(0.0);
	vec3 bump = vec3(0.0);
	float used = 0.0;
	// A flat floor pays for one of the three planes only.
	if (w.x > 0.02) {
		vec2 s = vec2(0.0);
		stochastic(vec2(p.z, -p.y), vec2(dx.z, -dx.y), vec2(dy.z, -dy.y), w.x, albedo, s, orm);
		bump += vec3(0.0, -s.y, s.x);
		used += w.x;
	}
	if (w.y > 0.02) {
		vec2 s = vec2(0.0);
		stochastic(p.xz, dx.xz, dy.xz, w.y, albedo, s, orm);
		bump += vec3(s.x, 0.0, s.y);
		used += w.y;
	}
	if (w.z > 0.02) {
		vec2 s = vec2(0.0);
		stochastic(vec2(p.x, -p.y), vec2(dx.x, -dx.y), vec2(dy.x, -dy.y), w.z, albedo, s, orm);
		bump += vec3(s.x, -s.y, 0.0);
		used += w.z;
	}
	albedo *= tint / used;
	orm /= used;
	bump /= used;

	// Large soft clouds, the slabs, and the joints between them, filled with mortar that has crumbled in places.
	float grain = texture(detail_tex, world_pos.xz * 0.9).r;
	albedo *= 0.86 + 0.28 * smoothstep(0.30, 0.50, texture(albedo_tex, world_pos.xz * 0.043).g);
	albedo *= mix(vec3(1.0), slab_shade(world_pos.xz), slabs) * mix(1.0, pow(grain * 2.0, 1.2), smoothstep(6.0, 1.2, length(world_pos - CAMERA_POSITION_WORLD)));
	float joint = slab_joint(world_pos.xz) * slabs;
	albedo = mix(albedo, albedo * mix(0.30, 0.80, smoothstep(0.36, 0.52, grain)), joint * 0.8);

	// Rubber fills the pores: darker, smoother underfoot, but matte.
	float black = rubber_cover(rubber(world_pos.xz), grain);
	albedo = mix(albedo, albedo * 0.10 + vec3(0.012), black * 0.88);
	bump *= normal_strength * mix(1.0, 0.35, black);
	n = normalize(n + bump);

	ALBEDO = albedo;
	AO = orm.r;
	ROUGHNESS = clamp(mix(rough_clean, rough_rubber, black) + (orm.g - 0.5) * rough_detail * (1.0 - black), 0.04, 1.0);
	METALLIC = 0.0;
	SPECULAR = 0.5;
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
}
