// Dents in a plastic barrier. The mesh has its long side on x and its thickness, half a metre, on z.
uniform vec4 dents[4];         // metres along, height, how far pushed in along z (signed), radius
uniform float dent_spring = 0.0;   // share by which a fresh dent is still deeper

float dent_bowl(vec2 at, vec4 d) {
	float r = length((at - d.xy) * vec2(1.0, 0.75)) / max(d.w, 0.01);
	// A bowl with a low rim round it, where the plastic has to go.
	return (1.0 - smoothstep(0.0, 1.0, r)) - 0.10 * smoothstep(0.75, 1.0, r) * (1.0 - smoothstep(1.0, 1.35, r));
}

float dent_push(vec3 l) {
	float s = 0.0;
	for (int i = 0; i < 4; i++) {
		if (dents[i].z != 0.0) {
			float near = clamp(0.5 - l.z * sign(dents[i].z) / 0.46, 0.0, 1.0);
			s += dent_bowl(l.xy, dents[i]) * dents[i].z * (1.0 + dent_spring) * near;
		}
	}
	return s;
}

// World-space vertex and normal in, pushed in and turned out. Returns how bruised the spot is.
float dent(mat4 model, inout vec3 v, inout vec3 n) {
	vec3 ax = normalize(model[0].xyz);
	vec3 az = normalize(model[2].xyz);
	vec3 o = model[3].xyz;
	vec3 l = vec3(dot(v - o, ax), v.y, dot(v - o, az));
	float d = dent_push(l);
	float gx = (dent_push(l + vec3(0.04, 0.0, 0.0)) - dent_push(l - vec3(0.04, 0.0, 0.0))) / 0.08;
	float gy = (dent_push(l + vec3(0.0, 0.04, 0.0)) - dent_push(l - vec3(0.0, 0.04, 0.0))) / 0.08;
	float face = dot(n, az);
	n = normalize(n - (ax * gx + vec3(0.0, 1.0, 0.0) * gy) * face);
	v += az * d;
	return clamp(abs(d) * 14.0, 0.0, 1.0) * smoothstep(0.2, 0.7, abs(face));
}
