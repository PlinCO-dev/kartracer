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

func at() -> Control:
	return root.gui_get_focus_owner()

func _init() -> void:
	_run.call_deferred()

func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 5: await process_frame
	var menu: GameMenu = main.menu
	check(at() == menu._go, "starts on Drive")

	# Walk everywhere the d-pad can go.
	var seen := [menu._go]
	var todo := [menu._go]
	while todo:
		var b: Control = todo.pop_back()
		for step: JoyButton in [JOY_BUTTON_DPAD_UP, JOY_BUTTON_DPAD_DOWN, JOY_BUTTON_DPAD_LEFT, JOY_BUTTON_DPAD_RIGHT]:
			b.grab_focus()
			await tap(step)
			if at() and at() not in seen:
				seen.append(at())
				todo.append(at())
	var missed := []
	for b: Button in menu.find_children("*", "Button", true, false):
		if b.is_visible_in_tree() and b not in seen: missed.append(b.text)
	check(missed.is_empty() and seen.size() > 10, "d-pad reaches all %d buttons %s" % [seen.size(), missed])

	# Tilt steering: level is straight, 30 degrees is full lock, and the thumb wheel stays until a sensor answers.
	var st := KartInputProvider.tilt_steer
	check(st.call(0.0) == 0.0 and st.call(0.02) == 0.0 and is_equal_approx(st.call(0.6), 1.0) and is_equal_approx(st.call(-0.6), -1.0) and st.call(0.2) > 0.3 and st.call(0.2) < 0.4, "tilt angle to steering")
	menu.set_mode(false, true)
	menu._btns.tilt.pressed.emit()
	check(main.input.tilt and not main.input.tilting() and menu.opt.tilt, "tilt switched on, thumb wheel kept without a sensor")
	menu._btns.tilt.pressed.emit()
	check(not main.input.tilt, "tilt switched off")
	menu.set_mode(false, false)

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

	menu._go.grab_focus()
	await stick(JOY_AXIS_LEFT_Y, -1.0)
	check(at() != menu._go and menu.is_ancestor_of(at()), "left stick moves")
	menu._btns.track[0].grab_focus()
	await tap(JOY_BUTTON_DPAD_RIGHT)
	await tap(JOY_BUTTON_A)
	check(menu.opt.track == 1, "A picks the other track")
	var help: bool = menu.opt.help
	menu._btns.help.grab_focus()
	await tap(JOY_BUTTON_A)
	check(menu.opt.help != help, "A flips a switch")
	await tap(JOY_BUTTON_B)
	check(not main.playing, "B does nothing before the first race")

	menu._go.grab_focus()
	await tap(JOY_BUTTON_A)
	check(main.playing and main.track_i == 1, "A on Drive starts the picked track")
	check(at() == null, "nothing holds focus while driving")
	await tap(JOY_BUTTON_DPAD_LEFT)
	await tap(JOY_BUTTON_A)
	check(at() == null and main.playing, "driving buttons stay with the kart")
	await tap(JOY_BUTTON_START)
	check(not main.playing and at() == menu._go, "Start pauses, on Carry on")
	await tap(JOY_BUTTON_B)
	check(main.playing, "B carries on")
	await tap(JOY_BUTTON_START)
	await tap(JOY_BUTTON_A)
	check(main.playing, "A carries on")
	print("menu: %d failures" % fails)
	quit(1 if fails else 0)
