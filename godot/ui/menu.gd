class_name GameMenu
extends Control
## All the pages outside the driving: what to play, how, pause, results, the lap review, options and the advanced
## settings. The advanced ones are for testing the kart and the barriers. A passcode keeps them out of the way, and
## only that: anybody can read the code of this game.

signal go                      # start what has been picked
signal carry_on
signal again                   # the same once more
signal opened(page: String)
signal picked                  # another track, kart or number of laps
signal helmet(kind: int)
signal dressed                # another name, number or colour
signal full_screen
signal tilt(on: bool)
signal build(from: int)       # open the track builder: on this track of TrackStore, -1 to go on with the last drawing
signal changed                 # a sound was switched on or off
signal unlocked(on: bool)      # the advanced settings
signal tier(name: String)
signal dial(name: String, pct: float)
signal drift_dial                # grip, power or turning angle of the drift kart
signal barrier(kg: float)
signal barrier_push(pct: float)
signal tyres(on: bool)
const PASS := "a5e7c002443743c5836758c7d1cd8ddefd9fcf2061daa0efaac683fb99966057"   # SHA-256 of the passcode in small letters
const PASS_LENGTH := 4
const LAPS := [5, 10, 20, 0]
const RUNS := [1, 3, 5]        # laps of a drift run
enum { RACE, DUEL, ATTACK, DRIFT, COACH }
const MODES := [["Race", "Against up to 9 rivals"], ["1 v 1", "One rival, no excuses"], ["Time attack", "You, the clock, a ghost"],
		["Drift", "Points for sliding"], ["Lap coach", "Learn the perfect lap"]]
const LEVELS := [["Easy", 0.86], ["Medium", 0.94], ["Hard", 1.0], ["Expert", 1.035]]    # and how fast the rivals go
## How many there are of everything that is picked from a row.
const MANY := {"mode": 5, "floor": 2, "wheel": 2, "rivals": 4, "level": 4, "laps": 4, "runs": 3, "ghost": 3, "setup": 3, "power": 3, "assist": 3, "units": 2}
var opt := {"mode": 0, "level": 2, "runs": 1, "ghost": 1, "setup": 0, "power": 1, "drift_power": 100, "drift_grip": 100, "drift_angle": 50, "assist": 0, "units": 0, "track": 0, "kart": 0, "helmet": 0, "floor": 0, "wheel": 0, "rivals": 2, "laps": 1, "help": true, "line": false, "tilt": false, "engine": true, "sound": true, "tyres": false, "dials": true}
const DRIVER_PAGES := ["driver", "name", "number"]
const PART := {"body": "Kart", "line": "Stripes", "helmet": "Helmet colour"}
var me := DriverCard.new()
var _swatches := {}            # part: [label, row, buttons]
var _who: Button
var _no: Button
var _written := {}             # page: the label over its keys
var shade := ColorRect.new()
var _panel: PanelContainer
var _btns := {}
var _go: Button
var _tiers := {}
var _title: Label
var _note: Label
var _record: Label
var _hints: Array[Label] = []
var _rows := {}                # the boxes made by _choice()
var _tiles: Array[Button] = []
var _on: Button                # Carry on
var _more: Button              # Race again
var _back_to_it: Button
var _reviews: Array[Button] = []
var result := "Race over"
var results := ResultsList.new()
var _result: Label
var review := ReviewPage.new()
var pad := PadPage.new()       # what the buttons of a controller do
var full: Button               # full screen, beside the title
var _touch := false
var _trouble := ""
var _names := {}               # the middle buttons made by _picker()
var _map := TrackThumb.new()
var _edit: Button
var _to_builder: Button
var running := false           # there is something to carry on with
var page := ""                 # "" what to play, then "setup", "paused", "results", "review", "options", "pad", "driver", "name", "number", "lock" or "advanced"
var _base := ""                # where Back leads to from the last four
var open := false              # the passcode has been given
var _pages := {}
var _first := {}               # where the focus goes on each page
var _typed := ""
var _was := ""                 # the options as last saved
var _dots: Array[Panel] = []
var _ask: Label
var _keys: Label
const DRIFT_DIALS := {"drift_grip": ["Drift grip", "Grip", "%", KartPhysicsSolver.DRIFT_DIAL], "drift_power": ["Drift power", "Power", "%", KartPhysicsSolver.DRIFT_DIAL],
	"drift_angle": ["Turning angle", "Angle", "°", [30.0, 60.0, 1.0]]}       # in the menu, beside the track, unit, span
