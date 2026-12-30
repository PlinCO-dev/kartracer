class_name TrackBuilder
extends Control
## Draw a track: drag its corners, widen them, put tyre stacks and slick patches on it, try it out, save it and pass
## it on as a code. Mouse, fingers, or a gamepad and the buttons alone. What a drawing is, see TrackMaker.

signal closed
signal drive(d: Dictionary)
signal saved(i: int)
enum Tool { CORNERS, TYRES, SLICK }
const REACH := 26.0              # how near a press has to be to take hold of something
const STEPS := 80                # that can be undone
const SNAP := 0.5
const THUMBS := 6                # tracks on a page of "Start from"
const WAIT := 0.3                # the racing line is worked out once the drawing has rested this long
const BLANK := {"name": "My track", "w": 7.5, "f": 0.5, "pts": [[24, 14, 9], [24, -14, 9], [6, -14, 8], [0, -3, 8], [-8, -14, 8], [-24, -14, 9], [-24, 14, 9]], "props": []}

var menu: GameMenu
var d := {}                      # the drawing
var from := -1                   # its number in TrackStore, -1 if never saved
var track: TrackData
var tool := Tool.CORNERS
var corner := -1                 # selected
var prop := -1
var show_line := true
var zoom := 8.0                  # pixels to a metre
var middle := Vector2.ZERO       # metres, in the centre of the canvas
var _canvas := Control.new()
var _side := PanelContainer.new()
var _btns := {}
var _tools: Array[Button] = []
var _radius: Array = []
var _width: Array = []
var _begin: Array = []
var _which: Button
var _boxes := {}
var _status: Label
var _told := ""                  # said once, until the next change
var _undo: Array = []
var _redo: Array = []
var _fingers := {}               # id: where, on the canvas. The mouse is -1
var _hold := ""                  # what is being dragged: "corner", "prop", "pan" or ""
var _grip := Vector2.ZERO        # from the pointer to what it holds, m
var _moved := false
var _before := {}
var _rest := 0.0
var _pages := {}
var _thumbs: GridContainer
var _page := 0
var _edit := LineEdit.new()
var _answer: JavaScriptObject      # has to be kept for as long as the page may call it
var _ask: Label
var _then: Callable
var _sure := false

func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_STOP
	_canvas.clip_contents = true
	_canvas.draw.connect(_paint_canvas)
	_canvas.gui_input.connect(_press)
	add_child(_canvas)
	var ps := menu._style(Color(0.055, 0.06, 0.07), 0, 14)
	_side.add_theme_stylebox_override("panel", ps)
	add_child(_side)
	var stack := VBoxContainer.new()
	_side.add_child(stack)
	_build_main(_sheet(stack, "main"))
	_build_from(_sheet(stack, "from"))
	_build_ask(_sheet(stack, "ask"))
	resized.connect(_lay)
	_side.minimum_size_changed.connect(_lay)
	show_line = not DisplayServer.is_touchscreen_available()      # half a second of thinking on a phone
	visibility_changed.connect(func() -> void: set_process(is_visible_in_tree()))

func _sheet(box: Control, name: String) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 7)
	box.add_child(v)
	_pages[name] = v
	return v

func _row(v: Control) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 7)
	v.add_child(h)
	return h

func _button(h: Control, key: String, txt: String, what: Callable) -> Button:
	var b := menu._pick(txt)
	b.custom_minimum_size.y = 42
	b.add_theme_font_size_override("font_size", 20)
	b.pressed.connect(what)
	menu._paint(b, false)
	h.add_child(b)
	# Along a row the gamepad goes from one to the next.
	if h is HBoxContainer and b.get_index() > 0:
		var a: Control = h.get_child(b.get_index() - 1)
		a.focus_neighbor_right = a.get_path_to(b)
		b.focus_neighbor_left = b.get_path_to(a)
	_btns[key] = b
	return b

