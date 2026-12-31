extends SceneTree
## godot --headless --path godot --fixed-fps 20 -s test/menu.gd
## Works the menu with a pretend gamepad: every button can be reached, picked, and none of it
## leaks into the race.
var fails := 0
var main: Node

func check(ok: bool, what: String) -> void:
	print(("ok    " if ok else "FAIL  ") + what)
	if not ok: fails += 1

func send(e: InputEvent) -> void:
	Input.parse_input_event(e)
	await process_frame
	await process_frame

func tap(b: JoyButton) -> void:
	for down in [true, false]:
		var e := InputEventJoypadButton.new()
		e.button_index = b
		e.pressed = down
		await send(e)

func stick(axis: JoyAxis, v: float) -> void:
	for x in [v, 0.0]:
		var e := InputEventJoypadMotion.new()
		e.axis = axis
		e.axis_value = x
		await send(e)

func key(c: Key) -> void:
	for down in [true, false]:
		var e := InputEventKey.new()
		e.keycode = c
		e.physical_keycode = c
		e.pressed = down
		await send(e)

## Every button the d-pad gets to from here.
func walk(from: Control) -> Array:
	var seen := [from]
	var todo := [from]
	while todo:
		var b: Control = todo.pop_back()
		for step: JoyButton in [JOY_BUTTON_DPAD_UP, JOY_BUTTON_DPAD_DOWN, JOY_BUTTON_DPAD_LEFT, JOY_BUTTON_DPAD_RIGHT]:
			b.grab_focus()
			await tap(step)
			if at() and at() not in seen:
				seen.append(at())
				todo.append(at())
	return seen

func at() -> Control:
	return root.gui_get_focus_owner()

func _init() -> void:
	_run.call_deferred()

