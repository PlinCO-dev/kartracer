extends SceneTree
## godot --headless --path godot --fixed-fps 60 -s test/modes.gd [-- race|solo|parts]
## Plays the modes of the menu with a bot at the wheel: race with results, 1 v 1, time attack with its ghost and saved
## laps, drift, lap coach and its review, driving help, levels, the camera over the whole track.
var fails := 0
var m: Node

func ok(c: bool, n: String, i := "") -> void:
	print(("  ok   " if c else "  FAIL ") + n + ("   " + i if i else ""))
	if not c: fails += 1

func _init() -> void: go.call_deferred()

## The player's kart on the ordinary controls, with somebody else's hands on them.
func drive(sec: float, pace := 0.95, stop := Callable(), hands := true) -> float:
	var b := BotDriver.new()
	b.pace = pace
	for i in int(sec * 60):
		if stop.is_valid() and stop.call(): return i / 60.0
		b.drive(m.solver, m.track)
		m.input.source = KartInputProvider.Source.TOUCH
		m.input.touch_steer = b.steer if hands else 0.0
		m.input.touch_throttle = b.throttle if hands else 1.0
		m.input.touch_brake = b.brake if hands else 0.0
		await process_frame
	return sec

func start(mode: int, o := {}) -> void:
	m.menu.opt.mode = mode
	for q: String in o: m.menu.opt[q] = o[q]
	m.menu.turn_to("setup")
	m._go()

func go() -> void:
	var u := OS.get_cmdline_user_args()
	m = load("res://scenes/main.tscn").instantiate()
	root.add_child(m)
	for i in 4: await process_frame
	m.touch.set_process(false)
	if u.is_empty() or "parts" in u: await parts()
	if u.is_empty() or "race" in u: await race()
	if u.is_empty() or "solo" in u: await solo()
	print("%d failed" % fails)
	quit(1 if fails else 0)

func parts() -> void:
	# The coach on laps it can know the answer for.
	for id: String in ["indoor350", "home12"]:
		var tr := TrackData.load_file("res://assets/%s.json" % id)
		var p := LapBook.perfect(tr, 0, 0)
		var c := LapCoach.new()
		c.setup(tr, p)
		var a := c.analyse(p)
		ok(a.score == 100 and a.match == 100 and absf(a.lost) < 0.001 and a.turns.all(func(t): return t.notes[0][0] == "good"), id + ": the perfect lap scores 100")
		# Everything 10 % slower, and one touch of the barrier in turn 2.
		var s := LapTape.unpack(p.pack())
		s.rate = p.rate / 1.1
		s.time = p.time * 1.1
		for i in s.v.size(): s.v[i] /= 1.1
		var t2: Dictionary = tr.turns[1]
		var near := 0
		for i in s.x.size():
			if Vector2(s.x[i] - tr.x[int(t2.mid)], s.y[i] - tr.y[int(t2.mid)]).length() < Vector2(s.x[near] - tr.x[int(t2.mid)], s.y[near] - tr.y[int(t2.mid)]).length(): near = i
		s.hit[near] = 1
		a = c.analyse(s)
		var sum := 0.0
		var two := {}
		for t: Dictionary in a.turns:
			sum += t.lost
			if t.n == int(t2.n): two = t
		ok(absf(a.lost - p.time * 0.1) < 0.01 and a.score == 74, id + ": 10 % slower costs 26 points", str(a.score))
		ok(absf(sum - a.lost) < a.lost * 0.25, id + ": the turns add up to the lap", "%.2f of %.2f s" % [sum, a.lost])
		ok(two.notes[0][0] == "hit", id + ": it saw the touch in turn 2")
		ok(a.turns.all(func(t): return LapCoach.tip(t.notes[0], t, true).length() > 10), id + ": a tip for every turn")
	# Saved laps: one for each key, the best of twelve kept.
	var p := LapBook.perfect(TrackStore.open(0), 0, 0)
	for i in 14: LapBook.keep("k%d" % i, p)
	LapBook.keep("k5", p)
	ok(LapBook.best("k0") == null and LapBook.best("k13").time == p.time and LapBook._saved().size() == LapBook.MOST, "saved laps are limited to %d" % LapBook.MOST)
	Keep.write("laps", "")

