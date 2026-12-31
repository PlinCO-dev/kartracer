extends SceneTree
## godot --headless --path godot -s test/drift.gd
## Drift mode. Nothing steers, brakes or lifts for the driver; the motor beats the rear tyres; the handbrake locks
## the rear axle; and a person with a thumb or keys, reacting 0.15 s late, breaks the kart loose, holds an angle and
## links the bends of both halls near the middle of the track. Then the points.
var fails := 0
## How the made-up person drives: seconds looked ahead, firmness and calm of the hands, angles, speeds, gas, handbrake.
var thumb := {"a0": 0.5, "a1": 0.83, "ay": 4.71, "gas": 0.52, "hb": 0.16, "k1": 0.76, "kd": 0.25, "look": 0.68, "vmax": 6.75}
var fingers := {"a0": 0.53, "a1": 0.7, "ay": 3.85, "gas": 0.45, "hb": 0.13, "k1": 1.02, "kd": 0.34, "look": 0.65, "vmax": 6.23}

func check(ok: bool, what: String) -> void:
	print(("ok    " if ok else "FAIL  ") + what)
	if not ok: fails += 1

func _kart(kind: int, tr: TrackData = null) -> KartPhysicsSolver:
	var k := KartPhysicsSolver.new()
	k.setup(KartSpecs.all()[kind], tr)
	k.set_feel(KartSpecs.TIERS.average.steering, KartSpecs.TIERS.average.grip)
	k.set_power(KartSpecs.TIERS.average.power)
	k.set_drift(true)
	return k

func _hands(keys := false) -> KartInputProvider:
	var p := KartInputProvider.new()
	p.drift = true
	p.source = KartInputProvider.Source.KEYS if keys else KartInputProvider.Source.TOUCH
	return p

func _tick(p: KartInputProvider, k: KartPhysicsSolver) -> void:
	p.update(1.0 / 60, k)
	k.steer = p.steer
	k.throttle = p.throttle
	k.brake = p.brake
	k.handbrake = p.handbrake
	k.advance(1.0 / 60)

func _basics(kind: int) -> void:
	# What is asked for is what the kart gets, sliding or not.
	var k := _kart(kind)
	var p := _hands()
	k.place(0, 0, 0, 8.0)
	k.v = -4.0
	p.touch_steer = 0.5
	p.touch_throttle = 1.0
	var off := 0.0
	var ask := 0.0
	for f in 40:
		_tick(p, k)
		if f == 20: ask = p.steer
		if f > 20: off = maxf(off, absf(p.steer - ask) + absf(p.throttle - 1.0))
	check(off < 0.001 and ask > 0.4, "%s: sideways at full gas, steering and gas stay as the hands and foot have them" % k.spec.name)
	# The motor spins the rear wheels whenever it is told to.
	k = _kart(kind)
	k.place(0, 0, 0, 7.0)
	p.touch_steer = 0.0
	var over := 0.0
	for f in 60:
		_tick(p, k)
		over = maxf(over, k.axle_w * k._rr / k.u)
	check(over > 1.25, "%s: full gas at 25 km/h spins the rear wheels %.0f %% faster than the kart goes" % [k.spec.name, (over - 1.0) * 100.0])
	# The handbrake stops the axle and leaves the front wheels rolling. Left alone, the tail then comes right round.
	k = _kart(kind)
	k.place(0, 0, 0, 8.0)
	p.touch_throttle = 0.0
	p.touch_steer = 0.6
	p.touch_hand = true
	var stop := 9.0
	var out := 0.0
	for f in 70:
		_tick(p, k)
		if absf(k.axle_w) < 0.5: stop = minf(stop, f / 60.0)
		if f == 20: p.touch_hand = false
		if f == 27: p.touch_throttle = 0.6
		if k.speed() > 1.0: out = maxf(out, absf(atan2(k.v, k.u)))
	check(stop < 0.25 and out > 0.5, "%s: the handbrake locks the axle in %.2f s, and with no countersteer the tail swings out %.0f degrees" % [k.spec.name, stop, rad_to_deg(out)])
	p.free()

