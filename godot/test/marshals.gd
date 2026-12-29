extends SceneTree
## godot --headless --path godot --fixed-fps 20 -s test/marshals.gd [-- cloth | rules | race]
## Marshals: where they stand, how the cloth behaves, which flag comes out when, and that rivals act on it.
var fails := 0
var tr: TrackData
var field: Array[Racer] = []
var dir: RaceDirector
var crew: FlagControl
var hall: Hall
var world: BarrierWorld
var hits := [0]

func ok(c: bool, n: String, i := "") -> void:
	print(("  ok   " if c else "  FAIL ") + n + ("   " + i if i else ""))
	if not c: fails += 1

func _init() -> void:
	go()

func go() -> void:
	await process_frame
	var want := OS.get_cmdline_user_args()
	if want.is_empty() or "cloth" in want: await cloth()
	if want.is_empty() or "rules" in want: await rules()
	if want.is_empty() or "race" in want: await race()
	print("%d failed" % fails)
	quit(1 if fails else 0)

func open(file: String, karts: int) -> void:
	tr = TrackData.load_file("res://assets/%s.json" % file)
	hall = Hall.of(tr)
	root.add_child(hall)
	hall.build(tr)
	world = BarrierWorld.new()
	root.add_child(world)
	world.build(tr, hall)
	dir = RaceDirector.new()
	root.add_child(dir)
	crew = FlagControl.new()
	root.add_child(crew)
	crew.director = dir
	field = []
	for n in karts:
		var q := Racer.new()
		root.add_child(q)
		q.setup(n + 1, tr, 0)
		q.body.solver.set_feel(42.5, 52.5)
		q.body.solver.set_power(130.0)
		q.put(200 + n * 40, 0.0)
		q.body.kart_collision.connect(func(i: float, _s: float, _p: Vector3, _o: Node3D) -> void:
			if i > 40.0: hits[0] += 1)
		field.append(q)
	for q in field: q.ai.field = field
	dir.watch(field)
	crew.place(tr, hall, false)
	await physics_frame
	await physics_frame

## drive: false keeps everyone where they are put.
func run(seconds: float, drive := true, each := Callable()) -> void:
	for f in int(seconds * 240):
		await physics_frame
		if f % 4: continue
		if drive:
			for q in field:
				q.ai.think(1.0 / 60)
				q.body.solver.steer = q.ai.steer
				q.body.solver.throttle = q.ai.throttle
				q.body.solver.brake = q.ai.brake
				q.tick(1.0 / 60, [0.0, 0.0, 0.0])
		dir.tick(1.0 / 60)
		crew.tick(1.0 / 60, true)
		if each.is_valid() and each.call(): return

func away(q: Racer, i: int, speed := 0.0) -> void:
	q.put(i, tr.line_o[posmod(i, tr.n)])
	var h := q.body.solver.yaw
	q.body.linear_velocity = Vector3(cos(h), 0, sin(h)) * speed
	q.body.solver.axle_w = speed / q.body.solver._rr

