extends SceneTree
## godot --headless --path godot -s test/contact.gd
## Karts against barriers, stacks, bollards and each other, in the real physics engine.
var fails := 0
var tr: TrackData
var hall: Hall
var world: BarrierWorld

func ok(c: bool, n: String, i := "") -> void:
	print(("  ok   " if c else "  FAIL ") + n + ("   " + i if i else ""))
	if not c: fails += 1

func _init() -> void:
	go()

func kart(kind := 0) -> KartContactSolver:
	var b := KartContactSolver.new()
	root.add_child(b)
	b.setup(KartSpecs.all()[kind], tr)
	b.solver.set_feel(42.5, 52.5)
	b.solver.set_power(130.0)
	return b

## Put a kart at a sample and offset, pointing off the track direction by turn, already moving.
func throw(b: KartContactSolver, i: int, o: float, turn: float, speed: float) -> void:
	b.place(tr.x[i] - tr.ty[i] * o, tr.y[i] + tr.tx[i] * o, tr.heading(i) + turn)
	await physics_frame
	await physics_frame
	var h := b.solver.yaw
	b.linear_velocity = Vector3(cos(h), 0, sin(h)) * speed
	b.solver.axle_w = speed / b.solver._rr

func ticks(n: int) -> void:
	for i in n: await physics_frame

