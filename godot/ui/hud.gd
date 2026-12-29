class_name Hud
extends Control
## Lap times, speed and power on the glass, and a live readout of each tyre for judging the physics.

var solver: KartPhysicsSolver
var lap := 0.0
var last := 0.0
var best := 0.0
var lap_n := 1
var telemetry := false
var note := ""
var touch := false
var demo := false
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
	# Times, top left.
	draw_style_box(_box, Rect2(m, m, 236 * k, 118 * k))
	_txt(f7, "Lap %d" % lap_n, Vector2(m + 14 * k, m + 28 * k), int(20 * k), YE)
	_txt(f9, time_text(lap), Vector2(m + 14 * k, m + 72 * k), int(46 * k))
	_txt(f5, "Last " + time_text(last), Vector2(m + 14 * k, m + 102 * k), int(19 * k), Color(1, 1, 1, 0.8))
	_txt(f5, "Best " + time_text(best), Vector2(m + 222 * k, m + 102 * k), int(19 * k), Color("#7be0a0"), HORIZONTAL_ALIGNMENT_RIGHT)
	# Speed and power. Centred low, or high up when thumbs need the bottom.
	var c := Vector2(size.x / 2, m + 60 * k if touch else size.y - m - 28 * k)
	draw_style_box(_box, Rect2(c.x - 130 * k, c.y - 62 * k, 260 * k, 84 * k))
	_txt(f9, str(int(round(solver.speed() * 3.6))), Vector2(c.x - 16 * k, c.y), int(58 * k), Color.WHITE, HORIZONTAL_ALIGNMENT_RIGHT)
	_txt(f5, "km/h", Vector2(c.x - 8 * k, c.y), int(20 * k), Color(1, 1, 1, 0.75))
	var elec := solver._kind == KartSpecs.ELECTRIC
	var top := "%.1f kW" % (absf(solver.drive_torque * solver.engine_w) / 1000.0) if elec else "%d rpm" % (int(solver.rpm() / 100.0) * 100)
	_txt(f7, top, Vector2(c.x + 116 * k, c.y - 30 * k), int(24 * k), YE, HORIZONTAL_ALIGNMENT_RIGHT)
	var frac := clampf(solver.rpm() / (8000.0 if elec else 14200.0), 0.0, 1.0)
	draw_rect(Rect2(c.x - 116 * k, c.y + 9 * k, 232 * k, 5 * k), Color(1, 1, 1, 0.16))
	draw_rect(Rect2(c.x - 116 * k, c.y + 9 * k, 232 * k * frac, 5 * k), Color("#ff4336") if frac > 0.94 else YE)
	if solver.locked:
		_txt(f9, "Rear locked", Vector2(size.x / 2, size.y * 0.30), int(30 * k), Color("#ff6a5c"), HORIZONTAL_ALIGNMENT_CENTER)
	if note != "":
		_txt(f9, note, Vector2(size.x / 2, size.y * 0.36), int(64 * k), YE, HORIZONTAL_ALIGNMENT_CENTER)
	if telemetry:
		_tyres(k, m)

func _tyres(k: float, m: float) -> void:
	var o := Vector2(m, m + 130 * k)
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
