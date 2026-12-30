extends SceneTree
## godot --headless --path godot --fixed-fps 20 -s test/timeout.gd [-- 0|1]      track
## A crash that folds the barriers stops the race, the course is put back, and everybody starts again.
var fails := 0

func ok(c: bool, n: String, i := "") -> void:
	print(("  ok   " if c else "  FAIL ") + n + ("   " + i if i else ""))
	if not c: fails += 1

func _init() -> void:
	go()

func until(what: Callable, most: float) -> float:
	for i in int(most * 240):
		if what.call(): return i / 240.0
		await physics_frame
	return -1.0

func go() -> void:
	var args := OS.get_cmdline_user_args()
	var m: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(m)
	for i in 4: await process_frame
	for t: int in ([int(args[0])] if args else [0, 1]):
		m.menu.opt.track = t
		m.menu.opt.rivals = 2
		m.menu.opt.laps = 2
		m._go()
		m._barrier_weight(BarrierWorld.WEIGHT[3], false)
		m._barrier_push(BarrierWorld.PUSH[3], false)
		m._reset()
		m._count = 0.0
		var d: RaceDirector = m.director
		var w: BarrierWorld = m.world
		var tr: TrackData = m.track
		print(tr.title)
		await until(func() -> bool: return m.racers.all(func(q): return q.laps >= 0), 20.0)
		ok(not d.time_out and w.unsafe() < 0, "racing: no time out")
		# A light hit first: the row gives, the race goes on.
		var me: Racer = m.me
		me.put(20, 0.0)
		me.body.place(tr.x[20], tr.y[20], tr.heading(20) + 1.35)
		await physics_frame
		await physics_frame
		me.body.linear_velocity = me.body.global_basis.x * 4.0
		await until(func() -> bool: return d.time_out, 2.5)
		ok(not d.time_out and w.walls.any(func(b): return b.moved() > 0.3), "a light hit moves the row but does not stop the race")
		me.body.place(tr.x[20], tr.y[20], tr.heading(20) + 1.35)
		await physics_frame
		await physics_frame
		me.body.linear_velocity = me.body.global_basis.x * 20.0
		var took := await until(func() -> bool: return d.time_out, 4.0)
		ok(took >= 0.0, "a big crash calls a time out", "after %.1f s, %.1f m out of place" % [took, w.walls.map(func(b): return b.moved()).max()])
		for i in 8: await physics_frame
		ok(m.flags.posts.all(func(p): return p.kind == FlagControl.RED), "every marshal shows red")
		var before := {}
		took = await until(func() -> bool:
			for q in m.racers: before[q] = q.progress()
			return m._mending, 12.0)
		ok(took >= 0.0, "everybody stops, then the course is put back", "after %.1f s" % took)
		var near := INF
		var back := 0.0
		for q: Racer in m.racers:
			back = maxf(back, (before[q] - q.progress()) * tr.ds)
			ok(q.progress() <= before[q] + 2.0, "%s gains nothing" % q.title) if q.progress() > before[q] + 2.0 else null
			for o: Racer in m.racers:
				if o != q: near = minf(near, o.body.global_position.distance_to(q.body.global_position))
		ok(near > 3.0, "lined up with room between them", "%.1f m apart at least, moved back %.1f m at most" % [near, back])
		var stood: Array = m.racers.map(func(q): return q.body.global_position)
		took = await until(func() -> bool: return not m._mending, 6.0)
		ok(took >= 0.0 and w.walls.all(func(b): return b.moved() < 0.001 and b.collision_layer == BarrierWorld.PRIMARY and not b.freeze) and w.worn.is_empty(), "every barrier is back and as new", "in %.1f s" % took)
		var crept := 0.0
		for i in stood.size(): crept = maxf(crept, (stood[i] as Vector3).distance_to(m.racers[i].body.global_position))
		ok(crept < 0.05, "nobody moves meanwhile")
		took = await until(func() -> bool: return m._count <= 0.0, 5.0)
		ok(took > 2.0 and d.red == 0.0 and not d.time_out, "a countdown, and green")
		var was: Array = m.racers.map(func(q): return q.progress())
		m.demo = true
		await until(func() -> bool: return false, 8.0)
		m.demo = false
		var on := 0
		for i in was.size():
			if m.racers[i].progress() > was[i] + 15.0 / tr.ds: on += 1
		ok(on == was.size(), "the race goes on", "%d of %d under way after 8 s" % [on, was.size()])
		ok(not d.time_out, "without another time out")
		# Lined up behind the line again: a lap less, so that crossing it counts once.
		var q0: Racer = m.racers[1]
		q0.put(3, 0.0)
		await physics_frame
		await physics_frame
		var lap0 := q0.laps
		var p0 := q0.progress()
		q0.respot(-6.0)
		await physics_frame
		await physics_frame
		ok(q0.laps == lap0 - 1 and absf((p0 - q0.progress()) * tr.ds - 6.0) < 1.0, "back over the line takes the lap off again", "%.1f m back" % ((p0 - q0.progress()) * tr.ds))
		# Karts on both sides of the line when they line up: no lap lost, the order kept.
		for i in m.racers.size():
			var q: Racer = m.racers[i]
			q.put(12 - i * 8, 0.0)
			q.laps = 1 if 12 - i * 8 >= 0 else 0
		for i in 2: await physics_frame
		var prior: Array = m.racers.map(func(q): return q.progress())
		d.line_up()
		for i in 2: await physics_frame
		var lost := 0.0
		var order := true
		for i in m.racers.size():
			lost = maxf(lost, (prior[i] - m.racers[i].progress()) * tr.ds)
			if i > 0: order = order and m.racers[i].progress() < m.racers[i - 1].progress()
		ok(order and lost < 5.0 * m.racers.size(), "lined up across the line without losing a lap", "%.1f m back at most" % lost)
		# Restart in the middle of one.
		d.call_time_out(20)
		d.ready_to_mend = true
		await until(func() -> bool: return m._mending, 1.0)
		m._reset()
		ok(not m._mending and not d.time_out and w._mend < 0.0, "a restart in the middle of it starts afresh")
	print("%d failed" % fails)
	quit(1 if fails else 0)
