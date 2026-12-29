extends SceneTree
## godot --headless --path godot -s test/rig.gd
var fails := 0
func ok(c: bool, n: String, i := "") -> void:
	print(("  ok   " if c else "  FAIL ") + n + ("   " + i if i else ""))
	if not c: fails += 1
func _init() -> void:
	var fit: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/driver_fit.json"))
	var t: float = fit.tilt
	var base := Basis(Vector3(0, 0, 1), Vector3(sin(t), cos(t), 0), Vector3(-cos(t), sin(t), 0)).get_rotation_quaternion()
	var rig := DriverRig.new()
	rig.setup(fit, null, base)
	var run := func(sec: float, fn: Callable) -> void:
		var n := int(sec * 60)
		for i in n:
			var o: Array = fn.call(i / 60.0)
			rig.update(1.0 / 60, base * Quaternion(Vector3.BACK, -o[0]), o[0], o[1], o[2], o[3], o[4], o[5], o[6], o[7])
	run.call(1.0, func(_x: float) -> Array: return [0, 0, 0, 0, 0, 0, 0, 0])
	print("     wheel straight: elbow angle %.0f deg, wrist flex %.0f, deviation %.0f" % [180 - rig.info.elbow_max, rig.info.flex, rig.info.dev])
	ok(180 - rig.info.elbow_max > 85 and 180 - rig.info.elbow_min < 125, "elbows sit near a right angle at rest")
	for lim in [45.0, 105.0]:
		rig.reset_info()
		rig.regrips = 0
		run.call(20.0, func(x: float) -> Array: return [deg_to_rad(lim) * sin(x * 3.1), 12 * sin(x * 5), maxf(0, sin(x * 4)), maxf(0, -sin(x * 4)), 15 * sin(x * 3.1), 6 * sin(x * 3.7), 0.6 * sin(x * 3.1), sin(x * 50)])
		print("     to %d deg: elbow angle %.0f..%.0f, wrist flex %.0f, deviation %.0f, hand turned on rim %.0f, ribs %.0f mm, elbow height %.2f m" % [lim, 180 - rig.info.elbow_max, 180 - rig.info.elbow_min, rig.info.flex, rig.info.dev, rig.info.over, rig.info.rib * 1000, rig.info.elbow_y])
		ok(rig.regrips == 0, "hands never leave nine and three up to %d degrees" % lim)
		ok(rig.info.hand < 0.001, "and stay on the rim", "%.2f mm" % (rig.info.hand * 1000))
		ok(rig.info.flex <= 70.01 and rig.info.dev <= 25.01, "wrists inside their limits, fingers closed")
		ok(rig.open[0] == 0.0 and rig.open[1] == 0.0, "fists never open")
		ok(rig.info.rib > 0.02 and rig.info.elbow_y > 0.25, "elbows clear of ribs and side pods")
	ok(rig.info.heel < 0.001 and absf(rig.info.hips) < 0.0065, "heels and hips anchored")
	rig.reset_info()
	rig.regrips = 0
	var both := 0
	var longest := 0.0
	var cur := 0.0
	for i in 60 * 6:
		var x := i / 60.0
		var w := deg_to_rad(148) * clampf(sin(x * 2.1) * 1.4, -1, 1)
		rig.update(1.0 / 60, base * Quaternion(Vector3.BACK, -w), w, 6, 0, 0, 5, 0, 0, 0)
		if rig.open[0] > 0.02 and rig.open[1] > 0.02: both += 1
		cur = cur + 1.0 / 60 if rig.moving >= 0 else 0.0
		longest = maxf(longest, cur)
	run.call(1.0, func(_x: float) -> Array: return [0, 0, 0, 0, 0, 0, 0, 0])
	ok(rig.regrips >= 4 and both == 0, "past 115 degrees the hands shuffle, one at a time", "%d re-grips, one hand always on" % rig.regrips)
	ok(longest < 0.15, "each takes about 0.12 s", "%.2f s" % longest)
	ok(absf(rig.hold[0] - PI) < 0.001 and absf(rig.hold[1]) < 0.001, "and they return to nine and three")
	# Finger capsules against the tube, across the whole range of grip tension.
	var worst := 9.0
	if FileAccess.file_exists("res://assets/hand_fit.json"):
		var hf: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/hand_fit.json"))
		worst = hf.clearance
		ok(worst >= 0.0, "glove surface never enters the rim tube", "%.2f mm at the closest vertex" % (worst * 1000))
		ok(hf.bones == 24, "24 bones a hand")
	# Column.
	var tr := TrackData.load_file("res://assets/home12.json")
	var k := KartPhysicsSolver.new()
	k.setup(KartSpecs.all()[0])
	k.place(0, 0, 0, 0)
	k.steer = 1.0
	var t90 := 0.0
	for i in 240:
		k.step()
		if t90 == 0.0 and k.wheel_a > 0.9 * k.LOCK: t90 = i / 240.0
	ok(absf(rad_to_deg(k.wheel_a) - 100) < 1.5 and t90 < 0.4, "wheel stops at 100 degrees", "90%% in %.2f s" % t90)
	# Ratio and Ackermann at the stop.
	var inn := rad_to_deg(k.angle[1])
	var out := rad_to_deg(k.angle[0])
	ok(inn > 36.0 and inn < 40.0 and out > 23.0 and out < 25.0 and absf((inn + out) / 2.0 - 30.0) < 0.3, "full lock: inside tyre 36 to 40, outside 23 to 25, average 30", "%.1f and %.1f" % [inn, out])
	k.delta = deg_to_rad(90) / k._steer_ratio
	k.spindles()
	ok(absf(rad_to_deg(k.angle[0] + k.angle[1]) / 2.0 - 27.0) < 0.5, "90 degrees of wheel is 27 of tyre", "%.1f" % (rad_to_deg(k.angle[0] + k.angle[1]) / 2.0))
	# Slammed from one side to the other, at both ends of the steering dial.
	for pct in [0.0, 100.0]:
		k.set_feel(pct, 62.5)
		k.place(0, 0, 0, 0)
		k.steer = -1.0
		for i in 360: k.step()
		k.steer = 1.0
		var top := 0.0
		var jerk := 0.0
		var was := 0.0
		var over := 0.0
		for i in 360:
			k.step()
			top = maxf(top, k.wheel_v)
			jerk = maxf(jerk, absf(k.wheel_v - was))
			was = k.wheel_v
			over = maxf(over, absf(k.wheel_a))
		ok(rad_to_deg(top) > 340 and rad_to_deg(top) < 480 and rad_to_deg(jerk) < 60 and over <= k.LOCK + 1e-6, "side to side runs at arm speed and eases in", "%.0f deg/s at %d %% steering" % [rad_to_deg(top), pct])
	k.set_feel(50, 50)
	var last := 2.0
	var fair := true
	for kmh in range(0, 95, 5):
		k.u = kmh / 3.6
		k.v = 0.0
		var m := KartInputProvider.max_steer(k)
		fair = fair and m <= last and (m == 1.0 or kmh > 15) and m * 30.0 > 12.0
		last = m
	ok(fair and last * 30.0 < 15.0, "keys and sticks: full lock to 15 km/h, easing to 12 to 15 degrees at top speed", "%.1f" % (last * 30.0))
	var sh := func(surf: int) -> float:
		var q := KartPhysicsSolver.new()
		q.setup(KartSpecs.all()[0])
		q.place(0, 0, 0, 11)
		var lo := 9.0
		var hi := -9.0
		for i in 480:
			q.surface[0] = surf
			q.surface[1] = 0
			q.throttle = 0.15
			q.step()
			if i > 120:
				lo = minf(lo, q.wheel_a)
				hi = maxf(hi, q.wheel_a)
		return rad_to_deg(hi - lo) / 2
	var smooth: float = sh.call(0)
	var kerb: float = sh.call(2)
	ok(kerb > 1.0 and kerb < 3.2 and smooth < 0.3, "kerbs shake the wheel, smooth floor does not", "+-%.1f deg on a kerb, +-%.2f deg on concrete" % [kerb, smooth])
	k.place(0, 0, 0, 9)
	k.steer = 0.0
	k.arm_grip = 0.0
	k.wheel_a = 0.7
	for i in 240: k.step()
	ok(absf(k.wheel_a) < 0.35, "let go and the tyres straighten the wheel by themselves", "%.0f deg from 40" % rad_to_deg(k.wheel_a))
	print("%d failed" % fails)
	quit(1 if fails else 0)
