class_name ModePanel
extends Control
## What the modes without a race show: the last laps, the drift score, and the coach's word on when to brake.

const TOLD := 1.1                 # seconds a word about a slide stays
var title := ""                   # "" hides the list of laps
var laps: Array[float] = []       # this session's, newest last; below zero did not count
var best := 0.0
var small := false
var at := Vector2.ZERO            # top left of the list
var under := 0.0                  # nothing above this
var centre := 0.0
var drift: DriftScore = null
var gold := 0
var cue := 0
var bottom := 0.0                 # of the list
var low := 0.0                    # of the score or the word
var _said := ""
var _good := true
var _left := 0.0
var _cue := 0
var _held := 0.0

func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_IGNORE

func clear() -> void:
	laps.clear()
	best = 0.0
	cue = 0
	_cue = 0
	_left = 0.0

func say(what: String, good: bool) -> void:
	_said = what
	_good = good
	_left = TOLD

func wide() -> float:
	return 196.0 * RaceStyle.scale_of(self) if title != "" else 0.0

static func points(p: float) -> String:
	var s := str(roundi(p))
	return s if s.length() < 4 else s.left(-3) + "," + s.right(3)

func _process(dt: float) -> void:
	_left -= dt
	_held -= dt
	if cue != _cue and _held <= 0.0:
		_cue = cue
		_held = 0.22                  # no flicker between two words
	queue_redraw()

func _draw() -> void:
	var k := RaceStyle.scale_of(self)
	bottom = at.y
	if title != "": _list(k)
	var x := centre if centre > 0.0 else size.x / 2
	var y := maxf(under, 26 * k) + 14 * k
	low = 0.0
	if drift:
		_score(k, x, y)
		low = y + 122 * k
	elif _cue:
		_word(k, x, y)
		low = y + 52 * k

func _list(k: float) -> void:
	var rows := mini(laps.size(), 3 if small else 6)
	var w := 196.0 * k
	var h := 27.0 * k
	RaceStyle.box(self, Rect2(at, Vector2(w, 30 * k + h * maxi(rows, 1))), RaceStyle.BG, 7 * k)
	RaceStyle.txt(self, RaceStyle.f7, title, at + Vector2(12, 22) * k, int(18 * k))
	bottom = at.y + 30 * k + h * maxi(rows, 1)
	if rows == 0:
		RaceStyle.txt(self, RaceStyle.f5, "Best " + Hud.time_text(best) if best > 0.0 else "First lap", at + Vector2(12, 48) * k, int(17 * k), RaceStyle.DIM)
	for i in rows:
		var n := laps.size() - i
		var t: float = laps[n - 1]
		var y := at.y + 30 * k + h * i + 19 * k
		RaceStyle.txt(self, RaceStyle.f5, str(n), Vector2(at.x + 12 * k, y), int(17 * k), RaceStyle.DIM)
		if t < 0.0:
			RaceStyle.txt(self, RaceStyle.f5, "Did not count", Vector2(at.x + 46 * k, y), int(17 * k), RaceStyle.DIM)
			continue
		var top := best > 0.0 and t <= best + 0.0005
		RaceStyle.txt(self, RaceStyle.f7, Hud.time_text(t), Vector2(at.x + 46 * k, y), int(18 * k), RaceStyle.PURPLE if top else RaceStyle.INK)
		RaceStyle.txt(self, RaceStyle.f5, "Best" if top else "+%.2f" % (t - best), Vector2(at.x + w - 12 * k, y), int(17 * k), RaceStyle.PURPLE if top else RaceStyle.DIM, 2)

func _score(k: float, x: float, y: float) -> void:
	var w := 270.0 * k
	RaceStyle.box(self, Rect2(x - w / 2, y, w, 74 * k), RaceStyle.BG, 9 * k)
	RaceStyle.txt(self, RaceStyle.f9, points(drift.total), Vector2(x, y + 43 * k), int(44 * k), RaceStyle.AMBER if gold and drift.total >= gold else RaceStyle.INK, 1)
	RaceStyle.txt(self, RaceStyle.f5, "Gold at %s" % points(gold), Vector2(x, y + 64 * k), int(17 * k), RaceStyle.DIM, 1)
	y += 74 * k
	if _left > 0.0:
		RaceStyle.txt(self, RaceStyle.f9, _said, Vector2(x, y + 40 * k), int(34 * k), RaceStyle.GREEN if _good else RaceStyle.RED, 1)
	elif drift.now > 1.0:
		RaceStyle.txt(self, RaceStyle.f9, "+%s" % points(drift.now) + ("  ×%d" % drift.times if drift.times > 1 else ""), Vector2(x, y + 40 * k), int(34 * k), RaceStyle.AMBER, 1)

func _word(k: float, x: float, y: float) -> void:
	var words: String = LapCoach.CUES[_cue]
	var c: Color = [Color.WHITE, RaceStyle.RED, RaceStyle.AMBER, RaceStyle.GREEN][_cue]
	var w := 210.0 * k
	RaceStyle.box(self, Rect2(x - w / 2, y, w, 52 * k), c, 9 * k)
	RaceStyle.txt(self, RaceStyle.f9, words, Vector2(x, y + 39 * k), int(36 * k), Color("#0b1220"), 1)
