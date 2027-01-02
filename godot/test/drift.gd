extends SceneTree
## godot --headless --path godot -s test/drift.gd [-- forces|slides|points|setups|<track>]
## The drift kart. What its sleeves, motor, brakes and steering do on their own, what a slide answers to, and whether a
## person with keys or a thumb, a fifth of a second late, gets round sliding. The angles, the speed and the time from
## one side to the other are those of the Battle Aero video: 30 to 50 degrees, 15 to 25 km/h, one to two seconds.
var fails := 0

func check(ok: bool, what: String) -> void:
	print(("ok    " if ok else "FAIL  ") + what)
	if not ok: fails += 1

static func deg(a: float) -> int:
	return roundi(rad_to_deg(a))

func _setup(mode := 0, change := {}) -> KartSetupResource:
	var s: KartSetupResource = KartSetupResource.open("BattleAero_Drift_Kart").duplicate()
	s.power_mode = mode
	for q: String in change: s.set(q, change[q])
	return s

func _kart(s: KartSetupResource, tr: TrackData = null) -> KartPhysicsSolver:
	var k := KartPhysicsSolver.new()
	k.setup(KartSpecs.tuned(s), tr)
	k.set_feel(KartSpecs.TIERS.average.steering, KartSpecs.TIERS.average.grip)
	k.set_power(KartSpecs.TIERS.average.power)
	return k

## Degrees the nose points to the right of where the kart goes.
static func out(k: KartPhysicsSolver) -> float:
	return rad_to_deg(-atan2(k.v, k.u))

func run(k: KartPhysicsSolver, sec: float, steer := 0.0, gas := 0.0, brake := 0.0, hand := 0.0) -> void:
	for i in roundi(sec * 60):
		k.steer = steer
		k.throttle = gas
		k.brake = brake
		k.handbrake = hand
		k.advance(1.0 / 60)

func _forces() -> void:
	var k := _kart(_setup())
	# The sleeves: a peak within a few degrees, then flat.
	var side := func(slide: float) -> float:
		k._tyre(2, 400.0, 6.0 * cos(slide), 6.0 * sin(slide), 6.0 * cos(slide))
		return sqrt(k._tfx * k._tfx + k._tfy * k._tfy) / 400.0
	var peak := 0.0
	var at := 0.0
	for i in range(1, 90):
		var f: float = side.call(deg_to_rad(i * 0.5))
		if f > peak:
			peak = f
			at = i * 0.5
	var flat := []
	for a in [15, 25, 40, 60, 90]: flat.append(side.call(deg_to_rad(a)))
	check(at < 5.0 and peak > flat[0] * 1.06 and flat.max() - flat.min() < 0.01 and flat[0] > 0.25 and flat[0] < 0.47, "sleeves let go at %.1f degrees, %.2f g, and then hold %.2f g at any angle" % [at, peak, flat[0]])
	k.place(0, 0, 0, 5.0)
	var cold: float = side.call(0.5)
	run(k, 20, 1.0, 1.0)
	check(is_equal_approx(side.call(0.5), cold), "twenty seconds of wheelspin change nothing")
	# Lock, and both rear wheels on the floor in a slide.
	k.place(0, 0, 0)
	run(k, 1.0, 1.0)
	check(deg(k.delta) >= 48 and rad_to_deg(maxf(k.angle[0], k.angle[1])) < 58.0, "%d degrees of lock, %d and %d at the wheels" % [deg(k.delta), deg(k.angle[0]), deg(k.angle[1])])
	k.place(0, 0, 0, 6.0)
	run(k, 2.0, 1.0, 1.0)
	check(minf(k.load[2], k.load[3]) > 250.0, "both rear wheels stay down in a slide: %d and %d N" % [k.load[2], k.load[3]])
	# Motor: three modes, each quicker to spin up and with more revs.
	var took := []
	var tops := []
	for m in 3:
		var q := _kart(_setup(m))
		q.place(0, 0, 0, 1.0)
		var t := 0.0
		while q.axle_w * q._rr < q.u + 2.0 and t < 3.0:
			run(q, 1.0 / 60, 0.0, 1.0)
			t += 1.0 / 60
		took.append(t)
		run(q, 3.0, 0.0, 1.0)
		tops.append(q.axle_w * q._rr)
	check(took[0] > took[1] and took[1] > took[2] and took[2] < 0.1 and tops[0] < tops[1] and tops[1] < tops[2], "modes 1 to 3: wheelspin after %.2f, %.2f and %.2f s, up to %.0f, %.0f and %.0f m/s" % [took[0], took[1], took[2], tops[0], tops[1], tops[2]])
	# Handbrake: the axle stops at once.
	k = _kart(_setup())
	k.place(0, 0, 0, 7.0)
	run(k, 0.12, 0.0, 0.0, 0.0, 1.0)
	check(k.locked and k.axle_w < 0.5, "handbrake locks the axle within a tenth of a second")
	k.place(0, 0, 0, 7.0)
	run(k, 0.3, 0.0, 0.0, 1.0)
	check(k.locked, "and so does the whole pedal")
	# Changing the setup on the move.
	k.place(0, 0, 0, 7.0)
	run(k, 1.0, 1.0, 1.0)
	var was := [k.u, k.v, k.r, k.delta]
	k.swap(KartSpecs.tuned(KartSetupResource.open("Pro_Racing_Kart")))
	check(was == [k.u, k.v, k.r, k.delta] and not k.sleeves, "another setup in the middle of a slide keeps the motion")
	run(k, 3.0, 0.3, 0.3)
	check(is_finite(k.u) and absf(out(k)) < 20.0, "and the kart grips again")