var _drift_dials := {"drift_grip": [], "drift_power": [], "drift_angle": []}
var _drift_rows: Array[Control] = []
var _dials := {}               # name: [[label, slider]]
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
	_rows[key] = h
	for i in labels.size():
		var b := _pick(labels[i])
		b.pressed.connect(func() -> void:
			opt[key] = i
			refresh()
			picked.emit())
		h.add_child(b)
		_btns[key].append(b)

## One of many: arrows either side of its name. Pressing the name takes the next one.
func _picker(box: Control, key: String, many: Callable, told: Callable) -> void:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 8)
	box.add_child(h)
	_btns[key] = []
	for d: int in [-1, 0, 1]:
		var b := _pick(["\u2039", "", "\u203a"][d + 1])
		if d == 0:
			_names[key] = b
			b.clip_text = true
		else:
			b.size_flags_horizontal = SIZE_FILL
			b.custom_minimum_size.x = 56
		_paint(b, d == 0)
		b.pressed.connect(func() -> void:
			opt[key] = posmod(opt[key] + (d if d else 1), many.call())
			refresh()
			told.call())
		h.add_child(b)
		_btns[key].append(b)

func _ready() -> void:
	if DisplayServer.is_touchscreen_available() and Keep.read("options") == "":
		opt.rivals = 1                     # a lighter field for phones; more can be picked
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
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
	var col := v
	v = _page(col, "")
	_tiles.append(_tile(v, RACE))
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	v.add_child(grid)
	for i in range(1, MODES.size()): _tiles.append(_tile(grid, i))
	var pair := HBoxContainer.new()
	pair.add_theme_constant_override("separation", 8)
	v.add_child(pair)
	_plain(pair, "Track builder", func() -> void: build.emit(-1))
	_btns.driver = _plain(pair, "Your driver", func() -> void: turn_to("driver"))
	_side_pages(v)
	_back_to_it = _plain(v, "Back to the race", back)

	v = _page(col, "setup")
	_picker(v, "track", TrackStore.count, picked.emit)
	_picker(v, "kart", func() -> int: return KartSpecs.all().size(), picked.emit)
	var look := HBoxContainer.new()
	look.add_theme_constant_override("separation", 14)
	v.add_child(look)
	_map.custom_minimum_size = Vector2(150, 84)
	look.add_child(_map)
	_note = _label("", 18, Color(1, 1, 1, 0.75))
	_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_note.size_flags_horizontal = SIZE_EXPAND_FILL
	_note.size_flags_vertical = SIZE_SHRINK_CENTER
	look.add_child(_note)
	_choice(v, "setup", ["Drift kart", "Rental grip", "Pro racing"])
	_choice(v, "power", ["Mode 1, gentle", "Mode 2", "Mode 3, all of it"])
	for c: Control in drift_sliders(true):
		v.add_child(c)
		_drift_rows.append(c)
	_choice(v, "rivals", ["Alone", "3 rivals", "5 rivals", "9 rivals"])
	_choice(v, "level", LEVELS.map(func(l: Array) -> String: return l[0]))
	_choice(v, "laps", ["5 laps", "10 laps", "20 laps", "No limit"])
	_choice(v, "runs", RUNS.map(func(n: int) -> String: return "1 lap" if n == 1 else "%d laps" % n))
	_choice(v, "ghost", ["No ghost", "Your best lap", "Perfect lap"])
	_record = _label("", 20, YE)
	_record.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(_record)
	_go = _big(v, "Drive", go.emit)
	_first.setup = _go
	_edit = _plain(_back(v), "Change this track", func() -> void: build.emit(opt.track))
	_hints.append(_small(v))

	v = _page(col, "paused")
	_on = _big(v, "Carry on", carry_on.emit)
	_first.paused = _on
	_plain(v, "Start again", again.emit)
	_to_builder = _plain(v, "Back to the track builder", func() -> void: build.emit(-1))
	can_build(false)
	for c: Control in drift_sliders(true):
		v.add_child(c)
		_drift_rows.append(c)
	_reviews.append(_plain(v, "Review my laps", func() -> void: turn_to("review")))
	_plain(v, "Change race", func() -> void: turn_to(""))
	_side_pages(v)
	_hints.append(_small(v))

	v = _page(col, "results")
	_result = _label("", 22, Color(1, 1, 1, 0.85))
	_result.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(_result)
	v.add_child(results)
	_more = _big(v, "Race again", again.emit)
	_first.results = _more
	_reviews.append(_plain(v, "Review my laps", func() -> void: turn_to("review")))
	_plain(v, "Change race", func() -> void: turn_to(""))

	v = _page(col, "review")
	v.add_child(review)
	review.build(self)
	_first.review = review._which

	v = _page(col, "options")
	_choice(v, "assist", ["No driving help", "Help braking", "Help braking and steering"])
	_choice(v, "units", ["km/h", "mph"])
	_choice(v, "wheel", ["Round-top wheel", "Flat-top wheel"])
	var h := GridContainer.new()
	h.columns = 2
	h.add_theme_constant_override("h_separation", 8)
	h.add_theme_constant_override("v_separation", 8)
	v.add_child(h)
	for q in [["engine", "Engine sound"], ["sound", "Other sounds"], ["help", "Grip help"], ["line", "Racing line"], ["tilt", "Tilt to steer"]]:
		var b := _pick(q[1])
		b.pressed.connect(func() -> void:
			opt[q[0]] = not opt[q[0]]
			if q[0] == "tilt": tilt.emit(opt.tilt)
			if q[0] in ["engine", "sound"]: changed.emit()
			refresh())
		if q[0] == "tilt": icon(b, "wheel")
		h.add_child(b)
		_btns[q[0]] = b
	_first.options = _btns.engine
	_btns.pad = _plain(v, "Controller buttons", func() -> void: turn_to("pad"))
	_back(v)
	v = _page(col, "pad")
	v.add_child(pad)
	pad.build(self)
	_first.pad = pad.first
	_driver_page(col)
	_lock_page(col)

	v = _page(col, "advanced")
	_choice(v, "floor", ["Sealed concrete", "Grippy asphalt"])
	for n: String in KartSpecs.TIERS:
		var b := _pick("")
		b.pressed.connect(func() -> void: tier.emit(n))
		v.add_child(b)
		_tiers[n] = b
	for n: String in KartSpecs.FEEL:
		_dials[n] = []
		v.add_child(_slider(true, KartSpecs.FEEL[n], _dials[n], func(to: float) -> void: dial.emit(n, to)))
	v.add_child(weight_slider(true))
	v.add_child(push_slider(true))
	show_tier(KartSpecs.TIERS.average)
	var two := HBoxContainer.new()
	two.add_theme_constant_override("separation", 8)
	v.add_child(two)
	for q in [["tyres", "Tyre data"], ["dials", "Settings beside the track"]]:
		var b := _pick(q[1])
		b.pressed.connect(func() -> void:
			opt[q[0]] = not opt[q[0]]
			if q[0] == "tyres": tyres.emit(opt.tyres)
			else: unlocked.emit(open)
			refresh())
		two.add_child(b)
		_btns[q[0]] = b
	_first.advanced = _btns.floor[0]
	var shut := _pick("Lock again")
	shut.pressed.connect(func() -> void: lock())
	_paint(shut, false)
	_back(v).add_child(shut)
	_keys = _label("Keys while driving: T tyre data, 1 2 steering, 3 4 grip, 5 6 power, 7 8 barrier weight, 9 0 barrier push", 17, Color(1, 1, 1, 0.7))
	_keys.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(_keys)
	turn_to("")
	refresh()
	# Godot moves the focus with a gamepad by itself, but has no gamepad button that presses.
	var a := InputEventJoypadButton.new()
	a.button_index = JOY_BUTTON_A
	a.device = -1                          # any gamepad
	if not InputMap.action_has_event("ui_accept", a):
		InputMap.action_add_event("ui_accept", a)
	visibility_changed.connect(_focus)
	_focus()

