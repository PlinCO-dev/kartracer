extends SceneTree
## godot --headless --path godot -s test/helmets.gd
## Every helmet in the menu loads, is a real helmet's size, sits where the team helmet sits, and goes on and off cleanly.
var bad := 0

func ok(on: bool, what: String, note := "") -> void:
	bad += 0 if on else 1
	print("  %s %s   %s" % ["ok  " if on else "FAIL", what, note])

func box(n: Node) -> AABB:
	var out := AABB()
	for m: MeshInstance3D in ([n] if n is MeshInstance3D else []) + n.find_children("*", "MeshInstance3D", true, false):
		out = m.get_aabb() if out.size == Vector3.ZERO else out.merge(m.get_aabb())
	return out

func _init() -> void:
	_run.call_deferred()

func _run() -> void:
	var v := KartView.new()
	root.add_child(v)
	v.build(0)
	var team := v.helmet
	# custom_aabb is set for drawing, so ask the mesh.
	var was: AABB = (team as MeshInstance3D).mesh.get_aabb()
	var holder := team.get_parent()
	var kids := holder.get_child_count()
	for i in range(1, KartView.HELMETS.size()):
		v.set_helmet(i)
		var b := box(v.helmet)
		var n: String = KartView.HELMETS[i][0]
		ok(b.size.x > 0.31 and b.size.x < 0.36 and b.size.y > 0.25 and b.size.y < 0.29 and b.size.z > 0.24 and b.size.z < 0.31, n + ": size of a real helmet", "%.0f x %.0f x %.0f mm" % [b.size.x * 1000, b.size.y * 1000, b.size.z * 1000])
		ok(absf(b.get_center().z) < 0.002 and absf(b.end.y - was.end.y) < 0.01 and absf(b.get_center().x - was.get_center().x) < 0.012, n + ": sits where the team helmet sits")
		ok(v.helmet.visible and not team.visible and holder.get_child_count() == kids + 1, n + ": alone on the head")
		var solid := true
		for m: MeshInstance3D in v.helmet.find_children("*", "MeshInstance3D", true, false):
			solid = solid and m.material_override != null
		ok(solid, n + ": painted")
	v.first_person(true)
	v.set_helmet(2)
	ok(not v.helmet.visible, "stays hidden in the driver's view when changed")
	v.first_person(false)
	ok(v.helmet.visible and not team.visible, "and comes back outside it")
	v.set_ghost(true)
	v.set_helmet(3)
	v.set_ghost(false)
	ok(v.helmet.find_child("Visor", true, false).material_override is StandardMaterial3D, "changes while the kart is a ghost")
	v.set_helmet(0)
	ok(v.helmet == team and team.visible and holder.get_child_count() == kids, "team helmet goes back on, nothing left behind")
	v.queue_free()
	await _pad()
	print("%d failed" % bad)
	quit(bad)

func _tap(b: JoyButton) -> void:
	for down in [true, false]:
		var e := InputEventJoypadButton.new()
		e.button_index = b
		e.pressed = down
		Input.parse_input_event(e)
		await process_frame
		await process_frame

## The Helmet row with a gamepad: down from the row above, across both arrows, A to press.
func _pad() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 5: await process_frame
	var menu: GameMenu = main.menu
	var row: Control = menu._names.helmet.get_parent()
	menu.turn_to("driver")
	menu._swatches.line[2][0].grab_focus()
	await _tap(JOY_BUTTON_DPAD_DOWN)
	ok(root.gui_get_focus_owner() and root.gui_get_focus_owner().get_parent() == row, "gamepad: down from the stripes lands on the Helmet row")
	for i in 3: await _tap(JOY_BUTTON_DPAD_RIGHT)
	ok(root.gui_get_focus_owner() == row.get_child(2), "gamepad: right arrow reached")
	await _tap(JOY_BUTTON_A)
	ok(menu.opt.helmet == 1 and main.view.helmet_kind == 1, "gamepad: A puts on the next helmet")
	for i in 3: await _tap(JOY_BUTTON_DPAD_LEFT)
	ok(root.gui_get_focus_owner() == row.get_child(0), "gamepad: left arrow reached")
	for i in 2: await _tap(JOY_BUTTON_A)
	ok(menu.opt.helmet == KartView.HELMETS.size() - 1 and main.view.helmet_kind == menu.opt.helmet, "gamepad: and goes back past the first")
	await _tap(JOY_BUTTON_DPAD_DOWN)
	ok(root.gui_get_focus_owner() and root.gui_get_focus_owner().get_parent() != row, "gamepad: down leaves the row")
	main.queue_free()
