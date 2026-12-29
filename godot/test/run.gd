extends SceneTree
## godot --headless -s test/run.gd
var fails := 0
var track: TrackData

func ok(c: bool, name: String, info := "") -> void:
	print(("  ok   " if c else "  FAIL ") + name + ("   " + info if info else ""))
	if not c:
		fails += 1

func kart(i: int, t: TrackData = null) -> KartPhysicsSolver:
	var k := KartPhysicsSolver.new()
	k.setup(KartSpecs.all()[i], t)
	return k

func run_for(k: KartPhysicsSolver, s: float) -> void:
	for i in int(s * 240):
		k.step()

## Hold a speed and a steer angle until things settle; returns averages of the last part.
func corner(k: KartPhysicsSolver, steer: float, sp: float) -> Dictionary:
	k.place(0, 0, 0, sp)
	for i in 4: k.temp[i] = 78.0
	k.use_heat = false
	var o := {"ay": 0.0, "r": 0.0, "rr": 0.0, "gap": 0.0, "drag": 0.0, "fl": 0.0, "u": 0.0, "beta": 0.0}
	var n := 0
	for i in 720:
		k.steer = steer * minf(1.0, i / 60.0)
		k.throttle = clampf((sp - k.u) * 1.0 + 0.2, 0.0, 0.7)
		k.step()
		if i >= 480:
			n += 1
			o.ay += k.ay; o.r += k.r; o.rr += k.load[3]; o.gap += k.gap[3]; o.fl += k.load[2]; o.u += k.u; o.beta += k.v
	for q in o: o[q] /= n
	return o

