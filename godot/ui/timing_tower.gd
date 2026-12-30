class_name TimingTower
extends VBoxContainer
## Live order, top left. Tap the heading (or press L) to switch between race position and best lap.

class Row extends Control:
	var t: TimingTower
	var q: Racer
	var place := 0
	var gap := ""
	func _draw() -> void:
		if q == null: return
		var k := t.k
		var h := size.y
		var mine := q.ai == null
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.10, 0.20, 0.38, 0.88) if mine else RaceStyle.BG)
		draw_rect(Rect2(0, h - 1, size.x, 1), RaceStyle.LINE)
		var y := h * 0.72
		var fs := int(18 * k)
		RaceStyle.txt(self, RaceStyle.f9, str(place), Vector2(17 * k, y), fs, RaceStyle.INK, 1)
		draw_rect(Rect2(31 * k, h * 0.18, 30 * k, h * 0.64), q.color)
		RaceStyle.txt(self, RaceStyle.f7, str(q.number), Vector2(46 * k, y - k), int(16 * k), Color("#0b1220") if q.color.get_luminance() > 0.55 else Color.WHITE, 1)
		var room := 95 * k - RaceStyle.f5.get_string_size(gap, HORIZONTAL_ALIGNMENT_LEFT, -1, int(16 * k)).x
		RaceStyle.txt(self, RaceStyle.f7, RaceStyle.fit(RaceStyle.f7, q.title, fs, room), Vector2(69 * k, y), fs)
		RaceStyle.txt(self, RaceStyle.f5, gap, Vector2(168 * k, y), int(16 * k), RaceStyle.DIM, 2)
		var x := 176 * k
		if not t.small:
			RaceStyle.txt(self, RaceStyle.f5, Hud.time_text(q.last), Vector2(234 * k, y), int(16 * k), RaceStyle.INK, 2)
			x = 242 * k
		for s in 3:
			draw_rect(Rect2(x + s * 10 * k, h * 0.30, 8 * k, h * 0.40), RaceStyle.MARK[q.marks[s]])
		x += 36 * k
		var n := t.director.note(q)
		if t.director.finished.has(q):
			FlagControl.paint(self, FlagControl.CHEQUERED, Rect2(x + 6 * k, h * 0.2, 24 * k, h * 0.55))
		elif n.order != "":
			FlagControl.paint(self, FlagControl.BLACK if n.order == "black" else FlagControl.MECHANICAL, Rect2(x + 6 * k, h * 0.2, 24 * k, h * 0.55))
		elif n.cut > 0.0:
			RaceStyle.tag(self, "50% PWR", Vector2(x, h * 0.16), int(14 * k), RaceStyle.RED)
		elif q.body.ghost:
			RaceStyle.tag(self, "GHOST", Vector2(x, h * 0.16), int(14 * k), RaceStyle.CYAN)
		elif n.points > 0:
			RaceStyle.tag(self, "WARN %d/3" % n.points, Vector2(x, h * 0.16), int(14 * k), RaceStyle.AMBER)

var director: RaceDirector
var field: Array[Racer] = []
var by_best := false
var small := false
var k := 1.0
var _head := Button.new()
var _rows: Array[Row] = []
var _wait := 0.0

func _ready() -> void:
	add_theme_constant_override("separation", 0)
	mouse_filter = MOUSE_FILTER_IGNORE
	_head.focus_mode = FOCUS_NONE
	_head.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_head.add_theme_font_override("font", RaceStyle.f7)
	for st in ["normal", "hover", "pressed"]:
		var s := StyleBoxFlat.new()
		s.bg_color = Color("#1e293b") if st == "normal" else Color("#334155")
		s.corner_radius_top_left = 6
		s.corner_radius_top_right = 6
		s.content_margin_left = 10
		_head.add_theme_stylebox_override(st, s)
	_head.pressed.connect(toggle)
	add_child(_head)

func toggle() -> void:
	by_best = not by_best
	_wait = 0.0

func order() -> Array[Racer]:
	var l := field.duplicate()
	if by_best:
		l.sort_custom(func(a: Racer, b: Racer) -> bool:
			if (a.best > 0.0) != (b.best > 0.0): return a.best > 0.0
			return a.best < b.best if a.best > 0.0 and a.best != b.best else a.progress() > b.progress())
	else:
		l.sort_custom(func(a: Racer, b: Racer) -> bool:
			# Places are settled at the chequered flag.
			var fa := director.finished.find(a) if director else -1
			var fb := director.finished.find(b) if director else -1
			if fa >= 0 or fb >= 0: return fa >= 0 and (fb < 0 or fa < fb)
			return a.progress() > b.progress())
	return l

func _process(dt: float) -> void:
	_wait -= dt
	if _wait > 0.0 or not is_visible_in_tree() or field.is_empty():
		return
	_wait = 0.2
	k = RaceStyle.scale_of(self)
	var w := ((210.0 if small else 276.0) + 76.0) * k
	var h := 25.0 * k
	_head.text = ("Best lap" if by_best else "Position") + ("" if small else _lap())
	_head.add_theme_font_size_override("font_size", int(17 * k))
	_head.custom_minimum_size = Vector2(w, 28 * k)
	while _rows.size() < field.size():
		var r := Row.new()
		r.t = self
		r.mouse_filter = MOUSE_FILTER_IGNORE
		add_child(r)
		_rows.append(r)
	var l := order()
	var me := l.find(field[0])
	# On a phone show a few rows round the player.
	var first := 0
	var most := _rows.size()
	if small:
		most = 4
		first = clampi(me - 1, 0, maxi(0, l.size() - most))
	for i in _rows.size():
		var r := _rows[i]
		r.visible = i < mini(most, l.size())
		if not r.visible: continue
		r.q = l[first + i]
		r.place = first + i + 1
		r.custom_minimum_size = Vector2(w, h)
		r.gap = _gap(l, first + i)
		r.queue_redraw()

func _lap() -> String:
	var lap: int = maxi(1, field.map(func(q): return q.laps).max() + 1)
	if director.laps <= 0: return "     Lap %d" % lap
	return "     Finished" if director.finished.size() > 0 else "     Lap %d of %d" % [lap, director.laps]

func _gap(l: Array[Racer], i: int) -> String:
	var q := l[i]
	if by_best:
		if q.best <= 0.0: return "–"
		return Hud.time_text(q.best) if i == 0 else "+%.2f" % (q.best - l[0].best)
	if i == 0: return "Leader"
	if director.finished.has(q): return "+%.1f" % (director.times[q] - director.times[l[0]])
	if director.finished.size() > 0: return ""
	var d := l[0].progress() - q.progress()
	if d >= q.track.n: return "+%d lap%s" % [int(d / q.track.n), "" if d < q.track.n * 2 else "s"]
	return "+%.1f" % (d * q.track.ds / 11.8)      # seconds at a typical lap's average speed
