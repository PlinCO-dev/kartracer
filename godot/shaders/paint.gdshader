shader_type spatial;
render_mode cull_disabled;
// Bodywork: the livery drawn in blue and yellow, with those two inks swapped for a team's own colours.
uniform sampler2D livery : source_color, filter_linear_mipmap_anisotropic;
uniform vec3 main_c : source_color = vec3(0.094, 0.408, 0.871);
uniform vec3 line_c : source_color = vec3(0.91, 0.894, 0.118);
void fragment() {
	vec3 t = texture(livery, UV).rgb;
	float blue = clamp((t.b - max(t.r, 0.02) * 1.6 - 0.06) * 3.0, 0.0, 1.0);
	float yellow = clamp((min(t.r, t.g) - t.b * 1.8 - 0.1) * 3.0, 0.0, 1.0);
	t = mix(t, main_c, blue);
	t = mix(t, line_c, yellow);
	ALBEDO = t * COLOR.rgb;
	ROUGHNESS = 0.22;
}