func _build_main(v: VBoxContainer) -> void:
	var h := _row(v)
	_button(h, "name", "", func() -> void: _ask_for("What is it called?", d.name, func(t: String) -> void:
		_change()
		d.name = t.strip_edges().left(24) if t.strip_edges() else d.name
		_changed()))
	_btns.name.clip_text = true
	_button(h, "back", "Back", _close).size_flags_stretch_ratio = 0.35
	h = _row(v)
	for q: Array in [["Corners", Tool.CORNERS], ["Tyre stacks", Tool.TYRES], ["Slick patches", Tool.SLICK]]:
		_tools.append(_button(h, "tool%d" % q[1], q[0], func() -> void:
			tool = q[1]
			corner = -1
			prop = -1
			_show()))
	h = _row(v)
	_button(h, "undo", "Undo", func() -> void: _step(_undo, _redo))
	_button(h, "redo", "Redo", func() -> void: _step(_redo, _undo))
	_button(h, "fit", "Show all", fit)

	var box := _row(v)
	_button(box, "prev", "\u2039", func() -> void: _next(-1)).size_flags_horizontal = SIZE_FILL
	_which = _button(box, "which", "", func() -> void: _next(1))
	_button(box, "next", "\u203a", func() -> void: _next(1)).size_flags_horizontal = SIZE_FILL
	for k: String in ["prev", "next"]: _btns[k].custom_minimum_size.x = 50

	# With nothing selected: the whole track.
	var all := _sheet(v, "all")
	all.add_child(menu._slider(true, [5.5, 11.0, 0.5], _width, func(to: float) -> void: _slide(func() -> void: d.w = to)))
	all.add_child(menu._slider(true, [5.0, 95.0, 5.0], _begin, func(to: float) -> void: _slide(func() -> void: d.f = to / 100.0)))
	h = _row(all)
	_button(h, "reverse", "Turn round", _reverse)
	_button(h, "mirror", "Mirror", _mirror)
	_button(h, "surprise", "Surprise me", func() -> void:
		_change()
		var name: String = d.name
		d = TrackMaker.surprise(d.env == "out")
		d.name = name
		_changed()
		fit())
	h = _row(all)
	_button(h, "in", "Indoor", _place.bind("in"))
	_button(h, "out", "Outdoor", _place.bind("out"))
	# One corner, or one thing on the track.
	var one := _sheet(v, "one")
	one.add_child(menu._slider(true, [4.0, 30.0, 0.5], _radius, func(to: float) -> void: _slide(func() -> void: d.pts[corner][2] = to)))
	h = _row(one)
	for q: Array in [["\u2190", Vector2(-1, 0), "Left"], ["\u2191", Vector2(0, -1), "Up"], ["\u2193", Vector2(0, 1), "Down"], ["\u2192", Vector2(1, 0), "Right"]]:
		_button(h, "go" + q[0], q[2], func() -> void:
			_change()
			var p := _selected()
			_put(Vector2(p[-2 if prop >= 0 else 0], p[-1 if prop >= 0 else 1]) + q[1])
			_changed())
	h = _row(one)
	_button(h, "add", "Add corner", func() -> void: _insert(corner))
	_button(h, "start", "Start here", _start_here)
	_button(h, "delete", "Delete", _delete)

	h = _row(v)
	_button(h, "line", "Racing line", func() -> void:
		show_line = not show_line
		_rest = 0.0
		_show())
	_button(h, "from", "Start from", func() -> void:
		_page = 0
		_fill()
		_turn("from"))
	h = _row(v)
	_button(h, "copy", "Copy code", _copy)
	_button(h, "paste", "Enter a code", _paste)
	_status = menu._label("", 19, Color(1, 1, 1, 0.85))
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.custom_minimum_size.y = 54
	_status.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	v.add_child(_status)
	h = _row(v)
	_button(h, "save", "Save", _save)
	_button(h, "remove", "Delete track", _remove)
	var b := menu._pick("Test drive", true)
	b.pressed.connect(func() -> void:
		if track.problems.is_empty(): drive.emit(d.duplicate(true)))
	menu._paint(b, true)
	v.add_child(b)
	_btns.drive = b

