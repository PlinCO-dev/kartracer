class_name LapCoach
extends RefCounted
## Compares a lap with the perfect one, turn by turn, and says what to change. While driving it says when to brake
## and when to go. The rules are those of the older game's coach.

enum { NOTHING, BRAKE, HOLD, POWER }
const CUES := ["", "Brake", "Hold it", "Full power"]
var track: TrackData
var tape: LapTape                       # the perfect lap
var ideal: Dictionary                   # and by place, see LapTape.by_place()
var acc: PackedFloat32Array             # its acceleration along the lap, m/s2
var _top := 0.0

func setup(t: TrackData, perfect: LapTape) -> void:
	track = t
	tape = perfect
	ideal = perfect.by_place(t)
	acc = _along(ideal.v)
	_top = 0.0
	for v: float in ideal.v: _top = maxf(_top, v)

func _along(v: PackedFloat32Array) -> PackedFloat32Array:
	var o := PackedFloat32Array()
	var n := v.size()
	for i in n:
		o.append((v[(i + 4) % n] ** 2 - v[(i - 4 + n) % n] ** 2) / (16.0 * track.ds))
	return o

## What to do now, by what the perfect lap does a third of a second from here.
func cue(k: KartPhysicsSolver) -> int:
	if k.u < 1.0: return NOTHING
	var i := (k.track_i + int(k.u * 0.32 / track.ds)) % track.n
	var v: float = ideal.v[i]
	if acc[i] < -1.1 or k.u > v + 1.0: return BRAKE
	if acc[i] > 0.4 or k.u < v - 0.7 or v > _top - 0.6: return POWER
	return HOLD

## {time, lost, score, match, delta: seconds behind at each sample, by: the lap by place, turns: worst first}.
func analyse(lap: LapTape) -> Dictionary:
	var by := lap.by_place(track)
	var n := track.n
	var t: PackedFloat32Array = by.t
	var it: PackedFloat32Array = ideal.t
	var delta := PackedFloat32Array()
	var off := 0.0
	for i in n:
		delta.append(t[i] - it[i])
		off += absf(by.n[i] - ideal.n[i]) / n
	delta.append(lap.time - tape.time)
	var o := {"time": lap.time, "lost": lap.time - tape.time, "delta": delta, "by": by, "turns": []}
	o.score = clampi(roundi(100.0 - o.lost / tape.time * 260.0), 0, 100)
	o.match = maxi(0, roundi(100.0 - off / track.half * 110.0))
	var a := _along(by.v)
	for q in track.turns.size(): o.turns.append(_turn(q, by, a, delta))
	o.turns.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return x.lost > y.lost)
	return o