func _page(col: Control, name: String) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	col.add_child(v)
	_pages[name] = v
	return v

func _back(v: Control) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 8)
	v.add_child(h)
	var b := _pick("Back")
	b.pressed.connect(back)
	_paint(b, v != _pages.get("setup"))
	h.add_child(b)
	return h

## One of MODES, with a line below its name.
func _tile(box: Control, i: int) -> Button:
	var b := _pick("")
	b.custom_minimum_size.y = 88
	_paint(b, i == RACE)
	b.pressed.connect(func() -> void:
		opt.mode = i
		refresh()
		turn_to("setup"))
	var ink := Color("#141518") if i == RACE else Color("#f2f2ee")
	var v := VBoxContainer.new()
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", -6)
	v.mouse_filter = MOUSE_FILTER_IGNORE
	b.add_child(v)
	v.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	for l: Label in [_label(MODES[i][0], 32, ink, "900"), _label(MODES[i][1], 18, Color(ink, 0.8))]:
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.mouse_filter = MOUSE_FILTER_IGNORE
		v.add_child(l)
	box.add_child(b)
	return b

func _big(box: Control, txt: String, what: Callable) -> Button:
	var b := _pick(txt, true)
	b.pressed.connect(what)
	_paint(b, true)
	box.add_child(b)
	return b