func _build_from(v: VBoxContainer) -> void:
	v.add_child(menu._label("Start from a copy of", 26, GameMenu.YE, "700"))
	_thumbs = GridContainer.new()
	_thumbs.columns = 2
	_thumbs.add_theme_constant_override("h_separation", 7)
	_thumbs.add_theme_constant_override("v_separation", 7)
	v.add_child(_thumbs)
	var h := _row(v)
	_button(h, "less", "\u2039", func() -> void:
		_page -= 1
		_fill())
	_button(h, "more", "\u203a", func() -> void:
		_page += 1
		_fill())
	_button(v, "from_back", "Back", func() -> void: _turn("main"))

func _build_ask(v: VBoxContainer) -> void:
	_ask = menu._label("", 24, GameMenu.YE, "700")
	_ask.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(_ask)
	_edit.custom_minimum_size.y = 52
	_edit.add_theme_font_override("font", RaceStyle.f5)
	_edit.add_theme_font_size_override("font_size", 22)
	v.add_child(_edit)
	var ok := func() -> void:
		_turn("main")
		_then.call(_edit.text)
	_edit.text_submitted.connect(func(_t: String) -> void: ok.call())
	var h := _row(v)
	_button(h, "ok", "OK", ok)
	menu._paint(_btns.ok, true)
	_button(h, "cancel", "Cancel", func() -> void: _turn("main"))

func _turn(to: String) -> void:
	for p: String in ["main", "from", "ask"]: _pages[p].visible = p == to
	var first: Control = {"main": _btns.drive, "from": _btns.from_back, "ask": _edit}[to]
	if to == "ask":
		_edit.grab_focus()
		_edit.select_all()
	elif is_visible_in_tree():
		first.grab_focus(Input.get_connected_joypads().is_empty())
	_lay()

## i: a track of TrackStore to change, -1 to go on with what was here last.
func open(i := -1) -> void:
	if i >= 0:
		d = TrackStore.drawing(i).duplicate(true)
		from = i if i >= TrackStore.first_mine() else -1
		_undo.clear()
		_redo.clear()
	elif d.is_empty():
		var k := Keep.read_all("drawing")
		d = TrackMaker.clean(k.get("d"))
		var own := TrackStore.find(TrackMaker.id_of(d)) if d else -1
		from = own if own >= TrackStore.first_mine() else -1
		if d.is_empty(): d = TrackMaker.clean(BLANK)
	corner = -1
	prop = -1
	visible = true
	_turn("main")
	_changed(false)
	fit()
	fit.call_deferred()              # once the buttons have found their places

func _close() -> void:
	closed.emit()

# What changes the drawing: _change() before it, _changed() after.
func _change() -> void:
	_undo.append(d.duplicate(true))
	if _undo.size() > STEPS: _undo.pop_front()
	_redo.clear()

func _changed(keep := true) -> void:
	_told = ""
	_sure = false
	track = TrackMaker.shape(d)
	_rest = WAIT
	if keep: Keep.write_all("drawing", {"d": d})
	_show()

func _step(back: Array, on: Array) -> void:
	if back.is_empty(): return
	on.append(d)
	d = back.pop_back()
	corner = mini(corner, d.pts.size() - 1)
	prop = mini(prop, d.props.size() - 1)
	_changed()

## A slider moves in many small steps; they are undone as one.
func _slide(what: Callable) -> void:
	if _before.is_empty():
		_before = d.duplicate(true)
		_change()
	_redo.clear()
	what.call()
	_changed()

func _selected() -> Array:
	return d.props[prop] if prop >= 0 else d.pts[corner]

func _put(at: Vector2) -> void:
	at = at.snapped(Vector2(SNAP, SNAP)).clamp(Vector2(-168, -118), Vector2(168, 118))
	if prop >= 0:
		d.props[prop][1] = at.x
		d.props[prop][2] = at.y
	else:
		d.pts[corner][0] = at.x
		d.pts[corner][1] = at.y

