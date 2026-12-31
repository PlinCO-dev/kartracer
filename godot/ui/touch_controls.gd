class_name TouchControls
extends Control
## On-screen wheel under the left thumb, brake and throttle under the right. Pedals are analogue:
## slide up the pedal for more.

var input: KartInputProvider
var _wheel_id := -1
var _wheel_x := 0.0
var _pedal := {}
var _hand := {}
var _font: Font = load("res://assets/saira-condensed-latin-700-normal.woff2")

func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_IGNORE

func _unit() -> float:
	return clampf(minf(size.x, size.y) / 100.0, 3.6, 8.0)

func _wheel_c() -> Vector2:
	return Vector2(34 * _unit(), size.y - 32 * _unit())

func _rect_of(gas: bool) -> Rect2:
	var u := _unit()
	return Rect2(size.x - (29 if gas else 55) * u, size.y - 52 * u, 21 * u, 44 * u)

## The handbrake, in drift mode: above both pedals, so the thumb slides up to it.
func _hand_rect() -> Rect2:
	var u := _unit()
	return Rect2(size.x - 55 * u, size.y - 74 * u, 47 * u, 18 * u)

func _unhandled_input(e: InputEvent) -> void:
	if not visible:
		return
	if e is InputEventScreenTouch:
		if e.pressed:
			if e.position.x < size.x * 0.5:
				if _wheel_id < 0 and not input.tilting():
					_wheel_id = e.index
					_wheel_x = e.position.x
			else:
				if input.drift and _hand_rect().grow(2 * _unit()).has_point(e.position):
					_hand[e.index] = true
					_pedal[e.index] = [true, INF]
					return
				for g in [true, false]:
					if _rect_of(g).grow(3 * _unit()).has_point(e.position):
						_pedal[e.index] = [g, e.position.y]
						break
		else:
			if e.index == _wheel_id:
				_wheel_id = -1
			_pedal.erase(e.index)
			_hand.erase(e.index)
	elif e is InputEventScreenDrag:
		if e.index == _wheel_id:
			input.touch_steer = clampf((e.position.x - _wheel_x) / (21.0 * _unit()), -1.0, 1.0)
		elif _pedal.has(e.index):
			_hand.erase(e.index)
			if input.drift and _hand_rect().has_point(e.position):
				_hand[e.index] = true
				_pedal[e.index][1] = INF            # off the pedals
				return
			_pedal[e.index][1] = e.position.y
			# Sliding across swaps pedals without lifting.
			for g in [true, false]:
				if _rect_of(g).has_point(e.position):
					_pedal[e.index][0] = g

func _process(dt: float) -> void:
	if not visible:
		input.touch_throttle = 0.0
		input.touch_brake = 0.0
		_pedal.clear()
		_hand.clear()
		input.touch_hand = false
		_wheel_id = -1
		return
	if _wheel_id < 0:
		input.touch_steer = move_toward(input.touch_steer, 0.0, dt * 7.0)
	var t := 0.0
	var b := 0.0
	input.touch_hand = input.drift and not _hand.is_empty()
	for i in _pedal:
		if _pedal[i][1] == INF: continue
		var g: bool = _pedal[i][0]
		var r := _rect_of(g)
		var v := clampf(1.15 - (_pedal[i][1] - r.position.y) / r.size.y, 0.25, 1.0)
		if g: t = v
		else: b = v
	input.touch_throttle = move_toward(input.touch_throttle, t, dt * (8.0 if t > 0.0 else 14.0))
	input.touch_brake = move_toward(input.touch_brake, b, dt * (6.0 if b > 0.0 else 14.0))
	queue_redraw()

func _draw() -> void:
	var u := _unit()
	var ink := Color(1, 1, 1, 0.75)
	# The wheel under the thumb. With tilt it is only a small picture that turns with the phone.
	if input:
		var c := _wheel_c()
		var a := input.touch_steer * 1.5
		if input.tilting():
			a = input.tilt_now() * 1.5
			u *= 0.45
			c = Vector2(20 * _unit(), size.y - 18 * _unit())
		draw_circle(c, 23 * u, Color(0.05, 0.055, 0.06, 0.35))
		draw_arc(c, 21 * u, 0, TAU, 56, Color(0.08, 0.09, 0.1, 0.8), 4.4 * u, true)
		draw_arc(c, 21 * u, a - PI / 2 - 0.16, a - PI / 2 + 0.16, 10, Color("#f0d312"), 4.4 * u, true)
		for q in [0.0, 2.094, 4.189]:
			var d := Vector2.from_angle(a - PI / 2 + q)
			draw_line(c + d * 4 * u, c + d * 19 * u, Color(0.6, 0.62, 0.65, 0.6), 2.6 * u, true)
	u = _unit()
	if input and input.drift:
		var r := _hand_rect()
		var s := StyleBoxFlat.new()
		s.bg_color = Color("#f0d312", 0.8) if input.touch_hand else Color(0.05, 0.055, 0.06, 0.5)
		s.set_corner_radius_all(int(4 * u))
		draw_style_box(s, r)
		var fs := int(6.2 * u)
		var w := _font.get_string_size("Handbrake", HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		draw_string(_font, r.position + Vector2((r.size.x - w) / 2, r.size.y / 2 + fs * 0.35), "Handbrake", HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color("#141518") if input.touch_hand else ink)
	for g in [false, true]:
		var r := _rect_of(g)
		var v := input.touch_throttle if g else input.touch_brake
		var col := Color("#2fd26a") if g else Color("#ff4336")
		var s := StyleBoxFlat.new()
		s.bg_color = Color(0.05, 0.055, 0.06, 0.5)
		s.set_corner_radius_all(int(4 * u))
		draw_style_box(s, r)
		if v > 0.01:
			var f := StyleBoxFlat.new()
			f.bg_color = Color(col, 0.75)
			f.set_corner_radius_all(int(4 * u))
			var h := maxf(8 * u, r.size.y * v)
			draw_style_box(f, Rect2(r.position + Vector2(0, r.size.y - h), Vector2(r.size.x, h)))
		var txt := "Go" if g else "Brake"
		var fs := int(6.2 * u)
		var w := _font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		draw_string(_font, r.position + Vector2((r.size.x - w) / 2, r.size.y - 5 * u), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, ink)