func cloth() -> void:
	for file: String in ["home12", "indoor350"]:
		var t := TrackData.load_file("res://assets/%s.json" % file)
		var h := Hall.of(t)

		root.add_child(h)
		h.build(t)
		var at := FlagControl.sites(t, h)
		var far := 0.0
		for i in at.size():
			far = maxf(far, wrapf((at[(i + 1) % at.size()][0] - at[i][0]) * t.ds, 0.0, t.length))
		ok(at.size() >= 6 and far < 75.0, t.title + ": a post at most every 75 m", "%d posts, longest gap %.0f m" % [at.size(), far])
		var near := 1e9
		for s in at:
			var o: float = (t.wall + FlagControl.OFF) * s[1]
			var p := Vector2(t.x[s[0]] - t.ty[s[0]] * o, t.y[s[0]] + t.tx[s[0]] * o)
			for q in t.n: near = minf(near, Vector2(t.x[q], t.y[q]).distance_to(p) - t.wall)
		ok(near > 1.1, "every stand is well behind the barriers", "%.2f m" % near)
		if file == "home12": hall = h
		else: h.queue_free()
	var m := Marshal.new()
	root.add_child(m)
	m.build(1, hall)
	var stretch := 0.0
	var fold := 1.0
	var clean := true
	for k in range(1, 9):
		for wave: bool in [true, false]:
			m.signal_flag(k, wave, 1.0, 7)
			for f in 200:
				m.step(1.0 / 60)
				if f < 90: continue
				for i in SignalFlag.COUNT:
					clean = clean and m.flag.p[i].is_finite()
				var ties := SignalFlag.links(m.flag.size)
				for i in ties[0].size():
					if ties[2][i] > 0.0:
						stretch = maxf(stretch, m.flag.p[ties[0][i]].distance_to(m.flag.p[ties[1][i]]) / ties[2][i])
			ok(m.flag.kind == k, "%s %s is up" % [FlagControl.TITLE[k].to_lower(), "waved" if wave else "held"])
			if not wave and k < 5:
				var a := m.flag.p[0]
				fold = minf(fold, a.distance_to(m.flag.p[SignalFlag.NX - 1]) / m.flag.size.x)
	ok(clean and stretch < 1.25, "the cloth holds together", "%.0f %% longest stretch" % (stretch * 100 - 100))
	ok(fold > 0.9, "a held flag is spread out", "%.0f %% of its width" % (fold * 100))
	m.signal_flag(4, true, 1.0)
	for f in 120: m.step(1.0 / 60)
	var lo := 1e9
	var hi := -1e9
	for f in 120:
		m.step(1.0 / 60)
		var tip := m.flag.stick * Vector3(0, SignalFlag.STICK, 0)
		lo = minf(lo, tip.z)
		hi = maxf(hi, tip.z)
	ok(hi - lo > 1.6, "waving sweeps from side to side", "%.1f m" % (hi - lo))
	m.queue_free()
	hall.queue_free()
	await process_frame

func rules() -> void:
	await open("home12", 5)
	var a := field[0]
	var b := field[1]
	crew.tick(1.0 / 60, false)
	ok(crew.posts[0].kind == FlagControl.GREEN and not crew.posts[0].waved, "green is ready at the line before the start")
	crew.tick(1.0 / 60, true)
	ok(crew.posts[0].kind == FlagControl.GREEN and crew.posts[0].waved, "and waved when the race is on")

	# A stopped kart: yellow waved at the post before it, held at the one before that.
	var spot := int((crew.posts[3].at + 30.0) / tr.ds)
	for i in 5: field[i].put(spot, 0.0 if i == 0 else 2.0)
	for q in field: if q != a: dir.ghost(q, "")
	var got := [false, false, false]
	await run(1.9, false, func() -> bool:
		var p := crew.posts
		if p[3].kind == FlagControl.YELLOW:
			got[0] = p[3].waved
			got[1] = p[2].kind == FlagControl.YELLOW and not p[2].waved
			got[2] = p[4].kind != FlagControl.YELLOW
		return false)
	ok(got[0] and got[1] and got[2], "yellow: waved just before the trouble, held one post earlier, none after it", str(got))
	b.put(int((crew.posts[3].at + 3.0) / tr.ds), 0.0)
	a.put(spot, 0.0)
	dir._solid(a)
	dir._solid(b)
	dir.note(b).stopped = 0.0
	var lifted := [false]
	await run(1.6, false, func() -> bool:
		lifted[0] = lifted[0] or b.ai.yellow
		return false)
	ok(lifted[0], "no passing from the waved yellow on")

	# Blocked track.
	dir.reset()
	crew.reset()
	for i in 5: field[i].put(200 + i * 6, 0.9 * (i % 2 * 2 - 1))
	var red := [false, false]
	await run(8.0, false, func() -> bool:
		if dir.red > 0.0:
			red[0] = red[0] or crew.posts.all(func(p): return p.kind == FlagControl.RED)
			red[1] = red[1] or field.all(func(q): return q.ai.stop_now)
		elif red[0]: return true
		return false)
	ok(red[0] and red[1], "four karts standing together: red at every post, everybody stops")
	ok(dir.red == 0.0 and field.all(func(q): return q.body.ghost), "then off again, with the stranded out of the way")

	# Black flag, driven.
	dir.reset()
	crew.reset()
	for i in 5: field[i].put(560 - i * 40 if i else 100, 0.0)
	away(a, 20, 6.0)
	a.ai.starting = false
	a.ai._join = 1.0
	dir.give_order(a, "black")
	var seq := []
	await run(32.0, true, func() -> bool:
		for p in crew.posts:
			if p.kind == FlagControl.BLACK and p.who == a and not "shown" in seq: seq.append("shown")
		if a.ai.pull_over and not "obeys" in seq: seq.append("obeys")
		if dir.note(a).serving and not "stopped" in seq: seq.append("stopped")
		if "stopped" in seq and dir.note(a).order == "" and not "free" in seq: seq.append("free")
		return "free" in seq and a.body.solver.u > 5.0)
	ok(seq == ["shown", "obeys", "stopped", "free"] and a.body.solver.u > 5.0, "black flag: shown with its number, pulls over, stops, carries on", str(seq))
	ok(absf(a.body.solver.torque_limit - 1.0) < 0.01, "with full power")
	for i in 3: dir._on_wall(900.0, 0.0, "tyres", Vector3.ZERO, Vector3.RIGHT, b)
	ok(dir.note(b).order == "mechanical", "three hard hits on the wall bring the mechanical flag")
	for q in field: q.queue_free()
	dir.queue_free()
	crew.queue_free()
	world.queue_free()
	hall.queue_free()
	await process_frame