func _insert(after: int, at := Vector2.INF) -> void:
	if d.pts.size() >= TrackMaker.CORNERS:
		_say("%d corners are the most there can be." % TrackMaker.CORNERS)
		return
	_change()
	var n: int = d.pts.size()
	var a: Array = d.pts[after]
	var b: Array = d.pts[(after + 1) % n]
	var m := (Vector2(a[0], a[1]) + Vector2(b[0], b[1])) / 2.0 if at == Vector2.INF else at
	d.pts.insert(after + 1, [snappedf(m.x, SNAP), snappedf(m.y, SNAP), 8.0])
	corner = after + 1
	prop = -1
	_changed()

func _delete() -> void:
	if prop >= 0:
		_change()
		d.props.remove_at(prop)
		prop = -1
	elif d.pts.size() > 3:
		_change()
		d.pts.remove_at(corner)
		corner = -1
	else:
		_say("A track needs three corners.")
		return
	_changed()
	if menu and get_viewport().gui_get_focus_owner() == null: _btns.which.grab_focus(true)

## The start line goes on the straight before the first corner of the list.
func _start_here() -> void:
	_change()
	d.pts = d.pts.slice(corner) + d.pts.slice(0, corner)
	corner = 0
	_changed()

func _reverse() -> void:
	_change()
	# The line stays where it is: on the straight between the last corner and the first.
	d.pts.reverse()
	d.f = 1.0 - d.f
	_changed()

func _mirror() -> void:
	_change()
	for p: Array in d.pts: p[0] = -p[0]
	for p: Array in d.props: p[1] = -p[1]
	_changed()
	fit()

## In a hall, or out on the grass.
func _place(env: String) -> void:
	if d.env == env: return
	_change()
	d.env = env
	_changed()

func _next(by: int) -> void:
	if tool == Tool.CORNERS:
		corner = posmod(corner + by, d.pts.size()) if corner >= 0 else 0 if by > 0 else d.pts.size() - 1
	elif d.props:
		prop = posmod(prop + by, d.props.size()) if prop >= 0 else 0
	_show()

func _save() -> void:
	if track.problems: return
	var i := TrackStore.save(d, from)
	if i < 0:
		_say("%d tracks are saved, which is all there is room for. Delete one first." % TrackStore.MOST)
		return
	from = i
	saved.emit(i)
	_show()
	_say("Saved. It is in the list of tracks now.")

func _remove() -> void:
	if not _sure:
		_sure = true
		_say("This deletes \"%s\" from your saved tracks. Press Delete track again to do it." % TrackStore.name_of(from))
		return
	_sure = false
	TrackStore.remove(from)
	if menu.opt.track >= from: menu.opt.track -= 1
	from = -1
	menu.refresh()
	_show()
	_say("Deleted. The drawing is still here until you start another.")

func _say(what: String) -> void:
	_told = what
	_status.text = what

func _copy() -> void:
	var code := TrackMaker.encode(d)
	if OS.has_feature("web"):
		JavaScriptBridge.get_interface("KartAsk").copy(code)
	else:
		DisplayServer.clipboard_set(code)
	_say("The code is copied. Send it to a friend, who can enter it here.")

func _paste() -> void:
	if not OS.has_feature("web") and _take(DisplayServer.clipboard_get()): return
	_ask_for("Paste or type a track code", "", func(t: String) -> void:
		if not _take(t): _say("That is not a track code. They start with KR1."))

func _take(code: String) -> bool:
	var got := TrackMaker.decode(code)
	if got.is_empty(): return false
	_change()
	d = got
	from = -1
	corner = -1
	prop = -1
	_changed()
	fit()
	_say("Opened \"%s\" from the code." % d.name)
	return true

## Browsers on phones only bring up their keyboard for a box on the page, which is in tools/shell.html.
func _ask_for(what: String, now: String, then: Callable) -> void:
	if OS.has_feature("web"):
		var page := JavaScriptBridge.get_interface("KartAsk")
		_answer = JavaScriptBridge.create_callback(func(a: Array) -> void: then.call(str(a[0])))
		page.done = _answer
		page.open(what, now)
		return
	_ask.text = what
	_edit.text = now
	_then = then
	_turn("ask")

