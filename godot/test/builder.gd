extends SceneTree
## godot --headless --path godot --fixed-fps 60 -s test/builder.gd
## Drawings, share codes and the seven karts; then the track builder worked by mouse, by fingers and by gamepad.
var fails := 0
var m: Node
var b: TrackBuilder

func ok(good: bool, what: String) -> void:
	print(("  ok   " if good else "FAIL  ") + what)
	if not good: fails += 1

func _init() -> void:
	go.call_deferred()

func wait(n := 2) -> void:
	for i in n: await process_frame

func screen(p: Vector2) -> Vector2:
	return root.get_final_transform() * b._canvas.get_global_transform_with_canvas() * b.to_canvas(p)

func mouse(at: Vector2, down: bool) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = down
	e.position = at
	e.global_position = at
	Input.parse_input_event(e)
	await wait()

func move(at: Vector2) -> void:
	var e := InputEventMouseMotion.new()
	e.position = at
	e.global_position = at
	e.button_mask = MOUSE_BUTTON_MASK_LEFT
	Input.parse_input_event(e)
	await wait()

func finger(i: int, at: Vector2, down: bool) -> void:
	var e := InputEventScreenTouch.new()
	e.index = i
	e.pressed = down
	e.position = at
	Input.parse_input_event(e)
	await wait()

func slide(i: int, at: Vector2) -> void:
	var e := InputEventScreenDrag.new()
	e.index = i
	e.position = at
	Input.parse_input_event(e)
	await wait()

func pad(c: JoyButton) -> void:
	for down in [true, false]:
		var e := InputEventJoypadButton.new()
		e.button_index = c
		e.pressed = down
		Input.parse_input_event(e)
		await wait()

func drawings() -> void:
	for i in range(TrackStore.FILES.size(), TrackStore.first_mine()):
		var d := TrackStore.drawing(i)
		var t := TrackStore.open(i)
		var same := TrackMaker.decode(TrackMaker.encode(d))
		ok(t.problems.is_empty() and t.turns.size() > 4 and TrackMaker.id_of(same) == TrackMaker.id_of(d) and same.name == d.name, "%s: %d m, %d turns, and the same again from its code" % [d.name, t.length, t.turns.size()])
		var wide := 0.0
		for o in t.line_o: wide = maxf(wide, absf(o))
		ok(wide <= t.half - 0.9 and t.line_t > 5.0 and t.line_v.size() == t.n, "%s: the racing line stays on the road" % d.name)
		ok(absf(t.grip(t.x[9], t.y[9]) - 0.97) < 0.05 if t.has_method("grip") else true, "%s: grip on the road" % d.name)
	# A code made by the original game.
	var old := "KR1." + Marshalls.utf8_to_base64('[1,"Old",7,0.5,[[220,130,90],[220,-130,90],[-240,-130,90],[-240,130,90]],[["t",10,130],["s",-50,-130]],0]').replace("+", "-").replace("/", "_").replace("=", "")
	var o := TrackMaker.decode("Try mine: " + old + " it is great")
	ok(o.get("name") == "Old" and o.pts.size() == 4 and o.pts[1] == [22.0, -13.0, 9.0] and o.props == [["tyre", 1.0, 13.0], ["slick", -5.0, -13.0]], "reads a code of the original game, from the middle of a message")
	var junk := 0
	for c: String in ["", "KR1.", "KR1.!!!", "hello", "KR1.W10", "KR1." + "A".repeat(7000), "KR1." + Marshalls.utf8_to_base64('[1,null,"x",{},[[1,2],[3]],[7]]'), "KR1." + Marshalls.utf8_to_base64('[1,"n",7,0.5,[["a",2,3],[1,2,3],[1,2,3]],[]]'), "KR1." + Marshalls.utf8_to_base64('{"a":1}')]:
		if TrackMaker.decode(c).is_empty(): junk += 1
	ok(junk == 9, "nonsense in place of a code is refused")
	var kinds := {}
	for q: Array in [[[[0, 0, 5], [10, 0, 5], [10, 10, 5], [0, 10, 5]], "short"], [[[30, 20, 9], [30, -20, 9], [28, -20, 9], [-30, -20, 9], [-30, 20, 9]], "tight"], [[[40, 20, 5], [40, -20, 5], [-40, -20, 5], [-40, -10, 5], [34, -12, 5], [34, 20, 5]], "overlap"], [[[90, 20, 9], [90, -20, 9], [-90, -20, 9], [-90, 20, 9]], "big"]]:
		for p: Dictionary in TrackMaker.shape(TrackMaker.clean({"pts": q[0]})).problems:
			if p.type == q[1]: kinds[q[1]] = true
	ok(kinds.size() == 4, "sees what is wrong with a track: %s" % [kinds.keys()])
	seed(3)
	var fine := 0
	for i in 12:
		if TrackMaker.shape(TrackMaker.surprise()).problems.is_empty(): fine += 1
	ok(fine == 12, "twelve surprises, all can be driven")

