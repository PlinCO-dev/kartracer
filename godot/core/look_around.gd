class_name LookAround
extends RefCounted
## The right stick turns the view. A light push pans a little; a firm one snaps to a look over that
## shoulder; pulled down it cuts to the rear view, and let go it comes straight back.

const DEAD := 0.18
const SNAP := 0.72               # stick travel where the side view clicks in
const FREE := 0.60               # and where it lets go again
const PAN := deg_to_rad(38.0)    # as far as a light push goes
const SIDE := deg_to_rad(78.0)
const QUICK := 16.0              # 1/s, there in about a fifth of a second

var yaw := 0.0                   # to the right
var rear := false
var _side := 0.0

func step(s: Vector2, dt: float) -> void:
	# Down has to be meant: mostly down, not a sideways push that sags.
	rear = s.y > (FREE - 0.15 if rear else SNAP - 0.12) and s.y > absf(s.x) * 0.9
	if rear:
		yaw = 0.0
		_side = 0.0
		return
	var a := absf(s.x)
	if a > SNAP: _side = signf(s.x)
	elif a < FREE: _side = 0.0
	var want := _side * SIDE
	if _side == 0.0 and a > DEAD:
		want = signf(s.x) * PAN * (a - DEAD) / (SNAP - DEAD)
	yaw = lerpf(yaw, want, 1.0 - exp(-dt * QUICK))

## Radians to add to the view, to the right.
func turn() -> float:
	return PI if rear else yaw
