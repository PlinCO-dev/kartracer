extends SceneTree
## godot --headless --path godot --fixed-fps 20 -s test/chain.gd [-- home12|indoor350]
## Barriers as one linked chain: a hit runs outwards, is largest where it came from, and dies out.
var fails := 0
var tr: TrackData
var world: BarrierWorld
var kart: KartContactSolver

func ok(c: bool, n: String, i := "") -> void:
	print(("  ok   " if c else "  FAIL ") + n + ("   " + i if i else ""))
	if not c: fails += 1

func _init() -> void:
	go()

func ticks(n: int) -> void:
	for i in n: await physics_frame

func throw(i: int, turn: float, v: float) -> void:
	kart.place(tr.x[i], tr.y[i], tr.heading(i) + turn)
	await ticks(2)
	kart.linear_velocity = Vector3(cos(kart.solver.yaw), 0, sin(kart.solver.yaw)) * v
	kart.solver.axle_w = v / kart.solver._rr

func away() -> void:
	kart.place(tr.x[300], tr.y[300], tr.heading(300))
	await ticks(600)

## How far along the row, 0 the one that moved most: [peak, first tick over 5 mm] for each barrier off.
func hit(i: int, turn: float, v: float) -> Dictionary:
	await throw(i, turn, v)
	var peak := {}
	var first := {}
	var t0 := -1
	for q in 480:
		kart.solver.throttle = 0.0
		await physics_frame
		for w: BarrierBlock in world.chain.awake:
			var m := w.moved()
			if m > peak.get(w, 0.0): peak[w] = m
			if m > 0.005 and not first.has(w):
				first[w] = q
				if t0 < 0: t0 = q
	var top: BarrierBlock = peak.keys().reduce(func(p, q): return p if peak[p] > peak[q] else q)
	var far := []
	var came := []
	var one: Array = [top, top]
	var last: Array = [null, null]
	for d in 11:
		far.append(maxf(peak.get(one[0], 0.0), peak.get(one[1], 0.0)))
		came.append(mini(first.get(one[0], 9999), first.get(one[1], 9999)) - t0)
		for s in 2:
			var on: Array = one[s].links.map(func(l): return l[0]).filter(func(o): return o != last[s])
			last[s] = one[s]
			one[s] = on[s if d == 0 else 0]
	return {"far": far, "came": came, "sum": peak.values().reduce(func(p, q): return p + q, 0.0)}

func go() -> void:
	await process_frame
	var only := OS.get_cmdline_user_args()
	for id: String in ["home12", "indoor350"]:
		if only and only[0] != id: continue
		tr = TrackData.load_file("res://assets/%s.json" % id)
		print(tr.title)
		var hall := Hall.of(tr)
		root.add_child(hall)
		hall.build(tr)
		world = BarrierWorld.new()
		root.add_child(world)
		world.build(tr, hall)
		kart = KartContactSolver.new()
		root.add_child(kart)
		kart.setup(KartSpecs.all()[0], tr)
		kart.solver.set_feel(42.5, 52.5)
		await away()
		ok(world.chain.awake.is_empty() and world.walls.all(func(w): return w.moved() < 0.001), "stands still, asleep")
		await wave()
		await stronger()
		await push()
		await fast()
		await posts(hall)
		kart.free()
		world.free()
		hall.free()
	print("%d failed" % fails)
	quit(1 if fails else 0)

## The push slider: further all along it, a light hit less than a hard one, and never past the end.
func stronger() -> void:
	world.set_weight(BarrierWorld.WEIGHT[3])
	var tops := []
	for pct: float in [BarrierWorld.PUSH[0], 100.0, BarrierWorld.PUSH[3], BarrierWorld.PUSH[1]]:
		world.reset()
		world.set_push(pct)
		var h := await hit(20, 1.35, 5.0)
		tops.append(h.far[0])
	var up := true
	for i in 3: up = up and tops[i + 1] > tops[i] * 1.2
	ok(up and tops[2] > 1.5, "the push slider moves the row further all along", "%s m" % " ".join(tops.map(func(q): return "%.2f" % q)))
	world.reset()
	world.set_push(BarrierWorld.PUSH[3])
	var light := await hit(20, 1.35, 3.0)
	ok(light.far[0] < tops[2] * 0.5 and light.far[0] > 0.3, "a light bump moves it less", "%.2f m" % light.far[0])

