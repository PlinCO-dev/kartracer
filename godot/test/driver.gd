extends SceneTree
## godot --headless --path godot -s test/driver.gd
## The driver model from tools/fix_driver_anatomy.py: skin, twist, seat, collar, atlas and the suit material.
var fails := 0
func ok(c: bool, n: String, i := "") -> void:
	print(("  ok   " if c else "  FAIL ") + n + ("   " + i if i else ""))
	if not c: fails += 1

func _init() -> void:
	go()

func go() -> void:
	var v := KartView.new()
	root.add_child(v)
	v.build(0)
	await process_frame
	var sk: Skeleton3D = v.suit.get_parent()
	var rig := v.rig
	var missing := rig.names.filter(func(n: String) -> bool: return sk.find_bone(n) < 0)
	ok(missing.is_empty(), "every bone the rig turns is in the model", str(missing))
	# The exported rest pose is the rig's own, so nothing moves when the rig takes over.
	var off := 0.0
	for b in rig.fit.bones:
		var g := sk.get_bone_global_rest(sk.find_bone(b.name))
		off = maxf(off, g.origin.distance_to(Vector3(b.rest[0], b.rest[1], b.rest[2])))
		off = maxf(off, g.basis.get_rotation_quaternion().angle_to(Quaternion(b.rest[3], b.rest[4], b.rest[5], b.rest[6])) * 0.1)
	ok(off < 1e-3, "model and rig agree on the resting pose", "%.2f mm" % (off * 1000))

	var a := v.suit.mesh.surface_get_arrays(0)
	var bones: PackedInt32Array = a[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = a[Mesh.ARRAY_WEIGHTS]
	var at: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var uv: PackedVector2Array = a[Mesh.ARRAY_TEX_UV]
	var worst := 0.0
	for i in at.size():
		var s := 0.0
		for k in 4: s += weights[i * 4 + k]
		worst = maxf(worst, absf(s - 1.0))
	ok(worst < 1e-3 and bones.size() == at.size() * 4, "skin weights add up, four bones a vertex", "%d vertices" % at.size())
	ok(a[Mesh.ARRAY_TANGENT] != null and a[Mesh.ARRAY_NORMAL] != null, "suit has normals and tangents")
	var inside := true
	for q in uv: inside = inside and q.x >= 0 and q.x <= 1 and q.y >= 0 and q.y <= 1
	ok(inside, "atlas stays inside the texture")
	ok(v.suit.mesh.get_blend_shape_count() == 2 and v.suit.find_blend_shape_by_name("GripL") == 0, "forearm swell shapes kept")
	var bind := v.suit.skin
	var skinned := func() -> PackedVector3Array:
		var m: Array[Transform3D] = []
		for i in bind.get_bind_count():
			var b := bind.get_bind_bone(i)
			if b < 0: b = sk.find_bone(bind.get_bind_name(i))
			m.append(sk.get_bone_global_pose(b) * bind.get_bind_pose(i))
		var out := PackedVector3Array()
		out.resize(at.size())
		for i in at.size():
			var p := Vector3.ZERO
			for k in 4: p += m[bones[i * 4 + k]] * at[i] * weights[i * 4 + k]
			out[i] = p
		return out

	# Hard cornering and braking: the seat of the suit stays put while the shoulders go.
	var solver := KartPhysicsSolver.new()
	solver.setup(KartSpecs.all()[0])
	solver.place(0, 0, 0)
	v.rig.bio = v.bio
	var hold := func(lat: float, lon: float, wheel: float) -> void:
		solver.wheel_a = wheel
		solver.o_wheel = wheel
		v.bio.reset()
		for i in 90:
			v.bio.feed(lat, lon, wheel / 1.745, 0.0, 0.0, 0.0, 0.016)
			v.pose(solver, 0.016, 0.0)
	hold.call(0.0, 0.0, 0.0)
	var up := rig.at[rig.idx.UpperArmR]
	var el := rig.at[rig.idx.ForeArmR]
	var flare := rad_to_deg(atan2(el.z - up.z, Vector2(el.x - up.x, el.y - up.y).length()))
	ok(flare >= 18.0 and flare <= 22.0, "elbows flare 18 to 22 degrees at rest", "%.1f" % flare)
	var rest: PackedVector3Array = skinned.call()
	for f: Array in [["left bend", 2.4, 0.0, 0.9], ["right bend, braking", -2.4, 1.6, -0.9]]:
		hold.call(f[1], f[2], f[3])
		var now: PackedVector3Array = skinned.call()
		var seat := 0.0
		var chest := 0.0
		for i in at.size():
			var d := now[i].distance_to(rest[i])
			if at[i].y < 0.20 and at[i].x < -0.20 and absf(at[i].z) < 0.15: seat = maxf(seat, d)
			if at[i].y > 0.60 and at[i].x < -0.30 and absf(at[i].z) < 0.10: chest = maxf(chest, d)
		ok(seat < 0.012 and chest > 0.05, "%s: seat stays, shoulders lean" % f[0], "%.0f mm and %.0f mm" % [seat * 1000, chest * 1000])
		# Neighbouring vertices keep their distance. Both poses are at the lean limit, where the knit under the
		# arms gives most: the seat holds the back while the shoulders go.
		var ind: PackedInt32Array = a[Mesh.ARRAY_INDEX]
		var stretch := PackedFloat32Array()
		var far := 0.0
		var where := Vector3.ZERO
		for i in range(0, ind.size(), 3):
			var l0 := at[ind[i]].distance_to(at[ind[i + 1]])
			if l0 > 0.004:
				var l1 := now[ind[i]].distance_to(now[ind[i + 1]]) / l0
				stretch.append(l1)
				if l1 > far:
					far = l1
					where = at[ind[i]]
		stretch.sort()
		ok(stretch[int(stretch.size() * 0.002)] > 0.5 and stretch[int(stretch.size() * 0.998)] < 2.0, "  cloth bends without pinching", "%.2f to %.2f of its length" % [stretch[int(stretch.size() * 0.002)], stretch[int(stretch.size() * 0.998)]] + ", most %.2f at %s" % [far, where])
	# Half of the hand's roll at the twist bone.
	var fa := sk.get_bone_global_pose(sk.find_bone("ForeArmR")).basis.get_rotation_quaternion()
	var tw := sk.get_bone_global_pose(sk.find_bone("ForearmTwistR")).basis.get_rotation_quaternion()
	ok(absf(rig.twist[1]) > 0.1 and absf(fa.angle_to(tw) - absf(rig.twist[1]) * 0.5) < 0.01, "forearm shares the roll half and half", "%.0f of %.0f degrees" % [rad_to_deg(fa.angle_to(tw)), rad_to_deg(rig.twist[1])])

	# No bare neck: whatever the head does, the balaclava starts inside the collar and ends inside the helmet.
	ok(v.collar.get_parent() == sk and v.collar.skin != null and v.hood.get_parent() == sk and v.hood.skin != null, "collar and balaclava move with the body")
	var ring := func(n: MeshInstance3D, high: bool) -> Array[Vector3]:
		var g := n.mesh.surface_get_arrays(0)
		var vs: PackedVector3Array = g[Mesh.ARRAY_VERTEX]
		var bi: PackedInt32Array = g[Mesh.ARRAY_BONES]
		var wi: PackedFloat32Array = g[Mesh.ARRAY_WEIGHTS]
		var h: PackedFloat32Array = []
		var neck := Transform3D(Basis(Quaternion(rig.fit.bones[rig.idx.Neck].rest[3], rig.fit.bones[rig.idx.Neck].rest[4], rig.fit.bones[rig.idx.Neck].rest[5], rig.fit.bones[rig.idx.Neck].rest[6])), Vector3(rig.fit.bones[rig.idx.Neck].rest[0], rig.fit.bones[rig.idx.Neck].rest[1], rig.fit.bones[rig.idx.Neck].rest[2]))
		for q in vs: h.append((neck.affine_inverse() * q).y)
		var s := h.duplicate()
		s.sort()
		var pts: Array[Vector3] = []
		for i in vs.size():
			if (h[i] > s[-1] - 0.002) if high else (h[i] < s[0] + 0.002):
				var p := Vector3.ZERO
				for k in 4:
					if wi[i * 4 + k] == 0.0: continue
					var b := n.skin.get_bind_bone(bi[i * 4 + k])
					if b < 0: b = sk.find_bone(n.skin.get_bind_name(bi[i * 4 + k]))
					p += sk.get_bone_global_pose(b) * n.skin.get_bind_pose(bi[i * 4 + k]) * vs[i] * wi[i * 4 + k]
				pts.append(p)
		return pts
	var covered := true
	var note := ""
	for f: Array in [[0.0, 0.0], [2.4, 0.0], [-2.4, 0.0], [0.0, 1.6], [0.0, -0.6], [2.4, 1.6]]:
		hold.call(f[0], f[1], 0.0)
		var head := sk.get_bone_global_pose(sk.find_bone("Head"))
		var neck := sk.get_bone_global_pose(sk.find_bone("Neck"))
		var top := INF
		for q: Vector3 in ring.call(v.hood, true): top = minf(top, (head.affine_inverse() * q).y)
		var low := -INF
		for q: Vector3 in ring.call(v.hood, false): low = maxf(low, (neck.affine_inverse() * q).y)
		covered = covered and top > 0.0 and low < 0.02
		note += "%.0f/%.0f " % [top * 1000, low * 1000]
	ok(covered, "no neck shows between collar and helmet, however it leans", note + "mm")
	v.first_person(true)
	ok(not v.hood.visible and not v.collar.visible and not v.helmet.visible, "and they are out of the driver's own view")
	var m := v.suit.material_override as ShaderMaterial
	var set_ := true
	for n in ["albedo_tex", "normal_tex", "orm_tex", "mask_tex", "detail_normal_tex"]: set_ = set_ and m.get_shader_parameter(n) is Texture2D
	ok(set_ and (m.get_shader_parameter("albedo_tex") as Texture2D).get_width() == 2048, "suit wears its 2048 textures")
	v.set_team(Color.RED, Color.WHITE, 7)
	ok(m.get_shader_parameter("main_c") == Color.RED and m != load("res://materials/mat_driver_suit.tres"), "each kart dyes its own copy")
	print("%d failed" % fails)
	quit(1 if fails else 0)
