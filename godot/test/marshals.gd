extends SceneTree
## godot --headless --path godot --fixed-fps 20 -s test/marshals.gd [-- cloth | body | rules | race]
## Marshals: where they stand and how, how the cloth behaves, which flag comes out when, and that rivals act on it.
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
	if want.is_empty() or "body" in want: await body()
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
			if not wave:
				var a := m.flag.p[0]
				fold = minf(fold, a.distance_to(m.flag.p[SignalFlag.NX - 1]) / m.flag.size.x)
	ok(clean and stretch < 1.25, "the cloth holds together", "%.0f %% longest stretch" % (stretch * 100 - 100))
	ok(fold > 0.85, "a held flag is spread out", "%.0f %% of its width" % (fold * 100))
	m.signal_flag(4, true, 1.0)
	for f in 120: m.step(1.0 / 60)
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

func body() -> void:
	tr = TrackData.load_file("res://assets/home12.json")
	hall = Hall.of(tr)
	root.add_child(hall)
	hall.build(tr)
	var men: Array[Marshal] = []
	for i in 6:
		var m := Marshal.make()
		root.add_child(m)
		m.position.x = i * 5.0
		m.build(i + 1, hall)
		men.append(m)
	# Two and a half minutes of waiting.
	var a := men[0].body
	var bends := []
	var load := []
	var at := []                  # hips of each, once a second
	var shifts := []
	var side := signf(a._load)
	var last := -1.0
	var poses := {}
	var feet := 0.0
	var f0 := a.bone("foot0").origin
	var f1 := a.bone("foot1").origin
	var swell := Vector2(9, -9)
	var jump := 0.0
	var was := a.bone("hips").origin
	for f in 9000:
		for m in men: m.body.advance(1.0 / 60)
		poses[a._moves[0].pose] = true
		if f > 60: bends.append(a.elbow)
		if a._shift >= 1.0: load.append(maxf(a.load_right, 1.0 - a.load_right))
		if signf(a._load) != side:
			side = signf(a._load)
			if last >= 0.0: shifts.append(f / 60.0 - last)
			last = f / 60.0
		feet = maxf(feet, maxf(a.bone("foot0").origin.distance_to(f0), a.bone("foot1").origin.distance_to(f1)))
		jump = maxf(jump, a.bone("hips").origin.distance_to(was))
		was = a.bone("hips").origin
		swell = Vector2(minf(swell.x, a.breath), maxf(swell.y, a.breath))
		if f % 60 == 0: at.append(men.map(func(m): return m.body.bone("hips").origin.z))
	bends.sort()
	ok(bends[450] > 12.0 and bends[-450] < 28.0, "waiting: the flag arm hangs with a bent elbow", "%.0f to %.0f degrees" % [bends[450], bends[-450]])
	ok(load.min() > 0.585 and load.max() < 0.66, "one leg carries most of the weight", "%.0f to %.0f %%" % [load.min() * 100, load.max() * 100])
	ok(shifts.size() >= 5 and shifts.min() > 7.0 and shifts.max() < 20.0, "and it changes legs now and then", "every %.0f to %.0f s" % [shifts.min(), shifts.max()])
	ok(feet < 0.002 and jump < 0.002, "without sliding the feet or jerking", "%.1f mm, %.1f mm a frame" % [feet * 1000, jump * 1000])
	ok(swell.x < 0.02 and swell.y > 0.98, "breathing")
	ok(poses.has(str(MarshalCharacterController.Rest.VEST)) or poses.has(str(MarshalCharacterController.Rest.HEADSET)), "a hand goes to the vest or the headset", str(poses.keys()))
	ok(a.held == 2 and a.state == MarshalCharacterController.State.IDLE_WAITING, "with the yellow ready in the hand")
	var alike := 0.0
	for i in 6:
		for j in i:
			var x := at.map(func(q): return q[i])
			var y := at.map(func(q): return q[j])
			var mx: float = x.reduce(func(p, q): return p + q) / x.size()
			var my: float = y.reduce(func(p, q): return p + q) / y.size()
			var s := Vector3.ZERO
			for q in x.size(): s += Vector3((x[q] - mx) * (y[q] - my), (x[q] - mx) ** 2, (y[q] - my) ** 2)
			alike = maxf(alike, s.x / sqrt(s.y * s.z))
	ok(alike < 0.8, "six marshals do not move in step", "%.2f at most" % alike)

	# Eyes on a kart going by, eyes before head.
	var early := 0
	var frames := 0
	for f in 180:
		a.watch(PackedVector3Array([Vector3(22.0 - f * 0.12, 0.3, 3.0)]))
		a.advance(1.0 / 60)
		if f > 100:
			frames += 1
			if a.gaze.x < a.facing.x: early += 1
	ok(a.facing.x < -0.75 and early > frames * 0.95, "the head follows a kart, behind the eyes", "%.0f degrees round" % -rad_to_deg(a.facing.x))
	a.watch(PackedVector3Array())
	for f in 120: a.advance(1.0 / 60)
	ok(absf(a.facing.x) < 0.4, "and goes back up-track")

	# From waiting to waving.
	var m := men[0]
	m.signal_flag(FlagControl.YELLOW)
	var t := 0
	while a.state != MarshalCharacterController.State.FLAGGING and t < 200:
		m.step(1.0 / 60)
		t += 1
	ok(t / 60.0 >= 0.25 and t / 60.0 <= 0.42, "the yellow is up at once", "%.2f s" % (t / 60.0))
	for f in 90: m.step(1.0 / 60)
	var path := []
	var turn := [0.0, 0.0]
	var qu := a.bone("upper1").basis
	var qf := a.bone("fore1").basis
	var tip := 0.0
	for f in 240:
		m.step(1.0 / 60)
		path.append(Vector3(sin(a.phase), a.stick.origin.z, a.stick.origin.y))
		var u := a.bone("upper1").basis
		var w := a.bone("fore1").basis
		turn[0] += (qu.inverse() * u).get_rotation_quaternion().get_angle()
		turn[1] += ((qf.inverse() * w)).get_rotation_quaternion().get_angle()
		qu = u
		qf = w
		tip = maxf(tip, a.tip_velocity.length())
	var ups := 0
	var across := 0
	for i in range(2, path.size()):
		if (path[i].z - path[i - 1].z) * (path[i - 1].z - path[i - 2].z) < 0.0: ups += 1
		if (path[i].y - path[i - 1].y) * (path[i - 1].y - path[i - 2].y) < 0.0: across += 1
	ok(absf(float(ups) / across - 2.0) < 0.35, "waving is a figure of eight: twice up and down for once across", "%d and %d turns" % [ups, across])
	ok(turn[1] > turn[0] * 1.2, "the forearm does more of it than the shoulder", "%.1f to 1" % (turn[1] / turn[0]))
	ok(tip > 4.0 and tip < 15.0, "end of the stick", "%.1f m/s" % tip)

	# Every flag, on either hand of the track, against the barrier in front of the middle of the stand.
	var low := 9.0
	for s: float in [-1.0, 1.0]:
		a.track_side = s
		for k in range(1, 9):
			for wave: bool in [true, false]:
				m.signal_flag(k, wave, 1.0, 7)
				a.point_at = m.global_position + Vector3(8, 0, s * 6)
				for f in 150:
					m.step(1.0 / 60)
					var pts := Array(m.flag.p) + [m.flag.stick * Vector3(0, SignalFlag.STICK, 0), a.grip[0].origin + m.position, a.grip[1].origin + m.position]
					for q: Vector3 in pts:
						if (q.z - m.position.z) * s > FlagControl.OFF - 0.45: low = minf(low, q.y + Marshal.LIFT)
	ok(low > 0.6, "no flag comes down onto the barrier", "%.2f m above the floor at the lowest" % low)
	m.signal_flag(FlagControl.PASSING, false)
	for f in 200: m.step(1.0 / 60)
	var arm := (a.stick.origin - a.bone("upper1").origin).normalized()
	var up := rad_to_deg(asin(arm.y))
	ok(up > 42.0 and up < 62.0 and a.tip_velocity.length() < 0.35, "the passing flag is held out still, arm up", "%.0f degrees" % up)
	ok(a._d.all(func(q): return q.is_finite()), "every joint is sound")

	# Where they really stand: nothing they hold goes through a barrier, their own lane's or another's.
	for file: String in ["home12", "indoor350"]:
		var t2 := TrackData.load_file("res://assets/%s.json" % file)
		var h2 := Hall.of(t2)
		root.add_child(h2)
		h2.build(t2)
		var c2 := FlagControl.new()
		root.add_child(c2)
		c2.place(t2, h2)
		var gap := 9.0
		for p in c2.posts:
			for k in [0, FlagControl.YELLOW, FlagControl.BLACK]:
				p.man.signal_flag(k, k == FlagControl.YELLOW, 1.0, 7 if k == FlagControl.BLACK else 0)
				for f in 130:
					p.man.step(1.0 / 60, false)
					if f % 5: continue
					for q: Vector3 in Array(p.man.flag.p) + [p.man.flag.stick.origin, p.man.flag.stick * Vector3(0, SignalFlag.STICK, 0)]:
						if q.y > 0.62: continue
						for i in range(0, t2.n, 2):
							gap = minf(gap, Vector2(t2.x[i], t2.y[i]).distance_to(Vector2(q.x, q.z)) - t2.wall)
		ok(gap > 0.5, t2.title + ": flags held low stay behind the barriers", "%.2f m from the face" % gap)
		c2.queue_free()
		h2.queue_free()

	# The same body on other skeletons.
	for style in ["godot", "mixamo"]:
		var sk := other(style)
		root.add_child(sk)
		var c := MarshalCharacterController.new()
		root.add_child(c)
		c.random_seed = 5
		var found := c.setup(sk)
		ok(found, style + " skeleton: bones found")
		if not found: continue
		var off := 0.0
		for k in [0, 2, 4]:
			c.show_flag(k, k == 2)
			for f in 150:
				c.advance(1.0 / 60)
				for n in 2:
					var foot: int = c._b["foot%d" % n]
					off = maxf(off, sk.get_bone_global_pose(foot).origin.distance_to(c.bone("foot%d" % n).origin))
					off = maxf(off, sk.get_bone_global_pose(c._b["hand%d" % n]).origin.distance_to(c.bone("hand%d" % n).origin))
		var head := sk.get_bone_global_pose(c._b.head).origin
		ok(off < 0.01 and head.y > 1.35, "hands and feet end up where they should", "%.1f mm off, head at %.2f m" % [off * 1000, head.y])
		ok(c.bone("hand1").origin.y > 1.6, "and the flag arm goes up")
		sk.queue_free()
		c.queue_free()
	for q in men: q.queue_free()
	hall.queue_free()
	await process_frame