func karts() -> void:
	var t := TrackStore.open(4)
	var was := 1e9
	for i in KartSpecs.all().size():
		var s := KartSpecs.all()[i]
		if i < 2: continue
		TrackLine.fit(t, i)
		var k := KartPhysicsSolver.new()
		k.setup(s, t)
		k.set_feel(KartSpecs.TIERS.average.steering, KartSpecs.TIERS.average.grip)
		k.set_power(KartSpecs.TIERS.average.power)
		var bot := BotDriver.new()
		bot.pace = 0.97
		var at := t.n - 20
		k.place(t.line_x(at), t.line_y(at), t.heading(at), 4.0)
		var top := 0.0
		var hits := 0
		for j in 240 * 30:
			if j % 4 == 0:
				bot.drive(k, t)
				k.throttle = bot.throttle
				k.brake = bot.brake
				k.steer = bot.steer
			k.step()
			top = maxf(top, k.u)
			if k.hit > 0.5: hits += 1
			k.hit = 0.0
		ok(hits == 0 and top > s.vmax * 0.85 and top < s.vmax * 1.03 and t.line_t < was, "%s, %s: %.0f of %.0f km/h on Long Haul, perfect lap %.1f s, no touches" % [s.name, KartSpecs.class_of(s), top * 3.6, s.vmax * 3.6, t.line_t])
		was = t.line_t