func _fill() -> void:
	for c in _thumbs.get_children(): c.free()
	var first := TrackStore.FILES.size()
	var n := TrackStore.count() - first
	_page = posmod(_page, ceili(float(n) / THUMBS))
	for i in range(first + _page * THUMBS, mini(first + n, first + (_page + 1) * THUMBS)):
		var b := menu._pick(TrackStore.name_of(i))
		b.custom_minimum_size = Vector2(0, 126)
		b.add_theme_font_size_override("font_size", 20)
		menu._paint(b, false)
		b.clip_text = true
		for st: String in ["normal", "hover", "pressed"]: (b.get_theme_stylebox(st) as StyleBoxFlat).content_margin_top = 92
		var m := TrackThumb.new()
		b.add_child(m)
		m.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
		m.offset_bottom = -34
		m.offset_top = 6
		m.show_line(TrackStore.outline(i))
		b.pressed.connect(func() -> void:
			_change()
			d = TrackStore.drawing(i).duplicate(true)
			# A copy, so what it was made from stays as it is.
			d.name = ("My " + d.name).left(24)
			from = -1
			corner = -1
			prop = -1
			_changed()
			_turn("main")
			fit())
		_thumbs.add_child(b)
	for k: String in ["less", "more"]: _btns[k].visible = n > THUMBS

func _show() -> void:
	_btns.name.text = d.name
	for i in _tools.size(): menu._paint(_tools[i], i == tool)
	menu._paint(_btns.line, show_line)
	for k: String in ["in", "out"]: menu._paint(_btns[k], d.env == k)
	var one := corner >= 0 or prop >= 0
	_pages.all.visible = not one and tool == Tool.CORNERS
	_pages.one.visible = one
	_radius[0][1].get_parent().get_parent().visible = corner >= 0
	_btns.add.visible = corner >= 0
	_btns.start.visible = corner >= 0
	if corner >= 0: _mark(_radius, "Radius %s m" % String.num(d.pts[corner][2], 1).trim_suffix(".0"), d.pts[corner][2])
	_mark(_width, "Width %s m" % String.num(d.w, 1).trim_suffix(".0"), d.w)
	_mark(_begin, "Start line at %d%%" % roundi(d.f * 100), d.f * 100)
	_which.text = "Corner %d of %d" % [corner + 1, d.pts.size()] if corner >= 0 else "Pick a corner" if tool == Tool.CORNERS else \
			("Tyre stack" if d.props[prop][0] == "tyre" else "Slick patch") if prop >= 0 else "Pick one" if d.props else "Tap the track to add one"
	for q: Array in [["undo", _undo.is_empty()], ["redo", _redo.is_empty()], ["save", not track.problems.is_empty()], ["drive", not track.problems.is_empty()]]:
		_btns[q[0]].modulate.a = 0.4 if q[1] else 1.0
	_btns.save.text = "Save" if from < 0 else "Save changes"
	_btns.remove.visible = from >= 0
	if _told == "": _status.text = track.problems[0].text if track.problems else _facts()
	_status.add_theme_color_override("font_color", RaceStyle.RED if track.problems and _told == "" else Color(1, 1, 1, 0.85))
	_canvas.queue_redraw()

func _facts() -> String:
	var s := "%d m, %d turns" % [roundi(track.length), track.turns.size()]
	if track.line_o.is_empty(): return s
	return s + ". A perfect lap in the %s: %s" % [KartSpecs.all()[menu.opt.kart].name, Hud.time_text(TrackLine.perfect_time(track))]

func _mark(l: Array, txt: String, v: float) -> void:
	l[0][0].text = txt
	l[0][1].set_value_no_signal(v)

func _process(dt: float) -> void:
	if _before and _hold == "" and not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT): _before = {}
	if not show_line or _rest < 0.0 or _hold in ["corner", "prop"]: return
	_rest -= dt
	if _rest < 0.0 and track.problems.is_empty():
		TrackLine.find(track, KartSpecs.all()[menu.opt.kart])
		TrackLine.suit(track, KartSpecs.all()[menu.opt.kart])
		_show()

