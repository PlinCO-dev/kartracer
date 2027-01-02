extends SceneTree
## godot --headless --path godot --fixed-fps 20 -s test/body.gd
## How the driver's body moves, that hands stay on the wheel, and that none of it reaches the physics.
var fails := 0
func ok(c: bool, n: String, i := "") -> void:
	print(("  ok   " if c else "  FAIL ") + n + ("   " + i if i else ""))
	if not c: fails += 1

func _init() -> void:
	go()

func hold(b: DriverBiomechanics, sec: float, lat: float, lon: float, steer := 0.0, slide := 0.0, slip := 0.0, curb := 0.0, hz := 240.0) -> void:
	for i in int(sec * hz): b.feed(lat, lon, steer, slide, slip, curb, 1.0 / hz)

func go() -> void:
	await process_frame
	var b := DriverBiomechanics.new()
	# Directions. A left turn pushes the kart left: lateral_g is negative, the driver goes right.
	hold(b, 2, -1.2, 0, -0.5)
	ok(b.torso_roll > 0.15 and b.head_yaw < -0.15, "left turn: leans right, looks left", "%.1f and %.1f deg" % [rad_to_deg(b.torso_roll), rad_to_deg(b.head_yaw)])
	ok(absf(b.head_roll + 0.65 * b.torso_roll) < 1e-6, "neck takes out 65 % of the roll")
	hold(b, 2, 9, 0, 1, 1)
	ok(absf(rad_to_deg(b.torso_roll) + 16.0) < 0.01 and absf(rad_to_deg(b.head_yaw) - 40.0) < 0.01, "never past 16 degrees of lean or 40 of gaze")
	b.reset()
	b.feed(0, 0, 1, 0, 0, 0, 0.004)
	ok(absf(rad_to_deg(b.torso_roll) + 4.0) < 0.01, "4 degrees with the wheel, before any force")
	hold(b, 2, 0, 0, 0, 0.35)
	ok(absf(b.head_yaw - 0.35) < 0.01, "in a slide it looks where the kart is going")
	b.max_head_yaw_deg = 55.0
	hold(b, 2, 0, 0, 0, -0.8)
	ok(absf(b.head_yaw + 0.8) < 0.01, "and on the drift kart as far round as a deep slide takes")
	b.max_head_yaw_deg = 40.0
	hold(b, 2, 0, 3)
	ok(absf(rad_to_deg(b.torso_pitch) - 12.0) < 0.01 and b.head_pitch > 0.1, "braking: 12 degrees forward at most")
	hold(b, 2, 0, -3)
	ok(absf(rad_to_deg(b.torso_pitch) + 6.0) < 0.01 and b.head_pitch >= -0.0524, "power: 6 degrees back, head short of the headrest")
	# The neck follows the force on a looser spring than the torso: late, a little past, then still.
	for f: Array in [["bend", 1.2, 0.0], ["braking", 0.0, 0.9], ["power", 0.0, -0.4]]:
		b.reset()
		var most_n := 0.0
		var early := 0.0
		for i in 720:
			b.feed(f[1], f[2], 0, 0, 0, 0, 1.0 / 240)
			var now := Vector2(b.neck_roll, b.neck_pitch).length()
			most_n = maxf(most_n, now)
			if i == 14: early = now
		var end := Vector2(b.neck_roll, b.neck_pitch)
		var way := end.x < 0.0 if f[1] > 0.0 else signf(end.y) == signf(f[2])
		ok(way and rad_to_deg(end.length()) > 7.0 and early < end.length() * 0.5 and most_n > end.length() * 1.03 and most_n < end.length() * 1.3, "%s: the neck gives along the force, swings past and settles" % f[0], "%.1f deg, peak %.1f" % [rad_to_deg(end.length()), rad_to_deg(most_n)])
	hold(b, 3, 0, 0)
	ok(absf(b.neck_roll) + absf(b.neck_pitch) < 1e-3, "and comes back upright by itself")
	hold(b, 2, 9, 9)
	ok(rad_to_deg(absf(b.neck_roll)) <= 16.0 and rad_to_deg(b.neck_pitch) <= 15.0, "never past 16 degrees sideways or 15 forward")
	# Spikes and tick rates.
	b.reset()
	b.feed(280, 0, 0, 0, 0, 0, 1.0 / 240)
	var top := 0.0
	for i in 240:
		b.feed(0, 0, 0, 0, 0, 0, 1.0 / 240)
		top = maxf(top, absf(b.torso_roll))
	ok(rad_to_deg(top) < 3.0, "a crash's one-tick spike barely shows", "%.1f deg" % rad_to_deg(top))
	var c := DriverBiomechanics.new()
	b.reset()
	hold(b, 0.2, 1, 0)
	hold(c, 0.2, 1, 0, 0, 0, 0, 0, 30)
	ok(absf(b.lateral_g - c.lateral_g) < 0.02, "same movement at 30 and 240 ticks a second", "%.3f and %.3f g" % [c.lateral_g, b.lateral_g])
	b.reset()
	c.reset()
	var over := 0.0
	for i in 480:
		b.feed(1, 0, 0, 0, 0, 0, 1.0 / 240)
		over = maxf(over, b.lateral_g)
	ok(over < 1.02, "settles without swinging", "%.1f %% past" % ((over - 1.0) * 100))
	# Trembling: size and pitch.
	b.reset()
	hold(b, 0.5, 0, 0)
	ok(b.chest_shift.length() < 1e-6, "no trembling on smooth floor")
	var big := 0.0
	var roll := 0.0
	var cross := 0
	var was := 0.0
	hold(b, 0.5, 0, 0, 0, 0, 1, 1)
	for i in 2400:
		b.feed(0, 0, 0, 0, 1, 1, 1.0 / 2400)
		big = maxf(big, b.chest_shift.length())
		roll = maxf(roll, absf(b.chest_shake_roll))
	for i in 24000:
		b.feed(0, 0, 0, 0, 1, 1, 1.0 / 2400)
		if was * b.chest_shift.x < 0.0: cross += 1
		was = b.chest_shift.x
	ok(big < 0.0015 and big > 0.0009 and rad_to_deg(roll) <= 0.8 and cross / 20.0 > 25 and cross / 20.0 < 40, "kerb: under 1.5 mm and 0.8 deg, 25 to 40 Hz", "%.2f mm, %.2f deg, %.0f Hz" % [big * 1000, rad_to_deg(roll), cross / 20.0])

	# Our rig: hands, wrists, elbows, and the weight shift the physics uses.
	var fit: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/driver_fit.json"))
	var t: float = fit.tilt
	var base := Basis(Vector3(0, 0, 1), Vector3(sin(t), cos(t), 0), Vector3(-cos(t), sin(t), 0)).get_rotation_quaternion()
	var plain := DriverRig.new()
	var moved := DriverRig.new()
	plain.setup(fit, null, base)
	moved.setup(fit, null, base)
	b.reset()
	moved.bio = b
	moved.reset_info()
	var same := true
	var most := 0.0
	var slack := 0.0
	for i in 60 * 40:
		var x := i / 60.0
		var w := deg_to_rad(100) * sin(x * 2.3)
		var lat := 1.6 * sin(x * 2.3 - 0.2)
		var lon := 0.9 * sin(x * 1.7)
		for q in 4: b.feed(lat, lon, w / 1.745, 0.3 * sin(x), 0.8, 0.5 * maxf(0, sin(x * 5)), 1.0 / 240)
		for r: DriverRig in [plain, moved]:
			r.update(1.0 / 60, base * Quaternion(Vector3.BACK, -w), w, 8, 0.5, 0, lat * 9.81, -lon * 9.81, 0.3 * sin(x), 0)
		same = same and plain.lean == moved.lean
		most = maxf(most, absf(moved.at[moved.idx.Neck].z))
		for k in 2:
			var n: String = DriverRig.SIDES[k]
			slack = maxf(slack, absf(moved.at[moved.idx["ForeArm" + n]].distance_to(moved.at[moved.idx["UpperArm" + n]]) - moved.U))
	ok(same, "weight shift sent to the physics is bit for bit what it was")
	ok(moved.info.hand < 0.001 and slack < 1e-4, "hands stay on the rim, arms keep their length", "%.2f mm" % (moved.info.hand * 1000))
	ok(moved.info.flex <= 70.01 and moved.info.dev <= 25.01 and moved.info.rib > 0.02, "wrists inside their limits, elbows clear of the ribs", "flex %.0f, sideways %.0f, ribs %.0f mm" % [moved.info.flex, moved.info.dev, moved.info.rib * 1000])
	ok(most > 0.06, "shoulders really move", "%.0f mm each way" % (most * 1000))

	# In a real kart: measured forces agree with the solver's own.
	var tr := TrackData.load_file("res://assets/home12.json")
	var q := Racer.new()
	root.add_child(q)
	q.setup(1, tr, 0)
	q.put(20, 0.0)
	q.ai.field = [q]
	q.body.solver.set_feel(42.5, 52.5)
	q.body.solver.set_power(130)
	var bio := q.view.bio
	bio.set_physics_process(true)
	var s := DriverBiomechanics.new()
	var err := 0.0
	var peak := Vector2.ZERO
	for i in 240 * 22:
		await physics_frame
		var k := q.body.solver
		if i % 4 == 0:
			q.ai.think(1.0 / 60)
			k.steer = q.ai.steer
			k.throttle = q.ai.throttle
			k.brake = q.ai.brake
		s.feed(k.ay / 9.81, -k.ax / 9.81, 0, 0, 0, 0, 1.0 / 240)
		if i > 240:
			err = maxf(err, maxf(absf(s.lateral_g - bio.lateral_g), absf(s.longitudinal_g - bio.longitudinal_g)))
			peak = Vector2(maxf(peak.x, absf(rad_to_deg(bio.torso_roll))), maxf(peak.y, absf(rad_to_deg(bio.head_yaw))))
	ok(err < 0.25 and peak.x > 5.0, "on track the measured forces match the solver's", "within %.2f g; a lap reaches %.0f deg of lean, %.0f of gaze" % [err, peak.x, peak.y])
	var bodies := 0
	for n in q.view.find_children("*", "", true, false):
		if n is CollisionObject3D or n is Joint3D or n is PhysicalBone3D or n is CollisionShape3D: bodies += 1
	ok(bodies == 0 and q.body.find_children("*", "DriverBiomechanics", true, false).is_empty(), "no bodies, shapes or joints anywhere in the driver")
	var t0 := Time.get_ticks_usec()
	for i in 5000: bio._physics_process(1.0 / 240)
	print("     %.1f us a tick for each kart" % ((Time.get_ticks_usec() - t0) / 5000.0))

	await mixamo()
	print("%d failed" % fails)
	quit(1 if fails else 0)