## Steered gently the angle changes slowly; a flick or the handbrake swings the kart at once.
func _steady(kind: int) -> void:
	var fastest := func(ease: float, far: float, hand: bool) -> float:
		var k := _kart(kind)
		k.place(0, 0, 0, 7.5)
		var was := 0.0
		var top := 0.0
		for f in 120:
			var t := f / 60.0
			k.throttle = 0.35
			k.steer = far * clampf((t - 0.5) / ease, 0.0, 1.0)
			k.handbrake = 1.0 if hand and t > 0.8 and t < 1.1 else 0.0
			if hand and t > 0.8 and t < 1.1: k.throttle = 0.0
			k.advance(1.0 / 60)
			var out := atan2(k.v, maxf(k.u, 0.1))
			top = maxf(top, absf(out - was) * 60.0)
			was = out
		return rad_to_deg(top)
	var calm: float = fastest.call(0.5, 0.5, false)
	var flick: float = fastest.call(0.1, 1.0, false)
	var hand: float = fastest.call(0.5, 0.5, true)
	check(calm > 22.0 and calm < 40.0 and flick > calm * 1.7 and hand > calm * 2.4, "%s: half lock turned in calmly changes the angle by %.0f degrees a second at most, a flick by %.0f, the handbrake by %.0f" % [KartSpecs.all()[kind].name, calm, flick, hand])

## The lever does what a real one does: the hand gets there first, the first part of the travel does nothing, and then
## the pressure follows the force.
func _lever() -> void:
	var k := _kart(0)
	k.place(0, 0, 0, 7.5)
	var settle := func(pull: float) -> void:
		k.handbrake = pull
		for f in 60: k._pull_lever()
	k.handbrake = 1.0
	var n := 0
	while k.lever == 0.0 and n < 100:
		k._pull_lever()
		n += 1
	var reach := n * KartPhysicsSolver.H
	var idle := 0.0
	while k.line_bar == 0.0 and n < 200:
		k._pull_lever()
		idle = k.lever
		n += 1
	while k.hand_torque() < 300.0 and n < 300:
		k._pull_lever()
		n += 1
	check(absf(reach - KartPhysicsSolver.REACH) < 0.01 and idle > 0.2 and n * KartPhysicsSolver.H < 0.2, "the hand takes %.2f s to the lever, %.0f %% of the travel is free, and the brake bites hard after %.2f s" % [reach, idle * 100, n * KartPhysicsSolver.H])
	settle.call(1.0)
	var full := k.hand_torque()
	var far := k.lever
	settle.call(0.5)
	var half := k.hand_torque()
	check(k.lever < far and half > 0.3 * full and half < 0.55 * full and absf(full - KartPhysicsSolver.HAND) < 60.0 and k.line_bar < 100.0 and far < 1.0, "pulled hard it gives %.0f N m, half as hard %.0f, at %.0f bar" % [full, half, k.line_bar])
	settle.call(0.0)
	check(k.lever == 0.0 and k.line_bar == 0.0 and k.hand_on == 1.0, "let go, it springs back and the brake is free, with the hand still there")
	for f in 60: k._pull_lever()
	check(k.hand_on == 0.0, "then the hand goes back to the wheel")