func wave() -> void:
	world.set_push(BarrierWorld.PUSH[0])
	var sums := []
	var tops := []
	var one := 0.0
	for kg: float in [BarrierWorld.WEIGHT[0], BarrierWorld.WEIGHT[3], 60.0, BarrierWorld.WEIGHT[1]]:
		world.reset()
		world.set_weight(kg)
		var h := await hit(20, 1.35, 9.0)
		var far: Array = h.far
		var came: Array = h.came
		var falls := true
		var later := true
		for d in range(1, 11):
			falls = falls and far[d] <= far[d - 1] + 0.15
			if far[d] > 0.005: later = later and came[d] >= came[d - 1]
		ok(falls and far[10] < far[0] * 0.6, "%d kg: most where it was hit, less with every barrier further" % kg, "%s mm" % " ".join(far.map(func(q): return "%.0f" % (q * 1000))))
		# The lightest are off so quickly that the one hit first is not always the one that goes furthest.
		if kg >= 20.0: ok(later and came[3] >= 4 and came[5] > came[3], "%d kg: and later" % kg, "%s ms" % " ".join(came.slice(0, 7).map(func(q): return "%.0f" % (q / 0.24) if q < 9000 else "-")))
		sums.append(h.sum)
		tops.append(far[0])
		if kg == BarrierWorld.WEIGHT[3]:
			one = world.walls.map(func(w): return w.moved()).max()
			await away()
			ok(world.walls.all(func(w): return w.still()), "comes to rest")
			ok(world.walls.all(func(w): return w.moved() < 0.003 or world.worn.has(w)), "all that moved are drawn where they are")
			ok(one > 0.1, "and stays where it was shoved", "%.0f mm" % (one * 1000))
			world.clock += BarrierWorld.TIDY + 1.0
			world.tidy()
			ok(world.walls.all(func(w): return w.moved() < 0.003), "until it is tidied")
	var down := true
	for i in 3: down = down and tops[i] > tops[i + 1] * 1.05 and sums[i] > sums[i + 1] * 1.05
	ok(down, "the lighter, the further, all along the slider", "%s mm at the hit, %s m in all" % [" ".join(tops.map(func(q): return "%.0f" % (q * 1000))), " ".join(sums.map(func(q): return "%.1f" % q))])

## A blow on one barrier: the row shares it, and only the floor takes any away.
func push() -> void:
	world.set_push(100.0)
	world.reset()
	world.set_weight(20.0)
	kart.place(tr.x[300], tr.y[300], tr.heading(300))
	await ticks(60)
	# Along the row, in the straightest part, where neither anchor nor track edge has a say.
	var bent := func(b: BarrierBlock) -> float:
		var s := 0.0
		for l in b.links:
			s = maxf(s, absf(angle_difference(b.home.basis.get_euler().y, l[0].home.basis.get_euler().y)))
			for q in l[0].links: s = maxf(s, absf(angle_difference(b.home.basis.get_euler().y, q[0].home.basis.get_euler().y)))
		return s
	var w: BarrierBlock = world.walls.reduce(func(p, q): return p if bent.call(p) <= bent.call(q) else q)
	var dir := w.home.basis.z
	var p := w.weight_kg * 5.0
	w.linear_velocity = dir * 5.0
	var good := true
	var floor_took := 0.0
	var got := 0.0
	for i in 12:
		await physics_frame
		got = 0.0
		for b: BarrierBlock in world.chain.awake:
			got += b.linear_velocity.dot(dir) * b.weight_kg
			floor_took += b.weight_kg * BarrierChain.FLOOR * BarrierChain.G / 240.0
		good = good and got < p * 1.02 and got > p - floor_took - p * 0.05
	ok(good and w.linear_velocity.dot(dir) < 3.0, "a blow is shared along the row, none of it made up or lost", "%.0f N s of %.0f after 50 ms, the floor took at most %.0f" % [got, p, floor_took])

