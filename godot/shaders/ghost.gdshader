shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, unshaded, shadows_disabled;
// A kart that cannot be hit: faint body, bright edge. Cyan while race control has taken it out of contact, other
// colours for the ghosts of time attack and the lap coach, which fade out near the camera.
uniform float alpha = 0.45;
uniform vec3 edge = vec3(0.15, 0.95, 1.0);
uniform float fade = 1.0;
void fragment() {
	float rim = pow(1.0 - clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0), 2.2);
	ALBEDO = mix(vec3(0.05) + edge * 0.2, edge, rim);
	ALPHA = clamp(alpha * 0.55 + rim * 0.8, 0.0, 0.95) * fade;
}
