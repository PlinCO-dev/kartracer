shader_type spatial;
render_mode unshaded, shadows_disabled;
#include "hall.gdshaderinc"
varying vec3 wp;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	// UV.x metres along the kerb, UV.y across. Painted ridges 14 cm apart.
	float ridge = 0.5 + 0.5 * cos(UV.x / 0.14 * 6.28318);
	vec3 c = fract(UV.x / 2.24) < 0.5 ? vec3(0.62, 0.035, 0.04) : vec3(0.72, 0.71, 0.67);
	vec3 v = normalize(wp - CAMERA_POSITION_WORLD);
	vec3 r = reflect(v, normalize(vec3(0.0, 1.0, 0.0)));
	ALBEDO = c * mix(0.62, 1.0, ridge) * volume_light(wp) * 0.8 + 0.25 * led_seen(wp, r, 0.2);
}
