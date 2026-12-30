extends SceneTree
## godot --headless --path godot --fixed-fps 20 -s test/card.gd
## The player's own name, number and colours: written with keys and with a gamepad, worn by the kart, told apart from the
## rivals', shown in the results, and still there next time.
var bad := 0
var main: Node

func ok(on: bool, what: String) -> void:
	bad += 0 if on else 1
	print(("ok    " if on else "FAIL  ") + what)

func key(c: Key, u := 0) -> void:
	for down in [true, false]:
		var e := InputEventKey.new()
		e.keycode = c
		e.physical_keycode = c
		e.unicode = u
		e.pressed = down
		Input.parse_input_event(e)
		await process_frame
		await process_frame

func press(b: Button) -> void:
	b.grab_focus()
	for down in [true, false]:
		var e := InputEventJoypadButton.new()
		e.button_index = JOY_BUTTON_A
		e.pressed = down
		Input.parse_input_event(e)
		await process_frame
		await process_frame

func pad(page: String) -> Dictionary:
	var out := {}
	for b: Button in main.menu._pages[page].find_children("*", "Button", true, false): out[b.text] = b
	return out

func _init() -> void:
	_run.call_deferred()

func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 5: await process_frame
	var menu: GameMenu = main.menu
	var me: Racer = main.me
	ok(me.title == "You" and me.number == 51 and me.color.is_equal_approx(Color(0.094, 0.408, 0.871)), "starts as You, 51, in blue")
	main._camera(0)
	await press(menu._btns.driver)
	ok(menu.page == "driver" and me.view.helmet.visible and me.view.collar.visible, "the page shows the whole driver, also from the seat")
	var was := me.view.position
	for i in 20: await process_frame
	ok(me.view.position.is_equal_approx(was), "and the kart stands still for it")

	await press(menu._who)
	for c in "zoe  b": await key(KEY_SPACE if c == " " else OS.find_keycode_from_string(c.to_upper()), c.unicode_at(0))
	ok(menu._typed == "zoe b", "typed: \"%s\"" % menu._typed)
	for i in 5: await key(KEY_BACKSPACE)
	await key(KEY_Z, 0x5A)
	await key(KEY_O, 0xEB)
	await key(KEY_ENTER)
	ok(menu.page == "driver" and me.title == "Z\u00eb", "accents too, Enter is Done: %s" % me.title)
	await press(menu._who)
	var k := pad("name")
	for i in 3: await press(k.Delete)
	for c: String in ["A", "N", "N", "A", "Space", "L", "E", "E", "Space"]: await press(k[c])
	ok(menu._typed == "Anna Lee ", "tapped: \"%s\"" % menu._typed)
	await press(k.Done)
	ok(me.title == "Anna Lee", "goes on the board as \"%s\"" % me.title)
	await press(menu._who)
	for i in 20: await key(KEY_W, 0x77)
	ok(menu._typed.length() == DriverCard.LONGEST, "no longer than %d" % DriverCard.LONGEST)
	await key(KEY_ESCAPE)
	ok(menu.page == "driver" and me.title == "Anna Lee", "Esc leaves the name as it was")

	await press(menu._no)
	k = pad("number")
	for c in ["0", "7", "2", "5"]: await press(k[c])
	ok(menu._typed == "72", "two digits, no nought in front: %s" % menu._typed)
	await press(k.Done)
	await press(menu._no)
	await press(k.Done)
	ok(me.number == 72, "left empty the number stays: %d" % me.number)
	await press(menu._swatches.body[2][1])
	await press(menu._swatches.line[2][2])
	await press(menu._swatches.helmet[2][5])
	var top: ShaderMaterial = me.view._team_helmet.material_override
	ok(me.color.is_equal_approx(Color("#c8202a")) and me.view.paint.get_shader_parameter("line_c").is_equal_approx(Color("#1a1b1e")), "red kart, black stripes")
	ok(top.get_shader_parameter("main_c").is_equal_approx(DriverCard.HELMET[5][1]) and me.view.suits[0].get_shader_parameter("main_c").is_equal_approx(me.color), "black helmet, red suit")
	ok(me.view.plates.all(func(l: Label3D) -> bool: return l.text == "72") and me.view.hand_mesh[0].material_override.get_shader_parameter("number") == 72, "72 on the kart and the gloves")
	menu.opt.helmet = 1
	menu.refresh()
	ok(not menu._swatches.helmet[1].visible, "a painted helmet has no colour to pick")
	menu.opt.helmet = 0
	menu.refresh()

	# On the track nobody shares it.
	menu.opt.rivals = 3
	menu.turn_to("setup")
	menu.go.emit()
	for i in 5: await process_frame
	ok(main.playing and main.me == me and not me.view.helmet.visible, "off to the race, from the driver's seat")
	for card: Array in [[1, 72], [0, 51], [8, 9], [3, 88]]:
		menu.me.pick.body = card[0]
		menu.me.number = card[1]
		menu._dressed()
		var no := {}
		var colours := {}
		for q: Racer in main.racers:
			no[q.number] = true
			colours[q.color.to_html()] = true
		ok(no.size() == 10 and colours.size() == 10, "10 numbers and 10 colours with %s and %d" % [DriverCard.BODY[card[0]][0], card[1]])
	main._show_results()
	ok(menu.results.rows.any(func(r: Dictionary) -> bool: return r.mine and r.name == "Anna Lee" and r.number == 88), "in the results by name and number")

	# Another track makes a new kart, and the next visit reads it all back.
	menu.opt.track = 1
	menu.turn_to("setup")
	menu.go.emit()
	for i in 5: await process_frame
	ok(main.me.title == "Anna Lee" and main.me.number == 88, "still you on another track")
	var next := DriverCard.new()
	next.read()
	ok(next.name == "Anna Lee" and next.number == 88 and next.pick == menu.me.pick, "kept for the next visit")
	Keep.write("driver", '{"name": "  <b>\\n\\t a very long name indeed", "number": 4000, "body": 99, "line": -3}')
	next.read()
	ok(next.name.length() <= DriverCard.LONGEST and next.number == 99 and next.pick == {"body": 9, "line": 0, "helmet": 0}, "a damaged file does no harm: \"%s\"" % next.name)
	Keep.write("driver", "")
	print("%d failed" % bad)
	quit(bad)
