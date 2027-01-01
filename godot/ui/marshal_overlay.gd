class_name MarshalOverlay
extends PanelContainer
## The marshal's view, on Tab or M: the circuit with every kart, yellow stretches, ghosts, and the log.

class Map extends Control:
	var m: MarshalOverlay
	func _draw() -> void:
		var t := m.track
		if t == null or size.x < 60.0 or size.y < 60.0: return
		var b := m.box
		var pad := 16.0
		var s := minf((size.x - pad * 2) / b.size.x, (size.y - pad * 2) / b.size.y)
		var off := size / 2 - (b.position + b.size / 2) * s
		var at := func(i: int) -> Vector2: return Vector2(t.x[posmod(i, t.n)], t.y[posmod(i, t.n)]) * s + off
		var line := PackedVector2Array()
		for i in range(0, t.n + 3, 3): line.append(at.call(i))
		draw_polyline(line, Color(0.80, 0.86, 0.95, 0.30), 6.4 * s, true)
		draw_polyline(line, Color("#1e293b"), 5.4 * s, true)
		for z in m.director.zones:
			var y := PackedVector2Array()
			for i in range(int(z.x / t.ds), int(z.y / t.ds) + 1): y.append(at.call(i))
			if y.size() > 1: draw_polyline(y, Color(RaceStyle.AMBER, 0.85), 5.4 * s, true)
		if m.flags and not m.flags.off:
			for q in m.flags.posts:
				var i := int(q.at / t.ds)
				var p: Vector2 = at.call(i) + Vector2(t.tx[i], t.ty[i]).orthogonal() * 5.2 * s
				if q.man: p = Vector2(q.man.position.x, q.man.position.z) * s + off
				draw_circle(p, 3.5, Color("#f0560f"))
				if q.kind: FlagControl.paint(self, q.kind, Rect2(p + Vector2(-1, -19), Vector2(21, 13)))
		var h := t.heading(0)
		var n := Vector2(-sin(h), cos(h)) * 3.4 * s
		draw_line(at.call(0) - n, at.call(0) + n, Color.WHITE, 2.5)
		var list := m.director.field.duplicate()
		list.reverse()
		for q: Racer in list:
			var p := Vector2(q.body.solver.px, q.body.solver.py) * s + off
			var r := 11.0 if q.ai == null else 9.5
			if q.body.ghost: draw_circle(p, r + 4, Color(RaceStyle.CYAN, 0.45))
			draw_circle(p, r + 1.6, Color.WHITE if q.ai == null else Color("#0b1220"))
			draw_circle(p, r, RaceStyle.CYAN if q.body.ghost else q.color)
			RaceStyle.txt(self, RaceStyle.f7, str(q.number), p + Vector2(0, 4.6), 13, Color("#0b1220") if q.body.ghost or q.color.get_luminance() > 0.55 else Color.WHITE, 1)

var director: RaceDirector
var flags: FlagControl
var track: TrackData
var box := Rect2()
var right := 0.0
var left := 0.0                 # right edge of the timing tower
var _map := Map.new()
var _log := RichTextLabel.new()
var _seen := ""

func setup(d: RaceDirector, t: TrackData) -> void:
	director = d
	track = t
	box = Rect2(t.x[0], t.y[0], 0, 0)
	for i in t.n: box = box.expand(Vector2(t.x[i], t.y[i]))
	box = box.grow(3.0)

func _ready() -> void:
	visible = false
	mouse_filter = MOUSE_FILTER_IGNORE
	var s := StyleBoxFlat.new()
	s.bg_color = Color(RaceStyle.BG, 0.90)
	s.set_corner_radius_all(12)
	s.set_content_margin_all(14)
	add_theme_stylebox_override("panel", s)
	var v := VBoxContainer.new()
	v.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(v)
	_map.m = self
	_map.mouse_filter = MOUSE_FILTER_IGNORE
	_map.size_flags_vertical = SIZE_EXPAND_FILL
	v.add_child(_map)
	_log.scroll_active = true
	_log.add_theme_font_override("normal_font", RaceStyle.f5)
	_log.add_theme_font_size_override("normal_font_size", 17)
	_log.add_theme_color_override("default_color", RaceStyle.INK)
	_log.custom_minimum_size.y = 5 * 28          # five lines, the rest by scrolling
	v.add_child(_log)

func toggle() -> void:
	visible = not visible

func _process(_d: float) -> void:
	if not is_visible_in_tree() or director == null: return
	var v := get_viewport_rect().size
	# Between the tower and the buttons.
	var room := right - left - 12.0
	size = Vector2(minf(620, room), minf(520, v.y * 0.72))
	position = Vector2(left + (room - size.x) / 2 + 6, (v.y - size.y) / 2 - 6)
	_map.queue_redraw()
	var t := "\n".join(director.log) if director.log else "No incidents"
	if t != _seen:
		_seen = t
		_log.text = t
