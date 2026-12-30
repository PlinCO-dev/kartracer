class_name ReviewPage
extends VBoxContainer
## The laps of this session against the perfect lap: where the time went, turn by turn, and what to change.

const GREEN := Color("#35d873")
const SHOWN := 4                  # turns listed at a time

class Map extends Control:
	var r: ReviewPage
	func _draw() -> void:
		draw_style_box(r.menu._style(Color("#1b1d22"), 10, 0), Rect2(Vector2.ZERO, size))
		if r.a.is_empty(): return
		var t := r.coach.track
		var b := t.box.grow(2.5)
		if r.turn:
			var i: int = r.turn.apex
			b = Rect2(t.x[i] - 15.0, t.y[i] - 15.0, 30.0, 30.0)
		var s := minf(size.x / b.size.x, size.y / b.size.y)
		var off := size / 2.0 - b.get_center() * s
		var road := PackedVector2Array()
		for i in range(0, t.n + 2, 2): road.append(Vector2(t.x[i % t.n], t.y[i % t.n]) * s + off)
		draw_polyline(road, Color("#8b8f99"), t.wall * 2.0 * s + 3.0, true)
		draw_polyline(road, Color("#3a3d45"), t.wall * 2.0 * s, true)
		# Redder where time slips away faster.
		var d: PackedFloat32Array = r.a.delta
		for i in t.n:
			var lo := maxi(0, i - 6)
			var hi := mini(t.n, i + 6)
			var by := (d[hi] - d[lo]) / ((hi - lo) * t.ds)
			if by < 0.004: continue
			var j := (i + 1) % t.n
			draw_line(Vector2(t.x[i], t.y[i]) * s + off, Vector2(t.x[j], t.y[j]) * s + off, Color(1.0, 0.29, 0.24, minf(0.85, by * 22.0)), t.wall * 1.9 * s)
		for q: Array in [[r.coach.tape, GREEN], [r.lap, Color.WHITE]]:
			var l := PackedVector2Array()
			for i in q[0].x.size(): l.append(Vector2(q[0].x[i], q[0].y[i]) * s + off)
			draw_polyline(l, q[1], 4.0 if r.turn else 2.4, true)
		for q: Dictionary in t.turns:
			var o: float = -q.sg * (t.half + 2.0)
			var i := int(q.mid)
			RaceStyle.txt(self, RaceStyle.f9, str(int(q.n)), Vector2(t.x[i] - t.ty[i] * o, t.y[i] + t.tx[i] * o) * s + off + Vector2(0, 8), 24, Color.WHITE, 1)
		# Where both were at that moment.
		var now := r.time_there()
		for q: Array in [[r.coach.tape, GREEN], [r.lap, Color.WHITE]]:
			var p: Vector4 = q[0].at(minf(now, q[0].time))
			draw_set_transform(Vector2(p.x, p.y) * s + off, p.z)
			var z := maxf(8.0, s)
			draw_style_box(r.menu._style(Color("#101114"), 3, 0), Rect2(-z - 2, -z * 0.65 - 2, z * 2 + 4, z * 1.3 + 4))
			draw_style_box(r.menu._style(q[1], 3, 0), Rect2(-z, -z * 0.65, z * 2, z * 1.3))
			draw_set_transform(Vector2.ZERO)
		var il := int(r.at)
		RaceStyle.txt(self, RaceStyle.f7, "%s, perfect lap %s, %+.2f s" % [LapCoach.fast(r.a.by.v[il], r.mph), LapCoach.fast(r.coach.ideal.v[il], r.mph), d[il]], Vector2(14, size.y - 14), 20)

