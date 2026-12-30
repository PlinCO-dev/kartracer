extends SceneTree
## godot --headless --path godot --fixed-fps 20 -s test/race.gd
## Ten rivals race for two minutes in the real physics engine. Add -- indoor350 for that track.
var fails := 0
func ok(c: bool, n: String, i := "") -> void:
	print(("  ok   " if c else "  FAIL ") + n + ("   " + i if i else ""))
	if not c: fails += 1

func _init() -> void:
	go()

func go() -> void:
	await process_frame
	var tr := TrackData.load_file("res://assets/%s.json" % ("indoor350" if "indoor350" in OS.get_cmdline_user_args() else "home12"))
	print("  ", tr.title)
	var hall := Hall.of(tr)
	root.add_child(hall)
	hall.build(tr)
	var world := BarrierWorld.new()
	root.add_child(world)
	world.build(tr, hall)
	var field: Array[Racer] = []
	for n in 10:
		var q := Racer.new()
		root.add_child(q)
		q.setup(n, tr, 0)
		if n == 0:
			# The player's place is taken by an ordinary driver.
			q.ai = AiDriver.new()
			q.ai.me = q
			q.ai.pace = 0.95
			q.ai.recovery = AiWallRecovery.new()
			q.ai.recovery.setup(q.body)
		q.body.solver.set_feel(42.5, 52.5)
		q.body.solver.set_power(130.0)
		field.append(q)
	var knocks := [0, 0, 0.0]
	for q in field:
		q.ai.field = field
		q.grid(q.id)
		q.body.kart_collision.connect(func(i: float, _s: float, _p: Vector3, _o: Node3D) -> void:
			if i > 40.0: knocks[0] += 1
			knocks[2] = maxf(knocks[2], i))
		q.body.barrier_impact.connect(func(i: float, _s: float, _m: String, _p: Vector3, _n: Vector3) -> void:
			if i > 100.0: knocks[1] += 1)
	var dir := RaceDirector.new()
	root.add_child(dir)
	dir.watch(field)
	var told := []
	dir.logged.connect(func(l: String) -> void: told.append(l))
	var haze := 0.0
	var best_of := [0.0, 0.0, 0.0]
	var stopped := []
	stopped.resize(10)
	stopped.fill(0.0)
	var out := 0.0
	var phys := 0.0
	var passes := 0
	var order: Array = field.map(func(q): return q.id)
	for f in 240 * 120:
		await physics_frame
		if f % 4 == 0:
			for q in field:
				q.ai.think(1.0 / 60)
				q.body.solver.steer = q.ai.steer
				q.body.solver.throttle = q.ai.throttle
				q.body.solver.brake = q.ai.brake
				q.tick(1.0 / 60, best_of)
				if f > 1200 and q.body.solver.speed() < 0.8: stopped[q.id] += 1.0 / 60
				out = maxf(out, absf(q.body.solver.track_n))
			dir.tick(1.0 / 60)
			for q in field:
				if q.body.ghost: haze += 1.0 / 60
		if f % 240 == 0:
			phys += Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS)
			var now := field.duplicate()
			now.sort_custom(func(a, b) -> bool: return a.progress() > b.progress())
			var ids: Array = now.map(func(q): return q.id)
			for n in 10:
				if ids[n] != order[n]: passes += 1
			order = ids
		if "-v" in OS.get_cmdline_user_args() and f % 2400 == 0:
			print(f / 240, "s ", field.map(func(q): return "%s %.0f u%.1f" % [q.title, q.progress(), q.body.solver.u]))
	for q in field:
		print("     %-5s laps %d  best %s  stopped %.1f s" % [q.title, q.laps, Hud.time_text(q.best), stopped[q.id]])
	ok(field.all(func(q): return q.laps >= 3), "everyone keeps lapping")
	ok(stopped.max() < 12.0, "nobody stays stuck", "longest standstill in all %.1f s" % stopped.max())
	ok(out < tr.wall + BarrierWorld.OUT, "nobody ends up behind the walls", "%.2f m" % out)
	ok(passes > 4, "places change", "%d place changes seen" % passes)
	ok(haze < 0.08 * 1200, "ghosting is the exception", "%.0f s of 1200 kart-seconds" % haze)
	ok(knocks[0] <= 24, "clean racing", "%d knocks over 40 N s in all" % knocks[0])
	print("     log, %d lines: " % told.size(), told.slice(0, 14))
	print("     %d kart knocks, hardest %.0f N s; %d wall hits over 100 N s" % [knocks[0], knocks[2], knocks[1]])
	print("%d failed" % fails)
	quit(1 if fails else 0)
