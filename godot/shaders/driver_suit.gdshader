shader_type spatial;
render_mode cull_disabled;
// Racing suit: maps from tools/make_suit_textures.py, plus a tiling twill that takes over close up.
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D orm_tex : hint_default_white, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D mask_tex : hint_default_black, filter_linear_mipmap, repeat_disable;       // red team colour, green piping
uniform sampler2D detail_normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float normal_strength : hint_range(0.0, 2.0) = 1.0;
uniform float detail_strength : hint_range(0.0, 2.0) = 0.5;
uniform float detail_scale = 105.0;                      // repeats across the atlas; one is 18 mm of cloth
uniform float rim_strength : hint_range(0.0, 1.0) = 0.15;
uniform float rim_tint : hint_range(0.0, 1.0) = 0.5;
uniform float rim_roughness : hint_range(0.0, 1.0) = 0.6;   // sheen at grazing angles; face on, the map's 0.78 to 0.88
// The colours the albedo is painted in. Other teams are dyed from them.
uniform vec3 main_ref : source_color = vec3(0.0941, 0.4078, 0.8706);
uniform vec3 line_ref : source_color = vec3(0.9098, 0.8941, 0.1176);
uniform vec3 main_c : source_color = vec3(0.0941, 0.4078, 0.8706);
uniform vec3 line_c : source_color = vec3(0.9098, 0.8941, 0.1176);

float grey(vec3 c) { return dot(c, vec3(0.2126, 0.7152, 0.0722)); }

void fragment() {
	vec3 c = texture(albedo_tex, UV).rgb;
	vec2 m = texture(mask_tex, UV).rg;
	float shade = grey(c);
	// Keep the painted shading, swap the dye.
	c = mix(c, main_c * clamp(shade / grey(main_ref), 0.0, 1.3), m.r);
	c = mix(c, line_c * clamp(shade / grey(line_ref), 0.0, 1.3), m.g);
	vec3 orm = texture(orm_tex, UV).rgb;
	vec2 n = (texture(normal_tex, UV).xy * 2.0 - 1.0) * normal_strength;
	n += (texture(detail_normal_tex, UV * detail_scale).xy * 2.0 - 1.0) * detail_strength;
	float edge = pow(1.0 - clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0), 4.0);
	ALBEDO = c;
	NORMAL_MAP = vec3(n * 0.5 + 0.5, 1.0);
	AO = orm.r;
	AO_LIGHT_AFFECT = 0.35;
	ROUGHNESS = mix(orm.g, rim_roughness, edge);
	METALLIC = orm.b;
	SPECULAR = 0.4;
	RIM = rim_strength;
	RIM_TINT = rim_tint;
}
