extends SceneTree
## godot --headless --path godot -s test/audio.gd
var fails := 0
func ok(c: bool, n: String, i := "") -> void:
	print(("  ok   " if c else "  FAIL ") + n + ("   " + i if i else ""))
	if not c: fails += 1
func _init() -> void: run()
func run() -> void:
	var m := TyreAudioModel.new()
	var t := SurfaceAudioProfile.table()
	var A := TyreAudioModel
	var at := func(slip: float, n: float, w: float, surf: int, temp := 60.0) -> PackedFloat32Array:
		m.wheel(0, slip, n, w, w * 0.14, 0.14, temp, t[surf])
		return m.out.slice(0, A.STRIDE)
	at.call(0.4, 600.0, 70.0, 0)
	var air: PackedFloat32Array = at.call(0.4, 0.0, 70.0, 0)
	ok(air[A.ROLL] + air[A.RUMBLE] + air[A.CAV] + air[A.SCRUB] + air[A.SQUEAL] + air[A.RIDGE] + air[A.CRACKLE] == 0.0, "a wheel with no load is silent in the same frame")
	ok(at.call(0.05, 400.0, 70.0, 1)[A.SCRUB] == 0.0 and at.call(0.18, 400.0, 70.0, 1)[A.SCRUB] > 0.0 and at.call(0.24, 400.0, 70.0, 1)[A.SQUEAL] == 0.0 and at.call(0.35, 400.0, 70.0, 1)[A.SQUEAL] > 0.0, "scrub runs from 0.08 to 0.25 slip, squeal starts past it")
	ok(at.call(0.2, 400.0, 70.0, 0)[A.SQUEAL] > 0.0 and at.call(0.2, 400.0, 70.0, 1)[A.SQUEAL] == 0.0, "sealed concrete sings earlier than asphalt")
	var c1: PackedFloat32Array = at.call(0.02, 300.0, 70.0, 0)
	var c2: PackedFloat32Array = at.call(0.02, 1100.0, 70.0, 0)
	ok(c2[A.CAV] > 2.5 * c1[A.CAV] and c1[A.CAV_F] >= 180.0 and c2[A.CAV_F] <= 240.0, "carcass resonance grows with load", "%.0f to %.0f Hz" % [c1[A.CAV_F], c2[A.CAV_F]])
	ok(absf(at.call(0.02, 400.0, 60.0, 2)[A.RIDGE_F] - 60.0 * 0.14 / 0.14) < 0.01, "kerb rate is wheel speed over ridge spacing")
	var cold: float = at.call(0.4, 400.0, 70.0, 0, 30.0)[A.SQUEAL_F]
	var hot: float = at.call(0.4, 400.0, 70.0, 0, 110.0)[A.SQUEAL_F]
	ok(hot < cold and hot >= 800.0 and cold <= 1600.0, "squeal drops as the tyre heats", "%.0f to %.0f Hz" % [cold, hot])
	ok(at.call(0.4, 400.0, 70.0, 3)[A.CRACKLE] > 0.1 and at.call(0.4, 400.0, 70.0, 3)[A.SQUEAL] < 0.02, "dust crackles and does not squeal")
	var sp := at.call(0.02, 400.0, 0.0, 0) as PackedFloat32Array
	m.wheel(0, 1.0, 400.0, 0.0, 9.0, 0.14, 60.0, t[0])
	ok(sp[A.ROLL] == 0.0 and m.out[A.ROLL] == 0.0 and m.out[A.SQUEAL] > 0.08, "a locked wheel at speed squeals but does not roll")
	m.wheel(0, 0.4, 400.0, 70.0, 9.8, 0.14, 40.0, t[0])
	var h := m.out.duplicate()
	KartAudio.tune(h)
	ok(h[A.SQUEAL_F] < 1000.0 and h[A.SCRUB_F] > 2300.0 and h[A.SCRUB_F] < 3400.0 and absf(KartAudio.motor_hz(0.0) - 160.0) < 10.0 and absf(KartAudio.motor_hz(25.0) - 435.0) < 10.0, "tyres follow the recording, the motor hums an octave below it", "motor %.0f to %.0f Hz, tyre hiss %.0f, squeal %.0f" % [KartAudio.motor_hz(0.0), KartAudio.motor_hz(25.0), h[A.SCRUB_F], h[A.SQUEAL_F]])
	var k := KartPhysicsSolver.new()
	k.setup(KartSpecs.electric())
	k.place(0, 0, 0, 10)
	k.step()
	m.update(k)
	var m0 := OS.get_static_memory_usage()
	for i in 2000:
		m.update(k)
	ok(OS.get_static_memory_usage() - m0 < 256, "2000 frames allocate nothing")
	# The two switches: motors, and everything else.
	var n := NativeKartAudio.new()
	root.add_child(n)
	await process_frame
	var d := PackedFloat32Array()
	d.resize(KartAudio.SIZE)
	d[KartAudio.MASTER] = 1.0
	var mute := func(b: String) -> bool: return AudioServer.is_bus_mute(AudioServer.get_bus_index(b))
	var seen := []
	for q: Array in [[1.0, 1.0], [0.0, 1.0], [1.0, 0.0]]:
		d[KartAudio.ENGINE] = q[0]
		d[KartAudio.EFFECTS] = q[1]
		n.write(d)
		seen.append([mute.call("Engine"), mute.call("Effects")])
	ok(seen == [[false, false], [true, false], [false, true]], "engine sound and the other sounds have a switch each")
	var astray := []
	for v: AudioStreamPlayer in n.find_children("*", "AudioStreamPlayer", true, false):
		var b := v.bus
		while b != &"Engine" and b != &"Effects" and b != &"Master": b = AudioServer.get_bus_send(AudioServer.get_bus_index(b))
		if b == &"Master": astray.append(v)
	ok(astray == [n.tone] and n.motor.p.bus == &"Engine" and n.rivals[0].p.bus == &"Engine" and n.wind.p.bus == &"Effects", "every looping sound belongs to one of them")
	n.queue_free()
	print("%d failed" % fails)
	quit(1 if fails else 0)