func _lay() -> void:
	if not is_inside_tree() or size.x < 10.0: return
	# The same size whatever is selected, so nothing jumps.
	var need := Vector2(400, maxf(_side.get_combined_minimum_size().y, 610.0))
	if size.y > size.x:
		# An upright phone: the drawing above, the buttons below.
		var s := minf(size.x / need.x, size.y * 0.60 / need.y)
		_side.scale = Vector2(s, s)
		_side.size = Vector2(size.x / s, need.y)
		_side.position = Vector2(0, size.y - need.y * s)
		_canvas.position = Vector2.ZERO
		_canvas.size = Vector2(size.x, size.y - need.y * s)
	else:
		var s := minf(1.15, size.y / need.y)
		_side.scale = Vector2(s, s)
		_side.size = Vector2(need.x, size.y / s)
		_side.position = Vector2(size.x - need.x * s, 0)
		_canvas.position = Vector2.ZERO
		_canvas.size = Vector2(size.x - need.x * s, size.y)
	_canvas.queue_redraw()

func fit() -> void:
	_lay()
	middle = track.box.get_center()
	zoom = clampf(minf((_canvas.size.x - 60.0) / track.box.size.x, (_canvas.size.y - 60.0) / track.box.size.y), 1.5, 60.0)
	_canvas.queue_redraw()

func to_canvas(p: Vector2) -> Vector2:
	return (p - middle) * zoom + _canvas.size / 2.0

func to_track(p: Vector2) -> Vector2:
	return (p - _canvas.size / 2.0) / zoom + middle

## Fingers need bigger targets than a mouse, and a phone's screen has many pixels to the millimetre.
func _near() -> float:
	return REACH * (1.8 if size.y > size.x else 1.0)

# A press begins on the canvas; from there on it is followed wherever it goes. Godot tells a control only about the
# first finger, so fingers are read in _input().
func _press(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.pressed:
		if e.button_index == MOUSE_BUTTON_LEFT: _down(-1, e.position)
		elif e.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]: _zoom(1.12 if e.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / 1.12, e.position)
	elif e is InputEventMagnifyGesture:
		_zoom(e.factor, e.position)

func _input(e: InputEvent) -> void:
	if not is_visible_in_tree(): return
	if e is InputEventKey and e.pressed and not _edit.has_focus():
		if e.keycode == KEY_ESCAPE: _leave()
		elif e.is_command_or_control_pressed() and e.keycode == KEY_Z: _step(_redo, _undo) if e.shift_pressed else _step(_undo, _redo)
		elif e.is_command_or_control_pressed() and e.keycode == KEY_Y: _step(_redo, _undo)
		elif e.keycode in [KEY_DELETE, KEY_BACKSPACE] and (corner >= 0 or prop >= 0): _delete()
		else: return
		get_viewport().set_input_as_handled()
	elif e is InputEventKey and e.pressed and e.keycode == KEY_ESCAPE:
		_turn("main")
		get_viewport().set_input_as_handled()
	elif e is InputEventJoypadButton and e.pressed and e.button_index == JOY_BUTTON_B:
		_leave()
		get_viewport().set_input_as_handled()
	elif e is InputEventScreenTouch and e.pressed:
		var at: Vector2 = _canvas.make_input_local(e).position
		if _canvas.get_rect().has_point(at): _down(e.index, at)
	elif _fingers:
		var id: int = e.index if e is InputEventScreenDrag or e is InputEventScreenTouch else -1
		if not _fingers.has(id): return
		if e is InputEventScreenDrag or e is InputEventMouseMotion:
			_drag(id, _canvas.make_input_local(e).position)
		elif e is InputEventScreenTouch and not e.pressed or e is InputEventMouseButton and not e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
			_up(id)

func _leave() -> void:
	if _pages.main.visible: _close()
	else: _turn("main")