func _init() -> void:
	track = TrackData.load_file("res://assets/home12.json")
	print("Track")
	var gmin := 9.0
	for i in track.n:
		for o in range(-34, 35):
			gmin = minf(gmin, track.grip_at(track.x[i] - track.ty[i] * o * 0.1, track.y[i] + track.tx[i] * o * 0.1))
	ok(gmin > 0.6, "grip map has no holes", "lowest %.2f" % gmin)
	print("Chassis")
	for i in 2:
		var k := kart(i)
		k.place(0, 0, 0)
		run_for(k, 1.0)
		var sum := k.load[0] + k.load[1] + k.load[2] + k.load[3]
		ok(absf(sum - k._m * 9.81) < 2.0 and absf(k.u) < 0.01, k.spec.name + " sits still, loads add up", "%.0f N, rear %.0f%%" % [sum, 100 * (k.load[2] + k.load[3]) / sum])
	var k := kart(0)
	k.place(0, 0, 0, 1.5)
	k.steer = 1.0
	for i in 120:
		k.throttle = clampf((1.5 - k.u), 0, 1)
		k.step()
	ok(k.load[3] < k.load[2] * 0.75, "full lock at walking pace already lightens the inside rear", "%.0f vs %.0f N" % [k.load[3], k.load[2]])
	print("Cornering")
	for sp in [7.0, 9.0, 12.0]:
		for st in [0.25, 0.4, 0.6, 1.0]:
			var a := corner(kart(0), st, sp)
			print("     v %4.1f  steer %.2f  got %.1f m/s  %.2f g  radius %.1f m  inside rear %4.0f N, %4.1f mm up  beta %.1f deg" % [sp, st, a.u, a.ay / 9.81, a.u / a.r, a.rr, a.gap * 1000, rad_to_deg(atan(a.beta / a.u))])
	var c1 := corner(kart(0), 1.0, 9.0)
	ok(c1.rr < 200 and c1.gap == 0.0, "hard corner: inside rear goes light but stays on the floor", "%.0f N left of 483" % c1.rr)
	var kn := kart(0)
	kn.use_jacking = false
	var c2 := corner(kn, 0.8, 5.0)
	var c3 := corner(kart(0), 0.8, 5.0)
	ok(c3.r > c2.r * 1.01, "without that lightening the solid axle binds and the kart pushes wide", "radius %.2f m with, %.2f m without" % [c3.u / c3.r, c2.u / c2.r])
	print("Feel dials")
	var slips: Array[float] = []
	var gees: Array[float] = []
	for g in [0, 25, 50, 75, 100]:
		k = kart(0)
		k.set_feel(100, g)
		k.place(0, 0, 0, 13)
		var worst_slip := 0.0
		for i in 360:
			k.steer = 0.5
			k.throttle = clampf(13.0 - k.u, 0.0, 1.0)
			k.step()
			worst_slip = maxf(worst_slip, absf(rad_to_deg(atan2(k.v - k.r * k._b, maxf(k.u, 0.5)))))
		slips.append(snappedf(worst_slip, 0.1))
		gees.append(snappedf(k.u * k.r / 9.81, 0.01))
	ok(slips[4] < 0.6 and gees[4] > gees[3] and gees[3] > gees[2] and gees[2] > gees[1] and gees[1] > gees[0], "more grip percent, more hold; none of it slides at 100", "g %s, rear slip deg %s" % [gees, slips])
	k = kart(0)
	k.set_feel(100, 100)
	k.place(0, 0, 0, 15)
	k.steer = 0.4
	k.brake = 1.0
	var ever := false
	for i in 200:
		k.step()
		ever = ever or k.locked
	ok(not ever and absf(k.v) < 0.8, "full brake in a bend at 100 neither locks nor slides")
	print("Straight line")
	for i in 2:
		k = kart(i)
		k.place(0, 0, 0)
		k.throttle = 1.0
		var t60 := 0.0
		for j in 240 * 25:
			k.step()
			if t60 == 0.0 and k.u > 13.9: t60 = j / 240.0
		ok(k.u > 17 and k.u < 32 and t60 > 1.5 and t60 < 6, k.spec.name, "0-50 km/h %.1f s, top %.0f km/h at %.0f rpm" % [t60, k.u * 3.6, k.rpm()])
	k = kart(1)
	k.place(0, 0, 0)
	run_for(k, 1.0)
	ok(k.rpm() > 2000 and k.rpm() < 3200 and k.u < 0.1, "two-stroke idles with the clutch open", "%.0f rpm" % k.rpm())
	k.throttle = 1.0
	run_for(k, 0.4)
	ok(k.clutch_slip > 20, "clutch slips off the line", "%.0f rpm crank, %.1f m/s" % [k.rpm(), k.u])
	run_for(k, 3.0)
	ok(absf(k.clutch_slip) < 5, "and is locked at speed", "slip %.2f rad/s" % k.clutch_slip)
	print("Braking")
	var best := 99.0
	var full := 0.0
	for b in [0.2, 0.3, 0.4, 0.5, 1.0]:
		k = kart(0)
		k.place(0, 0, 0, 15)
		for i in 4: k.temp[i] = 78.0
		k.brake = b
		var lock := false
		for i in 2400:
			k.step()
			lock = lock or k.locked
			if k.u < 0.4: break
		print("     brake %.1f  stops in %.1f m %s" % [b, k.px, "LOCKED" if lock else ""])
		if b == 1.0:
			full = k.px
			ok(lock, "full pedal locks the rear axle")
		else: best = minf(best, k.px)
	ok(best < full * 0.97, "easing off the lock-up stops shorter", "%.1f m vs %.1f m" % [best, full])
	k = kart(0)
	k.place(0, 0, 0, 13)
	k.steer = 0.3
	run_for(k, 0.5)
	k.brake = 1.0
	run_for(k, 1.0)
	ok(absf(k.yaw) > 1.2 , "locking up mid-corner spins the kart", "%.0f deg" % rad_to_deg(k.yaw))
	print("Tyres")
	k = kart(0)
	k.place(0, 0, 0, 12)
	for i in 240 * 20:
		k.steer = sin(i / 240.0 * 2.5) * 0.4
		k.throttle = clampf(12 - k.u, 0, 1)
		k.step()
	ok(k.temp.duplicate()[0] > 34 and k.temp[2] < 130, "weaving warms the tyres", "%.0f %.0f %.0f %.0f C" % [k.temp[0], k.temp[1], k.temp[2], k.temp[3]])
	print("Driver")
	k = kart(0); k.place(0, 0, 0); k.lean_y = 0.12
	run_for(k, 0.5)
	ok(k.load[1] + k.load[3] > k.load[0] + k.load[2] + 40, "leaning right loads the right tyres", "%.0f N" % (k.load[1] + k.load[3] - k.load[0] - k.load[2]))
	print("Robustness")
	var ends: Array[float] = []
	for fps in [24, 30, 60, 144]:
		k = kart(0, track)
		k.place(track.x[0], track.y[0], track.heading(0))
		k.throttle = 1.0
		for i in fps * 3:
			k.steer = 0.0
			k.advance(1.0 / fps)
		ends.append(k.px * track.tx[0] + k.py * track.ty[0])
	ok(ends.max() - ends.min() < 0.3, "24, 30, 60 and 144 fps end in the same place", str(ends))
	k = kart(1, track)
	k.place(track.x[0], track.y[0], track.heading(0), 15)
	var s0 := k.steps
	k.advance(2.0)
	ok(k.steps - s0 <= 12, "a two second stall advances at most 0.05 s", "%d steps" % (k.steps - s0))
	var rng := RandomNumberGenerator.new()
	rng.seed = 4
	var worst := 0.0
	var out := -9.0
	for i in 2:
		k = kart(i, track)
		k.place(track.x[0], track.y[0], track.heading(0))
		for f in 60 * 90:
			if f % 20 == 0:
				k.steer = rng.randf_range(-1, 1)
				k.throttle = rng.randf()
				k.brake = rng.randf() if rng.randf() < 0.3 else 0.0
				k.lean_y = rng.randf_range(-0.1, 0.1)
			k.advance(rng.randf_range(0.004, 0.2))
			worst = maxf(worst, maxf(absf(k.roll_r), absf(k.pitch)))
			out = maxf(out, absf(k.track_n) - track.wall)
			if is_nan(k.px) or is_nan(k.axle_w): worst = 9e9; break
	ok(worst < 0.5 and out < 0.0, "90 s of random driving with random frame times stays sane and inside the barriers", "max tilt %.1f deg, body centre %.2f m inside" % [rad_to_deg(worst), -out])
	k = kart(0, track)
	k.place(track.x[0], track.y[0], track.heading(0) + 0.5, 14)
	var e0 := k.energy()
	var maxhit := 0.0
	for i in 480:
		k.step()
		maxhit = maxf(maxhit, k.hit)
	ok(maxhit > 3 and k.energy() < e0 * 0.6, "barriers absorb the hit", "impact %.1f m/s, %.0f%% of energy left" % [maxhit, 100 * k.energy() / e0])
	k = kart(0, track)
	k.place(track.x[0], track.y[0], track.heading(0))
	k.throttle = 0.4
	run_for(k, 0.5)
	var t0 := Time.get_ticks_usec()
	var m0 := OS.get_static_memory_usage()
	run_for(k, 20.0)
	var m1 := OS.get_static_memory_usage()
	ok(m1 - m0 < 512, "4800 steps allocate nothing", "%d bytes, %.0f us a step" % [m1 - m0, (Time.get_ticks_usec() - t0) / 4800.0])
	print("Laps of %s, perfect line %.2f s" % [track.title, track.line_t])
	for i in 2:
		k = kart(i, track)
		k.place(track.x[0], track.y[0], track.heading(0))
		var bot := BotDriver.new()
		bot.pace = 0.92
		var laps: Array[float] = []
		var last := 0.0
		var hits := 0
		var hard := 0.0
		var lift := 0
		var prev := 0
		var peak := 0.0
		var most_up := 0.0
		for j in 240 * 200:
			if j % 4 == 0:
				bot.drive(k, track)
				k.steer = bot.steer; k.throttle = bot.throttle; k.brake = bot.brake
			k.step()
			peak = maxf(peak, absf(k.ay))
			most_up = maxf(most_up, maxf(maxf(k.gap[0], k.gap[1]), maxf(k.gap[2], k.gap[3])))
			if k.gap[2] > 0.0005 or k.gap[3] > 0.0005: lift += 1
			if k.hit > 0.4: hits += 1; hard = maxf(hard, k.hit)
			k.hit = 0.0
			if prev > track.n * 0.8 and k.track_i < track.n * 0.2:
				laps.append(j / 240.0 - last); last = j / 240.0
				if laps.size() == 5: break
			prev = k.track_i
		ok(most_up < 0.003, "all four tyres stay down for five laps", "highest %.1f mm" % (most_up * 1000))
		ok(laps.size() == 5 and hits == 0, k.spec.name, "%s  contacts %d (%.1f)  peak %.2f g  inside rear up %.0f%% of the time  temps %s" % [str(laps.map(func(q): return snappedf(q, 0.01))), hits, hard, peak / 9.81, 100.0 * lift / (last * 240), str(Array(k.temp).map(func(q): return int(q)))])
	print("%d failed" % fails)
	quit(1 if fails else 0)
