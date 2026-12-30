shader_type spatial;
render_mode unshaded, shadows_disabled;
// Mown grass. COLOR tints it in large patches, so the repeat of the picture does not show.
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 light = vec3(1.0);
uniform vec3 sun_light = vec3(0.0);
uniform vec3 sun_dir = vec3(0.129, 0.961, 0.243);
varying vec3 wp;
varying vec3 wn;
void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wn = NORMAL;
}
void fragment() {
	vec3 a = texture(albedo_tex, wp.xz / 5.3).rgb;
	vec3 b = texture(albedo_tex, vec2(wp.z, -wp.x) / 13.7 + 0.31).rgb;
	float big = texture(albedo_tex, wp.xz / 61.0).g;
	a = mix(a, b, smoothstep(0.08, 0.20, big) * 0.6);
	vec3 n = normalize(wn);
	ALBEDO = a * COLOR.rgb * (light * (0.5 + 0.5 * n.y) + sun_light * max(dot(n, sun_dir), 0.0));
}
