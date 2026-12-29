extends SceneTree
## godot --headless --path godot -s test/pace.gd
## The best clean flying lap anyone could do: a driver who knows the racing line, with cornering speed
## and braking point searched for the quickest lap that touches nothing. Power is set so this is 21.5 s.
const GOAL := 21.5
var fails := 0

func lap(kind: int, pace: float, late: float, floor: int) -> Array:
	var tr := TrackData.load_file("res://assets/home12.json")
	tr.set_floor(floor)
	var k := KartPhysicsSolver.new()
	k.setup(KartSpecs.all()[kind], tr)
	k.set_feel(55.0, 62.5)
	var v := PackedFloat64Array()
	for i in tr.n:
		v.append(minf(40.0, pace * sqrt(k.lat_max * 9.81 / maxf(1e-4, absf(tr.line_k[i])))))
	for r in 2:
		for i in range(tr.n - 1, -1, -1):
			v[i] = minf(v[i], sqrt(v[(i + 1) % tr.n] * v[(i + 1) % tr.n] + 2.0 * late * tr.ds))
	k.place(tr.x[0], tr.y[0], tr.heading(0))
	var b := BotDriver.new()
	b.pace = 1.0
	var prev := 0
	var last := -1.0
	var best := 999.0
	var top := 0.0
	var n := 0
	for j in 240 * 110:
		if j % 4 == 0:
			b.drive(k, tr)
			var e: float = v[(k.track_i + int((0.5 + k.u * 0.06) / tr.ds)) % tr.n] - k.u
			k.steer = b.steer
			k.brake = clampf(-e * 0.35 - 0.03, 0.0, 0.42)
			k.throttle = 0.0 if k.brake > 0.02 else clampf(e * 2.0 + 0.2, 0.0, 1.0)
		k.step()
		top = maxf(top, k.u)
		if k.hit > 0.4:
			return [999.0, 0.0]
		k.hit = 0.0
		if prev > tr.n * 0.8 and k.track_i < tr.n * 0.2:
			if last >= 0.0:
				best = minf(best, j / 240.0 - last)
				n += 1
			last = j / 240.0
			if n == 2:
				break
		prev = k.track_i
	return [best, top * 3.6]

func _init() -> void:
	for kind in 2:
		for floor in 2:
			var best := [999.0, 0.0]
			for pace: float in [1.08, 1.14, 1.2, 1.28]:
				for late: float in [6.0, 8.0]:
					var r := lap(kind, pace, late, floor)
					if r[0] < best[0]:
						best = r
			var good: bool = floor == 1 or absf(best[0] - GOAL) < 0.1
			fails += 0 if good else 1
			print("  %s %s on %s: perfect lap %.2f s, top speed %.0f km/h" % ["ok  " if good else "FAIL", KartSpecs.all()[kind].name, ["sealed concrete", "asphalt"][floor], best[0], best[1]])
	print("%d failed" % fails)
	quit(1 if fails else 0)