## A kart facing -Z with a driver named as Mixamo names them, facing +Z in its own space, awkward bone
## axes, and the engine's own SkeletonIK3D on both arms.
func mixamo() -> void:
	var kart := RigidBody3D.new()
	kart.gravity_scale = 0.0
	root.add_child(kart)
	kart.position = Vector3(500, 5, 500)
	var sk := Skeleton3D.new()
	kart.add_child(sk)
	sk.rotation.y = PI
	var at := {"Hips": ["", Vector3(0, 0, 0)], "Spine": ["Hips", Vector3(0, 0.1, 0)], "Spine1": ["Spine", Vector3(0, 0.25, 0)], "Spine2": ["Spine1", Vector3(0, 0.35, 0)], "Neck": ["Spine2", Vector3(0, 0.5, 0)], "Head": ["Neck", Vector3(0, 0.6, 0)]}
	for sd in [["Left", 1.0], ["Right", -1.0]]:
		at[sd[0] + "Arm"] = ["Spine2", Vector3(0.18 * sd[1], 0.45, 0)]
		at[sd[0] + "ForeArm"] = [sd[0] + "Arm", Vector3(0.30 * sd[1], 0.22, 0.05)]
		at[sd[0] + "Hand"] = [sd[0] + "ForeArm", Vector3(0.18 * sd[1], 0.25, 0.30)]
	var odd := {}
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	for n in at:
		var i := sk.add_bone("mixamorig_" + n)
		var g := Transform3D(Basis.from_euler(Vector3(rng.randf(), rng.randf(), rng.randf()) * 2.0), at[n][1])
		odd[n] = g
		if at[n][0] != "":
			sk.set_bone_parent(i, sk.find_bone("mixamorig_" + at[n][0]))
			sk.set_bone_rest(i, (odd[at[n][0]] as Transform3D).inverse() * g)
		else:
			sk.set_bone_rest(i, g)
	sk.reset_bone_poses()
	var wheel := Node3D.new()
	sk.add_child(wheel)
	wheel.position = Vector3(0, 0.25, 0.32)
	var bio := DriverBiomechanics.new()
	sk.add_child(bio)
	var marks: Array[Node3D] = []
	for sd in ["Left", "Right"]:
		var m := Marker3D.new()
		wheel.add_child(m)
		m.position = Vector3(0.16 if sd == "Left" else -0.16, 0, 0)
		marks.append(m)
		var ik := SkeletonIK3D.new()
		ik.root_bone = "mixamorig_%sArm" % sd
		ik.tip_bone = "mixamorig_%sHand" % sd
		ik.use_magnet = true
		ik.magnet = Vector3(0.6 if sd == "Left" else -0.6, 0, -0.2)
		ik.max_iterations = 30
		ik.min_distance = 0.001
		sk.add_child(ik)
		ik.target_node = ik.get_path_to(m)
		ik.start()
	ok(bio.kart == kart and not bio._bones.has(-1), "Mixamo bones and the kart found by themselves", str(bio._bones))
	var got := {}
	sk.skeleton_updated.connect(func() -> void:
		for n in ["Neck", "Head", "LeftHand", "RightHand"]: got[n] = sk.global_transform * sk.get_bone_global_pose(sk.find_bone("mixamorig_" + n)))
	await process_frame
	await process_frame
	var up0: Vector3 = (got.Neck as Transform3D).origin - kart.position
	# Left turn: the kart is pushed to its left (-X), with the wheel turned.
	bio.set_physics_process(false)
	for i in 240: bio.feed(-1.4, 0.5, -0.6, 0, 0, 0, 1.0 / 240)
	wheel.rotation.z = 0.8
	var first := Vector3.ZERO
	var gap := 0.0
	for i in 30:
		sk.set_bone_pose_rotation(0, sk.get_bone_pose_rotation(0))
		sk.force_update_all_bone_transforms()
		await process_frame
		if i == 3: first = (got.Neck as Transform3D).origin
		gap = 0.0
		for k in 2: gap = maxf(gap, (got[["LeftHand", "RightHand"][k]] as Transform3D).origin.distance_to(marks[k].global_position))
	var d: Vector3 = (got.Neck as Transform3D).origin - kart.position - up0
	ok(d.x > 0.05 and d.z < -0.01, "leans right and forward in the kart, whatever the bones' axes", "%.0f mm right, %.0f forward" % [d.x * 1000, -d.z * 1000])
	ok((got.Neck as Transform3D).origin.distance_to(first) < 1e-5, "never adds up from frame to frame")
	ok(gap < 0.004, "SkeletonIK3D runs after it and keeps both hands on the wheel", "%.1f mm off" % (gap * 1000))
	kart.queue_free()