func _plain(box: Control, txt: String, what: Callable) -> Button:
	var b := _pick(txt)
	b.pressed.connect(what)
	_paint(b, false)
	box.add_child(b)
	return b

func _small(box: Control) -> Label:
	var l := _label("", 17, Color(1, 1, 1, 0.7))
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(l)
	return l

func _side_pages(box: Control) -> void:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 8)
	box.add_child(h)
	for q: Array in [["Options", "options"], ["Advanced settings", "advanced"]]:
		_btns[q[1] + ("" if box == _pages[""] else "2")] = _plain(h, q[0], func() -> void: turn_to(q[1]))

## Where the B button, Esc and Back lead.
func back() -> void:
	match page:
		"setup", "results": turn_to("")
		"paused": carry_on.emit()
		"":
			if running: turn_to("paused")
		"name", "number": turn_to("driver")
		"pad": turn_to("options")
		_: turn_to(_base)

## Open a page. The advanced settings ask for the passcode first.
func turn_to(name: String) -> void:
	if name in ["", "paused", "results"]: _base = name
	page = "lock" if name == "advanced" and not open else name
	_first[""] = _tiles[opt.mode]
	_back_to_it.visible = running
	shade.visible = not page in DRIVER_PAGES
	_typed = me.name if page == "name" else ""
	_show_typed("Enter the passcode")
	_show_written()
	for q: String in _pages:
		_pages[q].visible = q == page
	_title.text = {"setup": MODES[opt.mode][0], "paused": "Paused", "results": result, "review": "Lap review", "options": "Options", "pad": "Controller buttons", "driver": "Your driver", "name": "Your name", "number": "Your number", "lock": "Advanced settings", "advanced": "Advanced settings"}.get(page, "Kartracer")
	if page == "pad": pad.open()
	opened.emit(page)
	_focus()

## The line above Drive: your best here.
func show_record(what: String) -> void:
	_record.text = what
	_record.visible = what != ""

