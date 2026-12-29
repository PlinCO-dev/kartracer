extends SceneTree
## godot --headless --path godot --fixed-fps 20 -s test/director.gd
## Race control's rules, wall recovery and collision sound, each set up on purpose.
var fails := 0
var tr: TrackData
var field: Array[Racer] = []
var dir := RaceDirector.new()
var alerts: Array = []

func ok(c: bool, n: String, i := "") -> void:
	print(("  ok   " if c else "  FAIL ") + n + ("   " + i if i else ""))
	if not c: fails += 1

func _init() -> void:
	go()

func run(seconds: float, each := Callable()) -> void:
	for i in int(seconds * 240):
		await physics_frame
		if i % 4 == 0:
			dir.tick(1.0 / 60)
			if each.is_valid(): each.call()

func shove(q: Racer, speed: float) -> void:
	var h := q.body.solver.yaw
	q.body.linear_velocity = Vector3(cos(h), 0, sin(h)) * speed
	q.body.solver.axle_w = speed / q.body.solver._rr

## a into the back of b on the straight, v m/s faster.
func ram(a: Racer, b: Racer, v: float) -> void:
	b.put(30, 0.0)
	a.put(22, 0.0)
	await physics_frame
	await physics_frame
	shove(a, v)
	await run(1.2)

