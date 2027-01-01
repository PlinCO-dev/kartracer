class_name MarshalBanner
extends Control
## Flag bar across the top, and a card that slides down when race control has something to say.

var director: RaceDirector
var flags: FlagControl
var _flag := 0                  # shown to me now
var _hold := 0.0                # seconds it stays up after the post
var me: Racer
var audio: KartAudio
var title := ""
var detail := ""
var left := 0.0                 # seconds the card stays
var full := 0.0                 # length of a countdown, 0 without one
var under := 0.0                # bottom of the dash strip when that is at the top
var centre := 0.0
var _drop := 0.0

func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_IGNORE

func on_alert(t: String, d: String, seconds: float, who: Racer) -> void:
	if who != me: return
	title = t
	detail = d
	full = seconds
	left = seconds if seconds > 0.0 else 2.6
	if audio: audio.chime()

## For the player's own laps: no sound, up for `seconds`.
func tell(t: String, d: String, seconds: float) -> void:
	title = t
	detail = d
	full = 0.0
	left = seconds

func clear() -> void:
	left = 0.0
	_drop = 0.0
	_flag = 0

func _process(dt: float) -> void:
	if not is_visible_in_tree(): return
	left = maxf(0.0, left - dt)
	var now := flags.shown(me) if flags and me else 0
	if director and director.red > 0.0: now = FlagControl.RED
	_hold -= dt
	if now != 0 and now != _flag:
		if audio and now != FlagControl.GREEN and _flag != now: audio.chime()
	if now != 0:
		_flag = now
		_hold = 1.2
	elif _hold <= 0.0:
		_flag = 0
	_drop = lerpf(_drop, 1.0 if left > 0.0 else 0.0, 1.0 - exp(-dt * 13.0))
	queue_redraw()

## Without marshals the bar only shows for a time out, when the course has to be put back.
func _bare() -> bool:
	return flags != null and flags.off and director != null and director.red <= 0.0

func height() -> float:
	return 0.0 if _bare() else 26.0 * RaceStyle.scale_of(self)

func _draw() -> void:
	if director == null: return
	var k := RaceStyle.scale_of(self)
	var h := height()
	var mine := me and director.in_yellow(me)
	var any := not director.zones.is_empty()
	if not _bare(): _bar(k, h, mine, any)
	_draw_flag(k, h)
	if _drop < 0.02: return
	# Long words go on more lines.
	var w := 400.0 * k
	var lines := PackedStringArray([""])
	for word in detail.split(" "):
		var longer := (lines[-1] + " " + word).strip_edges()
		if RaceStyle.f5.get_string_size(longer, HORIZONTAL_ALIGNMENT_LEFT, -1, int(17 * k)).x > w - 36 * k: lines.append(word)
		else: lines[-1] = longer
	var ch := (54.0 + 20.0 * lines.size()) * k
	var y0 := maxf(h, under) + (62.0 * k if _flag else 0.0)
	var o := Vector2((centre if centre > 0.0 else size.x / 2) - w / 2, y0 + 10 * k - (1.0 - _drop) * (y0 + ch + 20 * k))
	RaceStyle.box(self, Rect2(o, Vector2(w, ch)), Color(0.16, 0.05, 0.06, 0.94 * _drop) if full > 0.0 else Color(0.17, 0.12, 0.03, 0.94 * _drop), 10 * k)
	var c := RaceStyle.RED if full > 0.0 else RaceStyle.AMBER
	RaceStyle.txt(self, RaceStyle.f9, title, o + Vector2(18, 32) * k, int(25 * k), c)
	for i in lines.size(): RaceStyle.txt(self, RaceStyle.f5, lines[i], o + Vector2(18, 56 + 20 * i) * k, int(17 * k))
	if full > 0.0:
		RaceStyle.txt(self, RaceStyle.f9, "%.1f" % left, o + Vector2(w - 18 * k, 40 * k), int(32 * k), RaceStyle.INK, 2)
		draw_rect(Rect2(o.x + 18 * k, o.y + ch - 10 * k, w - 36 * k, 4 * k), Color(1, 1, 1, 0.15))
		draw_rect(Rect2(o.x + 18 * k, o.y + ch - 10 * k, (w - 36 * k) * left / full, 4 * k), c)

func _bar(k: float, h: float, mine: bool, any: bool) -> void:
	draw_rect(Rect2(0, 0, size.x, h), RaceStyle.AMBER if mine else Color(RaceStyle.BG, 0.88))
	var stop := director.red > 0.0
	draw_rect(Rect2(0, h - 3 * k, size.x, 3 * k), RaceStyle.RED if stop else RaceStyle.AMBER if any else RaceStyle.GREEN)
	var words := ("TIME OUT   Putting the course back" if director.ready_to_mend else "TIME OUT   Stop safely") if director.time_out else "RED FLAG   Stop safely" if stop else "LOCAL YELLOW   Slow down, no passing" if mine else ("LOCAL YELLOW   Turn %d" % director._turn(_nearest()) if any else "GREEN")
	RaceStyle.txt(self, RaceStyle.f7, words, Vector2(size.x / 2, h * 0.72), int(17 * k), RaceStyle.RED if stop else Color("#1c1204") if mine else (RaceStyle.AMBER if any else RaceStyle.GREEN), 1)

## The flag the marshal ahead is showing me, and what it asks.
func _draw_flag(k: float, h: float) -> void:
	if _flag == 0: return
	var words: String = FlagControl.MEANS[_flag]
	var w := maxf(RaceStyle.f7.get_string_size(words, HORIZONTAL_ALIGNMENT_LEFT, -1, int(17 * k)).x, 150 * k) + 92 * k
	var o := Vector2((centre if centre > 0.0 else size.x / 2) - w / 2, maxf(h, under) + 8 * k)
	RaceStyle.box(self, Rect2(o, Vector2(w, 54 * k)), Color(0.055, 0.06, 0.075, 0.92), 9 * k)
	FlagControl.paint(self, _flag, Rect2(o + Vector2(16, 10) * k, Vector2(48, 27) * k))
	RaceStyle.txt(self, RaceStyle.f9, FlagControl.TITLE[_flag], o + Vector2(78, 23) * k, int(19 * k))
	RaceStyle.txt(self, RaceStyle.f7, words, o + Vector2(78, 43) * k, int(17 * k), RaceStyle.DIM)

func _nearest() -> Racer:
	for q in director.field:
		if director.note(q).stopped > 1.0: return q
	return me
