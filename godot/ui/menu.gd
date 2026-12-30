class_name GameMenu
extends Control
## Start and pause screen.

signal go
signal tier(name: String)
signal helmet(kind: int)
signal barrier(kg: float)
signal barrier_push(pct: float)
signal full_screen
signal tilt(on: bool)
const TRACKS := [["Indoor 350", "indoor350", "Indoor, 350 m"], ["Home Twelve", "home12", "Indoor, 313 m"]]   # name, data file, note
const LAPS := [5, 10, 20, 0]
var opt := {"track": 0, "kart": 0, "helmet": 0, "floor": 0, "wheel": 0, "rivals": 2, "laps": 1, "help": true, "line": false, "tilt": false, "sound": true}
var _panel: PanelContainer
var _btns := {}
var _go: Button
var _tiers := {}
var _title: Label
var _note: Label
var _where: Label
var _hint: Label
var full: Button               # full screen, beside the title
var _touch := false
var _trouble := ""
var _helmet: Button
var _paused := false
var _weights: Array = []       # [label, slider] here and beside the track
var _pushes: Array = []
const YE := Color("#f0d312")

func _style(c: Color, r := 8, pad := 14) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = c
	s.set_corner_radius_all(r)
	s.content_margin_left = pad
	s.content_margin_right = pad
	s.content_margin_top = pad * 0.55
	s.content_margin_bottom = pad * 0.55
	return s

func _btn(txt: String, big := false) -> Button:
	var b := Button.new()
	b.text = txt
	b.focus_mode = Control.FOCUS_NONE      # buttons shown while driving must never swallow driving keys
	b.custom_minimum_size = Vector2(0, 60 if big else 48)
	b.size_flags_horizontal = SIZE_EXPAND_FILL
	b.add_theme_font_override("font", load("res://assets/saira-condensed-latin-%s-normal.woff2" % ("900" if big else "700")))
	b.add_theme_font_size_override("font_size", 32 if big else 22)
	return b

## A button of the menu itself. These take focus, so a gamepad or the arrow keys can move between them.
## Hiding the menu drops the focus, so nothing is held back from the driving.
func _pick(txt: String, big := false) -> Button:
	var b := _btn(txt, big)
	b.focus_mode = Control.FOCUS_ALL
	var ring := StyleBoxFlat.new()
	ring.draw_center = false
	ring.border_color = Color.WHITE
	ring.set_border_width_all(3)
	ring.set_corner_radius_all(11)
	ring.set_expand_margin_all(3)
	b.add_theme_stylebox_override("focus", ring)
	return b

## A picture on a button, alone or before its text.
func icon(b: Button, name: String) -> Button:
	b.icon = load("res://assets/ui/%s.svg" % name)
	b.add_theme_constant_override("icon_max_width", 28)
	b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER if b.text == "" else HORIZONTAL_ALIGNMENT_LEFT
	return b

func _paint(b: Button, on: bool) -> void:
	for st in ["normal", "hover", "pressed"]:
		b.add_theme_stylebox_override(st, _style((YE if st == "normal" else YE.lightened(0.15)) if on else (Color("#2a2c31") if st == "normal" else Color("#3a3d43"))))
	for st in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		b.add_theme_color_override(st, Color("#141518") if on else Color("#f2f2ee"))
		b.add_theme_color_override(st.replace("font", "icon").replace("icon_color", "icon_normal_color"), Color("#141518") if on else Color("#f2f2ee"))

func _label(txt: String, fs: int, c: Color, w := "600") -> Label:
	var l := Label.new()
	l.text = txt
	l.add_theme_font_override("font", load("res://assets/saira-condensed-latin-%s-normal.woff2" % w))
	l.add_theme_font_size_override("font_size", fs)
	l.add_theme_color_override("font_color", c)
	return l

func _choice(box: VBoxContainer, key: String, labels: Array) -> void:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 8)
	box.add_child(h)
	_btns[key] = []
	for i in labels.size():
		var b := _pick(labels[i])
		b.pressed.connect(func() -> void:
			opt[key] = i
			refresh())
		h.add_child(b)
		_btns[key].append(b)