class Chart extends Control:
	const L := 46.0
	const T := 28.0
	var r: ReviewPage
	func _draw() -> void:
		draw_style_box(r.menu._style(Color("#1b1d22"), 10, 0), Rect2(Vector2.ZERO, size))
		if has_focus(): draw_style_box(r.ring, Rect2(Vector2.ZERO, size))
		if r.a.is_empty(): return
		var t := r.coach.track
		var by := 2.237 if r.mph else 3.6
		var right := size.x - 12.0
		var low := size.y - 24.0
		var most := 0.0
		for i in t.n: most = maxf(most, maxf(r.coach.ideal.v[i], r.a.by.v[i]))
		most *= 1.06
		for q: Dictionary in t.turns:
			var x0 := lerpf(L, right, float(q.a) / t.n)
			var x1 := lerpf(L, right, float(q.b) / t.n)
			if x1 > x0: draw_rect(Rect2(x0, T, x1 - x0, low - T), Color("#4a4629") if r.turn and r.turn.n == int(q.n) else Color("#2a2c32"))
			RaceStyle.txt(self, RaceStyle.f7, str(int(q.n)), Vector2(lerpf(L, right, float(q.mid) / t.n), size.y - 6), 17, RaceStyle.DIM, 1)
		for part: float in [0.0, 0.5, 1.0]:
			var v := roundf(most * by * part / 5.0) * 5.0
			var y := lerpf(low, T, minf(1.0, v / by / most))
			draw_line(Vector2(L, y), Vector2(right, y), Color(1, 1, 1, 0.12))
			RaceStyle.txt(self, RaceStyle.f5, "%d" % int(v), Vector2(L - 8, y + 6), 16, RaceStyle.DIM, 2)
		for q: Array in [[r.coach.ideal.v, GREEN], [r.a.by.v, Color.WHITE]]:
			var l := PackedVector2Array()
			for i in range(0, t.n, 2): l.append(Vector2(lerpf(L, right, float(i) / t.n), lerpf(low, T, q[0][i] / most)))
			draw_polyline(l, q[1], 2.4, true)
		var x := lerpf(L, right, r.at / t.n)
		draw_line(Vector2(x, T - 4), Vector2(x, low), Color("#f0d312"), 2.5)
		var c := RaceStyle.f5.get_string_size("Speed in %s, by turn.  " % ("mph" if r.mph else "km/h"), HORIZONTAL_ALIGNMENT_LEFT, -1, 17).x
		RaceStyle.txt(self, RaceStyle.f5, "Speed in %s, by turn." % ("mph" if r.mph else "km/h"), Vector2(L, 20), 17, RaceStyle.DIM)
		RaceStyle.txt(self, RaceStyle.f7, "Your lap", Vector2(L + c, 20), 17, Color.WHITE)
		RaceStyle.txt(self, RaceStyle.f7, "Perfect lap", Vector2(L + c + 74, 20), 17, GREEN)
	func _gui_input(e: InputEvent) -> void:
		if r.a.is_empty(): return
		var n := r.coach.track.n
		if e is InputEventScreenDrag or e is InputEventScreenTouch and e.pressed or e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT or e is InputEventMouseMotion and e.button_mask & MOUSE_BUTTON_MASK_LEFT:
			r.look_at_sample((e.position.x - L) / (size.x - 12.0 - L) * n)
		elif e.is_action_pressed("ui_left", true):
			r.look_at_sample(r.at - 4)
		elif e.is_action_pressed("ui_right", true):
			r.look_at_sample(r.at + 4)
		else:
			return
		accept_event()

var menu: GameMenu
var coach: LapCoach
var laps: Array = []              # LapTape, in the order they were driven
var names: Array = []
var lap: LapTape
var a := {}                       # LapCoach.analyse() of it
var turn: Variant = null          # one of a.turns, null for the whole track
var at := 0.0                     # sample of the track looked at
var mph := false
var ring: StyleBox
var playing := false
var _i := 0
var _from := 0
var _time := 0.0
var _which: Button
var _nums: Array[Label] = []
var _both := BoxContainer.new()
var _map := Map.new()
var _chart := Chart.new()
var _head: Label
var _rows: Array = []             # [button, name, seconds, tip]
var _more: Button
var _play: Button
var _note: Label

func build(m: GameMenu) -> void:
	menu = m
	add_theme_constant_override("separation", 10)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 8)
	add_child(top)
	for d: int in [-1, 0, 1]:
		var b := menu._pick(["\u2039", "", "\u203a"][d + 1])
		if d == 0: _which = b
		else:
			b.size_flags_horizontal = SIZE_FILL
			b.custom_minimum_size.x = 64
		menu._paint(b, d == 0)
		b.pressed.connect(func() -> void: choose(_i + (d if d else 1)))
		top.add_child(b)
	_play = menu._pick("Play the lap")
	menu._paint(_play, false)
	_play.pressed.connect(func() -> void:
		playing = not playing
		_time = a.by.t[int(at)]
		_play.text = "Stop" if playing else "Play the lap")
	top.add_child(_play)
	var home := menu._pick("Back")
	menu._paint(home, false)
	home.pressed.connect(menu.back)
	top.add_child(home)
	for b: Button in [_play, home]:
		b.size_flags_horizontal = SIZE_FILL
		b.custom_minimum_size.x = 130
	ring = _which.get_theme_stylebox("focus")
	var tiles := HBoxContainer.new()
	tiles.add_theme_constant_override("separation", 8)
	add_child(tiles)
	for q: String in ["Score of 100", "Your lap", "Perfect lap", "Seconds lost", "Line match"]:
		var pc := PanelContainer.new()
		pc.size_flags_horizontal = SIZE_EXPAND_FILL
		pc.add_theme_stylebox_override("panel", menu._style(Color("#1b1d22"), 8, 10))
		var v := VBoxContainer.new()
		v.add_theme_constant_override("separation", -4)
		pc.add_child(v)
		var big := menu._label("", 32, Color.WHITE, "900")
		var cap := menu._label(q, 17, Color(1, 1, 1, 0.75))
		for l: Label in [big, cap]:
			l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			v.add_child(l)
		_nums.append(big)
		tiles.add_child(pc)
	_both.add_theme_constant_override("separation", 10)
	add_child(_both)
	_map.r = self
	_map.clip_contents = true
	_map.size_flags_horizontal = SIZE_EXPAND_FILL
	_map.size_flags_vertical = SIZE_EXPAND_FILL
	_both.add_child(_map)
	var list := VBoxContainer.new()
	list.add_theme_constant_override("separation", 7)
	list.custom_minimum_size.x = 470
	_both.add_child(list)
	_head = menu._label("", 22, GameMenu.YE, "700")
	list.add_child(_head)
	for i in SHOWN:
		var b := menu._pick("")
		b.custom_minimum_size.y = 74
		menu._paint(b, false)
		b.pressed.connect(func() -> void: _choose_turn(_from + i))
		list.add_child(b)
		var name := menu._label("", 21, Color.WHITE, "700")
		var sec := menu._label("", 21, Color.WHITE, "700")
		var tip := menu._label("", 17, Color(1, 1, 1, 0.8))
		tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		for l: Label in [name, sec, tip]:
			l.mouse_filter = MOUSE_FILTER_IGNORE
			b.add_child(l)
			l.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
			l.offset_left = 14
			l.offset_right = -14
			l.offset_top = 3
		sec.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		tip.offset_top = 27
		tip.add_theme_constant_override("line_spacing", -4)
		_rows.append([b, name, sec, tip])
	_more = menu._pick("")
	menu._paint(_more, false)
	_more.pressed.connect(func() -> void:
		_from = _from + SHOWN if _from + SHOWN < a.turns.size() else 0
		_show())
	list.add_child(_more)
	_chart.r = self
	_chart.focus_mode = FOCUS_ALL
	_chart.focus_entered.connect(_chart.queue_redraw)
	_chart.focus_exited.connect(_chart.queue_redraw)
	add_child(_chart)
	_note = menu._label("", 17, Color(1, 1, 1, 0.75))
	add_child(_note)

