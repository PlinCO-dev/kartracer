extends SceneTree
## godot --headless --path godot --fixed-fps 20 -s test/pads.gd
## Controllers and wheels, all pretend: the standard layout, another button for everything, pedals that rest anywhere,
## set-up step by step, and what is kept.
const PAD := 5
const WHEEL := 6
const RAW := 7
var bad := 0
var main: Node
var page: PadPage
var input: KartInputProvider
var heard := []

func ok(on: bool, what: String) -> void:
	bad += 0 if on else 1
	print(("ok    " if on else "FAIL  ") + what)

func frames(n: int) -> void:
	for i in n: await process_frame

func button(d: int, b: int, down: bool) -> void:
	var e := InputEventJoypadButton.new()
	e.device = d
	e.button_index = b
	e.pressed = down
	Input.parse_input_event(e)
	await frames(2)

func tap(d: int, b: int) -> void:
	await button(d, b, true)
	await button(d, b, false)

func axis(d: int, a: int, v: float) -> void:
	var e := InputEventJoypadMotion.new()
	e.device = d
	e.axis = a
	e.axis_value = v
	Input.parse_input_event(e)
	await frames(2)

func key(c: Key) -> void:
	for down in [true, false]:
		var e := InputEventKey.new()
		e.keycode = c
		e.physical_keycode = c
		e.pressed = down
		Input.parse_input_event(e)
		await frames(2)

func until(phase: int) -> void:
	for i in 100:
		if page.learner and page.learner.phase == phase: return
		await process_frame

## Pick an action on the page with the A button, then answer with a button.
func give(action: String, b: int, d := PAD) -> void:
	page.rows[action].grab_focus()
	await tap(d, JOY_BUTTON_A)
	await until(PadLearner.ASK)
	await tap(d, b)
	await frames(6)

func _init() -> void:
	_run.call_deferred()