func race() -> void:
	await start(GameMenu.RACE, {"track": 0, "rivals": 3, "level": 0, "laps": 0})
	ok(m.racers.size() == 10 and m.tower.visible and not m.panel.visible and m._count > 2.0, "race: ten karts on the grid, counting down")
	var easy: float = m.racers[1].ai.pace
	await start(GameMenu.RACE, {"level": 3, "rivals": 1})
	ok(m.racers.size() == 4 and m.racers[1].ai.pace > easy * 1.15, "expert rivals are faster than easy ones", "%.2f, %.2f" % [easy, m.racers[1].ai.pace])
	var met := {}
	for i in 8:
		await start(GameMenu.DUEL)
		met[m.racers[1].title] = true
		await process_frame
	ok(m.racers.size() == 2 and met.size() > 2, "1 v 1: one rival, not always the same", str(met.keys()))
	m._count = 0.0
	m.director.laps = 1
	await drive(60, 0.95, func() -> bool: return m.menu.page == "results")
	ok(not m.playing and m.menu.page == "results" and m.menu.results.rows.size() == 2, "results come up by themselves", "%s. %s" % [m.menu.result, m.menu._result.text])
	var at: float = m.me.progress()
	await drive(12, 0.95)
	ok(m.me.progress() > at + 50 and m.director.finished.size() == 2 and m.menu.results.rows[1].time.begins_with("+"), "the race runs on behind them", str(m.menu.results.rows.map(func(r): return r.time)))
	m.menu.carry_on.emit()
	ok(not m.playing, "nothing to carry on with")
	m.menu.again.emit()
	ok(m.playing and m._count > 2.0 and m.director.finished.is_empty() and m.me.laps == -1, "Race again starts over")
	m._count = 0.0
	await drive(3)
	m.solver.place(m.solver.px, m.solver.py, m.solver.yaw + PI)
	m.me.body.place(m.solver.px, m.solver.py, m.solver.yaw)
	m.touch.set_process(false)
	await drive(2.5, 0.95, Callable(), false)
	ok(m.hud.wrong, "wrong way is pointed out")