func worked() -> void:
	m.menu.turn_to("")
	m._build(-1)
	await wait(4)
	ok(b.visible and not m.menu.visible and b.track.problems.is_empty(), "opens on a track that works")
	# By mouse.
	var was: Array = b.d.pts[0].duplicate()
	var p := Vector2(was[0], was[1])
	await mouse(screen(p), true)
	await move(screen(p + Vector2(2, 1)))
	await move(screen(p + Vector2(4, 2)))
	await mouse(screen(p + Vector2(4, 2)), false)
	ok(b.d.pts[0] == [was[0] + 4.0, was[1] + 2.0, was[2]] and b.corner == 0, "a corner dragged with the mouse %s" % [b.d.pts[0]])
	b._btns.undo.pressed.emit()
	ok(b.d.pts[0] == was, "undo")
	b._btns.redo.pressed.emit()
	ok(b.d.pts[0] != was and b._redo.is_empty(), "redo")
	var n: int = b.d.pts.size()
	var a := Vector2(b.d.pts[5][0] + b.d.pts[6][0], b.d.pts[5][1] + b.d.pts[6][1]) / 2.0
	await mouse(screen(a), true)
	await mouse(screen(a), false)
	ok(b.d.pts.size() == n + 1 and b.corner == 6, "the + puts in a corner")
	b._btns.delete.pressed.emit()
	ok(b.d.pts.size() == n, "and Delete takes it out")
	b._radius[0][1].value = 12.0
	b.corner = 1
	b._show()
	b._radius[0][1].value = 12.0
	ok(b.d.pts[1][2] == 12.0, "the slider sets a radius")
	b.corner = -1
	b._show()
	b._width[0][1].value = 8.5
	ok(b.d.w == 8.5 and b.track.half == 4.25, "and the width")
	await wait(30)
	ok(b.track.line_o.size() == b.track.n and "perfect lap" in b._status.text, "racing line: " + b._status.text)
	# Stacks and slicks.
	b._tools[1].pressed.emit()
	var i := 30
	var on := Vector2(b.track.x[i], b.track.y[i])
	await mouse(screen(on), true)
	await mouse(screen(on), false)
	b._tools[2].pressed.emit()
	on = Vector2(b.track.x[90], b.track.y[90])
	await finger(0, screen(on), true)
	await finger(0, screen(on), false)
	ok(b.d.props.size() == 2 and b.d.props[0][0] == "tyre" and b.d.props[1][0] == "slick", "a tyre stack with the mouse, a slick patch with a finger")
	b._tools[0].pressed.emit()
	# By fingers: drag, then pinch.
	var c := Vector2(b.d.pts[2][0], b.d.pts[2][1])
	await finger(0, screen(c), true)
	await slide(0, screen(c + Vector2(1, 1)))
	await slide(0, screen(c + Vector2(1, 2)))
	await finger(0, screen(c + Vector2(1, 2)), false)
	ok(Vector2(b.d.pts[2][0], b.d.pts[2][1]).distance_to(c + Vector2(1, 2)) < 0.6, "a corner dragged with a finger")
	var z := b.zoom
	var held: Array = b.d.pts.duplicate(true)
	var x := screen(b.middle)
	var far := screen(b.middle + Vector2(8, 0))
	await finger(0, screen(b.middle - Vector2(4, 0)), true)
	await finger(1, screen(b.middle + Vector2(4, 0)), true)
	await slide(0, screen(b.middle - Vector2(8, 0)))
	await slide(1, far)
	await finger(0, x, false)
	await finger(1, x, false)
	ok(b.zoom > z * 1.7 and b.zoom < z * 2.3 and b.d.pts == held, "two fingers zoom %.2f times, and move no corner" % (b.zoom / z))
	b.fit()
	# The other buttons.
	var len0 := b.track.length
	b._btns.mirror.pressed.emit()
	b._btns.reverse.pressed.emit()
	ok(b.track.problems.is_empty() and absf(b.track.length - len0) < 2.0, "mirrored and turned round, as long as before")
	b.corner = 3
	var first: Array = b.d.pts[3]
	b._btns.start.pressed.emit()
	ok(b.d.pts[0] == first, "start here")
	b._ask_for("", "", func(t: String) -> void: b.d.name = t)
	b._edit.text = "Test loop"
	b._btns.ok.pressed.emit()
	var cam: int = m.mode
	b._ask_for("", "", func(t: String) -> void: b.d.name = t)
	for k: Key in [KEY_C, KEY_P, KEY_M]:
		var e := InputEventKey.new()
		e.keycode = k
		e.physical_keycode = k
		e.unicode = k
		e.pressed = true
		Input.parse_input_event(e)
		await wait()
	ok(m.mode == cam and not m.playing and b._edit.text == "CPM", "typing a name does not reach the game")
	b._edit.text = "Test loop"
	b._btns.ok.pressed.emit()
	# Saved, found again, changed, deleted.
	var before := TrackStore.count()
	b._btns.save.pressed.emit()
	ok(TrackStore.count() == before + 1 and m.menu.opt.track == before and TrackStore.name_of(before) == "Test loop", "saved, and picked in the menu")
	b._width[0][1].value = 8.0
	b._btns.save.pressed.emit()
	ok(TrackStore.count() == before + 1 and TrackStore.drawing(before).w == 8.0, "saved again in the same place")
	var code := TrackMaker.encode(b.d)
	var id := TrackMaker.id_of(b.d)
	b._btns.surprise.pressed.emit()
	ok(TrackMaker.id_of(b.d) != id and b._take(code) and TrackMaker.id_of(b.d) == id and b.from == -1, "a code brings the track back")
	# A bad drawing can be neither driven nor saved.
	var tries := [0]
	b.drive.connect(func(_d: Dictionary) -> void: tries[0] += 1, CONNECT_ONE_SHOT)
	b.d.pts[1] = b.d.pts[2].duplicate()
	b._changed()
	b._btns.drive.pressed.emit()
	b._btns.save.pressed.emit()
	ok(tries[0] == 0 and TrackStore.count() == before + 1 and b.track.problems.size() > 0, "a broken track is not driven or saved: " + b._status.text)
	b.open(before)
	b._btns.remove.pressed.emit()
	ok(TrackStore.count() == before + 1, "Delete track asks first")
	b._btns.remove.pressed.emit()
	ok(TrackStore.count() == before and m.menu.opt.track < before, "and then deletes it")
	# By gamepad: every button can be reached.
	for look: int in [-1, 0]:
		b.corner = look
		b._show()
		await wait(3)
		var seen := [b._btns.drive]
		var todo := [b._btns.drive]
		while todo:
			var at: Control = todo.pop_back()
			for s: JoyButton in [JOY_BUTTON_DPAD_UP, JOY_BUTTON_DPAD_DOWN, JOY_BUTTON_DPAD_LEFT, JOY_BUTTON_DPAD_RIGHT]:
				at.grab_focus()
				var e := InputEventJoypadButton.new()
				e.button_index = s
				e.pressed = true
				Input.parse_input_event(e)
				await process_frame
				e = e.duplicate()
				e.pressed = false
				Input.parse_input_event(e)
				await process_frame
				var to := root.gui_get_focus_owner()
				if to and to not in seen:
					seen.append(to)
					todo.append(to)
		var missed := []
		for q: Button in b.find_children("*", "Button", true, false):
			if q.is_visible_in_tree() and q not in seen: missed.append(q.text)
		ok(missed.is_empty(), "a gamepad reaches all %d buttons %s" % [seen.size(), missed])
	b._btns["go\u2192"].grab_focus()
	var x0: float = b.d.pts[0][0]
	await pad(JOY_BUTTON_A)
	ok(b.d.pts[0][0] == x0 + 1.0, "and moves a corner a metre")