func _slides() -> void:
	# The throttle sets the angle.
	var held := []
	for gas: float in [0.5, 0.7, 1.0]:
		var k := _kart(_setup(1))
		k.place(0, 0, 0, 6.0)
		run(k, 3.0, 1.0, gas)
		held.append(out(k))
	check(held[1] > held[0] + 2.0 and held[2] > held[1] + 2.0, "more throttle, more angle: %d, %d, %d degrees" % held)
	for m in 3:
		var k := _kart(_setup(m))
		k.place(0, 0, 0, 6.0)
		run(k, 2.0, 1.0, 1.0)
		var from := out(k)
		var least := 90.0
		var most := 0.0
		for i in 120:
			run(k, 1.0 / 60, 1.0, 1.0)
			least = minf(least, out(k))
			most = maxf(most, out(k))
		check(least > 25.0 and most < 55.0 and k.speed() > 4.0 and k.speed() < 9.0 and k.delta < -0.25, "mode %d: holds %d to %d degrees on opposite lock, %d km/h" % [m + 1, least, most, k.speed() * 3.6])
		var t := 0.0
		while out(k) > -25.0 and t < 4.0:
			run(k, 1.0 / 60, -1.0, 1.0)
			t += 1.0 / 60
		check(t > 0.4 and t < 1.5, "mode %d: to the other side in %.1f s" % [m + 1, t])
		# Let go of: the tail floats back over a second or two, and the kart glides on more or less the way it was going.
		t = 0.0
		var way := k.yaw + atan2(k.v, k.u)
		var was := out(k)
		var jerk := 0.0
		while absf(out(k)) > 6.0 and t < 4.0:
			run(k, 1.0 / 60, 0.0, 0.8)
			t += 1.0 / 60
			jerk = maxf(jerk, absf(out(k) - was) * 60.0)
			was = out(k)
		way = rad_to_deg(k.yaw + atan2(k.v, k.u) - way)
		run(k, 1.5, 0.0, 0.8)
		check(t > 1.1 and t < 2.6 and jerk < 95.0 and absf(way) < 45.0 and absf(out(k)) < 4.0 and absf(k.r) < 0.15, "mode %d: let go, the tail floats back in %.1f s, never faster than %d degrees a second, and the way it goes changes %d degrees" % [m + 1, t, jerk, way])
	# Smooth all the way: the nose never turns in jerks. The video stays under 120 degrees a second nearly always.
	var k2 := _kart(_setup(1))
	k2.place(0, 0, 0, 6.0)
	var turns := 0
	var top := 0.0
	var hi := 0.0
	var lo := 999.0
	for i in 180:
		run(k2, 1.0 / 60, 1.0, 0.8)
		top = maxf(top, k2.r)
		if i < 90: continue
		hi = maxf(hi, k2.r)
		lo = minf(lo, k2.r)
	check(rad_to_deg(top) < 170.0 and rad_to_deg(hi - lo) < 20.0, "into a slide at %d degrees a second at most, then steady within %d" % [rad_to_deg(top), rad_to_deg(hi - lo)])
	# The other way: a little steering only draws the tail in, a flick or the handbrake turns the kart.
	var swung := []
	for c: Array in [[-0.25, 0.0], [-1.0, 0.0], [-1.0, 1.0]]:
		var k := _kart(_setup(1))
		k.place(0, 0, 0, 6.5)
		run(k, 2.0, 1.0, 0.8)
		var way := k.yaw + atan2(k.v, k.u)
		run(k, 0.4, c[0], 0.8 * (1.0 - c[1]), 0.0, c[1])
		run(k, 0.9, c[0], 0.8)
		swung.append(rad_to_deg(way - k.yaw - atan2(k.v, k.u)))
		swung.append(out(k))
	check(absf(swung[1]) < 10.0 and swung[3] < -20.0 and swung[5] < -15.0 and minf(swung[2], swung[4]) > swung[0] + 25.0, "the other way for 1.3 s: eased, it turns %d degrees with the tail still at %d; flicked %d, tail at %d; on the handbrake %d, tail at %d" % swung)
	# Handbrake entry, against the same bend without it.
	var got := []
	for hand: float in [0.0, 1.0]:
		var k := _kart(_setup())
		k.place(0, 0, 0, 7.0)
		run(k, 0.6, 0.5, 0.0, 0.0, hand)
		got.append(out(k))
	check(got[1] > got[0] + 12.0, "handbrake into a bend: %d degrees in place of %d" % [got[1], got[0]])
	# Diving in: thrown at a right-angle corner on full lock and full throttle, at any speed the kart goes round it and not on
	# into the far barrier, and then holds its radius for as long as the lock is held.
	for v: float in [6.0, 8.0, 10.0]:
		var k := _kart(_setup(1))
		k.place(0, 0, 0, v)
		var t := 0.0
		while k.yaw + atan2(k.v, k.u) < PI / 2 and t < 4.0:
			run(k, 1.0 / 60, minf(1.0, t * 3.0), 1.0)
			t += 1.0 / 60
		var ahead := k.px
		run(k, 0.8, 1.0, 1.0)
		var round := []
		for j in 4:
			var from := k.yaw + atan2(k.v, k.u)
			var gone := 0.0
			for i in 24:
				run(k, 1.0 / 60, 1.0, 1.0)
				gone += k.speed() / 60
			round.append(gone / (k.yaw + atan2(k.v, k.u) - from))
		check(ahead < 1.15 * v and round.max() < 7.0 and round.max() - round.min() < 1.5 and out(k) > 30.0, "dives in at %d km/h: round within %.1f m, then a radius of %.1f to %.1f m at %d degrees" % [v * 3.6, ahead, round.min(), round.max(), out(k)])
	# What keeps it off the inside of the corner: the brakes. At the same speed it then runs wider.
	var arc := []
	for foot: Array in [[1.0, 0.0, 0.0], [1.0, 0.45, 0.0], [0.0, 0.0, 1.0]]:
		var k := _kart(_setup(1))
		k.place(0, 0, 0, 8.0)
		run(k, 1.5, 1.0, 1.0)
		var from := k.yaw + atan2(k.v, k.u)
		var gone := 0.0
		var sq := 0.0
		for i in 24:
			run(k, 1.0 / 60, 1.0, foot[0], foot[1], foot[2])
			gone += k.speed() / 60
			sq += k.speed() / 24
		arc.append(gone / (k.yaw + atan2(k.v, k.u) - from))
		arc.append(sq * 3.6)
		arc.append(out(k))
	check(arc[6] > arc[0] * 1.15 and arc[4] < arc[1] - 3.0 and arc[5] > 25.0 and arc[8] > 25.0, "full lock: radius %.1f m at %d km/h, %d degrees; on the brake too %.1f m at %d km/h, %d degrees; on the handbrake %.1f m at %d km/h, %d degrees" % arc)
	# The dials.
	var dial := []
	for q: Array in [[100, 100], [200, 100], [100, 200], [100, 50], [50, 100]]:
		var k := _kart(_setup(1))
		k.set_drift(q[0], q[1])
		k.place(0, 0, 0, 10.0)
		run(k, 1.2, 1.0, 1.0)
		dial.append(rad_to_deg(k.yaw + atan2(k.v, k.u)))
		k.place(0, 0, 0, 3.0)
		run(k, 8.0, 0.0, 1.0)
		dial.append(k.u * 3.6)
	check(dial[3] > dial[1] + 1.0 and dial[4] > dial[0] + 10.0 and dial[6] < dial[0] - 10.0 and dial[9] < dial[1] - 3.0, "dials: turned %d degrees and %d km/h; power 200 %% %d and %d; grip 200 %% %d and %d; grip 50 %% %d and %d; power 50 %% %d and %d" % dial)
	# The grip dial never stops the slide, whichever way it is turned; the turning angle sets how far out it hangs and how tight it goes.
	var hold := []
	for q: Array in [[50, 50.0], [100, 50.0], [200, 50.0], [100, 30.0], [100, 60.0]]:
		var k := _kart(_setup(1, {"max_steering_angle_deg": q[1]}))
		k.set_drift(100.0, q[0])
		k.place(0, 0, 0, 7.0)
		run(k, 3.0, 1.0, 1.0)
		hold.append([out(k), k.speed() / absf(k.r), k.speed() * 3.6])
	check(hold.all(func(h: Array) -> bool: return h[2] > 18.0 and h[0] > 15.0) and hold[2][1] < hold[0][1] and hold[3][0] + 10.0 < hold[1][0] and hold[4][0] > hold[1][0] + 4.0 and hold[4][1] < hold[1][1] and hold[1][1] < hold[3][1], "grip 50, 100, 200 %%, then angle 30 and 60 degrees: slide, radius, km/h %s" % [hold.map(func(h: Array) -> String: return "%d/%.1f/%d" % h)])
	# What the assist does.
	var most := []
	for help: float in [0.0, 0.8]:
		var k := _kart(_setup(2, {"counter_steer_assist_strength": help}))
		k.place(0, 0, 0, 6.0)
		var w := 0.0
		for i in 240:
			run(k, 1.0 / 60, 1.0, 1.0)
			w = maxf(w, absf(out(k)))
		most.append(w)
	check(most[0] > 90.0 and most[1] < 60.0, "full lock, full throttle, mode 3: a spin without the assist (%d degrees), a slide with it (%d)" % most)

