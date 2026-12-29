class_name BotDriver
extends RefCounted
## Follows the racing line. Used by the tests and by the demo lap.

var pace := 0.93
var steer := 0.0
var throttle := 0.0
var brake := 0.0
var cap := 99.0                 # never faster than this, m/s

func drive(k: KartPhysicsSolver, t: TrackData) -> void:
	var i := k.track_i
	var sp := maxf(k.u, 0.5)
	var look := i + int((1.7 + sp * 0.20) / t.ds)
	look %= t.n
	var o := _off(t, look)
	var dx := t.x[look] - t.ty[look] * o - k.px
	var dy := t.y[look] + t.tx[look] * o - k.py
	var c := cos(k.yaw)
	var s := sin(k.yaw)
	var f := dx * c + dy * s
	var l := -dx * s + dy * c
	var kap := 2.0 * l / maxf(f * f + l * l, 0.5)
	# Feed forward the bend, then correct with yaw rate so a slide gets caught.
	var want := kap * sp
	steer = clampf((atan(kap * 1.05) + (want - k.r) * 0.10) / k._smax, -1.0, 1.0)
	# Slowest thing coming up within braking distance.
	var target := 99.0
	var q := 0.0
	while q < 26.0:
		var j := (i + int(q / t.ds)) % t.n
		var vv := t.line_v[j] * pace
		target = minf(target, sqrt(vv * vv + 2.0 * 4.6 * maxf(0.0, q - 1.0)))
		q += 1.0
	var e := minf(target, cap) - sp
	throttle = clampf(e * 0.9 + 0.12, 0.0, 1.0)
	brake = clampf(-e * 0.22 - 0.05, 0.0, 0.42)
	if brake > 0.02:
		throttle = 0.0
	throttle *= clampf(1.35 - absf(k.slip[2] + k.slip[3]) * 0.22, 0.25, 1.0)
	if k.locked:
		brake *= 0.4

## Where to aim, metres right of the centreline.
func _off(t: TrackData, i: int) -> float:
	return t.line_o[i]
