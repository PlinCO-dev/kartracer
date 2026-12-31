extends SceneTree
## Searches for the perfect lap: the quickest clean one the real physics allow at the average set-up. The ghost
## and the lap coach use it.
##   godot --headless --path . -s tools/perfect_lap.gd -- 0 0 0 [seconds]     # track (its number in TrackStore), kart, floor
##   godot --headless --path . -s tools/perfect_lap.gd -- join                        # all of them into assets/perfect.json
## Starts from the racing line of the track file, then tries small changes of speed and line at points round the
## lap and keeps what is quicker. Best run several at once; each takes the seconds given, 120 if none.
var KNOTS := 26                  # more on a long lap
var tr: TrackData
var kart: KartPhysicsSolver
var kind := 0

## p: pace, late, look, then KNOTS changes of speed and KNOTS of line. Returns the lap, time 999 if it was not clean.
func lap(p: PackedFloat64Array) -> LapTape:
	var out := LapTape.new()
	out.rate = 60.0
	out.time = 999.0
	var n := tr.n
	var at := func(o: int, i: int) -> float:
		var f := float(i) / n * KNOTS
		var a := int(f)
		return lerpf(p[3 + o + a % KNOTS], p[3 + o + (a + 1) % KNOTS], smoothstep(0.0, 1.0, f - a))
	var v := PackedFloat64Array()
	var off := PackedFloat64Array()
	for i in n:
		v.append(minf(40.0, p[0] * at.call(0, i) * sqrt(kart.lat_max * 9.81 / maxf(1e-4, absf(tr.line_k[i])))))
		off.append(tr.line_o[i] + at.call(KNOTS, i))
	for r in 2:
		for i in range(n - 1, -1, -1):
			v[i] = minf(v[i], sqrt(v[(i + 1) % n] * v[(i + 1) % n] + 2.0 * p[1] * tr.ds))
	var k := kart
	var s := int(n * 0.45)
	k.place(tr.x[s] - tr.ty[s] * off[s], tr.y[s] + tr.tx[s] * off[s], tr.heading(s), v[s] * 0.9)
	for i in 4: k.temp[i] = 80.0
	k.hit = 0.0
	var prev := s
	var line := -1
	for j in 240 * 330:
		if j % 4 == 0:
			var i := k.track_i
			var sp := maxf(k.u, 0.5)
			var q := (i + int((1.7 + sp * p[2]) / tr.ds)) % n
			var dx := tr.x[q] - tr.ty[q] * off[q] - k.px
			var dy := tr.y[q] + tr.tx[q] * off[q] - k.py
			var c := cos(k.yaw)
			var w := sin(k.yaw)
			var f := dx * c + dy * w
			var l := -dx * w + dy * c
			var kap := 2.0 * l / maxf(f * f + l * l, 0.5)
			k.steer = clampf((atan(kap * 1.05) + (kap * sp - k.r) * 0.10) / k._smax, -1.0, 1.0)
			var e := v[(i + int((0.5 + k.u * 0.06) / tr.ds)) % n] - k.u
			k.brake = clampf(-e * 0.35 - 0.03, 0.0, 0.42)
			k.throttle = 0.0 if k.brake > 0.02 else clampf(e * 2.0 + 0.2, 0.0, 1.0)
			if line >= 0: out.add(k, (j - line) / 240.0)
		k.step()
		if k.hit > 0.2: return out
		# Outdoors the lap has to stay on the road and its curbs.
		if tr.out and line >= 0 and SurfaceAudioProfile.GRASS in k.surface: return out
		if prev > n * 0.8 and k.track_i < n * 0.2:
			if line >= 0:
				# A lap that ends slower or wider than it began could not be driven twice.
				var i := k.track_i
				if k.speed() < out.v[0] - 0.4: return out
				out.time = (j - line) / 240.0
				return out
			line = j
			out.add(k, 0.0)
		prev = k.track_i
	return out

func _init() -> void:
	var u := OS.get_cmdline_user_args()
	if u[0] == "join":
		# Those not searched for again stay as they are. The second floor is only for the tracks with a file.
		var all: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/perfect.json"))
		for n in TrackStore.first_mine():
			var id := TrackStore.id_of(n)
			var was: Array = all.get(id, [])
			all[id] = []
			for q in KartSpecs.all().size():
				all[id].append([])
				for f in (2 if n < TrackStore.FILES.size() else 1):
					var at := "res://tools/build/perfect_%s_%d_%d.json" % [id, q, f]
					all[id][q].append(JSON.parse_string(FileAccess.get_file_as_string(at)) if FileAccess.file_exists(at) else was[q][f])
					var t := TrackStore.open(n)
					TrackLine.fit(t, q)
					print("%s, %s, floor %d: %.2f s, line %.2f" % [TrackStore.name_of(n), KartSpecs.all()[q].name, f, all[id][q][f].time, t.line_t])
		FileAccess.open("res://assets/perfect.json", FileAccess.WRITE).store_string(JSON.stringify(all).replace(".0,", ",").replace(".0]", "]"))
		quit()
		return
	tr = TrackStore.open(int(u[0]))
	kind = int(u[1])
	TrackLine.fit(tr, kind)
	tr.set_floor(1 if tr.out else int(u[2]))
	KNOTS = maxi(26, roundi(tr.length / 24.0))
	kart = KartPhysicsSolver.new()
	kart.setup(KartSpecs.all()[kind], tr)
	kart.set_feel(KartSpecs.TIERS.average.steering, KartSpecs.TIERS.average.grip)
	kart.set_power(KartSpecs.TIERS.average.power)
	seed(7)
	var best := LapTape.new()
	best.time = 999.0
	var from := PackedFloat64Array()
	var end := Time.get_ticks_msec() + 1000.0 * float(u[3] if u.size() > 3 else "120")
	for pace: float in [0.8, 0.86, 0.93, 1.0, 1.07, 1.14, 1.2]:
		for late: float in [4.5, 6.0, 8.0]:
			var p := PackedFloat64Array([pace, late, 0.2])
			for i in KNOTS: p.append(1.0)
			for i in KNOTS: p.append(0.0)
			var l := lap(p)
			if l.time < best.time:
				best = l
				from = p
	if from.is_empty():
		print("ERROR: no clean lap to start from")
		quit(1)
		return
	var first := best.time
	var tries := 0
	var size := 1.0
	while Time.get_ticks_msec() < end:
		var p := from.duplicate()
		for q in randi_range(1, 3):
			var i := randi() % KNOTS
			if randf() < 0.6: p[3 + i] = clampf(p[3 + i] + randfn(0.0, 0.05) * size, 0.7, 1.4)
			else: p[3 + KNOTS + i] = clampf(p[3 + KNOTS + i] + randfn(0.0, 0.18) * size, -0.7, 0.7)
		if randf() < 0.2: p[1] = clampf(p[1] + randfn(0.0, 0.5), 4.0, 11.0)
		if randf() < 0.2: p[2] = clampf(p[2] + randfn(0.0, 0.015), 0.12, 0.30)
		var l := lap(p)
		tries += 1
		if l.time < best.time:
			best = l
			from = p
			size = minf(1.4, size * 1.15)
		else:
			size = maxf(0.35, size * 0.99)
	DirAccess.make_dir_recursive_absolute("res://tools/build")
	FileAccess.open("res://tools/build/perfect_%s_%d_%d.json" % [tr.id, kind, int(u[2])], FileAccess.WRITE).store_string(JSON.stringify(best.pack()))
	print("%s %s floor %s: %.2f s from the line, %.2f s after %d tries" % [tr.title, KartSpecs.all()[kind].name, u[2], first, best.time, tries])
	quit()
