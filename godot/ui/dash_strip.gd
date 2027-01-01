class_name DashStrip
extends Control
## Speed, power, lap and difference to your best, in one dark strip.

var me: Racer
var director: RaceDirector
var left := 0.0                 # free space between the tower and the buttons
var right := 0.0
var bottom := 0.0
var mph := false
var top := false                # up under the banner when thumbs need the bottom

func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_IGNORE

func _process(_d: float) -> void:
	if is_visible_in_tree(): queue_redraw()

func _draw() -> void:
	if me == null: return
	var k := RaceStyle.scale_of(self)
	if top: k = minf(k * 0.86, maxf(0.4, (right - left - 16.0) / 560.0))
	var s := me.body.solver
	var w := 560.0 * k
	var h := 74.0 * k
	var o := Vector2(((left + right) if top else size.x) / 2 - w / 2, 34.0 * RaceStyle.scale_of(self) if top else size.y - h - 14 * k)
	bottom = o.y + h if top else 0.0
	RaceStyle.box(self, Rect2(o, Vector2(w, h)), RaceStyle.BG, 10 * k)
	RaceStyle.txt(self, RaceStyle.f9, str(roundi(s.speed() * (2.237 if mph else 3.6))), o + Vector2(82, 55) * k, int(56 * k), RaceStyle.INK, 2)
	RaceStyle.txt(self, RaceStyle.f5, "mph" if mph else "km/h", o + Vector2(88, 55) * k, int(17 * k), RaceStyle.DIM)
	# Power to the right of the middle mark, energy going back to the left of it.
	var elec := s._kind == KartSpecs.ELECTRIC
	var kw := s.drive_torque * s.engine_w / 1000.0
	var most := s._pw / 1000.0
	var x0 := o.x + 142 * k
	var seg := 9.0 * k
	for i in range(-5, 16):
		var on := kw > 0.0 and i >= 0 and kw / most * 16.0 > i + 0.15
		var back := kw < -0.05 and i < 0 and -kw / 1.2 * 5.0 > -i - 1.0
		var c := RaceStyle.GREEN if back else (RaceStyle.RED if s.torque_limit < 1.0 else (RaceStyle.AMBER if i > 11 else Color("#38bdf8")))
		draw_rect(Rect2(x0 + (i + 5) * seg + (4 * k if i >= 0 else 0.0), o.y + 14 * k, seg - 2 * k, 18 * k), c if on or back else Color(1, 1, 1, 0.10))
	RaceStyle.txt(self, RaceStyle.f7, "%.1f kW" % absf(kw) if elec else "%d rpm" % (int(s.rpm() / 100) * 100), Vector2(x0, o.y + 58 * k), int(20 * k))
	var cut: bool = s.torque_limit < 1.0
	RaceStyle.txt(self, RaceStyle.f7, "MARSHAL LIMIT 50%" if cut else "MODE %d" % s.spec.power_mode if s.sleeves else "PRO %d%%" % roundi(s.power_pct), Vector2(x0 + 193 * k, o.y + 58 * k), int(18 * k), RaceStyle.RED if cut else RaceStyle.DIM, 2)
	# Lap clock and the running difference.
	var x1 := o.x + w - 16 * k
	RaceStyle.txt(self, RaceStyle.f9, Hud.time_text(me.lap), Vector2(x1, o.y + 32 * k), int(27 * k), RaceStyle.INK if me.valid or me.laps < 0 else RaceStyle.DIM, 2)
	var d := me.delta()
	if is_inf(d):
		RaceStyle.txt(self, RaceStyle.f5, "Best " + Hud.time_text(me.best), Vector2(x1, o.y + 60 * k), int(19 * k), RaceStyle.DIM, 2)
	else:
		RaceStyle.txt(self, RaceStyle.f9, "%+.2f" % d, Vector2(x1, o.y + 62 * k), int(27 * k), RaceStyle.GREEN if d <= 0.0 else RaceStyle.RED, 2)
		RaceStyle.txt(self, RaceStyle.f5, Hud.time_text(me.best if me.versus.is_empty() else me.versus_time), Vector2(x1 - 82 * k, o.y + 61 * k), int(17 * k), RaceStyle.DIM, 2)