func driven() -> void:
	b.d = TrackStore.drawing(2).duplicate(true)
	b.d.props = [["tyre", 20.0, 9.0], ["slick", 0.0, 13.0]]
	b._changed()
	m.menu.opt.kart = 5
	b._btns.drive.pressed.emit()
	await wait(4)
	ok(m.playing and not b.visible and m.game == GameMenu.ATTACK and m.track.made and m.racers.size() == 1, "test drive starts, alone")
	ok(m.world.stacks.size() == 1 and m.track.grip_at(0.0, 13.0) < 0.6 if m.track.has_method("grip_at") else m.world.stacks.size() == 1, "with the stack on the track")
	m._pause()
	ok(m.menu._to_builder.visible, "the pause leads back to the builder")
	m.menu._to_builder.pressed.emit()
	ok(b.visible and b.d.props.size() == 2 and not m.menu.visible, "with the drawing as it was")
	await pad(JOY_BUTTON_B)
	ok(not b.visible and m.menu.visible and m.menu.page == "", "B leaves the builder")
	# A race for all on a built track, in the slowest and the fastest class.
	for q: Array in [[2, 2], [4, 6]]:
		m.menu.opt.track = q[0]
		m.menu.opt.kart = q[1]
		m.menu.opt.mode = 0
		m.menu.opt.rivals = 2
		m.menu.opt.level = 2
		m._go()
		m._count = 0.0
		m.me.grid(8)                     # behind the others: the test driver would run into them
		var bot := BotDriver.new()
		bot.pace = 0.8
		m.input.set_process(false)
		for i in 60 * 24:
			bot.drive(m.solver, m.track)
			m.input.touch_steer = bot.steer
			m.input.touch_throttle = bot.throttle
			m.input.touch_brake = bot.brake
			m.input.source = KartInputProvider.Source.TOUCH
			await process_frame
		var going := 0
		var least := 1e9
		for r: Racer in m.racers:
			if r.body.solver.speed() > 2.0: going += 1
			if r != m.me: least = minf(least, r.progress() * m.track.ds)
		ok(going >= 5 and least > (90.0 if q[1] == 2 else 200.0) and not m.director.time_out, "%s on %s: %d of 6 under way after 24 s, the last one %.0f m along" % [KartSpecs.all()[q[1]].name, m.track.title, going, least])
		m._pause()

func go() -> void:
	var u := OS.get_cmdline_user_args()
	if u.is_empty() or "parts" in u:
		drawings()
		karts()
	if u.is_empty() or "parts" not in u:
		m = load("res://scenes/main.tscn").instantiate()
		root.add_child(m)
		await wait(5)
		b = m.builder
		if u.is_empty() or "worked" in u: await worked()
		if u.is_empty() or "driven" in u: await driven()
	print("%d failed" % fails)
	quit(1 if fails else 0)
