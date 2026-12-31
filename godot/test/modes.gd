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

## Space, the right bumper and the button on the screen: each locks the rear axle, and lets it go again.
func handbrake() -> void:
	for how: String in ["Space", "right bumper", "screen", "thumb slid up from the gas"]:
		await start(GameMenu.DRIFT, {"runs": 0})
		m.input.pads.pretend = {}
		m.touch.set_process(false)
		m.touch.visible = false
		await drive(1.6, 0.8)
		m.input.touch_throttle = 0.0
		m.input.touch_steer = 0.0
		m.touch.set_process(how != "Space" and how != "right bumper")
		var rolling: float = m.solver.axle_w
		var least := 99.0
		var act := func(down: bool) -> void:
			var e: InputEvent
			if how == "Space":
				e = InputEventKey.new()
				e.physical_keycode = KEY_SPACE
				e.pressed = down
			elif how == "right bumper":
				m.input.pads.pretend = {5: "Xbox Wireless Controller"}
				e = InputEventJoypadButton.new()
				e.device = 5
				e.button_index = JOY_BUTTON_RIGHT_SHOULDER
				e.pressed = down
			else:
				m.touch.visible = true
				e = InputEventScreenTouch.new()
				e.pressed = down
				e.position = m.touch._hand_rect().get_center() if how == "screen" else m.touch._rect_of(true).get_center()
				if down and how != "screen":
					m.touch._unhandled_input(e)
					e = InputEventScreenDrag.new()
					e.position = m.touch._hand_rect().get_center()
				m.touch._unhandled_input(e)
				return
			Input.parse_input_event(e)
		act.call(true)
		for i in 20:
			await process_frame
			least = minf(least, absf(m.solver.axle_w))
		act.call(false)
		var still: float = m.solver.u
		for i in 20: await process_frame
		ok(rolling > 20.0 and least < 0.5 and still > 2.0 and m.solver.handbrake == 0.0 and absf(m.solver.axle_w) > 5.0 and m.solver.brake == 0.0, "handbrake by %s locks the rear wheels and lets go" % how, "%.0f to %.1f rad/s, still rolling at %.1f m/s" % [rolling, least, still])
	m.input.pads.pretend = {}
	m.touch.set_process(false)

## The driver's right hand on the handbrake lever, and its elbow and wrist on the way there and back.
func arm() -> void:
	await start(GameMenu.DRIFT, {"runs": 2})
	var v: KartView = m.view
	ok(v.lever != null and is_equal_approx(v.lever.arm.rotation.z, HandLever.REST), "a drift kart has a handbrake lever")
	m.input.source = KartInputProvider.Source.TOUCH
	m.input.touch_steer = 0.0
	for i in 60: await process_frame
	v.rig.reset_info()
	var jump := 0.0
	var was := v.rig.hand_tf[1].origin
	var held := 9.0
	var back := 0.0
	for i in 110:
		m.input.touch_hand = i < 40
		await process_frame
		var h := v.rig.hand_tf[1].origin
		jump = maxf(jump, h.distance_to(was))
		was = h
		if i == 38:
			held = h.distance_to(v.lever.grip().origin)
			back = v.lever.arm.rotation.z - HandLever.REST
	m.input.touch_hand = false
	var home := (Basis(v.column.basis) * Basis(Vector3.BACK, -m.solver.wheel_a)) * Rim.point(v.rig.hold[1]) + v.column.position
	ok(held < 0.001 and back > 0.3 and jump < 0.09, "the right hand pulls it back", "%.0f degrees, hand moves %.0f mm a frame at most" % [rad_to_deg(back), jump * 1000])
	ok(was.distance_to(home) < 0.01 and v.rig.reach == 0.0, "and is back on the wheel afterwards")
	ok(v.rig.info.elbow_min > 5.0 and v.rig.info.rib > 0.0 and v.rig.info.hand < 0.01, "elbow, ribs and wrist stay as they should", "elbow %.0f to %.0f degrees, ribs %.0f mm clear, wrist off by %.1f mm" % [v.rig.info.elbow_min, v.rig.info.elbow_max, v.rig.info.rib * 1000, v.rig.info.hand * 1000])