## The page after a race or a run.
func show_results(title: String, what: String, rows: Array) -> void:
	result = title
	_result.text = what
	_result.visible = what != ""
	results.fill(rows)
	_more.text = "Race again" if rows else "Go again"

func can_review(on: bool) -> void:
	for b in _reviews: b.visible = on

## Start on the biggest button of the page. The ring stays hidden until it is needed if no
## gamepad is plugged in.
func _focus() -> void:
	if is_visible_in_tree() and _first.has(page):
		_first[page].grab_focus(Input.get_connected_joypads().is_empty())

## Letters to tap, to pick with a gamepad, or to type.
func _lock_page(col: Control) -> void:
	var v := _page(col, "lock")
	_ask = _label("", 22, Color(1, 1, 1, 0.8))
	_ask.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_ask)
	var h := HBoxContainer.new()
	h.alignment = BoxContainer.ALIGNMENT_CENTER
	h.add_theme_constant_override("separation", 14)
	v.add_child(h)
	for i in PASS_LENGTH:
		var p := Panel.new()
		p.custom_minimum_size = Vector2(22, 22)
		h.add_child(p)
		_dots.append(p)
	_first.lock = _keypad(v, ["QWERTYUIOP", "ASDFGHJKL", "ZXCVBNM<"], type)
	_back(v)

## Rows of keys, "<" to delete and "_" for a space. Returns the first.
func _keypad(v: Control, rows: Array, told: Callable) -> Button:
	var first: Button
	for row: String in rows:
		var r := HBoxContainer.new()
		r.alignment = BoxContainer.ALIGNMENT_CENTER
		r.add_theme_constant_override("separation", 6)
		v.add_child(r)
		for c in row:
			var b := _pick({"<": "Delete", "_": "Space"}.get(c, c))
			b.size_flags_horizontal = SIZE_SHRINK_CENTER
			b.custom_minimum_size = Vector2(92 if c in "<_" else 45, 52)
			b.pressed.connect(func() -> void: told.call({"<": "", "_": " "}.get(c, c)))
			_paint(b, false)
			r.add_child(b)
			if first == null: first = b
	return first

## Name, number and colours, with the kart itself in view beside the page.
func _driver_page(col: Control) -> void:
	var v := _page(col, "driver")
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 8)
	v.add_child(h)
	_who = _plain(h, "", func() -> void: turn_to("name"))
	_who.size_flags_stretch_ratio = 2.0
	_no = _plain(h, "", func() -> void: turn_to("number"))
	_first.driver = _who
	for part: String in PART:
		if part == "helmet":
			_picker(v, "helmet", func() -> int: return KartView.HELMETS.size(), func() -> void: helmet.emit(opt.helmet))
		var box := VBoxContainer.new()
		box.add_theme_constant_override("separation", 2)
		v.add_child(box)
		var l := _label("", 20, Color(1, 1, 1, 0.8))
		box.add_child(l)
		var r := HBoxContainer.new()
		r.add_theme_constant_override("separation", 6)
		box.add_child(r)
		_swatches[part] = [l, box, []]
		for i: int in DriverCard.COLOURS[part].size():
			var b := _pick("")
			b.custom_minimum_size = Vector2(46, 46)
			b.tooltip_text = DriverCard.COLOURS[part][i][0]
			b.pressed.connect(func() -> void:
				me.pick[part] = i
				_dressed())
			b.draw.connect(func() -> void:
				if me.pick[part] != i: return
				b.draw_circle(b.size / 2, 10, Color("#141518"), true, -1.0, true)
				b.draw_circle(b.size / 2, 6.5, Color.WHITE, true, -1.0, true))
			r.add_child(b)
			_swatches[part][2].append(b)
	_back(v)
	for q: Array in [["name", ["QWERTYUIOP", "ASDFGHJKL", "ZXCVBNM", "_<"]], ["number", ["123", "456", "789", "0<"]]]:
		v = _page(col, q[0])
		var l := _label("", 44, Color.WHITE, "700")
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		v.add_child(l)
		_written[q[0]] = l
		_first[q[0]] = _keypad(v, q[1], write)
		var h2 := _back(v)
		_paint(h2.get_child(0), false)
		var done := _plain(h2, "Done", _wrote)
		_paint(done, true)

