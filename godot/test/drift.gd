extends SceneTree
## godot --headless --path godot -s test/drift.gd
## Drift mode. The tail goes out as far as the steering asks and stays there; a person with keys or a thumb, a
## fifth of a second late, gets round both tracks sliding through the bends; and points are counted as they should be.
var fails := 0

func check(ok: bool, what: String) -> void:
	print(("ok    " if ok else "FAIL  ") + what)
	if not ok: fails += 1

func _kart(kind: int, tr: TrackData = null) -> KartPhysicsSolver:
	var k := KartPhysicsSolver.new()
	k.setup(KartSpecs.all()[kind], tr)
	k.set_feel(KartSpecs.TIERS.average.steering, KartSpecs.TIERS.average.grip)
	k.set_power(KartSpecs.TIERS.average.power)
	k.sleeves = true
	return k

## Right for four seconds, nothing for one, then left, on an open floor.
func _angle(kind: int, v0: float) -> void:
	var k := _kart(kind)
	k.place(0, 0, 0, v0)
	var p := KartInputProvider.new()
	p.drift = true
	p.source = KartInputProvider.Source.TOUCH
	p.touch_throttle = 1.0
	var most := 0.0
	var err := 0.0
	var n := 0
	var straight := 0.0
	for f in 60 * 9:
		var t := f / 60.0
		p.touch_steer = 1.0 if t < 4.0 else 0.0 if t < 5.0 else -1.0
		p.update(1.0 / 60, k)
		k.steer = p.steer
		k.throttle = p.throttle
		k.brake = p.brake
		k.advance(1.0 / 60)
		var out := -atan2(k.v, k.u)
		most = maxf(most, absf(out))
		if t > 1.0 and t < 4.0 or t > 6.0:
			err += absf(absf(out) - KartInputProvider.SLIDE)
			n += 1
		if t > 4.8 and t < 5.0: straight = maxf(straight, absf(out))
	p.free()
	check(err / n < 0.2 and most < 0.85 and straight < 0.15 and k.speed() > 2.5, "%s from %.1f m/s: slides at %.0f degrees, never beyond %.0f, straight again within a second (%.0f), %.1f m/s at the end" % [k.spec.name, v0, rad_to_deg(KartInputProvider.SLIDE - err / n), rad_to_deg(most), rad_to_deg(straight), k.speed()])

func _laps(id: String, kind: int, keys: bool) -> void:
	var tr := TrackData.load_file("res://assets/%s.json" % id)
	var k := _kart(kind, tr)
	var s0 := tr.n - 40
	k.place(tr.x[s0], tr.y[s0], tr.heading(s0))
	var p := KartInputProvider.new()
	p.drift = true
	p.source = KartInputProvider.Source.KEYS if keys else KartInputProvider.Source.TOUCH
	var late := []
	var score := DriftScore.new()
	var laps := -1
	var prev := s0
	var hits := 0
	var spins := 0
	var last_hit := -9.0
	var slid := 0.0
	var t := 0.0
	while t < 85.0:
		t += 1.0 / 60
		var sp := k.speed()
		var way := k.yaw + (atan2(k.v, maxf(k.u, 0.3)) if sp > 1.0 else 0.0)
		var far := 2.5 + sp * 0.7
		var look := (k.track_i + int(far / tr.ds)) % tr.n
		var o: float = tr.line_o[look] * 0.6
		var a := wrapf(atan2(tr.y[look] + tr.tx[look] * o - k.py, tr.x[look] - tr.ty[look] * o - k.px) - way, -PI, PI)
		# How hard the road turns, m/s2. Beyond 5 it takes a slide.
		var turn := 2.0 * sin(clampf(a, -1.4, 1.4)) / far * sp * sp
		var ask := turn / 5.0 * 0.35 if absf(turn) < 5.0 else signf(turn) * minf(1.0, 0.35 + (absf(turn) - 5.0) / 4.0 * 0.65)
		var top := 99.0
		for m in range(0, 20, 2):
			var v: float = tr.line_v[(k.track_i + int(m / tr.ds)) % tr.n] * 0.70
			top = minf(top, sqrt(v * v + 5.0 * maxf(0, m - 1.0)))
		var key := ask
		if keys:
			var soon := p._ks
			for w: Array in late: soon = move_toward(soon, w[0], (3.2 if w[0] != 0.0 else 1.95) / 60.0)
			key = 0.0
			if absf(ask) > 0.12 and (ask - soon) * signf(ask) > 0.05: key = signf(ask)
			elif (ask - soon) * signf(soon) < -0.35: key = -signf(soon)
		late.append([key, sp < top, sp > top + 1.5])
		var d: Array = late.pop_front() if late.size() > 11 else [0.0, true, false]
		p._keys.clear()
		if keys:
			if d[0] > 0: p._keys[KEY_RIGHT] = true
			if d[0] < 0: p._keys[KEY_LEFT] = true
		else:
			p.touch_steer = d[0]
		if d[1]: p._keys[KEY_UP] = true
		if d[2]: p._keys[KEY_DOWN] = true
		p.update(1.0 / 60, k)
		k.steer = p.steer
		k.throttle = p.throttle
		k.brake = p.brake
		k.advance(1.0 / 60)
		var out := absf(atan2(k.v, maxf(k.u, 0.1)))
		if sp > 3.0 and out > DriftScore.LEAST: slid += 1.0 / 60
		if sp > 2.0 and out > 1.2: spins += 1
		if k.hit > 1.0:
			if t - last_hit > 0.6: hits += 1
			last_hit = t
		score.tick(k, 1.0 / 60, k.hit > 0.8)
		k.hit = 0.0
		if prev > tr.n * 0.8 and k.track_i < tr.n * 0.2: laps += 1
		prev = k.track_i
	score.finish()
	p.free()
	check(laps >= 1 and spins == 0 and hits <= 8 and slid > 6.0 and score.total > 150.0, "%s, %s, %s: %d laps in 85 s, %.0f s of it sliding, %d hits, no spin, %d points" % [tr.title, k.spec.name, "keys" if keys else "thumb", laps, slid, hits, score.total])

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
	if u.is_empty() or "angle" in u:
		_points()
		for kind in 2:
			for v0: float in [5.5, 8.5]: _angle(kind, v0)
	for id: String in ["indoor350", "home12"]:
		if u.is_empty() or id in u:
			for kind in 2:
				for keys: bool in [true, false]: _laps(id, kind, keys)
	print("%d failed" % fails)
	quit(1 if fails else 0)
