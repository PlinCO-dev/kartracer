class_name Hud
extends Control
## Countdown, warnings, and a live readout of each tyre for judging the physics. Times and speed are in
## TimingTower and DashStrip.

var solver: KartPhysicsSolver
var under := 0.0        # bottom of whatever is above the tyre readout
var telemetry := false
var note := ""
var touch := false
var demo := false
var drifting := false   # drift mode: locking the rear is part of it, so nothing is said
var dots: Array = []    # [place on the screen, colour, number, mine] for the camera over the whole track
var wrong := false       # driving the wrong way round
var f7: Font = load("res://assets/saira-condensed-latin-700-normal.woff2")
var f9: Font = load("res://assets/saira-condensed-latin-900-normal.woff2")
var f5: Font = load("res://assets/saira-condensed-latin-600-normal.woff2")
const YE := Color("#f0d312")
const BG := Color(0.05, 0.055, 0.065, 0.72)
var _box := StyleBoxFlat.new()

func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_IGNORE
	_box.bg_color = BG
	_box.set_corner_radius_all(8)

static func time_text(t: float) -> String:
	if t <= 0.0:
		return "–"
	return "%d:%05.2f" % [int(t / 60.0), fmod(t, 60.0)]

func _process(_d: float) -> void:
	queue_redraw()

func _txt(f: Font, s: String, at: Vector2, fs: int, c := Color.WHITE, al := HORIZONTAL_ALIGNMENT_LEFT) -> void:
	var w := f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	if al == HORIZONTAL_ALIGNMENT_RIGHT: at.x -= w
	elif al == HORIZONTAL_ALIGNMENT_CENTER: at.x -= w / 2
	draw_string(f, at, s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, c)

func _draw() -> void:
	if solver == null:
		return
	var k := clampf(size.y / 720.0, 0.72, 1.5)
	var m := 18.0 * k
	for d: Array in dots:
		draw_circle(d[0], (13.0 if d[3] else 10.0) * k, Color.WHITE if d[3] else Color("#0b1220"), true, -1.0, true)
		draw_circle(d[0], (10.5 if d[3] else 8.5) * k, d[1], true, -1.0, true)
		_txt(f7, d[2], d[0] + Vector2(0, 5 * k), int(14 * k), Color("#0b1220") if d[1].get_luminance() > 0.55 else Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	if solver.locked and not drifting:
		_txt(f9, "Rear locked", Vector2(size.x / 2, size.y * 0.30), int(30 * k), Color("#ff6a5c"), HORIZONTAL_ALIGNMENT_CENTER)
	if note != "":
		_txt(f9, note, Vector2(size.x / 2, size.y * 0.36), int(64 * k), YE, HORIZONTAL_ALIGNMENT_CENTER)
	elif wrong:
		_txt(f9, "Wrong way", Vector2(size.x / 2, size.y * 0.36), int(48 * k), Color("#ff6a5c"), HORIZONTAL_ALIGNMENT_CENTER)
	if telemetry:
		_tyres(k, m)

func _tyres(k: float, m: float) -> void:
	var o := Vector2(m, under + 10 * k)
	draw_style_box(_box, Rect2(o, Vector2(236, 236) * k))
	_txt(f7, "Tyres", o + Vector2(14, 26) * k, int(18 * k), YE)
	_txt(f5, "%.2f g" % (solver.ay / 9.81), o + Vector2(222, 26) * k, int(18 * k), Color.WHITE, HORIZONTAL_ALIGNMENT_RIGHT)
	for i in 4:
		var p := o + Vector2(14 + 110 * (i % 2), 40 + 98 * (i >> 1)) * k
		var up := solver.load[i] <= 0.0
		var s := clampf(solver.slip[i], 0.0, 2.0)
		var col := Color("#5b9bff").lerp(Color("#2fd26a"), clampf(s, 0, 1)).lerp(Color("#ff4336"), clampf(s - 1.0, 0, 1))
		var h := 84.0 * k
		draw_rect(Rect2(p, Vector2(16 * k, h)), Color(1, 1, 1, 0.12))
		var f := clampf(solver.load[i] / 1200.0, 0.0, 1.0)
		draw_rect(Rect2(p + Vector2(0, h * (1 - f)), Vector2(16 * k, h * f)), col)
		_txt(f7, "In the air" if up else "%d N" % int(solver.load[i]), p + Vector2(23, 20) * k, int(18 * k), YE if up else Color.WHITE)
		_txt(f5, "slip %.2f" % solver.slip_raw[i], p + Vector2(23, 42) * k, int(16 * k), Color(1, 1, 1, 0.85))
		_txt(f5, "%d °C" % int(solver.temp[i]), p + Vector2(23, 62) * k, int(16 * k), Color(1, 1, 1, 0.85))
		_txt(f5, "%.0f mm up" % (solver.gap[i] * 1000.0) if up else ["concrete", "asphalt", "kerb", "dust"][solver.surface[i]], p + Vector2(23, 81) * k, int(16 * k), Color(1, 1, 1, 0.65))
