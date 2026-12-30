extends SceneTree
## godot --headless --path godot --fixed-fps 20 -s test/wear.gd
## Barriers start clean, wear where and as hard as they are rubbed, and what is kept of it is let go again.
var fails := 0
var tr: TrackData
var world: BarrierWorld
var a: Racer

func ok(c: bool, n: String, i := "") -> void:
	print(("  ok   " if c else "  FAIL ") + n + ("   " + i if i else ""))
	if not c: fails += 1

func _init() -> void:
	go()

func marks() -> int:
	return world.walls.reduce(func(s: int, w: BarrierBlock) -> int: return s + (w.wear.total() if w.wear else 0), 0)

func scratch() -> int:
	var s := 0
	for w in world.walls:
		if w.wear:
			for q in range(1, w.wear._px.size(), 2): s += w.wear._px[q]
	return s

## Into the right-hand wall at an angle.
func rub(angle: float, v: float) -> void:
	var o := 1.3
	a.body.place(tr.x[16] - tr.ty[16] * o, tr.y[16] + tr.tx[16] * o, tr.heading(16) + angle)
	await physics_frame
	await physics_frame
	a.body.linear_velocity = Vector3(cos(a.body.solver.yaw), 0, sin(a.body.solver.yaw)) * v
	a.body.solver.axle_w = v / a.body.solver._rr
	for i in 300:
		a.body.solver.throttle = 0.0
		await physics_frame

func away() -> void:
	a.body.place(tr.x[300], tr.y[300], tr.heading(300))
	for i in 600: await physics_frame

func go() -> void:
	seed(5)
	await process_frame
	for file: String in ["home12", "indoor350"]:
		tr = TrackData.load_file("res://assets/%s.json" % file)
		var hall := Hall.of(tr)
		root.add_child(hall)
		hall.build(tr)
		hall.barriers()
		world = BarrierWorld.new()
		root.add_child(world)
		world.build(tr, hall)
		world.set_push(BarrierWorld.PUSH[0])
		world.set_weight(BarrierWorld.WEIGHT[1])   # so that the next rub finds the same barriers
		a = Racer.new()
		root.add_child(a)
		a.setup(0, tr, 0)
		await away()
		ok(world.worn.is_empty() and world.walls.all(func(w): return w.wear == null and w.look == null), tr.title + ": every barrier starts as new")
		await rub(0.22, 9.0)
		var light := marks()
		var thin := scratch()
		ok(light > 0, "a light rub leaves a mark", str(light))
		var there := world.walls.filter(func(w): return w.wear != null)
		ok(there.size() <= 8 and there.all(func(w): return absf(wrapf(tr.nearest(w.home.origin.x, w.home.origin.z) - 16, -tr.n / 2.0, tr.n / 2.0)) * tr.ds < 14.0), "only where the kart touched", "%d barriers" % there.size())
		var high := 0.0
		for w in there:
			for z in 40: high = maxf(high, w.wear.at((z - 20) * 0.06, 0.42).x)
		ok(high == 0.0, "at the height of a kart, not above")
		var last := light
		var grows := true
		for i in 4:
			await rub(0.22, 9.0)
			grows = grows and marks() > last
			last = marks()
		ok(grows, "every further rub adds to it", str(last))
		world.reset()
		ok(marks() == 0 and world.worn.is_empty(), "a restart makes them new")
		await rub(0.45, 13.0)
		ok(marks() > light * 1.25 and scratch() > thin * 1.5, "a hard hit marks more and scratches deeper", "marks %d against %d, scratches %d against %d" % [marks(), light, scratch(), thin])

		# Letting go.
		var pics: Array = world.walls.filter(func(w): return w.wear != null).map(func(w): return weakref(w.wear))
		await away()
		world.tidy()
		ok(world.worn.size() > 0, "fresh marks are kept")
		world.clock += BarrierWorld.TIDY + 1.0
		a.body.place(tr.x[20], tr.y[20], tr.heading(20))
		await physics_frame
		await physics_frame
		world.tidy()
		ok(world.worn.size() > 0, "also old ones, while a kart is next to them")
		await away()
		world.tidy()
		ok(world.worn.is_empty() and world.walls.all(func(w): return w.look == null and w.moved() < 0.002 and w.dents.is_empty()), "then old ones go, dents and all", "%d still worn, moved %.1f mm" % [world.worn.size(), world.walls.map(func(w): return w.moved()).max() * 1000])
		ok(pics.all(func(r): return r.get_ref() == null), "and nothing of them stays in memory")
		# Wear and tidy again and again: memory must not creep up.
		var count := []
		for i in 4:
			await rub(0.45, 13.0)
			await away()
			world.clock += BarrierWorld.TIDY + 1.0
			world.tidy()
			for q in 3: await process_frame
			count.append(int(Performance.get_monitor(Performance.OBJECT_COUNT)))
		ok(world.worn.is_empty() and count[3] <= count[0], "and memory does not creep up", str(count))
		# Far more hits than there is room for.
		for i in 200:
			var w: BarrierBlock = world.walls[i]
			w.last = world.clock - 200.0 + i * 0.5
			w.rubbed(1, w.home * Vector3(0, 0.15, 0.1), 30.0, 5.0, 0.5)
			w.mark(0.01)
			world.worn[w] = true
		world.tidy()
		ok(world.worn.size() <= BarrierWorld.WORN and world.worn.has(world.walls[199]) and world.walls[0].wear == null, "never more than %d, the oldest go first" % BarrierWorld.WORN, "%d kept, %.1f MB at most" % [world.worn.size(), BarrierWorld.WORN * BarrierWear.bytes() / 1e6])
		for q in [a, world, hall]: q.queue_free()
		await process_frame
	print("%d failed" % fails)
	quit(1 if fails else 0)