## A bare T-pose with somebody else's bone names, facing z.
func other(style: String) -> Skeleton3D:
	var sk := Skeleton3D.new()
	var mix := style == "mixamo"
	var add := func(n: String, parent: String, at: Vector3) -> void:
		var pre := "mixamorig_" if mix else ""
		var i := sk.add_bone(pre + n)
		if parent:
			var j := sk.find_bone(pre + parent)
			sk.set_bone_parent(i, j)
			var g := sk.get_bone_global_rest(j)
			sk.set_bone_rest(i, g.affine_inverse() * Transform3D(Basis(Vector3(0.3, 0.5, 0.8).normalized(), i * 0.7), at))
		else:
			sk.set_bone_rest(i, Transform3D(Basis(), at))
	add.call("Hips", "", Vector3(0, 0.95, 0))
	add.call("Spine", "Hips", Vector3(0, 1.05, 0))
	add.call("Spine1" if mix else "Chest", "Spine", Vector3(0, 1.18, 0))
	add.call("Spine2" if mix else "UpperChest", "Spine1" if mix else "Chest", Vector3(0, 1.30, 0))
	var top := "Spine2" if mix else "UpperChest"
	add.call("Neck", top, Vector3(0, 1.48, 0))
	add.call("Head", "Neck", Vector3(0, 1.56, 0.02))
	for s in ["Left", "Right"]:
		var x := 1.0 if s == "Left" else -1.0
		add.call(s + "Shoulder", top, Vector3(0.03 * x, 1.44, 0))
		add.call(s + ("Arm" if mix else "UpperArm"), s + "Shoulder", Vector3(0.18 * x, 1.43, 0))
		add.call(s + ("ForeArm" if mix else "LowerArm"), s + ("Arm" if mix else "UpperArm"), Vector3(0.46 * x, 1.43, 0))
		add.call(s + "Hand", s + ("ForeArm" if mix else "LowerArm"), Vector3(0.71 * x, 1.43, 0))
		add.call(s + ("HandMiddle1" if mix else "MiddleProximal"), s + "Hand", Vector3(0.80 * x, 1.43, 0))
		add.call(s + ("UpLeg" if mix else "UpperLeg"), "Hips", Vector3(0.09 * x, 0.92, 0))
		add.call(s + ("Leg" if mix else "LowerLeg"), s + ("UpLeg" if mix else "UpperLeg"), Vector3(0.09 * x, 0.50, 0))
		add.call(s + "Foot", s + ("Leg" if mix else "LowerLeg"), Vector3(0.09 * x, 0.08, 0))
	sk.reset_bone_poses()
	return sk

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
		ok(time[1] and not time[2], tr.title + ": the passing flag is held out for the slower kart")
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