## Opens on the best lap.
func open(c: LapCoach, list: Array, numbers: Array, units: int, note: String) -> void:
	coach = c
	laps = list
	names = numbers
	mph = units == 1
	_note.text = note
	_note.visible = note != ""
	var best := 0
	for i in laps.size():
		if laps[i].time < laps[best].time: best = i
	choose(best)

func choose(i: int) -> void:
	if laps.is_empty(): return
	_i = posmod(i, laps.size())
	lap = laps[_i]
	a = coach.analyse(lap)
	turn = null
	at = 0.0
	_from = 0
	playing = false
	_play.text = "Play the lap"
	var best: float = laps.map(func(l: LapTape) -> float: return l.time).min()
	_which.text = "Lap %d: %s%s" % [names[_i], Hud.time_text(lap.time), " (best)" if lap.time == best else ""]
	var vals := [str(a.score), Hud.time_text(lap.time), Hud.time_text(coach.tape.time), "%+.2f" % a.lost, "%d%%" % a.match]
	for q in vals.size(): _nums[q].text = vals[q]
	_show()

func _show() -> void:
	var first: Dictionary = a.turns[0]
	_head.text = "Start with turn %d: %.2f s to find" % [first.n, first.lost] if first.lost > 0.08 else "Turn by turn"
	for i in SHOWN:
		var row: Array = _rows[i]
		var on: bool = _from + i < a.turns.size()
		row[0].visible = on
		if not on: continue
		var t: Dictionary = a.turns[_from + i]
		var mine: bool = turn != null and turn.n == t.n
		menu._paint(row[0], mine)
		for l: Label in [row[1], row[2], row[3]]:
			l.add_theme_color_override("font_color", Color("#141518") if mine else Color(1, 1, 1, 0.85))
		row[1].text = "Turn %d" % t.n
		row[2].text = "%+.2f s" % t.lost
		if not mine and t.lost > 0.08: row[2].add_theme_color_override("font_color", RaceStyle.RED)
		row[3].text = LapCoach.tip(t.notes[0], t, mph)
	_more.visible = a.turns.size() > SHOWN
	_more.text = "More turns" if _from + SHOWN < a.turns.size() else "Back to the first turns"
	_map.queue_redraw()
	_chart.queue_redraw()

func _choose_turn(i: int) -> void:
	var t: Dictionary = a.turns[i]
	turn = null if turn != null and turn.n == t.n else t
	if turn != null: at = posmod(int(t.a), coach.track.n)
	playing = false
	_play.text = "Play the lap"
	_show()

func look_at_sample(i: float) -> void:
	at = clampf(i, 0.0, coach.track.n - 1.0)
	playing = false
	_play.text = "Play the lap"
	_map.queue_redraw()
	_chart.queue_redraw()

func time_there() -> float:
	return _time if playing else a.by.t[int(at)]

func _process(dt: float) -> void:
	if not is_visible_in_tree() or a.is_empty(): return
	# Beside each other on a wide screen, one below the other on a tall one.
	var v := get_viewport_rect().size
	var tall := v.x < v.y
	_both.vertical = tall
	_map.custom_minimum_size = Vector2(620, 420) if tall else Vector2(740, 330)
	_chart.custom_minimum_size = Vector2(0, 220 if tall else 130)
	if playing:
		_time += dt
		if _time >= lap.time: _time = 0.0
		var t: PackedFloat32Array = a.by.t
		at = clampf(t.bsearch(_time) - 1, 0, t.size() - 1)
		_map.queue_redraw()
		_chart.queue_redraw()