func _down(id: int, at: Vector2) -> void:
	var o := get_viewport().gui_get_focus_owner()
	if o: o.release_focus()
	_fingers[id] = at
	if _fingers.size() > 1:
		# A second finger: zoom, and drop what the first one held.
		_hold = "pinch"
		return
	_moved = false
	_before = d.duplicate(true)
	_hold = "pan"
	var p := to_track(at)
	if tool == Tool.CORNERS:
		var best := _near()
		var hit := -1
		for i in d.pts.size():
			var far := to_canvas(Vector2(d.pts[i][0], d.pts[i][1])).distance_to(at)
			if far < best:
				best = far
				hit = i
		if hit >= 0:
			corner = hit
			_hold = "corner"
			_grip = Vector2(d.pts[hit][0], d.pts[hit][1]) - p
			_show()
			return
		for i in d.pts.size():
			if _plus(i).distance_to(at) < _near() * 0.8:
				_insert(i, to_track(_plus(i)))
				_hold = "corner"
				_grip = Vector2.ZERO
				_moved = true              # already on the list of things to undo
				return
	else:
		for i in d.props.size():
			var q := Vector2(d.props[i][1], d.props[i][2])
			if to_canvas(q).distance_to(at) < maxf(_near(), 0.6 * zoom):
				prop = i
				_hold = "prop"
				_grip = q - p
				_show()
				return

func _drag(id: int, at: Vector2) -> void:
	var was: Vector2 = _fingers[id]
	if _hold == "pinch":
		var other := Vector2.ZERO
		for k: int in _fingers:
			if k != id: other = _fingers[k]
		_fingers[id] = at
		middle -= (at - was) / zoom / 2.0
		_zoom(at.distance_to(other) / maxf(was.distance_to(other), 1.0), (at + other) / 2.0)
		return
	if not _moved and at.distance_to(was) < 5.0: return
	_fingers[id] = at
	if _hold == "pan":
		middle -= (at - was) / zoom
		_moved = true
		_canvas.queue_redraw()
		return
	if not _moved: _change()
	_moved = true
	_put(to_track(at) + _grip)
	track = TrackMaker.shape(d)
	_told = ""
	_show()

func _up(id: int) -> void:
	var at: Vector2 = _fingers[id]
	_fingers.erase(id)
	var held := _hold
	if _fingers.is_empty(): _hold = ""
	if held == "pinch": return
	_before = {}
	if held in ["corner", "prop"]:
		if _moved: _changed()
	elif held == "pan" and not _moved:
		if corner >= 0 or prop >= 0:
			corner = -1
			prop = -1
			_show()
		elif tool != Tool.CORNERS: _add(to_track(at))

func _add(at: Vector2) -> void:
	if d.props.size() >= TrackMaker.PROPS:
		_say("%d are the most there can be." % TrackMaker.PROPS)
		return
	var i := track.nearest(at.x, at.y)
	if absf(track.offset(at.x, at.y, i)) > track.half or Vector2(track.x[i], track.y[i]).distance_to(at) > track.half:
		_say("Put it on the track.")
		return
	_change()
	d.props.append(["tyre" if tool == Tool.TYRES else "slick", snappedf(at.x, 0.1), snappedf(at.y, 0.1)])
	_changed()

func _zoom(by: float, at: Vector2) -> void:
	var p := to_track(at)
	zoom = clampf(zoom * by, 1.5, 60.0)
	middle += p - to_track(at)
	_canvas.queue_redraw()

## Where the + on the straight after a corner is.
func _plus(i: int) -> Vector2:
	var a: Array = d.pts[i]
	var b: Array = d.pts[(i + 1) % d.pts.size()]
	return to_canvas(Vector2(a[0] + b[0], a[1] + b[1]) / 2.0)

