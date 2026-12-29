shader_type spatial;
render_mode cull_disabled;
// Track marshal: orange overalls with reflective bands, cap, sunglasses, ear defenders. One mesh, one
// material; UV2.y says which part this is and UV2.x how far along it, as tools/make_marshal.py wrote them.
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_disable;     // the driver's suit: seams and creases
uniform sampler2D detail_normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 cloth_c : source_color = vec3(0.90, 0.27, 0.03);
uniform vec3 band_c : source_color = vec3(0.80, 0.82, 0.80);
uniform vec3 edge_c : source_color = vec3(0.83, 0.90, 0.10);
uniform vec3 dark_c : source_color = vec3(0.035, 0.037, 0.045);
uniform vec3 skin_c : source_color = vec3(0.66, 0.44, 0.33);
varying flat int part;

// Gloves only: how far the cuff turns about the wrist to line up with the forearm.
uniform vec3 wrist = vec3(0.0);
uniform vec4 bend = vec4(0.0, 0.0, 0.0, 1.0);

vec3 turned(vec4 q, vec3 v) { return v + 2.0 * cross(q.xyz, cross(q.xyz, v) + q.w * v); }

void vertex() {
	part = int(UV2.y + 0.5);
	if (part == 8) {
		vec4 q = normalize(mix(vec4(0.0, 0.0, 0.0, 1.0), bend, smoothstep(0.0, 1.0, UV2.x)));
		VERTEX = turned(q, VERTEX - wrist) + wrist;
		NORMAL = turned(q, NORMAL);
		TANGENT = turned(q, TANGENT);
	}
}

float strip(float x, float at, float wide) {
	float w = fwidth(x) + 1e-5;
	return smoothstep(-w, w, wide - abs(x - at));
}

void fragment() {
	float x = UV2.x;
	vec3 c = dark_c;
	float rough = 0.6;
	float shine = 0.0;
	if (part <= 2) {
		c = cloth_c;
		float e = 0.0;
		if (part == 0) { shine = max(strip(x, 1.10, 0.026), strip(x, 1.27, 0.026)); e = max(strip(x, 1.10, 0.040), strip(x, 1.27, 0.040)); }
		if (part == 1) { shine = strip(x, -0.20, 0.024); e = strip(x, -0.20, 0.038); }
		if (part == 2) { shine = max(strip(x, 0.33, 0.026), strip(x, 0.45, 0.026)); e = max(strip(x, 0.33, 0.040), strip(x, 0.45, 0.040)); }
		c = mix(mix(c, edge_c, e), band_c, shine);
		rough = mix(0.86, 0.32, shine);
		vec2 n = (texture(normal_tex, UV).xy * 2.0 - 1.0) * 0.9 + (texture(detail_normal_tex, UV * 105.0).xy * 2.0 - 1.0) * 0.35 * (1.0 - shine);
		NORMAL_MAP = vec3(n * 0.5 + 0.5, 1.0);
	} else if (part == 3) { c = x < -0.035 ? vec3(0.02) : dark_c; rough = 0.5; }
	else if (part == 4) { c = mix(skin_c, vec3(0.42, 0.17, 0.14), x * 0.7); rough = 0.55; }
	else if (part == 5) { c = x < 0.0 ? dark_c : (x < 0.10 ? band_c : cloth_c); rough = 0.8; }
	else if (part == 6) { c = vec3(0.01); rough = 0.06; }
	else if (part == 7) { c = x > 0.5 ? dark_c : vec3(0.55, 0.02, 0.02); rough = 0.3; }
	ALBEDO = c;
	ROUGHNESS = rough;
	SPECULAR = 0.4;
	// Retro-reflective cloth sends light back to where it came from, so it reads bright from every kart.
	EMISSION = band_c * shine * 0.22 * clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
}