func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 5: await process_frame
	var menu: GameMenu = main.menu
	check(at() == menu._tiles[0], "starts on Race")

	# The advanced settings stay out of sight, and their keys dead, until the passcode has been given.
	var tuned := func() -> Array: return [main.feel.duplicate(), main.barrier_kg, main.barrier_push, main.hud.telemetry]
	var before: Array = tuned.call()
	var all_keys := func() -> void:
		for c: Key in [KEY_1, KEY_4, KEY_6, KEY_8, KEY_9, KEY_T]: await key(c)
		await tap(JOY_BUTTON_X)
	await all_keys.call()
	check(tuned.call() == before and not main._dials.visible and not main._tyres_b.visible, "testing keys and dials are off while locked")
	menu._btns.advanced.grab_focus()
	await tap(JOY_BUTTON_A)
	check(menu.page == "lock" and at() == menu._first.lock, "advanced settings ask for the passcode")
	for c: Key in [KEY_P, KEY_A, KEY_S, KEY_S]: await key(c)
	check(menu.page == "lock" and not menu.open and not main.playing, "a wrong passcode opens nothing, and its letters do not reach the race")
	var pad := {}
	for b: Button in menu._pages.lock.find_children("*", "Button", true, false): pad[b.text] = b
	check(pad.size() == 28, "26 letters, Delete and Back to tap")
	for c: String in ["B", "X", "Delete", "O", "S", "S"]:
		pad[c].grab_focus()
		await tap(JOY_BUTTON_A)
	check(menu.open and menu.page == "advanced" and main._tyres_b.visible and main._dials.visible, "the passcode opens them")
	var kept: Array = tuned.call()
	await all_keys.call()
	check(tuned.call() != kept and main.hud.telemetry == false, "then the keys work")
	for c: Key in [KEY_2, KEY_3, KEY_5, KEY_7, KEY_0]: await key(c)
	check(tuned.call() == kept, "and back %s %s" % [tuned.call(), kept])
	# Walk everywhere the d-pad can go, on every page.
	var perfect := LapBook.perfect(main.track, 0, 0)
	main.coach.setup(main.track, perfect)
	main.laps_done.assign([perfect, perfect])
	main.lap_numbers.assign([1, 2])
	for p: String in ["", "setup", "paused", "results", "review", "options", "pad", "driver", "name", "number", "advanced"]:
		menu.turn_to(p)
		var seen := await walk(menu._first[p])
		var missed := []
		for b: Button in menu.find_children("*", "Button", true, false):
			if b.is_visible_in_tree() and b not in seen: missed.append(b.text)
		check(missed.is_empty() and seen.size() > 2, "d-pad reaches all %d buttons of page \"%s\" %s" % [seen.size(), p, missed])
	menu.turn_to("options")
	menu._btns.engine.grab_focus()
	await tap(JOY_BUTTON_A)
	check(not main.audio.engine_on and main.audio.on, "engine sound switched off, the others stay on")
	menu._btns.sound.pressed.emit()
	menu._btns.engine.pressed.emit()
	check(main.audio.engine_on and not main.audio.on, "the others off, engine sound on")
	menu._btns.sound.pressed.emit()
	await tap(JOY_BUTTON_B)
	check(menu.page == "results", "B goes back to the page it came from")
	await tap(JOY_BUTTON_B)
	check(menu.page == "" and at() == menu._tiles[0], "and to the first page")
	main.laps_done.clear()
	menu.turn_to("advanced")
	for i in 3: await process_frame

	# Tilt steering: level is straight, 30 degrees is full lock, and the thumb wheel stays until a sensor answers.
	var st := KartInputProvider.tilt_steer
	check(st.call(0.0) == 0.0 and st.call(0.02) == 0.0 and is_equal_approx(st.call(0.6), 1.0) and is_equal_approx(st.call(-0.6), -1.0) and st.call(0.2) > 0.3 and st.call(0.2) < 0.4, "tilt angle to steering")
	menu.set_touch(true)
	menu._btns.tilt.pressed.emit()
	check(main.input.tilt and not main.input.tilting() and menu.opt.tilt, "tilt switched on, thumb wheel kept without a sensor")
	menu._btns.tilt.pressed.emit()
	check(not main.input.tilt, "tilt switched off")
	menu.set_touch(false)

	var was: float = main.barrier_push
	menu._pushes[0][1].value = 100.0
	check(main.world.push == 100.0 and main.world.walls[0].push == 1.0 and menu._pushes[1][1].value == 100.0, "barrier push slider reaches the barriers and the one beside the track")
	menu._pushes[0][1].value = was
	check(main.barrier_push == was, "and back")
	# By finger, on a phone: press near the right end, then slide to the left end.
	for q: Array in [[menu._weights[0][1], "weight"], [menu._pushes[0][1], "push"]]:
		var s: HSlider = q[0]
		var old := s.value
		var r := root.get_final_transform() * s.get_global_transform_with_canvas()
		var t := InputEventScreenTouch.new()
		t.pressed = true
		t.position = r * Vector2(s.size.x * 0.9, s.size.y * 0.5)
		Input.parse_input_event(t)
		for i in 2: await process_frame
		var high := s.value
		var d := InputEventScreenDrag.new()
		d.position = r * Vector2(2, s.size.y * 0.5)
		d.relative = d.position - t.position
		Input.parse_input_event(d)
		for i in 2: await process_frame
		var low := s.value
		t = t.duplicate()
		t.pressed = false
		t.position = d.position
		Input.parse_input_event(t)
		for i in 2: await process_frame
		check(high > s.max_value * 0.8 and low == s.min_value, "a finger moves the %s slider: %s, then %s" % [q[1], high, low])
		s.value = old

	var steer: float = main.feel.steering
	menu._dials.steering[0][1].value = 80.0
	check(main.feel.steering == 80.0 and main.solver.steering_pct == 80.0, "steering slider reaches the kart")
	menu._dials.steering[0][1].value = steer
	menu._btns.dials.pressed.emit()
	check(not main._dials.visible and main._tyres_b.visible, "the dials beside the track can be put away")
	menu._btns.dials.pressed.emit()
	menu.lock()
	check(not menu.open and menu.page == "" and not main._dials.visible and not main.input.advanced and main.feel.steering == steer, "locked again, settings kept")

	menu._tiles[0].grab_focus()
	await tap(JOY_BUTTON_A)
	check(menu.page == "setup" and at() == menu._go, "A on Race leads to its page, on Drive")
	await stick(JOY_AXIS_LEFT_Y, -1.0)
	check(at() != menu._go and menu.is_ancestor_of(at()), "left stick moves")
	menu._btns.track[0].grab_focus()
	await tap(JOY_BUTTON_DPAD_RIGHT)
	await tap(JOY_BUTTON_A)
	check(menu.opt.track == 1, "A picks the other track")
	var help: bool = menu.opt.help
	menu.turn_to("options")
	menu._btns.help.grab_focus()
	await tap(JOY_BUTTON_A)
	check(menu.opt.help != help, "A flips a switch")
	await key(KEY_ESCAPE)
	check(menu.page == "" and not main.playing, "Esc goes back a page")
	await tap(JOY_BUTTON_B)
	check(not main.playing and menu.page == "", "B does nothing before the first race")

	await tap(JOY_BUTTON_A)
	await tap(JOY_BUTTON_A)
	check(main.playing and main.track.id == "home12", "A on Drive starts the picked track")
	check(at() == null, "nothing holds focus while driving")
	await tap(JOY_BUTTON_DPAD_LEFT)
	await tap(JOY_BUTTON_A)
	check(at() == null and main.playing, "driving buttons stay with the kart")
	await tap(JOY_BUTTON_START)
	check(not main.playing and at() == menu._on, "Start pauses, on Carry on")
	await tap(JOY_BUTTON_B)
	check(main.playing, "B carries on")
	await tap(JOY_BUTTON_START)
	await tap(JOY_BUTTON_A)
	check(main.playing, "A carries on")
	await key(KEY_ESCAPE)
	check(not main.playing and menu.page == "paused", "Esc pauses")
	menu.turn_to("")
	check(menu._back_to_it.visible, "from the first page there is a way back to the race")
	await key(KEY_ESCAPE)
	await key(KEY_ESCAPE)
	check(main.playing, "Esc twice carries on")
	print("menu: %d failures" % fails)
	quit(1 if fails else 0)