func go() -> void:
	await process_frame
	tr = TrackData.load_file("res://assets/home12.json")
	var hall := Hall.new()
	root.add_child(hall)
	hall.build(tr)
	var world := BarrierWorld.new()
	root.add_child(world)
	world.build(tr, hall)
	for n in 4:
		var q := Racer.new()
		root.add_child(q)
		q.setup(n, tr, 0)
		q.put(200 + n * 60, 0.0)
		field.append(q)
	root.add_child(dir)
	dir.watch(field)
	dir.alert.connect(func(t: String, _d: String, s: float, w: Racer) -> void: alerts.append([t, s, w]))
	await physics_frame
	var a := field[0]
	var b := field[1]

	await ram(a, b, 2.5)
	ok(dir.note(a).points == 0, "a gentle nudge is not an incident")
	for n in 3:
		await run(1.6)
		await ram(a, b, 9.0)
		if n < 2: ok(dir.note(a).points == n + 1 and dir.note(b).points == 0, "hit %d from behind: a point for the kart behind only" % (n + 1))
	ok(a.body.solver.torque_limit == 0.5 and alerts[-1][0] == "Speed cut" and alerts[-1][1] == 4.0, "third one brings the speed cut")
	await run(4.2)
	ok(a.body.solver.torque_limit == 1.0 and dir.note(a).points == 0, "and it ends after 4 s with a clean slate")

	# Side by side is not a rear-end.
	b.put(30, 1.3)
	a.put(30, -0.4)
	await run(0.1)
	a.body.linear_velocity += a.body.global_basis.z * 6.0
	await run(0.8)
	ok(dir.note(a).points == 0, "a side knock gives no points")

	# Stranded sideways.
	for q in field: q.put(200 + q.id * 60, 0.0)
	a.body.place(tr.x[30], tr.y[30], tr.heading(30) + 1.5)
	await run(1.5)
	ok(not a.body.ghost, "sideways for a moment is allowed")
	ok(dir.zones.size() > 0, "a stopped kart brings out a yellow")
	var z := dir.zones[0]
	ok(absf((z.y - z.x) - 24.0) < 0.01 and absf(a.at() - z.x - 18.0) < 0.01, "18 m before it to 6 m past it")
	b.put(30 - 24, 0.0)
	field[2].put(30 + 30, 0.0)
	dir.note(b).stopped = 0.0
	dir.note(field[2]).stopped = 0.0
	await run(0.05)
	ok(dir.in_yellow(b) and not dir.in_yellow(field[2]) and b.ai.yellow, "karts coming up to it are under yellow, those past it are not")
	await run(1.0)
	ok(a.body.ghost and a.body.collision_mask & 2 == 0 and a.body.collision_mask & 4 == 4, "ghosted after 2 s: passes karts, still meets walls")
	# A kart drives straight through.
	b.put(14, 0.0)
	await run(0.05)
	shove(b, 9.0)
	await run(1.4)
	ok(b.body.solver.track_i > 34 and b.body.solver.speed() > 7.0, "others drive through a ghost", "%.1f m/s" % b.body.solver.speed())
	await run(2.5)
	ok(a.body.ghost, "stays a ghost while it stands still")
	a.put(300, 0.0)
	b.put(300, 0.0)
	dir.ghost(b, "")
	await run(0.05)
	for i in 5:
		shove(a, 7.0)
		shove(b, 7.0)
		await run(0.2)
	ok(a.body.ghost, "never turns solid inside another kart")
	b.put(500, 0.0)
	await run(0.05)
	for i in 5:
		a.put(330, 0.0)
		await run(0.03)
		shove(a, 7.0)
		await run(0.25)
	ok(not a.body.ghost and a.body.collision_layer == 2, "solid again once moving and clear")

	var left := 0
	for m: MeshInstance3D in a.view.find_children("*", "MeshInstance3D", true, false):
		var sh := m.material_override as ShaderMaterial
		if sh and sh.shader and sh.shader.resource_path.ends_with("ghost.gdshader"): left += 1
	ok(left == 0, "and every part has its own paint back", "%d parts still see-through" % left)

	# Wrong way and pile-up.
	a.body.place(tr.x[20], tr.y[20], tr.heading(20) + PI)
	await run(0.05)
	shove(a, 3.0)
	await run(1.4)
	ok(a.body.ghost, "wrong way for 1.2 s is ghosted")
	for q in field: dir._solid(q)
	for q in 3: field[q].put(400 + q * 4, (q - 1) * 1.45)
	await run(1.9)
	ok(field[0].body.ghost or field[1].body.ghost or field[2].body.ghost, "three stopped together count as a pile-up")
	for q in field: dir._solid(q)

	# Recovery: nose against the wall, a rival gets itself going.
	for q in field: q.put(200 + q.id * 60, 0.0)
	var r := field[2]
	r.ai.field = [r]
	r.body.solver.set_feel(42.5, 52.5)
	r.body.solver.set_power(130.0)
	var i0 := 15
	r.body.place(tr.x[i0] - tr.ty[i0] * 2.35, tr.y[i0] + tr.tx[i0] * 2.35, tr.heading(i0) + 1.15)
	await run(9.0, func() -> void:
		r.ai.think(1.0 / 60)
		r.body.solver.steer = r.ai.steer
		r.body.solver.throttle = r.ai.throttle
		r.body.solver.brake = r.ai.brake
		if r.ai.throttle < 0.0: r.set_meta("backed", true))
	ok(r.body.solver.track_i > 40, "a rival nosed into the wall frees itself", "%d m on in 9 s%s" % [(r.body.solver.track_i - 15) / 2, ", after backing up" if r.has_meta("backed") else ""])
	r.put(20, 1.9)
	await run(0.05)
	r.ai.drive(r.body.solver, tr)
	r.ai.recovery.last_wall_normal = r.body.global_basis.z
	r.ai.recovery.wall_scrape_timer = 0.35
	r.ai.recovery._reverse = 0.0
	r.ai.throttle = 1.0
	r.ai.recovery.adjust(r.ai, 1.0 / 60)
	ok(r.ai.steer < -0.5 and r.ai.throttle == 0.55, "wall on the right: steers left on 55 % throttle")

	# Sound recipe.
	var s := KartCollisionAudio.new()
	s.on_barrier_impact(40.0, 0.0, "hdpe", Vector3.ZERO, Vector3.ZERO)
	ok(s.impact_env == 0.0, "a touch under 45 N s is silent")
	s.on_barrier_impact(600.0, 0.0, "hdpe", Vector3.ZERO, Vector3.ZERO)
	var loud := 0.0
	for i in 2000: loud = maxf(loud, absf(s.sample()))
	var later := 0.0
	for i in 15000:
		var v := absf(s.sample())
		if i > 12000: later = maxf(later, v)
	ok(loud > 0.4 and later < 0.01, "a hard hit knocks and dies away", "%.2f then %.3f" % [loud, later])
	s.smooth_scrape_speed = 10.0
	var e := 0.0
	for i in 20000: e += pow(s.sample(), 2)
	ok(sqrt(e / 20000) > 0.05 and sqrt(e / 20000) < 0.6, "scraping hisses", "rms %.2f" % sqrt(e / 20000))
	s.free()
	print("     log: ", dir.log.slice(0, 4))
	print("%d failed" % fails)
	quit(1 if fails else 0)