## One character of the name or the number, "" to take the last one back. Tapped letters come as capitals: only the
## first of a word stays one.
func write(c: String, as_typed := false) -> void:
	if c == "":
		_typed = _typed.left(-1)
	elif page == "number":
		if c.is_valid_int() and _typed.length() < 2 and _typed + c != "0": _typed += c
	elif DriverCard.takes(c) and _typed.length() < DriverCard.LONGEST and not (c == " " and (_typed == "" or _typed.ends_with(" "))):
		_typed += c if as_typed or _typed == "" or _typed.ends_with(" ") else c.to_lower()
	_show_written()

func _show_written() -> void:
	if not _written.has(page): return
	var l: Label = _written[page]
	var empty := _typed == ""
	l.text = (me.called() if page == "name" and me.name == "" else "No name" if page == "name" else str(me.number)) if empty else _typed + "_"
	l.modulate.a = 0.4 if empty else 1.0

## Done. A number left empty stays what it was; without a name you are "You".
func _wrote() -> void:
	if page == "name": me.name = DriverCard.tidy(_typed)
	elif _typed: me.number = int(_typed)
	_dressed()
	turn_to("driver")

func _dressed() -> void:
	me.write()
	refresh()
	dressed.emit()

## One letter of the passcode, "" to take the last one back.
func type(c: String) -> void:
	_typed = _typed.left(-1) if c == "" else _typed + c.to_lower()
	_show_typed("Enter the passcode")
	if _typed.length() < PASS_LENGTH:
		return
	open = _typed.sha256_text() == PASS
	_typed = ""
	if open:
		unlocked.emit(true)
		turn_to("advanced")
	else:
		_show_typed("That is not the passcode. Try again")

func _show_typed(what: String) -> void:
	_ask.text = what
	for i in _dots.size():
		var s := _style(YE if i < _typed.length() else Color("#3a3d45"), 11, 0)
		_dots[i].add_theme_stylebox_override("panel", s)

func lock() -> void:
	open = false
	opt.tyres = false
	tyres.emit(false)
	unlocked.emit(false)
	turn_to(_base)
	refresh()

func _input(e: InputEvent) -> void:
	if pad.listening():
		# Whatever is pressed on the controller is the answer, not a way round the menu.
		if e is InputEventJoypadButton or e is InputEventJoypadMotion: get_viewport().set_input_as_handled()
		elif e is InputEventKey and e.pressed and e.keycode == KEY_ESCAPE:
			pad.stop()
			get_viewport().set_input_as_handled()
			return
	if page == "" and not running or not is_visible_in_tree() or not e is InputEventKey or not e.pressed:
		return
	if e.keycode == KEY_ESCAPE:
		back()
	elif _written.has(page) and e.keycode in [KEY_ENTER, KEY_KP_ENTER]:
		if not e.echo: _wrote()
	elif _written.has(page) and e.keycode == KEY_BACKSPACE:
		write("")
	elif _written.has(page) and e.unicode >= 32 and not e.ctrl_pressed and not e.meta_pressed:
		write(char(e.unicode), true)
	elif page == "lock" and e.keycode == KEY_BACKSPACE:
		type("")
	elif page == "lock" and e.keycode >= KEY_A and e.keycode <= KEY_Z:
		if not e.echo: type(char(e.keycode))
	else:
		return
	get_viewport().set_input_as_handled()      # not for the kart: P would start the race, S is the brake

func _unhandled_input(e: InputEvent) -> void:
	# B goes back a page, and from the pause to the race.
	if is_visible_in_tree() and e is InputEventJoypadButton and e.pressed and e.button_index == JOY_BUTTON_B:
		get_viewport().set_input_as_handled()
		back()