func _paint_canvas() -> void:
	var c := _canvas
	var big := 1.8 if size.y > size.x else 1.0
	c.draw_rect(Rect2(Vector2.ZERO, c.size), Color("#1c2a17") if d.env == "out" else Color("#15171b"))
	var a := to_track(Vector2.ZERO)
	var b := to_track(c.size)
	var step := 5.0 if zoom > 5.0 else 10.0 if zoom > 2.5 else 20.0
	for i in range(ceili(a.x / step), floori(b.x / step) + 1): c.draw_line(to_canvas(Vector2(i * step, a.y)), to_canvas(Vector2(i * step, b.y)), Color(1, 1, 1, 0.09 if i % 5 == 0 else 0.035))
	for i in range(ceili(a.y / step), floori(b.y / step) + 1): c.draw_line(to_canvas(Vector2(a.x, i * step)), to_canvas(Vector2(b.x, i * step)), Color(1, 1, 1, 0.09 if i % 5 == 0 else 0.035))
	var t := track
	if t == null: return
	var mid := PackedVector2Array()
	for i in t.n + 1: mid.append(to_canvas(Vector2(t.x[i % t.n], t.y[i % t.n])))
	c.draw_polyline(mid, Color("#e8e8e4") if d.env == "out" else Color("#d9b814"), (t.half * 2.0 + 0.9) * zoom, true)
	c.draw_polyline(mid, Color("#5b5e63"), t.half * 2.0 * zoom, true)
	for p: Dictionary in t.problems:
		if p.type == "overlap":
			for i: int in p.at: c.draw_circle(mid[i], t.half * zoom, Color(0.95, 0.25, 0.2, 0.30))
	if show_line and t.line_o.size():
		var line := PackedVector2Array()
		var ink := PackedColorArray()
		var top := 0.0
		for v in t.line_v: top = maxf(top, v)
		for i in range(0, t.n + 2, 2):
			var j := i % t.n
			line.append(to_canvas(Vector2(t.line_x(j), t.line_y(j))))
			ink.append(Color("#f0453a").lerp(Color("#3ddc7f"), smoothstep(0.45, 0.95, t.line_v[j] / top)))
		c.draw_polyline_colors(line, ink, 2.5 * big, true)
	for i in d.props.size():
		var p: Array = d.props[i]
		var at := to_canvas(Vector2(p[1], p[2]))
		if p[0] == "tyre":
			c.draw_circle(at, maxf(0.28 * zoom, 7.0 * big), Color("#121214"))
			c.draw_arc(at, maxf(0.20 * zoom, 5.0 * big), 0, TAU, 24, Color("#e8e6df"), 2.0 * big, true)
		else:
			c.draw_circle(at, TrackMaker.SLICK * zoom, Color(0.35, 0.65, 0.95, 0.45))
		if i == prop: c.draw_arc(at, maxf(0.28 * zoom, 7.0 * big) + 7.0, 0, TAU, 32, Color.WHITE, 2.5 * big, true)
	# The start line, and which way to go.
	var way := (mid[1] - mid[0]).normalized()
	var over := way.orthogonal() * t.half * zoom
	c.draw_line(mid[0] - over, mid[0] + over, Color.WHITE, 4.0 * big)
	var tip := mid[0] + way * (2.6 * zoom + 14.0)
	c.draw_colored_polygon(PackedVector2Array([tip, tip - way * 14 * big + way.orthogonal() * 9 * big, tip - way * 14 * big - way.orthogonal() * 9 * big]), Color.WHITE)
	if tool != Tool.CORNERS: return
	var bad := []
	for p: Dictionary in t.problems:
		if p.type == "tight": bad = p.corners
	for i in d.pts.size():
		var s := _plus(i)
		c.draw_circle(s, 9.0 * big, Color(1, 1, 1, 0.22))
		c.draw_line(s - Vector2(5, 0) * big, s + Vector2(5, 0) * big, Color.WHITE, 2.0 * big)
		c.draw_line(s - Vector2(0, 5) * big, s + Vector2(0, 5) * big, Color.WHITE, 2.0 * big)
	for i in d.pts.size():
		var at := to_canvas(Vector2(d.pts[i][0], d.pts[i][1]))
		if i == corner: c.draw_circle(at, 19.0 * big, Color.WHITE)
		c.draw_circle(at, 15.0 * big, RaceStyle.RED if i in bad else GameMenu.YE)
		RaceStyle.txt(c, RaceStyle.f7, str(i + 1), at + Vector2(0, 6.5 * big), roundi(18 * big), Color("#141518"), 1)