func _setups() -> void:
	for f: String in KartSetupResource.FILES:
		var s := KartSetupResource.open(f)
		var d := KartSpecs.tuned(s)
		check(s.title != "" and d.mass_kart > 50.0 and d.cg_h > 0.1, "%s: %s, %d degrees of lock, %d %% on the front" % [f, s.title, s.max_steering_angle_deg, s.front_weight * 100])
	var told := [0]
	var s := _setup()
	s.changed.connect(func() -> void: told[0] += 1)
	s.rear_sleeve_friction = 0.3
	s.power_mode = KartSetupResource.PowerMode.MODE_3
	check(told[0] == 2 and is_equal_approx(KartSpecs.tuned(s).sleeve_mu, 0.3), "a value changed by hand is told and used")

func _laps(id: String, mode: int, keys: bool) -> void:
	var tr := TrackData.load_file("res://assets/%s.json" % id)
	var k := _kart(_setup(mode), tr)
	var s0 := tr.n - 40
	k.place(tr.x[s0], tr.y[s0], tr.heading(s0), 2.0)
	var p := KartInputProvider.new()
	p.drift = true
	p.source = KartInputProvider.Source.KEYS if keys else KartInputProvider.Source.TOUCH
	var b := DriftBot.new()
	b.bold = not keys
	var late := []
	var score := DriftScore.new()
	var laps := -1
	var prev := s0
	var hits := 0
	var spins := 0
	var last_hit := -9.0
	var slid := 0.0
	var wide := 0.0
	var fast := 0.0
	var t := 0.0
	while t < 110.0:
		t += 1.0 / 60
		b.drive(k, tr)
		var key := b.steer
		if keys:
			# On or off, tapped often enough to come to about what is wanted.
			var soon := p._ks
			for w: Array in late: soon = move_toward(soon, w[0], (3.2 if w[0] != 0.0 else 1.95) / 60.0)
			key = 0.0
			if absf(b.steer) > 0.1 and (b.steer - soon) * signf(b.steer) > 0.05: key = signf(b.steer)
			elif (b.steer - soon) * signf(soon) < -0.35: key = -signf(soon)
		late.append([key, b.throttle, b.brake])
		var d: Array = late.pop_front() if late.size() > 11 else [0.0, 1.0, 0.0]
		p._keys.clear()
		if keys:
			if d[0] > 0: p._keys[KEY_RIGHT] = true
			if d[0] < 0: p._keys[KEY_LEFT] = true
			if d[1] > 0.5: p._keys[KEY_UP] = true
			if d[2] > 0.1: p._keys[KEY_DOWN] = true
		else:
			p.touch_steer = d[0]
			p.touch_throttle = d[1]
			p.touch_brake = d[2]
		p.update(1.0 / 60, k)
		k.steer = p.steer
		k.throttle = p.throttle
		k.brake = p.brake
		k.handbrake = p.handbrake
		k.advance(1.0 / 60)
		var a := absf(atan2(k.v, maxf(k.u, 0.1)))
		var sp := k.speed()
		fast = maxf(fast, sp)
		if sp > 2.5 and a > DriftScore.LEAST: slid += 1.0 / 60
		if sp > 2.5: wide = maxf(wide, a)
		if sp > 2.0 and a > 1.4: spins += 1
		if k.hit > 1.0:
			if t - last_hit > 0.6: hits += 1
			last_hit = t
		score.tick(k, 1.0 / 60, k.hit > 0.8)
		k.hit = 0.0
		if prev > tr.n * 0.8 and k.track_i < tr.n * 0.2: laps += 1
		prev = k.track_i
	score.finish()
	p.free()
	var per := score.total / (laps * tr.length) if laps > 0 else 0.0
	check(laps >= 1 and spins == 0 and hits <= 8 and slid > 40.0 and score.total > 400.0, "%s, mode %d, %s: %d laps in 110 s, %.0f s of it sliding, widest %d degrees, %d km/h at most, %d hits, %d points, %.1f a metre" % [tr.title, mode + 1, "keys" if keys else "thumb", laps, slid, deg(wide), fast * 3.6, hits, score.total, per])