func set_touch(touch: bool) -> void:
	_touch = touch
	_tell()
	_btns.tilt.visible = touch
	_keys.visible = not touch

func _tell() -> void:
	var t := "Left thumb steers. Slide up a pedal for more. Hold Brake when stopped to reverse"
	if not _touch:
		t = "Arrows or WASD drive. C camera, M map, L order, R back on track, Esc pause. Hold brake to reverse"
		if opt.mode == DRIFT: t = "Arrows or WASD drive, also brake and throttle together. Space handbrake, V power mode, K next kart, C camera, R back on track, Esc pause"
	elif _trouble == "denied":
		t = "The browser has blocked the motion sensors, so your left thumb steers. Allow motion for this site, then reload"
	elif opt.tilt:
		t = "Hold the phone level and turn it like a steering wheel. Slide up a pedal for more. Hold Brake when stopped to reverse"
	for l in _hints: l.text = t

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
	for n: String in _dials:
		for w: Array in _dials[n]:
			w[0].text = "%s %s%%" % [n.capitalize(), String.num(feel[n], 1).trim_suffix(".0")]
			w[1].set_value_no_signal(feel[n])

## Sliders for the grip, the power and the turning angle of the drift kart.
func drift_sliders(focus: bool) -> Array[Control]:
	var l: Array[Control] = []
	for q: String in DRIFT_DIALS:
		l.append(_slider(focus, DRIFT_DIALS[q][3], _drift_dials[q], func(to: float) -> void:
			opt[q] = int(to)
			refresh()
			drift_dial.emit()))
		# Three of them fit under the buttons beside the track, and no value makes them wider.
		if not focus: _drift_dials[q][-1][0].custom_minimum_size.x = 118
	return l

## Sliders for the weight of the barriers and for how strongly a hit moves them. focus: a gamepad or the
## arrow keys can get to it.
func weight_slider(focus: bool) -> Control:
	var pc := _slider(focus, BarrierWorld.WEIGHT, _weights, barrier.emit)
	show_weight(BarrierWorld.WEIGHT[3])
	return pc

func push_slider(focus: bool) -> Control:
	var pc := _slider(focus, BarrierWorld.PUSH, _pushes, barrier_push.emit)
	show_push(BarrierWorld.PUSH[3])
	return pc

## span: least, most, step.
func _slider(focus: bool, span: Array, into: Array, told: Callable) -> Control:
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
	s.value_changed.connect(told)
	return pc

func show_weight(kg: float) -> void:
	for w in _weights:
		w[0].text = "Barriers %d kg / 2 m" % int(kg)
		w[1].set_value_no_signal(kg)

func show_push(pct: float) -> void:
	for w in _pushes:
		w[0].text = "Barrier push %d%%" % int(pct)
		w[1].set_value_no_signal(pct)

## What was picked last time. The floor and the tyre data are for testing and start as they should be.
func remember() -> void:
	me.read()
	var d := Keep.read_all("options")
	for q: String in d:
		if opt.has(q) and not q in ["floor", "tyres"]:
			opt[q] = bool(d[q]) if opt[q] is bool else int(d[q])
	for q: String in MANY: opt[q] = clampi(opt[q], 0, MANY[q] - 1)
	for q: String in DRIFT_DIALS: opt[q] = clampi(opt[q], int(DRIFT_DIALS[q][3][0]), int(DRIFT_DIALS[q][3][1]))
	opt.helmet = clampi(opt.helmet, 0, KartView.HELMETS.size() - 1)
	opt.track = clampi(opt.track, 0, TrackStore.count() - 1)
	opt.kart = clampi(opt.kart, 0, KartSpecs.all().size() - 1)