func _ready() -> void:
	if DisplayServer.is_touchscreen_available():
		opt.rivals = 1                     # a lighter field for phones; more can be picked
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var shade := ColorRect.new()
	shade.color = Color(0.03, 0.03, 0.04, 0.35)
	shade.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	shade.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(shade)
	_panel = PanelContainer.new()
	var ps := _style(Color(0.055, 0.06, 0.07, 0.94), 14, 24)
	ps.content_margin_top = 18
	ps.content_margin_bottom = 20
	_panel.add_theme_stylebox_override("panel", ps)
	add_child(_panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	_panel.add_child(v)
	_title = _label("Kartracer", 52, YE, "900")
	_title.size_flags_horizontal = SIZE_EXPAND_FILL
	var top := HBoxContainer.new()
	top.add_child(_title)
	full = icon(_pick(""), "full")
	full.size_flags_horizontal = SIZE_SHRINK_END
	full.size_flags_vertical = SIZE_SHRINK_CENTER
	full.custom_minimum_size = Vector2(60, 52)
	full.tooltip_text = "Full screen"
	full.pressed.connect(func() -> void: full_screen.emit())
	_paint(full, false)
	top.add_child(full)
	v.add_child(top)
	_where = _label("", 20, Color(1, 1, 1, 0.75))
	v.add_child(_where)
	_choice(v, "track", TRACKS.map(func(t: Array) -> String: return t[0]))
	_choice(v, "kart", ["Volt electric", "Stroker 125"])
	_note = _label("", 18, Color(1, 1, 1, 0.75))
	_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(_note)
	_choice(v, "rivals", ["Alone", "3 rivals", "5 rivals", "9 rivals"])
	_choice(v, "laps", ["5 laps", "10 laps", "20 laps", "No limit"])
	_choice(v, "floor", ["Sealed concrete", "Grippy asphalt"])
	_choice(v, "wheel", ["Round-top wheel", "Flat-top wheel"])
	var hr := HBoxContainer.new()
	hr.add_theme_constant_override("separation", 8)
	v.add_child(hr)
	for d: int in [-1, 0, 1]:
		var b := _pick(["\u2039", "", "\u203a"][d + 1])
		if d == 0:
			_helmet = b
		else:
			b.size_flags_horizontal = SIZE_FILL
			b.custom_minimum_size.x = 56
		_paint(b, d == 0)
		b.pressed.connect(func() -> void:
			opt.helmet = posmod(opt.helmet + (d if d else 1), KartView.HELMETS.size())
			refresh()
			helmet.emit(opt.helmet))
		hr.add_child(b)
	var h := GridContainer.new()
	h.columns = 2
	h.add_theme_constant_override("h_separation", 8)
	h.add_theme_constant_override("v_separation", 8)
	v.add_child(h)
	for q in [["help", "Grip help"], ["line", "Racing line"], ["tilt", "Tilt to steer"], ["sound", "Sound"]]:
		var b := _pick(q[1])
		b.pressed.connect(func() -> void:
			opt[q[0]] = not opt[q[0]]
			if q[0] == "tilt": tilt.emit(opt.tilt)
			refresh())
		if q[0] == "tilt": icon(b, "wheel")
		h.add_child(b)
		_btns[q[0]] = b
	for n: String in KartSpecs.TIERS:
		var b := _pick("")
		b.pressed.connect(func() -> void: tier.emit(n))
		v.add_child(b)
		_tiers[n] = b
	v.add_child(weight_slider(true))
	v.add_child(push_slider(true))
	show_tier(KartSpecs.TIERS.average)
	_go = _pick("Drive", true)
	_go.pressed.connect(func() -> void: go.emit())
	v.add_child(_go)
	_hint = _label("Arrows or WASD drive. C camera, M map, L order, T tyre data, R back on track, Esc pause. Hold brake to reverse. Keys 1 2 steering, 3 4 grip, 5 6 power, 7 8 barrier weight, 9 0 barrier push", 17, Color(1, 1, 1, 0.7))
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(_hint)
	refresh()
	# Godot moves the focus with a gamepad by itself, but has no gamepad button that presses.
	var a := InputEventJoypadButton.new()
	a.button_index = JOY_BUTTON_A
	a.device = -1                          # any gamepad
	if not InputMap.action_has_event("ui_accept", a):
		InputMap.action_add_event("ui_accept", a)
	visibility_changed.connect(_focus)
	_focus()

## Start on the Drive button. The ring stays hidden until it is needed if no gamepad is plugged in.
func _focus() -> void:
	if is_visible_in_tree():
		_go.grab_focus(Input.get_connected_joypads().is_empty())

func _unhandled_input(e: InputEvent) -> void:
	# B goes back to the race from the pause screen.
	if _paused and is_visible_in_tree() and e is InputEventJoypadButton and e.pressed and e.button_index == JOY_BUTTON_B:
		get_viewport().set_input_as_handled()
		go.emit()

func set_mode(paused: bool, touch: bool, over := false) -> void:
	_paused = paused
	_title.text = "Race over" if over else "Paused" if paused else "Kartracer"
	_go.text = "Race again" if over else "Carry on" if paused else "Drive"
	_touch = touch
	_tell()
	_btns.tilt.visible = touch

func _tell() -> void:
	if not _touch:
		_hint.text = "Arrows or WASD drive. C camera, M map, L order, T tyre data, R back on track, Esc pause. Hold brake to reverse. Keys 1 2 steering, 3 4 grip, 5 6 power, 7 8 barrier weight, 9 0 barrier push"
	elif _trouble == "denied":
		_hint.text = "The browser has blocked the motion sensors, so your left thumb steers. Allow motion for this site, then reload"
	elif opt.tilt:
		_hint.text = "Hold the phone level and turn it like a steering wheel. Slide up a pedal for more. Hold Brake when stopped to reverse"
	else:
		_hint.text = "Left thumb steers. Slide up a pedal for more. Hold Brake when stopped to reverse"

## Why tilt does not steer yet, from KartInputProvider.tilt_trouble().
func tilt_trouble(why: String) -> void:
	if why != _trouble:
		_trouble = why
		_tell()

## Lit while the dials match the tier. Pressing it puts them back.
func show_tier(feel: Dictionary) -> void:
	for n: String in _tiers:
		var t: Dictionary = KartSpecs.TIERS[n]
		var on := true
		for q in t:
			on = on and absf(t[q] - feel[q]) < 0.01
		_tiers[n].text = "%s setup: steering %s, grip %s, power %s" % [n.capitalize(), str(t.steering).trim_suffix(".0"), str(t.grip).trim_suffix(".0"), str(t.power).trim_suffix(".0")]
		_paint(_tiers[n], on)

## Sliders for the weight of the barriers and for how strongly a hit moves them. focus: a gamepad or the
## arrow keys can get to it.
func weight_slider(focus: bool) -> Control:
	var pc := _slider(focus, BarrierWorld.WEIGHT, _weights, barrier)
	show_weight(BarrierWorld.WEIGHT[3])
	return pc

func push_slider(focus: bool) -> Control:
	var pc := _slider(focus, BarrierWorld.PUSH, _pushes, barrier_push)
	show_push(BarrierWorld.PUSH[3])
	return pc

## span: least, most, step.
func _slider(focus: bool, span: Array, into: Array, told: Signal) -> Control:
	var pc := PanelContainer.new()
	pc.add_theme_stylebox_override("panel", _style(Color("#2a2c31") if focus else Color(0.055, 0.06, 0.07, 0.88)))
	# Beside the track the two stand next to each other, above the pedals: there the name goes on top.
	var h := BoxContainer.new()
	h.vertical = not focus
	h.add_theme_constant_override("separation", 14 if focus else 0)
	pc.add_child(h)
	var l := _label("", 22, YE, "700")
	l.custom_minimum_size.x = 206
	h.add_child(l)
	var s := HSlider.new()
	s.min_value = span[0]
	s.max_value = span[1]
	s.step = span[2]
	s.custom_minimum_size = Vector2(120, 40 if focus else 30)
	s.size_flags_horizontal = SIZE_EXPAND_FILL
	s.size_flags_vertical = SIZE_SHRINK_CENTER
	s.focus_mode = Control.FOCUS_ALL if focus else Control.FOCUS_NONE
	for st: String in ["slider", "grabber_area", "grabber_area_highlight"]:
		var b := StyleBoxFlat.new()
		b.bg_color = Color("#4a4d55") if st == "slider" else YE
		b.set_corner_radius_all(4)
		b.content_margin_top = 4
		b.content_margin_bottom = 4
		s.add_theme_stylebox_override(st, b)
	if focus:
		# The slider has no ring of its own, so the box round it lights up.
		var plain := pc.get_theme_stylebox("panel")
		var lit := plain.duplicate() as StyleBoxFlat
		lit.border_color = Color.WHITE
		lit.set_border_width_all(3)
		s.focus_entered.connect(func() -> void: pc.add_theme_stylebox_override("panel", lit))
		s.focus_exited.connect(func() -> void: pc.add_theme_stylebox_override("panel", plain))
	h.add_child(s)
	# Godot's slider only knows a mouse, and touches are not turned into one here (that would steer and press
	# at once). The whole box takes the finger, so it need not hit the thin line.
	pc.mouse_filter = MOUSE_FILTER_STOP
	h.mouse_filter = MOUSE_FILTER_PASS
	l.mouse_filter = MOUSE_FILTER_PASS
	for c: Control in [pc, s]:
		c.gui_input.connect(func(e: InputEvent) -> void:
			if e is InputEventScreenDrag or e is InputEventScreenTouch and e.pressed:
				var x: float = (s.get_global_transform().affine_inverse() * (c.get_global_transform() * e.position)).x
				if x > -24.0 or e is InputEventScreenDrag:
					s.value = lerpf(s.min_value, s.max_value, clampf((x - 8.0) / (s.size.x - 16.0), 0.0, 1.0))
				c.accept_event())
	into.append([l, s])
	s.value_changed.connect(func(to: float) -> void: told.emit(to))
	return pc

func show_weight(kg: float) -> void:
	for w in _weights:
		w[0].text = "Barriers %d kg / 2 m" % int(kg)
		w[1].set_value_no_signal(kg)

func show_push(pct: float) -> void:
	for w in _pushes:
		w[0].text = "Barrier push %d%%" % int(pct)
		w[1].set_value_no_signal(pct)

func refresh() -> void:
	_where.text = TRACKS[opt.track][2]
	_helmet.text = "Helmet: " + KartView.HELMETS[opt.helmet][0]
	for k in ["track", "kart", "rivals", "laps", "floor", "wheel"]:
		for i in _btns[k].size():
			_paint(_btns[k][i], opt[k] == i)
	for k in ["help", "line", "tilt", "sound"]:
		_paint(_btns[k], opt[k])
	_tell()
	_paint(_go, true)
	var sp: Dictionary = KartSpecs.all()[opt.kart]
	_note.text = "%s. Kart %d kg, driver %d kg" % [sp.note, sp.mass_kart, sp.mass_driver]

func _process(_d: float) -> void:
	# One column that always fits: scales down on short phone screens.
	var need := _panel.get_combined_minimum_size()
	need.x = maxf(need.x, 440)
	var s := minf(1.25, minf((size.y - 20) / need.y, (size.x - 20) / need.x))
	_panel.size = need
	_panel.scale = Vector2(s, s)
	_panel.position = Vector2(size.x * 0.5 - need.x * s / 2 if size.x < 900 else size.x * 0.06, (size.y - need.y * s) / 2)