func _run(tr: TrackData, kind: int, keys: bool, m: Dictionary, secs := 80.0) -> Dictionary:
	var k := _kart(kind, tr)
	var p := _hands(keys)
	var top := PackedFloat64Array()
	var w := int(1.5 / tr.ds)
	for i in tr.n:
		var bend := absf(wrapf(tr.heading((i + w) % tr.n) - tr.heading(posmod(i - w, tr.n)), -PI, PI)) / (2 * w * tr.ds)
		top.append(minf(m.vmax, sqrt(m.ay / maxf(bend, 0.001))))
	for r in 2:
		for i in range(tr.n - 1, -1, -1): top[i] = minf(top[i], sqrt(top[(i + 1) % tr.n] ** 2 + 6.0 * tr.ds))
	var prev := tr.n - 60
	k.place(tr.x[prev], tr.y[prev], tr.heading(prev), 5.0)
	var late := []
	var score := DriftScore.new()
	var o := {"laps": -1, "slid": 0.0, "hits": 0, "spins": 0, "off": 0.0, "angle": 0.0, "points": 0.0, "longest": 0.0}
	var t := 0.0
	var pull := 0.0
	var pulled := -9.0
	var last := -9.0
	var spun := -9.0
	var now := 0.0
	var gone := 0.0
	var sum := 0.0
	while t < secs:
		t += 1.0 / 60
		var sp := k.speed()
		var out := -atan2(k.v, maxf(k.u, 0.1))
		var far: float = 2.2 + sp * m.look
		var j := (k.track_i + int(far / tr.ds)) % tr.n
		var to := wrapf(atan2(tr.y[j] - k.py, tr.x[j] - k.px) - k.yaw + out, -PI, PI)
		var path := (k.u * k.ay - k.v * k.ax) / maxf(sp * sp, 1.0)
		late.append([out, k.r - path, k._a * k.r / maxf(sp, 2.0), 2.0 * sin(clampf(to, -1.4, 1.4)) / far * sp * sp, sp, top[(k.track_i + int(sp * 0.35 / tr.ds)) % tr.n]])
		if late.size() < 10: late.append(late[-1])
		var d: Array = late.pop_front()
		var turn: float = d[3]
		var sliding: bool = absf(d[0]) > 0.17
		var aim := signf(turn) * lerpf(m.a0, m.a1, clampf((absf(turn) - 2.0) / 6.0, 0, 1)) if absf(turn) > 2.0 else 0.0
		var want := 0.0
		if sliding or absf(turn) > 2.5: 
			sum = clampf(sum + (aim - d[0]) * 0.8 / 60, -0.4, 0.4) if signf(aim) == signf(d[0]) else sum * 0.9
			want = -d[0] + d[2] + sum + m.k1 * (aim - d[0]) - m.kd * d[1]
		else: want = atan(1.05 * turn / maxf(sp * sp, 1.0)) * 1.2 - d[0]
		var gas := clampf((m.gas if sliding else 0.35) + 0.35 * (d[5] - d[4]), 0.0, 1.0)
		if pull <= 0.0 and absf(turn) > 3.5 and d[0] * signf(turn) < 0.12 and sp > 3.5 and t - pulled > 1.0:
			pull = m.hb
			pulled = t
		if pull > 0.0:
			pull -= 1.0 / 60
			want = signf(turn) * 0.5
			gas = 0.0
		want = clampf(want / k._smax, -1.0, 1.0)
		_drive(p, k, keys, want, gas, pull > 0.0)
		out = absf(atan2(k.v, maxf(k.u, 0.1)))
		var bump := k.hit > 0.8
		score.tick(k, 1.0 / 60, bump)
		k.hit = 0.0
		if sp > 3.0 and out > DriftScore.LEAST:
			o.slid += 1.0 / 60
			o.off += absf(k.track_n) / 60
			o.angle += out / 60
			now += 1.0 / 60
			gone = 0.0
			o.longest = maxf(o.longest, now)
		else:
			gone += 1.0 / 60
			if gone > 0.5: now = 0.0
		if bump:
			if t - last > 0.6: o.hits += 1
			last = t
		if sp > 1.5 and out > 1.4 or sp < 0.6 and t - spun > 2.0:
			o.spins += 1
			spun = t
			k.place(tr.x[k.track_i], tr.y[k.track_i], tr.heading(k.track_i), 3.0)
			late.clear()
		if prev > tr.n * 0.8 and k.track_i < tr.n * 0.2: o.laps += 1
		prev = k.track_i
	score.finish()
	p.free()
	o.points = score.total
	o.off /= maxf(o.slid, 0.1)
	o.angle = rad_to_deg(o.angle / maxf(o.slid, 0.1))
	return o

