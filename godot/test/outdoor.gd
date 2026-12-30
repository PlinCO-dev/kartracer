extends SceneTree
## godot --headless --path godot --fixed-fps 60 -s test/outdoor.gd
## The outdoor circuits: their shape, where the barriers and marshals stand, share codes, and what grass does.
var fails := 0

func ok(good: bool, what: String) -> void:
	print(("ok   " if good else "FAIL ") + what)
	if not good: fails += 1

func _init() -> void: go.call_deferred()

func go() -> void:
	for name: String in ["Parkland", "Millbrook"]:
		var no := -1
		for i in TrackStore.count():
			if TrackStore.name_of(i) == name: no = i
		var t := TrackStore.open(no)
		ok(t.out and t.problems.is_empty(), "%s: outdoors, %d m, nothing wrong" % [name, roundi(t.length)])
		var d := TrackStore.drawing(no)
		ok(TrackMaker.id_of(TrackMaker.decode(TrackMaker.encode(d))) == TrackMaker.id_of(d), "its code gives the same track")
		var clear := 1e9
		for side: float in [-1.0, 1.0]:
			for i in range(0, t.n, 6):
				var o := t.edge(i, side) * side
				var p := Vector2(t.x[i] - t.ty[i] * o, t.y[i] + t.tx[i] * o)
				for j in range(0, t.n, 6): clear = minf(clear, Vector2(t.x[j], t.y[j]).distance_to(p) - t.half)
		ok(clear > -0.05, "no barrier stands on the road, %.2f m clear" % clear)
		for q in KartSpecs.all().size():
			TrackLine.fit(t, q)
			var l := LapBook.perfect(t, q, 0)
			var wide := 0.0
			var at := 0
			for j in l.x.size():
				at = t.nearest(l.x[j], l.y[j]) if j == 0 else t.follow(l.x[j], l.y[j], at)
				wide = maxf(wide, absf(t.offset(l.x[j], l.y[j], at)))
			ok(l.time < t.line_t and l.time > t.line_t * 0.85 and wide < t.half + TrackMaker.KERB, "%s's perfect lap %.2f s, on the road" % [KartSpecs.all()[q].name, l.time])
		var hall := Hall.of(t)
		root.add_child(hall)
		hall.build(t)
		ok(FlagControl.sites(t, hall).size() >= 6, "%d marshals" % FlagControl.sites(t, hall).size())
		hall.free()
	var t := TrackStore.open(TrackStore.first_mine() - 2)
	var i := 0
	while t.run[1][i] < 6.0 or t.kerb[1][i]: i += 1
	ok(t.surface_at(t.x[i], t.y[i]) == t.base_surface, "road in the middle")
	var o := t.half + 3.0
	var g := Vector2(t.x[i] - t.ty[i] * o, t.y[i] + t.tx[i] * o)
	ok(t.surface_at(g.x, g.y) == SurfaceAudioProfile.GRASS and t.grip_at(g.x, g.y) < 0.6, "grass beside it, with less grip")
	for q in KartSpecs.all().size():
		var k := KartPhysicsSolver.new()
		k.setup(KartSpecs.all()[q], t)
		k.place(g.x, g.y, t.heading(i))
		k.set_feel(42.5, 52.5)
		k.set_power(130.0)
		k.throttle = 1.0
		for s in 240 * 5: k.step()
		ok(k.u > 1.0, "%s gets going on the grass, %.1f m/s" % [KartSpecs.all()[q].name, k.u])
	print("%d failed" % fails)
	quit(fails)
