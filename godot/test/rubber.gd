extends SceneTree
## godot --headless --path godot -s test/rubber.gd
## The floor starts clean and takes rubber where tyres go, as much as they work, until a restart wipes it.
var fails := 0

func ok(c: bool, n: String, i := "") -> void:
	print(("  ok   " if c else "  FAIL ") + n + ("   " + i if i else ""))
	if not c: fails += 1

func _init() -> void:
	go()

## Drives a stand-in kart along the track from point i for some metres, with every tyre slipping this much.
func pass_by(r: TyreRubber, tr: TrackData, i: int, metres: float, slip: float, load := 450.0, kerb := false) -> KartPhysicsSolver:
	var k := KartPhysicsSolver.new()
	k._x = PackedFloat64Array([0.5, 0.5, -0.5, -0.5])
	k._y = PackedFloat64Array([-0.55, 0.55, -0.55, 0.55])
	for w in 4:
		k.slip[w] = slip
		k.load[w] = load
		k.surface[w] = SurfaceAudioProfile.KERB if kerb else tr.base_surface
	k.yaw = tr.heading(i)
	for s in int(metres / 0.2):
		k.px = tr.x[i] + cos(k.yaw) * s * 0.2
		k.py = tr.y[i] + sin(k.yaw) * s * 0.2
		r.lay(k)
	return k

## Mean darkness under the left and right wheels over the middle of that stretch, or a step beside them.
func dark(r: TyreRubber, tr: TrackData, i: int, aside := 0.0) -> float:
	var s := 0.0
	var h := Vector2(cos(tr.heading(i)), sin(tr.heading(i)))
	for n in 60:
		for y: float in [-0.55 - aside, 0.55 + aside]:
			var p := Vector2(tr.x[i], tr.y[i]) + h * (1.0 + n * 0.05) + Vector2(-h.y, h.x) * y
			s += r.at(p.x, p.y) / 120.0
	return s

func go() -> void:
	await process_frame
	for file: String in ["home12", "indoor350"]:
		var tr := TrackData.load_file("res://assets/%s.json" % file)
		var hall := Hall.of(tr)
		root.add_child(hall)
		hall.build(tr)
		var r := hall.rubber
		ok(r.tiles.is_empty(), tr.title + ": the floor starts clean")
		var wide := true
		for i in tr.n:
			for o: float in [-tr.half, 0.0, tr.half]:
				var p := (Vector2(tr.x[i] - tr.ty[i] * o, tr.y[i] + tr.tx[i] * o) - r._at) / TyreRubber.TILE
				wide = wide and r._layer.has(Vector2i(p.floor()))
		ok(wide, "all of the track can take rubber", "%d tiles, %.1f MB at most" % [r._layer.size(), r.bytes().x / 1e6])
		var i := 8
		pass_by(r, tr, i, 6.0, 0.02)
		var roll := dark(r, tr, i)
		r.clear()
		pass_by(r, tr, i, 6.0, 0.7)
		var turn := dark(r, tr, i)
		r.clear()
		pass_by(r, tr, i, 6.0, 2.6)
		var slide := dark(r, tr, i)
		ok(roll < 0.01 and turn > roll and turn < 0.08 and slide > 0.2, "rolling leaves next to nothing, cornering a little, sliding a streak", "%.3f, %.3f, %.3f" % [roll, turn, slide])
		ok(dark(r, tr, i, 0.2) == 0.0, "only where the tyres went")
		var last := slide
		var grows := true
		for n in 3:
			pass_by(r, tr, i, 6.0, 2.6)
			grows = grows and dark(r, tr, i) > last
			last = dark(r, tr, i)
		for n in 40: pass_by(r, tr, i, 6.0, 5.0)
		ok(grows and dark(r, tr, i) <= 1.0, "every pass adds to it, up to a limit", "%.2f after four, %.2f after many" % [last, dark(r, tr, i)])
		r.clear()
		for n in 150: pass_by(r, tr, i, 6.0, 0.4)
		ok(dark(r, tr, i) > 0.25, "clean laps darken the line in time", "%.2f after 150 passes" % dark(r, tr, i))
		r.clear()
		pass_by(r, tr, i, 6.0, 3.0, 10.0)
		pass_by(r, tr, i, 6.0, 3.0, 450.0, true)
		var k := pass_by(r, tr, i, 0.1, 3.0)
		k.px += 5.0
		r.lay(k)
		ok(r.tiles.is_empty(), "nothing from a lifted wheel, on a curb, or from a kart put elsewhere")
		# Straight over the seam between two tiles: the same on both.
		var c := Vector2i(((Vector2(tr.x[i], tr.y[i]) - r._at) / TyreRubber.TILE).floor())
		for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			if r._layer.has(c + d):
				var x := r._at + (Vector2(c) + Vector2(0.5, 0.5)) * TyreRubber.TILE
				var g := PackedFloat32Array(); g.resize(9); g.fill(1.0)
				r.streak(x, x + Vector2(d) * TyreRubber.TILE, 0.09, 0.5, g)
				var least := 1.0
				for n in 100:
					var p := x + Vector2(d) * TyreRubber.TILE * (0.005 + n * 0.0099)
					least = minf(least, r.at(p.x, p.y))
				ok(least > 0.4, "no gap between tiles", "%.2f at least" % least)
				break
		hall.reset()
		ok(r.tiles.is_empty() and r._last.is_empty() and r._dirty.is_empty() and r.bytes().y == 0, "a restart wipes it, and nothing stays in memory")
		hall.queue_free()
		await process_frame
	print("%d failed" % fails)
	quit(1 if fails else 0)