## An open floor, one long bend: how much of eight seconds the tail stays within 10 degrees of the angle meant.
func _hold(kind: int, keys: bool, m: Dictionary, aim: float) -> Dictionary:
	var k := _kart(kind)
	var p := _hands(keys)
	k.place(0, 0, 0, 7.5)
	var late := []
	var sum := 0.0
	var o := {"held": 0.0, "angle": 0.0, "spins": 0, "speed": 0.0}
	for f in 600:
		var t := f / 60.0
		var sp := k.speed()
		var out := -atan2(k.v, maxf(k.u, 0.1))
		var path := (k.u * k.ay - k.v * k.ax) / maxf(sp * sp, 1.0)
		late.append([out, k.r - path, k._a * k.r / maxf(sp, 2.0), sp])
		if late.size() < 10: late.append(late[-1])
		var d: Array = late.pop_front()
		if t > 0.8: sum = clampf(sum + (aim - d[0]) * 0.8 / 60, -0.5, 0.5)      # learns what this bend needs
		var want: float = clampf((-d[0] + d[2] + sum + m.k1 * (aim - d[0]) - m.kd * d[1]) / k._smax, -1.0, 1.0)
		var gas := clampf(m.gas + 0.35 * (7.0 - d[3]), 0.0, 1.0)
		var pull: bool = t > 0.2 and t < 0.2 + m.hb
		if t < 0.2 + m.hb:
			want = 0.7
			gas = 0.0
		_drive(p, k, keys, want, gas, pull)
		if t > 2.0:
			o.angle += out / 480
			o.speed += sp / 480
			if absf(out - aim) < 0.175: o.held += 1.0 / 480
		if sp > 1.0 and absf(out) > 1.4: o.spins = 1
	p.free()
	o.angle = rad_to_deg(o.angle)
	return o

## Thumb and foot as they are, or fingers tapping towards what is wanted.
func _drive(p: KartInputProvider, k: KartPhysicsSolver, keys: bool, want: float, gas: float, pull: bool) -> void:
	p._keys.clear()
	if keys:
		if want - p._ks > 0.12 and want > -0.1 or want > 0.6: p._keys[KEY_RIGHT] = true
		elif want - p._ks < -0.12 and want < 0.1 or want < -0.6: p._keys[KEY_LEFT] = true
		if gas > p._kt or gas > 0.9: p._keys[KEY_UP] = true
		if pull: p._keys[KEY_SPACE] = true
	else:
		p.touch_steer = want
		p.touch_throttle = gas
		p.touch_hand = pull
	_tick(p, k)

func _say(o: Dictionary) -> String:
	return "%d laps, %.0f s sliding at %.0f degrees, longest %.1f s, %.1f m from the middle, %d hits, %d spins, %d points" % [o.laps, o.slid, o.angle, o.longest, o.off, o.hits, o.spins, o.points]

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
	if u.is_empty() or "points" in u:
		_points()
		_lever()
		for kind in KartSpecs.all().size():
			_basics(kind)
			_steady(kind)
			for keys: bool in [false, true]:
				var o := _hold(kind, keys, fingers if keys else thumb, 0.6)
				check(o.held > (0.6 if keys else 0.85) and o.spins == 0, "%s, %s: asked for 34 degrees on an open floor, %.0f on average, within 10 of it %.0f %% of 8 s, at %.0f km/h" % [KartSpecs.all()[kind].name, "keys" if keys else "thumb", o.angle, o.held * 100.0, o.speed * 3.6])
	for id in 2:
		if u.is_empty() or str(id) in u:
			var tr := TrackStore.open(id)
			for kind in KartSpecs.all().size():
				for keys: bool in [false, true]:
					var o := _run(tr, kind, keys, fingers if keys else thumb)
					check(o.laps >= 1 and o.spins <= int(keys) and o.hits <= (4 if keys else 2) and o.slid > 30.0 and o.longest > 4.0 and o.off < (1.5 if keys else 1.0), "%s, %s, %s: %s" % [tr.title, KartSpecs.all()[kind].name, "keys" if keys else "thumb", _say(o)])
	print("%d failed" % fails)
	quit(1 if fails else 0)