func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await frames(5)
	page = main.menu.pad
	input = main.input
	var pads := input.pads
	for q: Array in [["pause", input.pause_pressed], ["camera", input.camera_pressed], ["reset", input.reset_pressed], ["map", input.marshal_pressed], ["order", input.order_pressed]]:
		q[1].connect(func() -> void: heard.append(q[0]))
	pads.pretend = {PAD: "Xbox Wireless Controller"}
	var menu: GameMenu = main.menu
	menu.turn_to("options")
	menu._btns.pad.grab_focus()
	await tap(PAD, JOY_BUTTON_A)
	ok(menu.page == "pad" and root.gui_get_focus_owner() == page.rows.steer, "options lead to the page")
	ok(page.rows.gas.text == "Throttle: right trigger or A" and page.rows.camera.text == "Camera: Y" and page.rows.map.text == "Map: not set", "standard: %s, %s, %s" % [page.rows.gas.text, page.rows.camera.text, page.rows.map.text])
	await axis(PAD, JOY_AXIS_TRIGGER_RIGHT, 1.0)
	await axis(PAD, JOY_AXIS_LEFT_X, -1.0)
	ok(page._bars.v[1] > 0.99 and page._bars.v[0] < -0.99, "the bars show the trigger and the stick")
	await axis(PAD, JOY_AXIS_TRIGGER_RIGHT, 0.0)
	await axis(PAD, JOY_AXIS_LEFT_X, 0.0)

	heard.clear()
	await give("camera", JOY_BUTTON_RIGHT_SHOULDER)
	ok(page.rows.camera.text == "Camera: right bumper" and heard.is_empty() and not page.listening(), "camera on the right bumper, and nothing else happened")
	await tap(PAD, JOY_BUTTON_Y)
	ok(heard.is_empty(), "its old button does nothing")
	await tap(PAD, JOY_BUTTON_RIGHT_SHOULDER)
	ok(heard == ["camera"], "the new one works")
	await give("map", JOY_BUTTON_B)
	ok(menu.page == "pad" and page.rows.map.text == "Map: B" and page.rows.brake.text == "Brake: left trigger", "B for the map leaves the brake on its trigger, and does not go back a page")
	await give("reset", JOY_BUTTON_START)
	ok(page.rows.reset.text == "Back on track: Start" and page.rows.pause.text == "Pause: Back", "taking the pause's button swaps the two")
	await give("order", JOY_BUTTON_DPAD_RIGHT)
	ok(page.rows.order.text == "Running order: d-pad right" and root.gui_get_focus_owner() == page.rows.order, "the d-pad too, without moving the choice")
	await button(PAD, JOY_BUTTON_DPAD_RIGHT, true)
	ok(input.steering(PAD) == 0.0, "then it no longer steers")
	await button(PAD, JOY_BUTTON_DPAD_RIGHT, false)

	# A stick for both pedals, a trigger for an action.
	for q: Array in [["gas", -1.0], ["brake", 1.0]]:
		page.rows[q[0]].grab_focus()
		await tap(PAD, JOY_BUTTON_A)
		await until(PadLearner.ASK)
		for v in [0.3, 0.7, 1.0]: await axis(PAD, JOY_AXIS_RIGHT_Y, q[1] * v)
		await until(PadLearner.LET_GO)
		await axis(PAD, JOY_AXIS_RIGHT_Y, 0.02)
		await frames(12)
	ok(page.rows.gas.text == "Throttle: right stick up" and page.rows.brake.text == "Brake: right stick down", "%s, %s" % [page.rows.gas.text, page.rows.brake.text])
	await axis(PAD, JOY_AXIS_RIGHT_Y, -0.5)
	var half := input.pressed(PAD, "gas")
	ok(half > 0.4 and half < 0.55 and input.pressed(PAD, "brake") == 0.0, "half way up is half throttle (%.2f), no brake" % half)
	await axis(PAD, JOY_AXIS_RIGHT_Y, 1.0)
	input.update(0.05, main.solver)
	ok(input.pressed(PAD, "brake") > 0.99 and input.pressed(PAD, "gas") == 0.0 and input.look == Vector2.ZERO, "down brakes, and that stick no longer looks round")
	await axis(PAD, JOY_AXIS_RIGHT_Y, 0.0)
	page.rows.camera.grab_focus()
	await tap(PAD, JOY_BUTTON_A)
	await until(PadLearner.ASK)
	await axis(PAD, JOY_AXIS_TRIGGER_LEFT, 1.0)
	await until(PadLearner.LET_GO)
	await axis(PAD, JOY_AXIS_TRIGGER_LEFT, 0.0)
	await frames(12)
	heard.clear()
	for v in [0.3, 0.6, 0.5, 0.7, 1.0, 0.0, 1.0, 0.0]: await axis(PAD, JOY_AXIS_TRIGGER_LEFT, v)
	ok(heard == ["camera", "camera"], "a trigger works as a button, once a press: %s" % [heard])

	# Calling it off, and nobody answering.
	var before := JSON.stringify(pads.of(PAD))
	page.rows.gas.grab_focus()
	await tap(PAD, JOY_BUTTON_A)
	await until(PadLearner.ASK)
	await key(KEY_ESCAPE)
	ok(not page.listening() and not input.deaf and menu.page == "pad", "Esc calls it off and stays on the page")
	page.rows.gas.pressed.emit()
	await until(PadLearner.ASK)
	await frames(180)
	ok(not page.listening() and JSON.stringify(pads.of(PAD)) == before, "nothing pressed changes nothing")
	page.rows.gas.pressed.emit()
	pads.pretend = {WHEEL: "Logitech G29 Driving Force raw"}
	await frames(4)
	ok(not page.listening() and page._dev == WHEEL, "unplugged half way does no harm")

	# A wheel nobody knows: pedals that rest at 1 and that the browser reports as 0 until they are touched.
	page.step_by_step.pressed.emit()
	await until(PadLearner.ASK)
	for v in [0.2, 0.5, 0.8]: await axis(WHEEL, 0, v)
	await until(PadLearner.LET_GO)
	await axis(WHEEL, 0, 0.0)
	for q: Array in [["gas", 5], ["brake", 6]]:
		await frames(10)
		await until(PadLearner.ASK)
		ok(page.learner.action == q[0], "then asks for: " + q[0])
		for v in [1.0, 0.4, -0.5, -1.0]: await axis(WHEEL, q[1], v)
		await until(PadLearner.LET_GO)
		for v in [0.0, 1.0]: await axis(WHEEL, q[1], v)
	for b in [12, 9, 4, 7]:
		await frames(10)
		await until(PadLearner.ASK)
		await tap(WHEEL, b)
	await frames(10)
	ok(not page.listening() and page.rows.gas.text == "Throttle: axis 6" and page.rows.brake.text == "Brake: axis 7" and page.rows.pause.text == "Pause: button 8", "seven steps: %s, %s, %s" % [page.rows.gas.text, page.rows.brake.text, page.rows.pause.text])
	ok(input.pressed(WHEEL, "gas") == 0.0 and input.pressed(WHEEL, "brake") == 0.0, "pedals up count as nothing")
	await axis(WHEEL, 5, 0.0)
	await axis(WHEEL, 0, -0.5)
	ok(absf(input.pressed(WHEEL, "gas") - 0.5) < 0.05 and is_equal_approx(input.steering(WHEEL), -0.5), "half a pedal is half (%.2f), the wheel stays one to one" % input.pressed(WHEEL, "gas"))
	await axis(WHEEL, 5, 1.0)
	await axis(WHEEL, 0, 0.0)

	# On the track with the first controller's own buttons.
	pads.pretend = {PAD: "Xbox Wireless Controller"}
	menu.turn_to("setup")
	menu.go.emit()
	await frames(5)
	main._count = 0.0
	await axis(PAD, JOY_AXIS_RIGHT_Y, -1.0)
	await axis(PAD, JOY_AXIS_LEFT_X, 0.6)
	await frames(10)
	ok(input.throttle > 0.3 and input.steer > 0.1 and main.solver.throttle > 0.0, "drives: throttle %.2f, steering %.2f" % [input.throttle, input.steer])
	await axis(PAD, JOY_AXIS_RIGHT_Y, 0.0)
	await axis(PAD, JOY_AXIS_LEFT_X, 0.0)
	await tap(PAD, JOY_BUTTON_BACK)
	ok(not main.playing and menu.page == "paused", "the pause is on Back now")
	await tap(PAD, JOY_BUTTON_BACK)
	ok(main.playing, "and carries on")
	await tap(PAD, JOY_BUTTON_BACK)

	# Kept, and put back.
	var next := PadMap.new()
	next.pretend = {PAD: "Xbox Wireless Controller", WHEEL: "Logitech G29 Driving Force raw", RAW: "Another pad raw"}
	next.read()
	ok(JSON.stringify(next.of(PAD).gas) == JSON.stringify(pads.of(PAD).gas) and next.told(WHEEL, "brake") == "axis 7" and not next.is_own(RAW), "each controller keeps its own")
	menu.turn_to("pad")
	await frames(3)
	page.usual.pressed.emit()
	ok(page.rows.gas.text == "Throttle: right trigger or A" and page.rows.map.text == "Map: not set", "standard buttons again")
	next.read()
	ok(not next.is_own(PAD) and next.is_own(WHEEL), "for that one only")
	Keep.write("controllers", '{"a": 3, "b": {"gas": "x"}, "Another pad raw": {"steer": [{"k": "a", "i": 900}], "gas": [{"k": "b", "i": 1}], "brake": [null]}}')
	next.read()
	ok(not next.is_own(RAW) and next.told(RAW, "steer") == "axis 1", "a damaged file does no harm")
	next.pretend = {PAD: "PS5 Controller"}
	ok(next.told(PAD, "gas") == "R2 or Cross" and next.told(PAD, "pause") == "Options", "PlayStation names: " + next.told(PAD, "gas"))
	Keep.write("controllers", "")
	print("%d failed" % bad)
	quit(bad)
