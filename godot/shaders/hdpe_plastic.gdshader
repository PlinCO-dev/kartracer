shader_type spatial;
render_mode world_vertex_coords;
// Moulded HDPE barrier: pebble grain, black rubber scuffs at kart height, and a dent where a kart
// hits. The impact is given in world space, so barriers can share one material: only those within
// impact_radius of the point move.

uniform vec3 base_color : source_color = vec3(0.8, 0.02, 0.02);
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable, hint_default_white;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D orm_tex : filter_linear_mipmap, repeat_enable, hint_default_white;
uniform float tile_metres : hint_range(0.05, 4.0) = 0.4;
uniform float grain_strength : hint_range(0.0, 2.0) = 0.6;

group_uniforms scuffs;
uniform float scuff_low = 0.05;   // metres above the floor
uniform float scuff_high = 0.35;
uniform float scuff_amount : hint_range(0.0, 1.0) = 0.75;
uniform float rough_clean : hint_range(0.0, 1.0) = 0.35;
uniform float rough_scuffed : hint_range(0.0, 1.0) = 0.78;

group_uniforms impact;
uniform vec3 impact_point = vec3(0.0);                // world space
uniform vec3 impact_normal = vec3(0.0, 0.0, 1.0);     // world space, the way the plastic is pushed
uniform float impact_magnitude = 0.0;                 // metres at the deepest point
uniform float impact_radius : hint_range(0.05, 4.0) = 0.8;

varying vec3 world_pos;
varying vec3 world_normal;

void vertex() {
	world_pos = VERTEX;  // before the dent, so the grain moves with the plastic
	world_normal = normalize(NORMAL);
	if (impact_magnitude > 0.0 && dot(impact_normal, impact_normal) > 0.0) {
		float near = 1.0 - smoothstep(0.0, impact_radius, distance(VERTEX, impact_point));
		VERTEX += normalize(impact_normal) * impact_magnitude * near;
	}
}

float hash(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * 0.1031);
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
			mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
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
	// OpenGL normals: green points up the picture, against v.
	vec2 nx = texture(normal_tex, ux).rg * 2.0 - 1.0;
	vec2 ny = texture(normal_tex, uy).rg * 2.0 - 1.0;
	vec2 nz = texture(normal_tex, uz).rg * 2.0 - 1.0;
	vec3 bump = w.x * vec3(0.0, nx.y, nx.x) + w.y * vec3(ny.x, 0.0, -ny.y) + w.z * vec3(nz.x, nz.y, 0.0);

	// Long horizontal streaks between the two heights, on the sides only.
	float height = smoothstep(scuff_low - 0.03, scuff_low + 0.04, world_pos.y)
			* (1.0 - smoothstep(scuff_high - 0.10, scuff_high, world_pos.y));
	float along = world_pos.x + world_pos.z;
	float streaks = value_noise(vec2(along * 1.7, world_pos.y * 38.0)) * 0.6
			+ value_noise(vec2(along * 6.0 + 31.0, world_pos.y * 95.0)) * 0.4;
	float patches = value_noise(vec2(along * 0.55, world_pos.x * 0.31 - world_pos.z * 0.47));
	float scuff = height * smoothstep(0.30, 0.62, streaks * 0.65 + patches * 0.45) * (1.0 - w.y) * scuff_amount;

	n = normalize(n + bump * grain_strength * mix(1.0, 0.5, scuff));
	ALBEDO = mix(base_color * albedo, vec3(0.025), scuff);
	AO = orm.r;
	ROUGHNESS = mix(rough_clean, rough_scuffed, scuff);
	METALLIC = 0.0;
	SPECULAR = 0.5;
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
}
