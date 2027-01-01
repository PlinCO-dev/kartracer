class_name DriftBot
extends RefCounted
## Drives the drift kart round a track sideways with what a player has: steering, throttle, brake and handbrake. For the tests and
## for the laps behind the results.

const SIDE := 3.3          # m/s2 it counts on in a bend
var pace := 1.0
var bold := true         # throws it in and keeps the wheels spinning through the bend, rather than only as much as it takes
var steer := 0.0
var _side := 0.0         # m/s2 it is cornering at
var need := 0.0          # and what the next bend asks for
var top := 0.0           # m/s it wants to go
var throttle := 0.0
var brake := 0.0
var handbrake := 0.0

func drive(k: KartPhysicsSolver, t: TrackData) -> void:
	var sp := k.speed()
	var way := k.yaw + (atan2(k.v, maxf(k.u, 0.3)) if sp > 1.0 else 0.0)
	var far := 2.2 + sp * 0.62
	var j := (k.track_i + int(far / t.ds)) % t.n
	var o: float = t.line_o[j] * 0.5
	var a := wrapf(atan2(t.y[j] + t.tx[j] * o - k.py, t.x[j] - t.ty[j] * o - k.px) - way, -PI, PI)
	need = 2.0 * sin(clampf(a, -1.4, 1.4)) / far * sp * sp
	# The tail takes its time, so it steers for what the bend needs and for what is still missing.
	var has := k.u * k.ay - k.v * k.ax
	_side += (has / maxf(sp, 1.0) - _side) * 0.25
	steer = clampf((need + (need - _side) * 0.2) / (SIDE * (1.0 if bold else 1.2)), -1.0, 1.0)
	if sp < 1.5: steer = clampf(a * 1.5, -1.0, 1.0)
	# As fast as the bends within braking distance allow.
	top = 99.0
	for m in range(0, 24, 2):
		var i := (k.track_i + int(m / t.ds)) % t.n
		var q := (i + int(4.0 / t.ds)) % t.n
		var bend := absf(wrapf(atan2(t.ty[q], t.tx[q]) - atan2(t.ty[i], t.tx[i]), -PI, PI)) / 4.0
		var v := sqrt(SIDE * 1.05 / maxf(bend, 0.01)) * pace
		top = minf(top, sqrt(v * v + 2.0 * 1.9 * maxf(0.0, m - 1.0)))
	var out := absf(atan2(k.v, maxf(k.u, 0.1)))
	throttle = clampf(0.75 + (top - sp) * 0.5, 0.7 if bold and absf(need) > 1.0 and sp < top + 1.5 else 0.0, 1.0)
	if out > 0.75: throttle *= 0.4
	brake = clampf((sp - top - 0.4) * 0.35, 0.0, 0.6)
	handbrake = 0.0
