shader_type spatial;
render_mode unshaded, shadows_disabled;
#include "hall.gdshaderinc"
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D light_tex : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D wear_tex : filter_linear_mipmap, repeat_disable;
uniform sampler2D barrier_tex : source_color, filter_linear_mipmap, repeat_disable;
uniform float tile = 5.5;
uniform float gloss = 1.0;        // 1 sealed concrete, 0 asphalt
uniform vec3 tint = vec3(1.0);
varying vec3 wp;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	vec2 uv = (wp.xz - hall_rect.xy) / hall_rect.zw;
	vec3 a = texture(albedo_tex, wp.xz / tile).rgb * tint;
	a *= 0.86 + 0.28 * texture(albedo_tex, wp.xz / (tile * 5.7)).g;
	vec2 w = texture(wear_tex, uv).rg;
	a = mix(a, a * vec3(0.33, 0.32, 0.31), w.r * 0.85);
	a = mix(a, vec3(0.42, 0.40, 0.36), w.g * 0.30 * (1.0 - 0.4 * gloss));
	vec3 light = texture(light_tex, uv).rgb * 2.0;
	vec3 v = normalize(wp - CAMERA_POSITION_WORLD);
	vec3 nt = texture(normal_tex, wp.xz / tile).rgb * 2.0 - 1.0;
	vec3 n = normalize(vec3(nt.x * 0.018, 1.0, nt.y * 0.018));
	vec3 r = reflect(v, n);
	float rough = mix(0.30, 0.075, gloss) * (1.0 + 1.6 * w.g + 0.7 * w.r);
	float fr = 0.045 + 0.62 * pow(1.0 - clamp(-v.y, 0.0, 1.0), 4.0);
	fr *= mix(0.25, 1.0, gloss) * (1.0 - 0.75 * w.g);
	// Low rays hit the barriers before the ceiling: look up what stands there.
	vec3 env = vec3(0.028, 0.026, 0.03) + 26.0 * vec3(1.0, 0.98, 0.95) * led_seen(wp, r, rough);
	float low = clamp(r.y, 0.03, 1.0);
	vec2 step_uv = r.xz / hall_rect.zw;
	vec4 b1 = textureLod(barrier_tex, uv + step_uv * (0.12 / low), 0.5);
	vec4 b2 = textureLod(barrier_tex, uv + step_uv * (0.36 / low), 1.0);
	vec4 b = mix(b2, b1, b1.a);
	env = mix(env, b.rgb * light * 0.55, clamp(max(b1.a, b2.a) * 1.25, 0.0, 1.0));
	ALBEDO = a * light * 0.74 * (1.0 - fr * 0.5) + env * fr;
}