func solo() -> void:
	await start(GameMenu.ATTACK, {"track": 1, "ghost": 1, "assist": 0})
	ok(m.racers.size() == 1 and m._count == 0.0 and m.panel.visible and not m.tower.visible, "time attack: alone, rolling start")
	var took := await drive(12, 0.9, func() -> bool: return m.me.laps == 0)
	ok(took < 6.0 and not m.ghost.visible, "over the line, no ghost before the first lap", "%.1f s" % took)
	await drive(45, 0.9, func() -> bool: return m.me.laps == 1)
	var first: float = m.me.best
	ok(first > 0.0 and absf(LapBook.best(m._key()).time - first) < 0.002 and m.ghost.tape != null, "first lap saved and chased", "%.2f s" % first)
	ok(m.laps_done[0].x.size() > first * 29.0, "all of it on tape")
	await drive(6, 0.8)
	var g := Vector2(m.ghost._k.px - m.solver.px, m.ghost._k.py - m.solver.py).length()
	ok(m.ghost.visible and m.me.delta() > 0.1 and g > 1.0, "going slower: behind the ghost", "%+.2f s, %.1f m" % [m.me.delta(), g])
	await drive(45, 0.8, func() -> bool: return m.me.laps == 2)
	ok(m.me.best == first and m.panel.laps.size() == 2 and absf(LapBook.best(m._key()).time - first) < 0.002, "a slower lap does not replace it")
	m._rescue()
	await drive(50, 1.0, func() -> bool: return m.me.laps == 3)
	ok(m.panel.laps[-1] < 0.0, "a lap put back on track does not count")
	m._pause()
	ok(m.menu.page == "paused" and m.menu._reviews[0].visible, "laps can be reviewed")
	m.menu.turn_to("review")
	ok(m.menu.review.laps.size() == 2 and m.menu.review.lap.time == first and m.menu.review.a.lost > 0.5, "the review opens on the best lap", "%.2f s lost" % m.menu.review.a.lost)
	m._go()
	ok(m.me.best == LapBook.best(m._key()).time and m.ghost.tape != null, "next time the saved lap is there to chase")

	await start(GameMenu.COACH)
	ok(m.hall.line_mesh.visible and m.ghost.tape == m.coach.tape and m.me.versus_time > 0.0, "lap coach: line and perfect lap")
	var seen := {}
	await drive(50, 0.93, func() -> bool:
		seen[m.panel.cue] = true
		return m.me.laps == 1)
	ok(seen.size() == 4, "says brake, hold it and full power", str(seen.keys()))
	ok("score" in m.banner.title and "Turn" in m.banner.detail, "and gives a tip after the lap", m.banner.title + ": " + m.banner.detail)

	# Flat on the pedal the whole time: the help has to do the braking.
	var hits := [0]
	m.me.body.barrier_impact.connect(func(i: float, _s: float, _m: String, _p: Vector3, _n: Vector3) -> void:
		if i > 60.0: hits[0] += 1)
	var saved := 0.0
	for level in 3:
		await start(GameMenu.ATTACK, {"assist": level, "ghost": 0})
		hits[0] = 0
		if level == 1: saved = LapBook.best(m._key()).time
		var b := BotDriver.new()
		for i in 60 * 34:
			b.drive(m.solver, m.track)
			m.input.source = KartInputProvider.Source.TOUCH
			m.input.touch_steer = b.steer if level < 2 else 0.0
			m.input.touch_throttle = 1.0
			m.input.touch_brake = 0.0
			await process_frame
		if level == 0: ok(hits[0] > 0, "no help and never braking: into the barriers", "%d hits" % hits[0])
		else: ok(hits[0] == 0 and m.me.laps >= 1, ["", "help with braking gets round without braking", "help with steering gets round hands off"][level], "%d laps, %d hits" % [m.me.laps, hits[0]])
	ok(m.me.laps >= 1 and LapBook.best(m._key()).time == saved, "helped laps are not saved")
	m.menu.opt.assist = 0

	await start(GameMenu.DRIFT, {"runs": 0})
	ok(m.solver.sleeves and m.input.drift and m.director.laps == 1 and m.panel.gold > 1000 and m.solver.spec.power_mode == 2, "drift: the drift kart, sleeves on the rear tyres", "gold %d" % m.panel.gold)
	await drive(15, 0.8, func() -> bool: return m.me.laps == 0)
	ok(m.flags.off and not m.flags.visible and m.flags.shown(m.me) == FlagControl.NONE and m.banner.height() == 0.0 and m.world._stands.all(func(c): return c.disabled), "no marshals, flags or flag bar")
	ok(m.hud.drifting and m._drift_bar.visible, "the drift dials are beside the track, and a locked rear is not announced")
	m.menu._drift_dials.drift_grip[0][1].value = 150.0
	m.menu._drift_dials.drift_power[1][1].value = 80.0
	ok(m.solver.drift_grip == 150.0 and m.solver.drift_power == 80.0 and m.menu._drift_dials.drift_grip[1][1].value == 150.0, "both dials reach the kart")
	m.menu._drift_dials.drift_grip[0][1].value = 100.0
	m.menu._drift_dials.drift_power[0][1].value = 100.0
	m.menu._drift_dials.drift_angle[1][1].value = 60.0
	ok(absf(rad_to_deg(m.solver._smax) - 60.0) < 0.01 and absf(rad_to_deg(m.solver.lock_a) - 120.0) < 0.01, "60 degrees of turning angle reach the front wheels, and the steering wheel turns further for them")
	m.menu._drift_dials.drift_angle[0][1].value = 50.0
	# The menu stays the size it is, whatever the sliders say.
	m.menu.show_record("x")
	m.menu._drift_dials.drift_grip[0][1].value = 130.0
	ok(m.menu._record.text != "", "a line for the best score whether there is one or not")
	m.menu._drift_dials.drift_grip[0][1].value = 100.0
	# No time out: a barrier across the track stays until the kart has left it behind.
	var w: BarrierBlock = m.world.walls[0]
	for b: BarrierBlock in m.world.walls:
		if absf(wrapf(m.track.nearest(b.home.origin.x, b.home.origin.z) - m.solver.track_i - 40.0, -m.track.n / 2.0, m.track.n / 2.0)) < 6.0: w = b
	var wi: int = m.track.nearest(w.home.origin.x, w.home.origin.z)
	w.global_transform = w.home.translated(Vector3(-w.out.x, 0, -w.out.y) * 2.5)
	m.world._busy[w] = true
	for i in 3: await process_frame
	m.world.worn[w] = true
	ok(w.moved() > 2.0 and m.world.unsafe() >= 0, "a barrier stands in the lane")
	m.world.put_back(wi)
	m.world.put_back((wi + int(8.0 / m.track.ds)) % m.track.n)
	ok(w.moved() > 2.0, "it stays while the kart is in that section")
	m.world.put_back((wi + int(20.0 / m.track.ds)) % m.track.n)
	ok(w.moved() < 0.01 and not m.world.worn.has(w), "and is back once the kart has left it")
	w.global_transform = w.home.translated(Vector3(-w.out.x, 0, -w.out.y) * 2.5)
	m.world.worn[w] = true
	m._look_round = 1.0
	m._safe(0.0)
	m._look_round = 1.0
	m._safe(0.0)
	m._look_round = 1.0
	m._safe(0.0)
	ok(not m.director.time_out, "no time out in drift mode")
	m.world.put_back()
	# Everything by its own button: handbrake, power mode, and another setup while it slides.
	m.input._keys[KEY_SPACE] = true
	for i in 12: await process_frame
	ok(m.solver.handbrake > 0.9 and m.solver.locked, "Space pulls the handbrake")
	m.input._keys.clear()
	m.input.power_pressed.emit()
	ok(m.solver.spec.power_mode == 3 and m.solver.speed() > 1.0, "power mode changes on the move")
	m.setup.rear_sleeve_friction = 0.3
	ok(is_equal_approx(m.solver._smu, 0.3), "a value changed in the Inspector is felt at once")
	m.setup.rear_sleeve_friction = 0.45
	var was: float = m.solver.speed()
	m.input.setup_pressed.emit()
	ok(not m.solver.sleeves and m.solver._steer_ratio > 3.0 and absf(m.solver.speed() - was) < 0.01, "the rental grip kart takes over at the same speed")
	m.input.setup_pressed.emit()
	m.input.setup_pressed.emit()
	ok(m.solver.sleeves and m.setup_i == 0, "and round to the drift kart again")
	m.drift.now = 500.0
	m._knock = 2.0
	for i in 3: await process_frame
	ok(m.drift.now < 5.0 and m.panel._said.begins_with("Barrier"), "a barrier loses the slide")
	m.drift.total = 1234.0
	await drive(70, 0.7, func() -> bool: return m.menu.page == "results")
	ok(m.menu.page == "results" and LapBook.drift_best(LapBook.drift_key("home12", KartSetupResource.FILES[0], 1)) >= 1234 and "points" in m.menu._result.text, "run over, points kept", m.menu._result.text)
	await start(GameMenu.RACE)
	await process_frame                # the stands come back at the end of the frame
	ok(not m.solver.sleeves and not m.input.drift and m.ghost.tape == null and m.flags.visible and not m.flags.off and m.world._stands.all(func(c): return not c.disabled), "a race after it is on ordinary tyres")
	m._camera(3)
	for i in 3: await process_frame
	var v: Vector2 = root.get_visible_rect().size
	var inside := true
	for i in range(0, m.track.n, 10): inside = inside and Rect2(Vector2.ZERO, v).has_point(m.cam.unproject_position(Vector3(m.track.x[i], 0, m.track.y[i])))
	ok(inside and m.hud.dots.size() == m.racers.size(), "the last camera shows all of the track")
