shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, unshaded, shadows_disabled;
// A kart that cannot be hit: faint body, bright cyan edge.
uniform float alpha = 0.45;
void fragment() {
	float rim = pow(1.0 - clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0), 2.2);
	ALBEDO = mix(vec3(0.10, 0.22, 0.27), vec3(0.15, 0.95, 1.0), rim);
	ALPHA = clamp(alpha * 0.55 + rim * 0.8, 0.0, 0.95);
}