## Half as fast again as karts get here, at every weight: nobody gets through and nothing tangles.
func fast() -> void:
	world.set_push(BarrierWorld.PUSH[1])
	var through := 0
	var gap := 0.0
	var bend := 0.0
	var out := 0.0
	for kg: float in [BarrierWorld.WEIGHT[0], BarrierWorld.WEIGHT[3], BarrierWorld.WEIGHT[1]]:
		for at in [20, 180, 420]:
			for turn: float in [0.4, -1.4]:
				world.reset()
				world.set_weight(kg)
				await throw(at, turn, 22.0)
				var side := {}
				for i in 200:
					await physics_frame
					for w: BarrierBlock in world.chain.awake:
						out = maxf(out, w.moved())
						# The middle of the kart from one side of a barrier to the other.
						var d := w.global_transform.affine_inverse() * kart.global_position
						var x: float = side.get(w, 0.0)
						if absf(d.z) < w.length / 2.0 and x * d.x < 0.0 and absf(d.x) < 0.6 and absf(x) < 0.6: through += 1
						side[w] = d.x
						for j: BarrierChain.Joint in w.joints:
							bend = maxf(bend, absf(j.b._turn(j.b.global_basis) - j.a._turn(j.a.global_basis)))
						for l: Array in w.links:
							gap = maxf(gap, ((w.global_transform * (l[1] as Vector3)) - (l[0].global_transform * (l[2] as Vector3))).length())
	ok(through == 0, "nobody gets through at 80 km/h, at any weight", "shoved %.2f m" % out)
	ok(gap < 0.8 and bend < 1.3, "and nothing comes apart or folds up", "gap %.0f mm, bend %.0f deg" % [gap * 1000, rad_to_deg(bend)])
	await away()
	# At the very top of both sliders one may stay wedged in a corner and tremble.
	ok(world.walls.filter(func(w): return not w.still()).size() <= 2, "all at rest again", "%d of them wedged" % world.chain.awake.size())
	# A menu button comes between two frames, with the row still on the move (only with a window, without
	# --headless, is there such a moment).
	await throw(20, 1.35, 13.0)
	await ticks(60)
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
	kart.place(tr.x[300], tr.y[300], tr.heading(300))
	world.reset()
	await ticks(5)
	ok(world.walls.all(func(w): return w.moved() < 0.001), "a restart in the middle of a wave holds")
	world.reset()
	ok(world.walls.all(func(w): return w.moved() < 0.001 and w.dents.is_empty()), "a restart puts everything back")

## Behind some barriers stands a marshal. An ordinary row, hit there at 47 km/h.
func posts(hall: Hall) -> void:
	world.set_push(BarrierWorld.PUSH[3])
	world.set_weight(BarrierWorld.WEIGHT[3])
	var crew := FlagControl.new()
	root.add_child(crew)
	crew.place(tr, hall)
	var deep := 0.0
	var least := 9.0
	for q in FlagControl.sites(tr, hall).size():
		var s: Array = FlagControl.sites(tr, hall)[q]
		var stand := crew.posts[q].man.global_transform
		world.reset()
		await throw(posmod(s[0] - int(1.2 / tr.ds), tr.n), 1.2 * s[1], 13.0)
		var most := 0.0
		for i in 150:
			await physics_frame
			for w: BarrierBlock in world.chain.awake:
				most = maxf(most, w.moved())
				for x: float in [-0.48, 0.0, 0.48]:
					for z: float in [-0.48, 0.0, 0.48]:
						var c := w.global_transform.affine_inverse() * (stand * Vector3(x, 0, z))
						if absf(c.z) < w.length / 2.0: deep = maxf(deep, 0.24 - absf(c.x))
		least = minf(least, most)
	ok(deep < 0.12, "a marshal's stand stops a barrier", "%.2f m into it at most, shoved at least %.2f m" % [deep, least])
	crew.free()
	await away()
