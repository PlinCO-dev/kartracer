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