func _points() -> void:
	var k := KartPhysicsSolver.new()
	k.setup(KartSpecs.all()[0])
	var s := DriftScore.new()
	var go := func(sec: float, slide: float, touched := false) -> float:
		var got := 0.0
		k.u = 8.0 * cos(slide)
		k.v = 8.0 * sin(slide)
		for i in roundi(sec * 60): got += s.tick(k, 1.0 / 60, touched)
		return got
	go.call(1.0, 0.4)
	check(absf(s.now - 41.6) < 1.0 and s.times == 1 and s.total == 0.0, "a second of sliding: %.1f points, not counted yet" % s.now)
	go.call(0.5, 0.0)
	go.call(1.0, -0.4)
	check(s.times == 2, "swung straight into the next slide: times %d" % s.times)
	var got: float = go.call(1.0, 0.0)
	check(got > 160.0 and s.total == got and s.now == 0.0, "back in line: %d points count" % got)
	go.call(1.0, 0.4)
	got = go.call(0.02, 0.4, true)
	check(got < 0.0 and s.total == s.best and s.now == 0.0, "touching a barrier loses the slide")
	go.call(20.0, 0.4)
	check(s.times == DriftScore.MOST, "at most times %d" % s.times)

func _init() -> void:
	var u := OS.get_cmdline_user_args()
	if u.is_empty() or "points" in u: _points()
	if u.is_empty() or "setups" in u: _setups()
	if u.is_empty() or "forces" in u: _forces()
	if u.is_empty() or "slides" in u: _slides()
	for id: String in ["indoor350", "home12"]:
		if u.is_empty() or id in u:
			for mode in 2:
				for keys: bool in [true, false]: _laps(id, mode, keys)
	print("%d failed" % fails)
	quit(1 if fails else 0)
