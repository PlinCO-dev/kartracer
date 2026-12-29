shader_type spatial;
render_mode world_vertex_coords;
// Moulded HDPE barrier: pebble grain, clean until karts leave dents, rubber and scratches in it.
#include "dent.gdshaderinc"
#include "wear.gdshaderinc"

uniform vec3 base_color : source_color = vec3(0.8, 0.02, 0.02);
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable, hint_default_white;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D orm_tex : filter_linear_mipmap, repeat_enable, hint_default_white;
uniform float tile_metres : hint_range(0.05, 4.0) = 0.4;
uniform float grain_strength : hint_range(0.0, 2.0) = 0.6;

uniform float rough_clean : hint_range(0.0, 1.0) = 0.35;
uniform float rough_scuffed : hint_range(0.0, 1.0) = 0.78;

varying vec3 world_pos;
varying vec3 world_normal;

varying float bruise;
varying flat float seed;
varying vec3 wear_at;

void vertex() {
	world_pos = VERTEX;  // before the dent, so the grain moves with the plastic
	vec3 n = normalize(NORMAL);
	seed = fract(MODEL_MATRIX[3].x * 7.31 + MODEL_MATRIX[3].z * 3.17) * 40.0;
	wear_at = wear_point(MODEL_MATRIX, VERTEX, n);
	bruise = dent(MODEL_MATRIX, VERTEX, n);
	world_normal = n;
}

void fragment() {
	vec3 n = normalize(world_normal);
	vec3 w = pow(abs(n), vec3(6.0));
	w /= w.x + w.y + w.z;
	vec3 p = world_pos / tile_metres;
	vec2 ux = vec2(p.z, -p.y);
	vec2 uy = p.xz;
	vec2 uz = vec2(p.x, -p.y);

	vec3 albedo = texture(albedo_tex, ux).rgb * w.x + texture(albedo_tex, uy).rgb * w.y + texture(albedo_tex, uz).rgb * w.z;
	vec3 orm = texture(orm_tex, ux).rgb * w.x + texture(orm_tex, uy).rgb * w.y + texture(orm_tex, uz).rgb * w.z;
	// New plastic is even in tone.
	albedo = mix(vec3(0.97), albedo, 0.30);
	orm.r = mix(1.0, orm.r, 0.30);
	// OpenGL normals: green points up the picture, against v.
	vec2 nx = texture(normal_tex, ux).rg * 2.0 - 1.0;
	vec2 ny = texture(normal_tex, uy).rg * 2.0 - 1.0;
	vec2 nz = texture(normal_tex, uz).rg * 2.0 - 1.0;
	vec3 bump = w.x * vec3(0.0, nx.y, nx.x) + w.y * vec3(ny.x, 0.0, -ny.y) + w.z * vec3(nz.x, nz.y, 0.0);

	vec2 worn = wear(wear_at, seed);
	float rough = max(worn.x, worn.y);
	n = normalize(n + bump * grain_strength * mix(1.0, 0.5, worn.x));
	ALBEDO = worn_colour(base_color * albedo, worn);
	AO = orm.r * (1.0 - 0.5 * bruise);
	ROUGHNESS = mix(rough_clean, rough_scuffed, rough);
	METALLIC = 0.0;
	SPECULAR = 0.5;
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
}
