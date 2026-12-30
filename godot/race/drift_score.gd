class_name DriftScore
extends RefCounted
## Points for sliding: the angle times the speed, and more the longer one slide goes on. It counts once the slide has
## ended. Touching a barrier loses it.

const LEAST := 0.17              # radians between where the kart points and where it goes
const SPUN := 1.3
const SLOWEST := 3.0             # m/s
const WAIT := 0.75               # seconds to swing into the next slide before this one is over
const STEP := 1.4                # seconds for each step of the multiplier
const MOST := 5
var total := 0.0
var now := 0.0                   # points of the slide under way, before the multiplier
var times := 1
var best := 0.0                  # best slide of this run
var _long := 0.0
var _idle := 0.0

func clear() -> void:
	total = 0.0
	best = 0.0
	_end()

func _end() -> void:
	now = 0.0
	times = 1
	_long = 0.0
	_idle = 0.0

## Points of a slide that has just counted, below zero for one that was just lost, else 0.
func tick(k: KartPhysicsSolver, dt: float, touched: bool) -> float:
	var a := absf(atan2(k.v, k.u))
	var sp := k.speed()
	if touched or sp > SLOWEST and a >= SPUN:
		var lost := -now * times
		_end()
		return lost if lost < -5.0 else 0.0
	if a > LEAST and a < SPUN and sp > SLOWEST:
		now += minf(a, 0.8) * sp * 13.0 * dt
		_long += dt
		times = mini(MOST, 1 + int(_long / STEP))
		_idle = 0.0
	elif now > 0.0:
		_idle += dt
		if _idle > WAIT:
			return finish()
	return 0.0

## The slide under way counts now.
func finish() -> float:
	var got := now * times
	total += got
	best = maxf(best, got)
	_end()
	return got
