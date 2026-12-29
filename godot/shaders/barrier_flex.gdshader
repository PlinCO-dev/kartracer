shader_type spatial;
render_mode unshaded, shadows_disabled, world_vertex_coords;
#include "hall.gdshaderinc"
// HDPE wall that dents where it is hit. Same look as solid.gdshader; the last four blows push the
// vertices round them into the wall, most at the lip and least at the floor.
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, hint_default_white;
uniform vec3 tint : source_color = vec3(1.0);
uniform float gloss = 0.5;
uniform float ground = 0.35;
uniform vec4 impact_points[4];     // xyz where, w how far in, metres
uniform vec4 impact_normals[4];    // xyz into the wall
varying vec3 wp;
varying vec3 wn;
void vertex() {
	float hinge = clamp(VERTEX.y / 0.45, 0.2, 1.0);
	vec2 at = VERTEX.xz;
	for (int i = 0; i < 4; i++) {
		float fall = 1.0 - smoothstep(0.0, 1.6, length(at - impact_points[i].xz));
		VERTEX.xz += impact_normals[i].xz * impact_points[i].w * fall * hinge;
	}
	wp = VERTEX;
	wn = normalize(NORMAL);
}
void fragment() {
	vec3 n = normalize(wn);
	vec3 a = texture(albedo_tex, UV).rgb * tint * COLOR.rgb;
	vec3 l = volume_light(wp + n * 0.4);
	float up = 0.5 + 0.5 * n.y;
	float low = 1.0 - ground * exp(-max(wp.y, 0.0) * 7.0);
	vec3 v = normalize(wp - CAMERA_POSITION_WORLD);
	vec3 r = reflect(v, n);
	float fr = 0.04 + 0.5 * pow(1.0 - clamp(-dot(v, n), 0.0, 1.0), 4.0);
	ALBEDO = a * l * mix(0.52, 1.0, up) * low + gloss * fr * (11.0 * led_seen(wp, r, 0.09) + 0.05);
}