func race() -> void:
	# A slow rival with a quick one a lap up behind it.
	for file: String in ["home12", "indoor350"]:
		await open(file, 2)
		var slow := field[0]
		var quick := field[1]
		for q in field:
			q.ai.starting = false
			q.ai._join = 1.0
			q.ai.skill = 1.0
			q.ai._next_slip = 999.0
		slow.ai.pace = 0.93
		slow.ai.nerve = 1.0
		quick.ai.pace = 0.99
		quick.ai.nerve = 0.2
		away(slow, 60, 6.0)
		away(quick, 44, 6.0)
		quick.laps = 3
		slow.laps = 2
		hits[0] = 0
		var time := [0.0, false, false]
		await run(40.0, true, func() -> bool:
			time[0] += 1.0 / 60
			for p in crew.posts:
				if p.kind == FlagControl.PASSING and p.who == slow and p.after == quick:
					time[1] = true
					time[2] = time[2] or p.waved
			return wrapf(quick.at() - slow.at(), -tr.length / 2, tr.length / 2) > 5.0)
		ok(time[1] and time[2], tr.title + ": the passing flag comes out for the slower kart, and is waved")
		ok(time[0] < 35.0, "and lets the other one by within about a lap", "after %.0f s" % time[0])
		ok(hits[0] == 0, "without touching")
		await run(3.0)
		ok(slow.ai.let_by == null, "then races on")
		for q in field: q.queue_free()
		dir.queue_free()
		crew.queue_free()
		world.queue_free()
		hall.queue_free()
		await process_frame

	# A whole short race.
	await open("home12", 5)
	for i in 5: field[i].grid(i)
	dir.laps = 2
	dir.reset()
	for i in 5: field[i].grid(i)
	var seen := {}
	await run(130.0, true, func() -> bool:
		var k := crew.posts[0].kind
		if not seen.has(k): seen[k] = field.map(func(q): return q.laps).max()
		return dir.finished.size() == 5)
	ok(seen.get(FlagControl.WHITE, -9) == 1, "white at the line for the last lap", str(seen))
	ok(seen.get(FlagControl.CHEQUERED, -9) == 2, "chequered when the winner is home")
	ok(dir.finished.size() == 5 and field.all(func(q): return q.ai.cool_down), "everybody finishes and slows down", "%d home" % dir.finished.size())
	var place := func() -> Array: return dir.finished.map(func(q): return q.title)
	var was: Array = place.call()
	await run(4.0)
	ok(place.call() == was, "places stay as they were at the line", str(was))