## Drifting: no flags, no time out, the track as new behind the kart, and a new run for somebody who is stuck.
func repairs() -> void:
	await start(GameMenu.DRIFT, {"runs": 2})
	var w: BarrierWorld = m.world
	var tr: TrackData = m.track
	var near := func(i: int) -> BarrierBlock:
		var best: BarrierBlock = w.walls[0]
		for b in w.walls:
			if Vector2(b.home.origin.x - tr.x[i], b.home.origin.z - tr.y[i]).length() < Vector2(best.home.origin.x - tr.x[i], best.home.origin.z - tr.y[i]).length(): best = b
		return best
	var shove := func(b: BarrierBlock, by: Vector3) -> void:
		var xf := b.global_transform
		xf.origin += by
		b.global_transform = xf
		PhysicsServer3D.body_set_state(b.get_rid(), PhysicsServer3D.BODY_STATE_TRANSFORM, xf)
		b.fold(xf.origin, 0.1)
	# One beside the kart, shoved right into the lane.
	var here: BarrierBlock = near.call(m.solver.track_i)
	shove.call(here, -here.home.basis.x * 1.6)
	for i in 180: await process_frame
	ok(w.unsafe() >= 0 and here.moved() > 0.8 and not here.dents.is_empty(), "a barrier in the lane next to the kart stays where it is", "%.1f m out" % here.moved())
	ok(not m.director.time_out and m.director.red == 0.0 and m.director.zones.is_empty() and m.flags.posts.all(func(p) -> bool: return p.kind == FlagControl.NONE) and m.banner._flag == 0 and m.flags.posts.all(func(p) -> bool: return p.man == null or not p.man.flag.visible), "no time out and no flag, although it blocks the lane and the kart stands still")
	var i := posmod(m.solver.track_i + int(45.0 / tr.ds), tr.n)
	m.solver.place(tr.x[i], tr.y[i], tr.heading(i))
	m.me.body.place(tr.x[i], tr.y[i], tr.heading(i))
	for q in 150: await process_frame
	ok(here.moved() < 0.002 and here.dents.is_empty() and here.look == null and here.collision_layer == BarrierWorld.PRIMARY and not here.freeze and w._home.is_empty(), "left behind, it is back in its place, as new and solid")
	# Standing about is not being stuck; pushing against something that does not give is.
	m.drift.total = 50.0
	m.input.touch_steer = 0.0
	m.input.touch_brake = 0.0
	m.input.touch_throttle = 0.0
	for q in 60 * 5: await process_frame
	ok(m.drift.total == 50.0, "waiting for five seconds does not start the run again")
	shove.call(here, here.home.basis.x * 0.5)
	m.input.source = KartInputProvider.Source.TOUCH
	m.input.touch_throttle = 1.0
	m.me.body.axis_lock_linear_x = true
	m.me.body.axis_lock_linear_z = true
	var at := 0.0
	for q in 60 * 6:
		await process_frame
		if m.drift.total == 0.0: break
		m.me.body.place(tr.x[i], tr.y[i], tr.heading(i))
		at += 1.0 / 60
	m.me.body.axis_lock_linear_x = false
	m.me.body.axis_lock_linear_z = false
	m.input.touch_throttle = 0.0
	ok(at > 2.5 and at < 4.0 and m.drift.total == 0.0 and here.moved() < 0.002 and m.banner.title == "Stuck" and m.playing and m.solver.sleeves, "stuck for %.1f s: the track is reset and the run starts again" % at)
	var start_i: int = m.solver.track_i
	ok(absi(start_i - (tr.n - int(m.RUN_UP / tr.ds))) < 12, "from the start")
	# In a race the marshals are back.
	await start(GameMenu.RACE)
	for q in 30: await process_frame
	ok(not m.banner.quiet and not m.director.no_flags and m.flags.posts[0].kind != FlagControl.NONE and m.flags.posts.any(func(p) -> bool: return p.man and p.man.flag.visible), "a race has its flags")
	ok(m.view.lever == null, "and no handbrake lever")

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
	ok(m.solver.sleeves and m.input.drift and m.director.laps == 1 and m.panel.gold > 1000, "drift: sleeves on the rear tyres", "gold %d" % m.panel.gold)
	await handbrake()
	await arm()
	await repairs()
	await start(GameMenu.DRIFT, {"runs": 0})
	await drive(5, 0.8)
	m.drift.now = 500.0
	m._knock = 2.0
	for i in 3: await process_frame
	ok(m.drift.now < 5.0 and m.panel._said.begins_with("Barrier"), "a barrier loses the slide")
	m.drift.total = 1234.0
	await drive(70, 0.7, func() -> bool: return m.menu.page == "results")
	ok(m.menu.page == "results" and LapBook.drift_best(LapBook.drift_key("home12", 0, 1)) >= 1234 and "points" in m.menu._result.text, "run over, points kept", m.menu._result.text)
	await start(GameMenu.RACE)
	ok(not m.solver.sleeves and not m.input.drift and m.ghost.tape == null, "a race after it is on ordinary tyres")
	ok(m.input._feet() == 0.0 and KEY_SPACE in KartInputProvider.BRAKE and is_equal_approx(m.solver._izz, m.solver.spec.izz) and is_equal_approx(m.me.body.inertia.y, m.solver.spec.izz), "and is an ordinary kart again")
	m._camera(3)
	for i in 3: await process_frame
	var v: Vector2 = root.get_visible_rect().size
	var inside := true
	for i in range(0, m.track.n, 10): inside = inside and Rect2(Vector2.ZERO, v).has_point(m.cam.unproject_position(Vector3(m.track.x[i], 0, m.track.y[i])))
	ok(inside and m.hud.dots.size() == m.racers.size(), "the last camera shows all of the track")
