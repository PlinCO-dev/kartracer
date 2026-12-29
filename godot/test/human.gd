extends SceneTree
## godot --headless --path godot -s test/human.gd
## An ordinary keyboard player: on/off keys, a fifth of a second late, looks at the road ahead and
## never feels the tyres. Runs cold tyres from the grid. Counts spins and barrier hits.
var fails := 0
var FEEL := [100.0, 100.0]
func _init() -> void:
	var verbose := "-v" in OS.get_cmdline_user_args()
	for run in 16:
		FEEL = [100.0, 100.0] if run < 12 else [[55.0, 62.5], [55.0, 62.5], [55.0, 62.5], [55.0, 62.5]][run - 12]
		var floor := run & 1
		var i := (run >> 1) & 1
		var help := run < 8 or run > 11
		if true:
			for eager in ([0.80] if run < 4 or not help else [0.95]):
				var tr := TrackData.load_file("res://assets/home12.json")
				tr.set_floor(floor) if tr.has_method("set_floor") else null
				var k := KartPhysicsSolver.new()
				k.setup(KartSpecs.all()[i], tr)
				k.set_feel(FEEL[0], FEEL[1])
				var s0 := tr.n - 12
				for m in tr.n: tr.line_o[m] *= 0.7     # leaves a margin to the wall
				k.place(tr.x[s0], tr.y[s0], tr.heading(s0))
				var p := KartInputProvider.new()
				p.source = KartInputProvider.Source.KEYS
				p.help = help
				var q: Array = []
				var spins := 0
				var hits := 0
				var laps := 0
				var prev := s0
				var t := 0.0
				var spun := false
				var best := 999.0
				var t0 := 0.0
				var slide := 0.0
				var stuck := 0.0
				var last_hit := -9.0
				var resets := 0
				for f in 60 * 150:
					t += 1.0 / 60
					# What the player decides now reaches the keys 0.18 s later.
					var look := (k.track_i + int((2.8 + absf(k.u) * 0.50) / tr.ds)) % tr.n
					var a := wrapf(atan2(tr.line_y(look) - k.py, tr.line_x(look) - k.px) - k.yaw - k.r * 0.15, -PI, PI)
					var vmax := 99.0
					for m in range(0, 24, 2):
						var v: float = tr.line_v[(k.track_i + int(m / tr.ds)) % tr.n] * eager
						vmax = minf(vmax, sqrt(v * v + 2 * 4.0 * maxf(0, m - 2.0)))
					# Taps the key to keep the wheel near where the road asks for it.
					var ask := clampf(atan(2.2 * sin(a) / (2.8 + absf(k.u) * 0.50)) / k._smax * (1.05 + 0.25 * k.hold_on + 0.0072 * k.u * k.u * (1.0 - k.hold_on)), -1.0, 1.0)
					var key := 0.0
					# Knows the wheel keeps moving for a moment after each decision.
					var useful := clampf((1.05 * k.lat_max * 9.81 / maxf(k.u * k.u, 1.0) + lerpf(0.095, 0.012, k.hold_on)) / k._smax, 0.25, 1.0)
					var soon := k.steer
					for w in q: soon = move_toward(soon, w[0], (1.7 if w[0] != 0.0 else 2.4) * k.response * lerpf(1.0, clampf(useful * 1.25, 0.75, 1.0), k.hold_on) / 60.0)
					if absf(ask) > 0.06 and (ask - soon) * signf(ask) > 0.0: key = signf(ask)
					elif (ask - soon) * signf(soon) < -0.30: key = -signf(soon)
					q.append([key, k.u < vmax, k.u > vmax + 1.0])
					var d: Array = q.pop_front() if q.size() > 11 else [0.0, true, false]
					p._keys.clear()
					if d[0] > 0: p._keys[KEY_RIGHT] = true
					if d[0] < 0: p._keys[KEY_LEFT] = true
					if d[1]: p._keys[KEY_UP] = true
					if d[2]: p._keys[KEY_DOWN] = true
					p.update(1.0 / 60, k)
					k.steer = p.steer
					k.throttle = p.throttle
					k.brake = p.brake
					k.advance(1.0 / 60)
					if verbose and f < 60 * 26 and f % 9 == 0: print('t%.1f i%d u%.1f v%.1f r%.2f n%.2f a%.2f key%s st%.2f thr%.2f br%.2f vmax%.1f slip %.1f %.1f T%d hit%.1f' % [t, k.track_i, k.u, k.v, k.r, k.track_n, a, str(d), k.steer, k.throttle, k.brake, vmax, k.slip[2], k.slip[3], k.temp[2], k.hit])
					var beta := absf(atan2(k.v, maxf(k.u, 0.1)))
					if k.speed() > 3 and beta > 0.2: slide += 1.0 / 60
					if k.speed() > 2 and beta > 1.0:
						if not spun: spins += 1
						spun = true
					elif k.speed() > 3 and beta < 0.3: spun = false
					if k.hit > 1.5:
						if t - last_hit > 0.5: hits += 1
						last_hit = t
					k.hit = 0.0
					if prev > tr.n * 0.8 and k.track_i < tr.n * 0.2:
						if t0 > 0: best = minf(best, t - t0)
						t0 = t
						laps += 1
					prev = k.track_i
					stuck = stuck + 1.0 / 60 if k.speed() < 0.5 and f > 120 else 0.0
					# Put a stuck kart back on line, as a player would press reset.
					if absf(wrapf(k.yaw - tr.heading(k.track_i), -PI, PI)) > 2.0 and k.speed() < 1.0 or stuck > 2.0:
						resets += 1
						stuck = 0.0
						k.place(tr.line_x(k.track_i), tr.line_y(k.track_i), tr.heading(k.track_i))
				var good := spins == 0 and hits <= 3 * laps and laps >= 5
				if not good: fails += 1
				print("  %s %-8s %-9s %-12s pace %.2f  steering %.1f grip %.1f  laps %d best %.1f s  spins %d  hard hits %d  sliding %.1f s  resets %d" % ["ok  " if good else "FAIL", "help on" if help else "help off", ["concrete", "asphalt"][floor], k.spec.name, eager, FEEL[0], FEEL[1], laps, best, spins, hits, slide, resets])
				p.free()
	print("%d failed" % fails)
	quit(1 if fails else 0)