func refresh() -> void:
	var now := JSON.stringify(opt)
	if _was != "" and now != _was: Keep.write_all("options", opt)
	_was = now
	var race: bool = opt.mode <= DUEL
	for q: Array in [["rivals", opt.mode == RACE], ["level", race and (opt.mode == DUEL or opt.rivals > 0)], ["laps", race], ["runs", opt.mode == DRIFT], ["ghost", opt.mode == ATTACK], ["setup", opt.mode == DRIFT], ["power", opt.mode == DRIFT and opt.setup == 0]]:
		_rows[q[0]].visible = q[1]
	for c in _drift_rows: c.visible = opt.mode == DRIFT and opt.setup == 0
	for q: String in DRIFT_DIALS:
		for w: Array in _drift_dials[q]:
			w[0].text = "%s %d%s" % [DRIFT_DIALS[q][0 if w[1].focus_mode == Control.FOCUS_ALL else 1], opt[q], DRIFT_DIALS[q][2]]
			w[1].set_value_no_signal(opt[q])
	_who.text = me.called()
	_no.text = "Number %d" % me.number
	for part: String in _swatches:
		var w: Array = _swatches[part]
		w[0].text = "%s: %s" % [PART[part], DriverCard.COLOURS[part][me.pick[part]][0].to_lower()]
		w[1].visible = part != "helmet" or opt.helmet == 0       # the others come painted
		for i: int in w[2].size():
			var c: Color = DriverCard.COLOURS[part][i][1] if part != "helmet" or i else me.color("body")
			for st in ["normal", "hover", "pressed"]:
				var s := _style(c.lightened(0.15) if st == "hover" else c, 8, 0)
				s.border_color = Color(1, 1, 1, 0.25)
				s.set_border_width_all(1)
				w[2][i].add_theme_stylebox_override(st, s)
			w[2][i].queue_redraw()
	_names.helmet.text = "Helmet: " + KartView.HELMETS[opt.helmet][0]
	for k: String in _rows:
		for i in _btns[k].size():
			_paint(_btns[k][i], opt[k] == i)
	for k in ["help", "line", "tilt", "engine", "sound", "tyres", "dials"]:
		_paint(_btns[k], opt[k])
	_tell()
	_paint(_go, true)
	_names.kart.get_parent().visible = opt.mode != DRIFT
	var su: KartSetupResource = KartSetupResource.open(KartSetupResource.FILES[opt.setup]) if opt.mode == DRIFT else null
	var sp: Dictionary = KartSpecs.tuned(su) if su else KartSpecs.all()[opt.kart]
	var level := KartSpecs.class_of(sp)
	_names.track.text = TrackStore.name_of(opt.track)
	_names.kart.text = "%s, %s" % [sp.name, "hire kart" if level == "Hire" else level + " class"]
	_map.show_line(TrackStore.outline(opt.track))
	_edit.visible = not TrackStore.drawing(opt.track).is_empty()
	var top := ". Up to %d %s" % [roundi(sp.vmax * (2.237 if opt.units == 1 else 3.6)), "mph" if opt.units == 1 else "km/h"] if sp.has("vmax") else ""
	_note.text = "%s.\n%s%s. Kart %d kg, driver %d kg" % [TrackStore.note_of(opt.track), su.note if su else sp.note, top, sp.mass_kart, sp.mass_driver]

## While a drawing is being tried out, the pause leads back to it.
func can_build(on: bool) -> void:
	_to_builder.visible = on

func _process(_d: float) -> void:
	# One column that always fits: scales down on short phone screens, and fills the width of an upright one.
	var need := _panel.get_combined_minimum_size()
	need.x = maxf(need.x, 440)
	var s := minf(2.6 if size.y > size.x else 1.25, minf((size.y - 20) / need.y, (size.x - 20) / need.x))
	_panel.size = need
	_panel.scale = Vector2(s, s)
	_panel.position = Vector2(size.x * 0.5 - need.x * s / 2 if size.x < 900 or size.y > size.x or page == "review" else size.x * 0.06, (size.y - need.y * s) / 2)
	if page in DRIVER_PAGES and size.y > size.x: _panel.position.y = size.y - need.y * s - 10      # the kart is above it
