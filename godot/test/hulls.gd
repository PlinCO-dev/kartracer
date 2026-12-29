extends SceneTree
## godot --headless --path godot --fixed-fps 20 -s test/hulls.gd
## Every kart in KartSpecs collides where its model ends: no bodywork outside the hull, no hull in thin air.
## -- print shows the outline of each model, for KartSpecs.
var fails := 0
func ok(c: bool, n: String, i := "") -> void:
	print(("  ok   " if c else "  FAIL ") + n + ("   " + i if i else ""))
	if not c: fails += 1

func _init() -> void:
	go()

func go() -> void:
	await process_frame
	var tr := TrackData.load_file("res://assets/home12.json")
	for kind in KartSpecs.all().size():
		var name: String = KartSpecs.all()[kind].name
		var q := Racer.new()
		root.add_child(q)
		q.setup(0, tr, kind)
		q.put(20, 0.0)
		for i in 30:
			await physics_frame
			await process_frame
			q.pose(0.02, Vector3.ZERO, 0.0)
		var back: Transform3D = q.body.global_transform.affine_inverse()
		var pts := PackedVector2Array()
		for m: MeshInstance3D in q.view.find_children("*", "MeshInstance3D", true, false):
			# The driver moves about, and the shadow is not part of the kart.
			if not m.is_visible_in_tree() or m.mesh == null or m.skin:
				continue
			var xf := back * m.global_transform
			for s in m.mesh.get_surface_count():
				for p: Vector3 in m.mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]:
					var v := xf * p
					if v.y > 0.04 and v.y < 0.45: pts.append(Vector2(v.x, v.z))
		var drawn := Geometry2D.convex_hull(pts)
		if "print" in OS.get_cmdline_user_args():
			print(name, " ", Array(drawn).filter(func(p): return p.y >= 0).map(func(p): return p.snappedf(0.001)))
		var flat := PackedVector2Array()
		for c in q.body.get_children():
			if c is CollisionShape3D:
				for p: Vector3 in c.shape.points: flat.append(Vector2(p.x, p.z))
		var hull := Geometry2D.convex_hull(flat)
		var bare := 0.0
		for p in drawn:
			if not Geometry2D.is_point_in_polygon(p, hull): bare = maxf(bare, _off(p, hull))
		var air := 0.0
		for p in hull:
			if not Geometry2D.is_point_in_polygon(p, drawn): air = maxf(air, _off(p, drawn))
		ok(bare < 0.015, name + ": all of the bodywork collides", "%.0f mm sticks out at most" % (bare * 1000))
		ok(air < 0.015, name + ": and nothing collides beyond it", "%.0f mm at most" % (air * 1000))
		q.queue_free()
	print("%d failed" % fails)
	quit(1 if fails else 0)

func _off(p: Vector2, poly: PackedVector2Array) -> float:
	var d := INF
	for i in poly.size() - 1:
		d = minf(d, p.distance_to(Geometry2D.get_closest_point_to_segment(p, poly[i], poly[i + 1])))
	return d
