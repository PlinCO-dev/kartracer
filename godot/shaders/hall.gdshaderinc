// Shared by everything static in the hall. Light is baked; reflections of the LED high-bays are
// worked out exactly from their grid, so they slide over the floor as they should without any
// screen-space or ray-traced effect.
uniform sampler2D hall_light : source_color, filter_linear, repeat_disable;
uniform vec4 hall_rect;       // x, z, width, depth
uniform vec2 led_grid;        // fixtures along each side
uniform vec2 led_half;        // half size of one fixture
uniform float led_h = 5.9;
uniform vec3 sun_light = vec3(0.0);   // outdoors
uniform vec3 sun_dir = vec3(0.129, 0.961, 0.243);

float led_seen(vec3 p, vec3 r, float rough) {
	if (r.y < 0.02) return 0.0;
	float t = (led_h - p.y) / r.y;
	vec2 q = p.xz + r.xz * t - hall_rect.xy;
	if (q.x < 0.0 || q.y < 0.0 || q.x > hall_rect.z || q.y > hall_rect.w) return 0.0;
	vec2 c = hall_rect.zw / led_grid;
	vec2 d = abs(mod(q, c) - c * 0.5);
	// A rough mirror smears along the view and hardly at all across it.
	vec2 dir = abs(normalize(r.xz + vec2(1e-5)));
	vec2 b = vec2(0.03) + rough * t * mix(vec2(r.y), vec2(0.55), dir * dir);
	vec2 e = smoothstep(led_half + b, max(vec2(0.0), led_half - b), d);
	vec2 h2 = min(vec2(1.0), led_half / b);
	return e.x * e.y * h2.x * h2.y;
}
vec3 volume_light(vec3 p) {
	return texture(hall_light, (p.xz - hall_rect.xy) / hall_rect.zw).rgb * 2.0;
}
