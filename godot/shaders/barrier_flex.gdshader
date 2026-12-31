shader_type spatial;
render_mode unshaded, shadows_disabled, world_vertex_coords;
#include "hall.gdshaderinc"
// HDPE wall that keeps the dents it is given. Same look as solid.gdshader.
#include "dent.gdshaderinc"
#include "wear.gdshaderinc"
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, hint_default_white;
uniform vec3 tint : source_color = vec3(1.0);
uniform float gloss = 0.5;
uniform float ground = 0.35;
varying vec3 wp;
varying vec3 wn;
varying float bruise;
varying flat float seed;
varying vec3 wear_at;
void vertex() {
	vec3 n = normalize(NORMAL);
	seed = fract(MODEL_MATRIX[3].x * 7.31 + MODEL_MATRIX[3].z * 3.17) * 40.0;
	wear_at = wear_point(MODEL_MATRIX, VERTEX, n);
	bruise = dent(MODEL_MATRIX, VERTEX, n);
	wp = VERTEX;
	wn = n;
}
void fragment() {
	vec3 n = normalize(wn);
	vec3 a = texture(albedo_tex, UV).rgb * tint * COLOR.rgb;
	vec2 worn = wear(wear_at, seed);
	a = worn_colour(a, worn) * (1.0 - 0.30 * bruise * bruise);
	vec3 l = volume_light(wp + n * 0.4);
	float up = 0.5 + 0.5 * n.y;
	float low = 1.0 - ground * exp(-max(wp.y, 0.0) * 7.0);
	vec3 v = normalize(wp - CAMERA_POSITION_WORLD);
	vec3 r = reflect(v, n);
	float fr = 0.04 + 0.5 * pow(1.0 - clamp(-dot(v, n), 0.0, 1.0), 4.0);
	ALBEDO = a * (l * mix(0.52, 1.0, up) + sun_light * max(dot(n, sun_dir), 0.0)) * low + gloss * (1.0 - 0.45 * max(worn.x, worn.y)) * fr * (11.0 * led_seen(wp, r, 0.09) + 0.05);
}
