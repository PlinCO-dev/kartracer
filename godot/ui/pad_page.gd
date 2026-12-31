class_name PadPage
extends VBoxContainer
## The menu's page for a gamepad or racing wheel: what each button does, a press to change it, and live bars to try it out.

var menu: GameMenu
var input: KartInputProvider
var first: Button
var learner: PadLearner
var rows := {}                 # action: button
var step_by_step: Button
var usual: Button
var _steps: Array = []         # still to come
var _head: Label
var _told := ""                # what came of the last one
var _dev := -1
var _bars := Bars.new()

class Bars extends Control:
	var v := [0.0, 0.0, 0.0]
	func _draw() -> void:
		var w := (size.x - 24) / 3
		for i in 3:
			var x := i * (w + 12)
			RaceStyle.txt(self, RaceStyle.f5, ["Steering", "Throttle", "Brake"][i], Vector2(x, 16), 17, RaceStyle.DIM)
			RaceStyle.box(self, Rect2(x, 22, w, 12), Color("#3a3d43"), 4)
			var a: float = clampf(v[i], -1.0, 1.0)
			if i == 0:
				draw_rect(Rect2(x + w / 2 + minf(a, 0) * w / 2, 22, absf(a) * w / 2, 12), GameMenu.YE)
				draw_rect(Rect2(x + w / 2 - 1, 20, 2, 16), Color.WHITE)
			elif a > 0.01: RaceStyle.box(self, Rect2(x, 22, maxf(a * w, 6), 12), RaceStyle.GREEN if i == 1 else RaceStyle.RED, 4)

func build(m: GameMenu) -> void:
	menu = m
	add_theme_constant_override("separation", 10)
	_head = m._label("", 21, Color(1, 1, 1, 0.85))
	_head.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_head.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_head.custom_minimum_size = Vector2(600, 58)
	add_child(_head)
	_bars.custom_minimum_size.y = 38
	add_child(_bars)
	var g := GridContainer.new()
	g.columns = 2
	g.add_theme_constant_override("h_separation", 8)
	g.add_theme_constant_override("v_separation", 8)
	add_child(g)
	for q: String in PadMap.ACTIONS:
		var b := m._plain(g, "", func() -> void: _pressed([q]))
		b.clip_text = true
		b.custom_minimum_size.x = 296
		rows[q] = b
	first = rows.steer
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 8)
	add_child(h)
	step_by_step = m._plain(h, "Set up step by step", func() -> void: _pressed(PadMap.STEPS.duplicate()))
	usual = m._plain(h, "Standard buttons", func() -> void:
		stop()
		if _dev >= 0: input.pads.forget(_dev)
		_told = "Back to the standard buttons."
		show_all())
	m._back(self)

func open() -> void:
	_told = ""
	stop()
	_dev = -1

func listening() -> bool:
	return learner != null

## Pressed while it was listening: that is for calling it off.
func _pressed(what: Array) -> void:
	if listening():
		stop()
		return
	if _dev < 0: return
	_steps = what
	_next()

func _next() -> void:
	if _steps.is_empty():
		stop()
		return
	learner = PadLearner.new(input.pads, _dev, _steps.pop_front())
	input.deaf = true
	show_all()

func stop() -> void:
	learner = null
	_steps = []
	if input: input.deaf = false
	show_all()

func _process(dt: float) -> void:
	if input == null: return
	if not is_visible_in_tree():
		if listening(): stop()
		return
	if learner:
		learner.step(minf(dt, 0.1))
		var a := learner.action
		if learner.phase == PadLearner.DONE:
			input.pads.assign(_dev, a, learner.found)
			_told = "%s is now: %s." % [PadMap.ACTIONS[a][0], input.pads.told(_dev, a)]
			_next()
		elif learner.phase == PadLearner.GAVE_UP:
			_told = "%s: nothing was pressed, so it stays as it was." % PadMap.ACTIONS[a][0]
			_next()
	var all := input.pads.devices()
	var now: int = _dev if learner else input.latest if input.latest in all else all[0] if all else -1
	if now != _dev:
		_dev = now
		show_all()
	_bars.v = [input.steering(_dev), input.pressed(_dev, "gas"), input.pressed(_dev, "brake")] if _dev >= 0 else [0.0, 0.0, 0.0]
	_bars.queue_redraw()
	_say()

func _say() -> void:
	var t := ""
	if _dev < 0:
		t = "Plug in a controller or a wheel, then press any button on it."
	elif learner:
		var more := " Esc or a click stops."
		match learner.phase:
			PadLearner.QUIET: t = "Let go of everything."
			PadLearner.ASK: t = "%s (%d s)." % [PadMap.ACTIONS[learner.action][1], ceili(learner.left)]
			_: t = "Got it. Let go."
		t += more
	else:
		t = "%s. %s" % [input.pads.name_of(_dev).left(40), _told if _told else "Pick an action, then press the button you want for it."]
	if t != _head.text: _head.text = t
	_head.add_theme_color_override("font_color", GameMenu.YE if learner else Color(1, 1, 1, 0.85))

func show_all() -> void:
	if input == null or rows.is_empty(): return
	for q: String in rows:
		var b: Button = rows[q]
		var on := learner != null and learner.action == q
		b.text = "%s: %s" % [PadMap.ACTIONS[q][0], "\u2026" if on else input.pads.told(_dev, q) if _dev >= 0 else "\u2013"]
		menu._paint(b, on)
	menu._paint(step_by_step, false)
	menu._paint(usual, _dev >= 0 and not input.pads.is_own(_dev))
	_say()
