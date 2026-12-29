shader_type spatial;
// Shell of the optional helmets. The texture is a side view of the paint, mirrored onto the far side by the
// mesh's uv, with the roughness in alpha.
uniform sampler2D paint_t : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform float metal = 0.0;
// The side view cannot show a stripe along the middle of the crown, so that one is drawn here.
uniform float band = 0.0;
uniform vec3 band_c : source_color = vec3(1.0);
varying vec3 at;
void vertex() { at = VERTEX; }
void fragment() {
	vec4 p = texture(paint_t, UV);
	float d = 0.044 + 0.12 * clamp(at.x, -0.12, 0.05) - abs(at.z);
	float w = max(fwidth(d), 0.0002);
	ALBEDO = mix(p.rgb, band_c, band * smoothstep(-w, w, d) * step(at.x > 0.0 ? 0.1 : 0.165, at.y));
	ROUGHNESS = p.a;
	METALLIC = metal * (1.0 - step(0.4, p.a));
	SPECULAR = 0.5;
}