func _turn(q: int, by: Dictionary, a: PackedFloat32Array, delta: PackedFloat32Array) -> Dictionary:
	var n := track.n
	var ds := track.ds
	var count := track.turns.size()
	var t: Dictionary = track.turns[q]
	var before := maxi(1, posmod(int(t.a) - int(track.turns[(q + count - 1) % count].b), n))
	var after := maxi(1, posmod(int(track.turns[(q + 1) % count].a) - int(t.b), n))
	var inside := posmod(int(t.b) - int(t.a), n)
	# Each turn owns most of the straight behind it, for its exit decides the speed there.
	var lead := roundi(before * 0.35)
	var from := int(t.a) - lead
	var size := lead + inside + roundi(after * 0.65)
	var lost := 0.0
	for i in size:
		var j := posmod(from + i, n)
		lost += delta[j + 1] - delta[j]
	# Slowest point, theirs and mine.
	var si := 0
	var sm := 0
	for i in mini(size, lead + inside + 8):
		if ideal.v[posmod(from + i, n)] < ideal.v[posmod(from + si, n)]: si = i
		if by.v[posmod(from + i, n)] < by.v[posmod(from + sm, n)]: sm = i
	# The perfect line is nearest the inside here.
	var apex := int(t.a)
	for i in inside + 1:
		if ideal.n[posmod(int(t.a) + i, n)] * t.sg > ideal.n[posmod(apex, n)] * t.sg: apex = int(t.a) + i
	apex = posmod(apex, n)
	var reach := roundi(before * 0.6)
	var bi := _brakes(acc, from, si, reach)
	var bm := _brakes(a, from, sm, reach)
	var gi := _goes(acc, from, si, size)
	var gm := _goes(a, from, sm, size)
	var ex := posmod(from + mini(size - 1, lead + inside + 4), n)
	var slide := 0.0
	var hit := false
	for i in size:
		var j := posmod(from + i, n)
		slide = maxf(slide, by.slide[j])
		hit = hit or by.hit[j] > 0
	var o := {"n": int(t.n), "right": t.sg > 0, "a": int(t.a), "b": int(t.b), "apex": apex, "lost": lost}
	var no: Array = []
	var flat := bi > size
	var early := 0.0 if flat or bm > size else (bi - bm) * ds
	var late := 0.0 if gi < 0 or gm < 0 else (gm - gi) * ds
	var miss: float = (ideal.n[apex] - by.n[apex]) * t.sg
	var vi: float = ideal.v[posmod(from + si, n)]
	var vm: float = by.v[posmod(from + sm, n)]
	var xi: float = ideal.v[ex]
	var xm: float = by.v[ex]
	if hit: no.append(["hit", 9.0])
	if flat and bm <= size and lost > 0.04: no.append(["flat", 5.0])
	if early > 2.0: no.append(["early", 2.0 + early * 0.5, early])
	if early < -2.0 and lost > 0.05: no.append(["late", 2.0 - early * 0.5, -early])
	if miss > 0.8: no.append(["apex", 1.5 + miss * 1.6, miss])
	if vi - vm > 0.5: no.append(["slow", 1.0 + (vi - vm) * 1.6, vm, vi])
	if late > 2.5 and late < 40.0: no.append(["throttle", 1.5 + late * 0.45, late])
	if slide > 0.3: no.append(["slide", 2.0 + slide * 6.0])
	if xi - xm > 0.7: no.append(["exit", 1.0 + xi - xm, xm, xi])
	no.sort_custom(func(x: Array, y: Array) -> bool: return x[1] > y[1])
	o.notes = [["good", 0.0]] if lost < 0.05 else [["tidy", 0.0]] if no.is_empty() else no.slice(0, 2)
	return o

## Where the braking for the slowest point starts, in samples from `from`; may be before it. 1 << 20 if it never does.
func _brakes(a: PackedFloat32Array, from: int, slowest: int, reach: int) -> int:
	var at := 1 << 20
	for i in range(slowest, -reach, -1):
		var v := a[posmod(from + i, track.n)]
		if v < -1.1: at = i
		elif at < 1 << 20 and v > -0.3: break
	return at

## And where the power comes on again, -1 if not in this turn.
func _goes(a: PackedFloat32Array, from: int, slowest: int, size: int) -> int:
	for i in range(slowest, size):
		if a[posmod(from + i, track.n)] > 0.45: return i
	return -1

static func far(m: float, mph: bool) -> String:
	return "%d ft" % maxi(1, roundi(m * 3.281)) if mph else "%.1f m" % m if m < 3.0 else "%d m" % roundi(m)

static func fast(v: float, mph: bool) -> String:
	return "%.0f mph" % (v * 2.237) if mph else "%.0f km/h" % (v * 3.6)

static func tip(note: Array, turn: Dictionary, mph: bool) -> String:
	match note[0]:
		"hit": return "You touched the barrier. Leave a hand of space on the way out."
		"flat": return "This one is flat out. Keep your foot in and let the kart run wide."
		"early": return "You slowed %s too soon. Hold full power a little longer." % far(note[2], mph)
		"late": return "You braked %s too late and paid for it at the exit. Slow earlier, leave faster." % far(note[2], mph)
		"apex": return "You missed the inside by %s. Get closer to the %s barrier in the middle of the turn." % [far(note[2], mph), "right" if turn.right else "left"]
		"slow": return "Your slowest point was %s, and %s will hold. Carry more speed in." % [fast(note[2], mph), fast(note[3], mph)]
		"throttle": return "Power came on %s late. Squeeze it on as you pass the inside." % far(note[2], mph)
		"slide": return "The kart was sliding. Turn the wheel less and let the tyres roll."
		"exit": return "You left the turn at %s, the perfect lap at %s. Open the wheel sooner and use all the track." % [fast(note[2], mph), fast(note[3], mph)]
		"good": return "As good as it gets. Same again."
	return "Small losses all through. Smoother hands will find them."

## One line for right after a lap.
static func advice(a: Dictionary, mph: bool) -> String:
	if a.turns.is_empty() or a.turns[0].lost < 0.05: return "Nothing to add. Same again"
	return "Turn %d: %s" % [a.turns[0].n, tip(a.turns[0].notes[0], a.turns[0], mph).trim_suffix(".")]