func go() -> void:
	await process_frame
	tr = TrackData.load_file("res://assets/home12.json")
	hall = Hall.new()
	root.add_child(hall)
	hall.build(tr)
	world = BarrierWorld.new()
	root.add_child(world)
	world.build(tr, hall)
	await ticks(30)
	print("%d barriers, %d tyre stacks, %d bollards" % [world.walls.size(), world.stacks.size(), world.bollards.size()])
	ok(world.walls.size() == hall.blocks().size() and world.stacks.size() >= 4 and world.bollards.size() == 36, "obstacles in place")
	var still := 0.0
	for b in world.walls: still = maxf(still, b.moved())
	for b in world.homes: still = maxf(still, (b.global_position - world.homes[b].origin).length())
	ok(still < 0.002, "nothing moves by itself", "%.2f mm" % (still * 1000))

	# The engine must not change how a kart drives.
	var a := kart()
	a.place(tr.x[610], tr.y[610], tr.heading(610))
	var free := KartPhysicsSolver.new()
	free.setup(KartSpecs.all()[0], tr)
	free.set_feel(42.5, 52.5)
	free.set_power(130.0)
	free.place(tr.x[610], tr.y[610], tr.heading(610))
	await physics_frame
	for i in 900:
		for k in [a.solver, free]:
			k.throttle = 1.0
			k.steer = 0.10 * sin(i * 0.02)
		await physics_frame
		free.step()
	ok(Vector2(a.solver.px - free.px, a.solver.py - free.py).length() < 0.10 and absf(a.solver.u - free.u) < 0.05, "handling is the same with and without the engine", "%.1f mm apart after %.0f m at %.0f km/h" % [Vector2(a.solver.px - free.px, a.solver.py - free.py).length() * 1000, free.u * 1.9, free.u * 3.6])

	# Glancing blow along a straight wall.
	var hits := []
	a.barrier_impact.connect(func(imp: float, slide: float, m: String, _p: Vector3, n: Vector3) -> void: hits.append([imp, slide, m, n]))
	for side: float in [-1.0, 1.0]:
		hits.clear()
		await throw(a, 20, 1.6 * side, 0.22 * side, 13.0)
		a.solver.throttle = 0.0
		a.solver.steer = 0.0
		var most := 0.0
		var y := 0.0
		for i in 240:
			await physics_frame
			most = maxf(most, absf(wrapf(a.solver.yaw - tr.heading(a.solver.track_i), -PI, PI)) if i > 60 else 0.0)
			y = maxf(y, absf(a.position.y))
		var into: Vector3 = hits[0][3] if hits else Vector3.ZERO
		var out := Vector3(-tr.ty[24], 0, tr.tx[24]) * side
		ok(hits.size() > 0 and a.solver.speed() > 7.5 and most < 0.3 and y < 0.001 and into.dot(out) > 0.95, "glances off the %s wall and runs on" % ["left", "right"][int(side > 0)], "%.1f of 13 m/s left, worst angle %.0f deg, impulse %.0f N s" % [a.solver.speed(), rad_to_deg(most), hits.map(func(q): return q[0]).max() if hits else 0.0])

	# Head-on into a barrier, light, ordinary and heavy.
	var best := 0.0
	var gave := []
	var stays := []
	var folds := []
	for kg: float in [5.0, 20.0, 150.0]:
		world.reset()
		world.set_weight(kg)
		await throw(a, 20, 0.0, 1.35, 9.0)
		best = 0.0
		for i in 480:
			a.solver.throttle = 0.0
			await physics_frame
			for b in world.walls:
				if not b.sleeping: best = maxf(best, b.moved())
		gave.append(best)
		stays.append(world.walls.map(func(b): return b.moved()).max())
		folds.append(world.walls.map(func(b): return b.dents.map(func(d): return absf(d.z)).max() if b.dents else 0.0).max())
	var mm := func(l: Array) -> String: return " / ".join(l.map(func(q): return "%.0f" % (q * 1000)))
	ok(gave[0] > gave[1] and gave[1] > gave[2] and gave[2] > 0.1 and gave[0] < 0.95, "barriers give, the light ones most", "%s mm at 5 / 20 / 150 kg" % mm.call(gave))
	ok(stays[1] > 0.05 and stays[1] < gave[1], "spring back a little and stay shoved", "%s mm" % mm.call(stays))
	ok(folds[2] > folds[0] and folds[0] > 0.01, "and dent, the heavy ones most", "%s mm" % mm.call(folds))
	a.place(tr.x[300], tr.y[300], tr.heading(300))
	await ticks(720)
	ok(world.walls.all(func(b): return b.sleeping), "then lie still")
	world.reset()
	world.set_weight(BarrierWorld.WEIGHT[3])
	ok(world.walls.all(func(b): return b.moved() < 0.001 and b.dents.is_empty()), "a restart puts them back")

	# Bollard: folds, comes up again, does not steer the kart.
	var post: RigidBody3D = world.bollards[3]
	var j := tr.nearest(post.position.x, post.position.z)
	var off := tr.offset(post.position.x, post.position.z, j)
	var hp := tr.heading(j)
	var fwd := Vector3(cos(hp), 0, sin(hp))
	var from := post.position - fwd * 2.4 - Vector3(-fwd.z, 0, fwd.x) * 0.45 * signf(off)
	a.place(from.x, from.z, hp)
	await ticks(2)
	a.linear_velocity = fwd * 10.0
	a.solver.axle_w = 10.0 / a.solver._rr
	var bent := 0.0
	var line := 0.0
	var h0 := a.solver.yaw
	for i in 70:
		a.solver.throttle = 0.0
		await physics_frame
		bent = maxf(bent, post.global_basis.y.angle_to(Vector3.UP))
		line = maxf(line, absf(wrapf(a.solver.yaw - h0, -PI, PI)))
	await ticks(400)
	ok(bent > 0.5, "bollard folds under the kart", "%.0f deg" % rad_to_deg(bent))
	ok(post.global_basis.y.angle_to(Vector3.UP) < 0.05, "and stands up again")
	ok(line < 0.35, "without steering the kart", "%.0f deg of turn in all" % rad_to_deg(line))

	# Tyre stack.
	var st: RigidBody3D = world.stacks[0]
	j = tr.nearest(st.position.x, st.position.z)
	off = tr.offset(st.position.x, st.position.z, j)
	await throw(a, j - 8, off - 0.55 * signf(off), 0.0, 8.0)
	best = 0.0
	for i in 200:
		await physics_frame
		best = maxf(best, (st.global_position - world.homes[st].origin).length())
	ok(best > 0.02 and best < 0.52, "tyre stack shoves aside on its tether", "%.0f mm" % (best * 1000))

	# Kart into kart.
	var b2 := kart(1)
	var bumps := []
	a.kart_collision.connect(func(imp: float, slide: float, lp: Vector3, _o: Node3D) -> void: bumps.append([imp, slide, lp]))
	b2.place(tr.x[25], tr.y[25], tr.heading(25))
	await throw(a, 14, 0.0, 0.0, 9.0)
	var up := 0.0
	for i in 360:
		a.solver.throttle = 0.0
		await physics_frame
		up = maxf(up, maxf(absf(a.position.y), absf(b2.position.y)))
	ok(bumps.size() > 0 and b2.solver.u > 2.0 and a.solver.u < 6.5 and up < 0.001, "rear-ending shares the speed and nobody climbs", "%.1f and %.1f m/s after 9 and 0, impulse %.0f N s, hit at %s" % [a.solver.u, b2.solver.u, bumps.map(func(q): return q[0]).max() if bumps else 0.0, str(bumps[0][2].snappedf(0.01)) if bumps else ""])
	ok(bumps.size() > 0 and bumps[0][2].z < -0.5, "reported as a hit on the front bumper")

	# Laps by the line-follower against the real walls.
	b2.place(tr.x[300], tr.y[300], tr.heading(300))
	b2.queue_free()
	a.place(tr.x[615], tr.y[615], tr.heading(615))
	hits.clear()
	var bot := BotDriver.new()
	var laps := 0
	var prev := 615
	for i in 240 * 85:
		if i % 4 == 0:
			bot.drive(a.solver, tr)
			a.solver.steer = bot.steer; a.solver.throttle = bot.throttle; a.solver.brake = bot.brake
		await physics_frame
		if prev > 500 and a.solver.track_i < 100: laps += 1
		prev = a.solver.track_i
	ok(laps >= 3, "laps against the real walls", "%d in 85 s, %d touches" % [laps, hits.size()])

	# Ten karts at once.
	var field: Array[KartContactSolver] = [a]
	for n in 9: field.append(kart(n % 2))
	for n in 10: field[n].place(tr.line_x(n * 12 + 60), tr.line_y(n * 12 + 60), tr.heading(n * 12 + 60))
	var bots := field.map(func(_q): return BotDriver.new())
	var t0 := Time.get_ticks_usec()
	for i in 1200:
		if i % 4 == 0:
			for n in 10:
				bots[n].drive(field[n].solver, tr)
				field[n].solver.steer = bots[n].steer; field[n].solver.throttle = bots[n].throttle; field[n].solver.brake = bots[n].brake
		await physics_frame
	var each := Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1e6
	ok(field.all(func(q): return absf(q.solver.track_n) < 3.6), "ten karts stay on the track")
	print("     ten karts cost %.2f ms a tick here, %.0f%% of real time" % [each / 1000.0, each / 4166.7 * 100])
	print("%d failed" % fails)
	quit(1 if fails else 0)
