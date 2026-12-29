shader_type spatial;
render_mode unshaded, shadows_disabled;
#include "hall.gdshaderinc"
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D light_tex : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D wear_tex : filter_linear_mipmap, repeat_disable;
uniform sampler2D barrier_tex : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D detail_tex : filter_linear_mipmap_anisotropic, repeat_enable, hint_default_white;
uniform float tile = 4.0;
uniform float mirror = 0.42;      // how much of the room shows in the floor
uniform float gloss = 1.0;        // 1 sealed concrete, 0 asphalt
uniform vec3 tint = vec3(1.0);
varying vec3 wp;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	vec2 uv = (wp.xz - hall_rect.xy) / hall_rect.zw;
	float dist = length(wp - CAMERA_POSITION_WORLD);
	// Two turned copies, swapped by a slow cloud, hide the repeat of the tile.
	vec2 q = wp.xz / tile;
	vec3 a = texture(albedo_tex, q).rgb;
	vec3 a2 = texture(albedo_tex, vec2(q.y, -q.x) * 0.83 + 0.37).rgb;
	float cloud = texture(albedo_tex, q * 0.113 + 0.21).g;
	a = mix(a, a2, smoothstep(0.50, 0.64, cloud) * gloss) * tint;
	a *= 0.80 + 0.36 * texture(albedo_tex, q * 0.17).g;
	// Grain you only see close up.
	float near = smoothstep(6.0, 1.2, dist) * gloss;
	a *= mix(1.0, pow(texture(detail_tex, wp.xz / 0.7).r * 2.0, 1.25), near);
	// Saw-cut joints, filled with pale mortar that has crumbled in places.
	vec2 jq = abs(mod(wp.xz + vec2(1.1, 2.3), 4.6) - 2.3);
	float jd = min(jq.x, jq.y);
	float jw = max(fwidth(jd), 0.002);
	float crumb = texture(detail_tex, wp.xz * 0.9).r;
	float joint = smoothstep(0.009 + jw, 0.009 - jw, jd) * min(1.0, 0.018 / jw) * gloss;
	a = mix(a, vec3(0.46, 0.45, 0.43) * (0.55 + 0.9 * crumb), joint * 0.62);
	a *= 1.0 - 0.75 * joint * smoothstep(0.42, 0.36, crumb);
	vec2 w = texture(wear_tex, uv).rg;
	a = mix(a, a * vec3(0.33, 0.32, 0.31), w.r * 0.85);
	a = mix(a, vec3(0.42, 0.40, 0.36), w.g * 0.30 * (1.0 - 0.4 * gloss));
	vec3 light = texture(light_tex, uv).rgb * 2.0;
	vec3 v = normalize(wp - CAMERA_POSITION_WORLD);
	vec3 nt = texture(normal_tex, wp.xz / tile).rgb * 2.0 - 1.0;
	vec3 n = normalize(vec3(nt.x * 0.03, 1.0, nt.y * 0.03));
	vec3 r = reflect(v, n);
	float rough = mix(0.30, 0.17, gloss) * (1.0 + 1.6 * w.g + 0.7 * w.r);
	float fr = 0.035 + 0.50 * pow(1.0 - clamp(-v.y, 0.0, 1.0), 4.0);
	fr *= mix(0.25, mirror, gloss) * (1.0 - 0.75 * w.g) * (0.7 + 0.6 * smoothstep(0.35, 0.65, cloud)) * (1.0 - joint);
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
