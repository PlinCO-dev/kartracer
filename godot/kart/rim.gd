class_name Rim
extends RefCounted
## Shape of the steering wheel rim: round at the sides, flat at top and bottom. Matches tools/kart.mjs.
const R := 0.15
const TUBE := 0.0165

static func point(a: float) -> Vector3:
	var y := sin(a) * R
	return Vector3(cos(a) * R * (0.94 if y < -0.09 else 1.0), maxf(-0.112 + (y + 0.112) * 0.12, minf(y, 0.112 + (y - 0.112) * 0.14)), 0)

## Frame of a hand holding the rim at angle a: x away from the hub, y along the rim, z to the driver.
static func frame(a: float, right: bool) -> Transform3D:
	var t := (point(a + 0.12) - point(a - 0.12)).normalized()
	if not right:
		t = -t
	return Transform3D(Basis(t.cross(Vector3.BACK), t, Vector3.BACK), point(a))
