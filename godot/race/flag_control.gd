class_name FlagControl
extends Node3D
## Puts marshals round the track and decides which flag each of them shows, and to whom. The meanings are
## those of the usual racing flags. Rivals act on a flag once they are close enough to see it.
## Yellow is waved at the last post before the trouble and held still at the one before that. The passing flag, black
## and mechanical are held out still, turned to the kart they are for; the last two with its number.

enum { NONE, GREEN, YELLOW, RED, PASSING, BLACK, MECHANICAL, WHITE, CHEQUERED }
const TITLE := ["", "GREEN FLAG", "YELLOW FLAG", "RED FLAG", "PASSING FLAG", "BLACK FLAG", "MECHANICAL FLAG", "WHITE FLAG", "CHEQUERED FLAG"]
const MEANS := ["", "The race is on", "Slow down, no passing", "Stop safely, the track is closed", "Faster kart behind, hold your line",
		"Pull over and stop", "Damaged kart, pull over and stop", "One lap to go", "The race is over"]
const SEE := 24.0                # metres before the post
const GAP := 48.0                # about this far apart
const OFF := 1.86                # middle of the stand behind the face of the barrier
const CLEAR := 4.0               # seconds of green after a yellow
const STUCK := 4.0               # seconds held up before a faster kart in the race gets help

class Post:
	var at := 0.0                # metres round the lap
	var kind := 0
	var waved := false
	var who: Racer = null        # the one it is meant for, null for everybody
	var after: Racer = null      # the faster kart a passing flag is about
	var green := 0.0
	var man: Marshal

var posts: Array[Post] = []      # the first stands at the line
var director: RaceDirector
var track: TrackData
var off := false:                # nobody at the posts and no flags: drift mode
	set(on):
		off = on
		visible = not on
		if on: reset()
var seen := {}                   # Racer -> flag it can see now
var _pace := {}                  # Racer -> speed against the racing line's, with nobody in the way
var _held := {}                  # Racer -> seconds stuck behind the same kart
var _clock := 0.0
var _started := -1.0

func place(t: TrackData, hall: Hall, draw := true) -> void:
	for p in posts:
		if p.man: p.man.free()
	posts.clear()
	track = t
	for s in sites(t, hall):
		var p := Post.new()
		p.at = s[0] * t.ds
		posts.append(p)
		if not draw:
			continue
		p.man = Marshal.make()
		add_child(p.man)
		var i: int = s[0]
		var o: float = (t.edge(s[0], s[1]) + OFF) * s[1]
		p.man.position = Vector3(t.x[i] - t.ty[i] * o, Marshal.LIFT, t.y[i] + t.tx[i] * o)
		# Facing the karts as they come.
		var j := posmod(i - int(15.0 / t.ds), t.n)
		var d := Vector2(t.x[j], t.y[j]) - Vector2(p.man.position.x, p.man.position.z)
		p.man.rotation.y = -d.angle()
		p.man.build(posts.size(), hall)
		# Which hand the track is on.
		p.man.body.track_side = signf((p.man.transform.affine_inverse() * Vector3(t.x[i], 0, t.y[i])).z)
	reset()

## [sample, side] for every post: clear of the other lanes, the walls and the columns, and in plain view of
## whoever is coming.
static func sites(t: TrackData, hall: Hall) -> Array:
	var inf: Dictionary = hall.info
	var r: Array = inf.rect
	var ok := func(i: int, side: float) -> float:
		var o := (t.edge(i, side) + OFF) * side
		var p := Vector2(t.x[i] - t.ty[i] * o, t.y[i] + t.tx[i] * o)
		if p.x < r[0] + 0.9 or p.y < r[1] + 0.9 or p.x > r[0] + r[2] - 0.9 or p.y > r[1] + r[3] - 0.9:
			return -1.0
		for q in range(0, t.n, 2):
			var way := p - Vector2(t.x[q], t.y[q])
			if way.length() < t.wall + 10.0 and way.length() < t.edge(q, way.y * t.tx[q] - way.x * t.ty[q]) + OFF - (0.5 if t.out else 0.12):
				return -1.0
		for c in inf.columns:
			if p.distance_to(Vector2(c[0], c[1])) < 0.95: return -1.0
		for c in inf.big:
			if p.distance_to(Vector2(c[0], c[1])) < 1.6: return -1.0
		# How long a driver has it in front of them.
		var see := 0.0
		for back in range(6, 28, 2):
			var j := posmod(i - int(back / t.ds), t.n)
			var a := absf(wrapf((p - Vector2(t.x[j], t.y[j])).angle() - t.heading(j), -PI, PI))
			see += maxf(0.0, 1.0 - a / 0.75)
		return see
	var best := func(from: int, to: int) -> Array:
		var top := -1.0
		var at := []
		for i in range(from, to, 3):
			for side: float in [-1.0, 1.0]:
				var v: float = ok.call(posmod(i, t.n), side)
				if v > top:
					top = v
					at = [posmod(i, t.n), side]
		return at
	var out := [best.call(int(1.0 / t.ds), int(9.0 / t.ds))]
	if out[0].is_empty(): out.clear()
	var count := roundi(t.length / (GAP if not t.out else GAP * 1.6))
	for q in range(1, count):
		var mid := t.length * q / count
		var s: Array = best.call(int((mid - GAP * 0.27) / t.ds), int((mid + GAP * 0.27) / t.ds))
		if not s.is_empty(): out.append(s)
	return out

func reset() -> void:
	_clock = 0.0
	_started = -1.0
	seen.clear()
	_pace.clear()
	_held.clear()
	for p in posts:
		p.kind = NONE
		p.who = null
		p.after = null
		p.green = 0.0
		if p.man: p.man.signal_flag(NONE)

## The flag this kart can see, or NONE.
func shown(q: Racer) -> int:
	return seen.get(q, NONE)

func _to(from: float, to: float) -> float:
	return wrapf(to - from, 0.0, track.length)

## Sixty times a second. racing: the lights have gone out.
func tick(dt: float, racing: bool) -> void:
	if off or director == null or director.field.is_empty() or posts.is_empty():
		return
	_clock += dt
	if racing and _started < 0.0:
		_started = _clock
	if racing:
		_watch(dt)
	for i in posts.size():
		_decide(i, dt, racing)
	_tell()

## Who is quicker than whom.
func _watch(dt: float) -> void:
	for q in director.field:
		var k := q.body.solver
		var ahead := _next(q)
		var gap: float = ahead[1]
		if gap > 9.0 and k.u > 2.0 and not q.body.ghost and director.note(q).cut <= 0.0:
			var now := k.u / maxf(track.line_v[k.track_i], 1.0)
			_pace[q] = lerpf(_pace.get(q, now), now, dt / 6.0)
		var h: Array = _held.get(q, [null, 0.0])
		_held[q] = [ahead[0], (h[1] + dt if h[0] == ahead[0] else 0.0) if gap < 6.0 else 0.0]

## [kart in front, metres to it]
func _next(q: Racer) -> Array:
	var near := 1e9
	var who: Racer = null
	for o in director.field:
		if o == q or o.body.ghost:
			continue
		var g := _to(q.at(), o.at())
		if g < near:
			near = g
			who = o
	return [who, near]

func pace_of(q: Racer) -> float:
	return _pace.get(q, q.ai.pace if q.ai else 0.0)

## The kart that q should let by, or null. Karts a lap up always; one in the same race once it has been held up.
func _faster(q: Racer) -> Array:
	var near := 16.0
	var who: Racer = null
	for o in director.field:
		if o == q or o.body.ghost or director.finished.has(o):
			continue
		var g := _to(o.at(), q.at())
		if g >= near:
			continue
		var lapping := o.progress() - q.progress() > track.n * 0.5
		var h: Array = _held.get(o, [null, 0.0])
		if lapping or h[0] == q and h[1] > STUCK and q.laps > 0 and pace_of(o) > pace_of(q) + 0.015:
			near = g
			who = o
	return [who, near]

func _decide(i: int, dt: float, racing: bool) -> void:
	var p := posts[i]
	var was := p.kind
	var kind := NONE
	var wave := true
	var hurry := 1.0
	var who: Racer = null
	var after: Racer = null
	var line := i == 0
	# Karts on their way to this post, nearest first.
	var coming: Array[Racer] = []
	for q in director.field:
		if _to(q.at(), p.at) < SEE + 6.0: coming.append(q)
	coming.sort_custom(func(a: Racer, b: Racer) -> bool: return _to(a.at(), p.at) < _to(b.at(), p.at))
	var next := _to(p.at, posts[(i + 1) % posts.size()].at)
	var next2 := _to(p.at, posts[(i + 2) % posts.size()].at)
	var trouble := INF
	for z in director.zones:
		trouble = minf(trouble, _to(p.at, z.y - RaceDirector.ZONE_AHEAD))
	if director.red > 0.0:
		kind = RED
	elif line and not racing:
		kind = GREEN if _started < 0.0 and _clock > 0.0 else NONE
		wave = false
	elif trouble < next:
		kind = YELLOW
	elif trouble < next2 and posts.size() > 3:
		kind = YELLOW
		wave = false
	elif line and not director.finished.is_empty():
		kind = CHEQUERED if director.finished.size() < director.field.size() and director.clock - director.won < 60.0 else NONE
	else:
		for q in coming:
			var n := director.note(q)
			if n.order != "" and not n.serving:
				kind = BLACK if n.order == "black" else MECHANICAL
				who = q
				wave = false
				break
		if kind == NONE:
			if was == YELLOW or was == RED:
				p.green = CLEAR
			p.green -= dt
			if p.green > 0.0 or line and _clock - _started < CLEAR + 1.0:
				kind = GREEN
		if kind == NONE and line and director.last_lap():
			kind = WHITE
		if kind == NONE:
			for q in coming:
				if director.finished.has(q):
					continue
				var f := _faster(q)
				if f[0]:
					kind = PASSING
					who = q
					after = f[0]
					wave = false                          # held out at the kart it is for
					break
	if coming.is_empty():
		hurry = 0.6                               # nobody to see it: a slow wave will do
	elif kind == WHITE:
		hurry = 0.8
	p.kind = kind
	p.waved = wave
	p.who = who
	p.after = after
	if p.man:
		p.man.signal_flag(kind, wave, hurry, who.number if who else 0)
		# To look at: everyone on the way here, and those just going by.
		var karts := PackedVector3Array()
		var gust := Vector3.ZERO
		for q in director.field:
			var b := q.body.solver
			var at := Vector3(b.px, 0.6, b.py)
			if q in coming or _to(p.at, q.at()) < 2.5:
				karts.append(at)
				var v := q.body.linear_velocity
				gust += Vector3(v.x, 0, v.z) * 0.25 * exp(-at.distance_to(p.man.position) / 2.0)
		p.man.body.watch(karts)
		p.man.flag.wind = gust
		p.man.body.point_at = Vector3(who.body.solver.px, 0.6, who.body.solver.py) if who else karts[0] if karts else Vector3.INF

## What each driver can see, and what the rivals do about it.
func _tell() -> void:
	for q in director.field:
		var kind := NONE
		var let: Racer = null
		for p in posts:
			if p.kind == NONE or p.who and p.who != q:
				continue
			if _to(q.at(), p.at) < SEE:
				kind = p.kind
				let = p.after
				if kind == BLACK or kind == MECHANICAL:
					director.told(q)
				break
		seen[q] = kind
		if q.ai == null:
			continue
		q.ai.stop_now = director.red > 0.0
		# Once shown, it holds until the other is by or has dropped back.
		if let:
			q.ai.let_by = let
		elif q.ai.let_by:
			var o := q.ai.let_by
			if not is_instance_valid(o) or o.body.ghost or _to(o.at(), q.at()) > 18.0:
				q.ai.let_by = null
		# From a waved yellow to the trouble itself nobody passes.
		if not q.ai.yellow and not director.zones.is_empty():
			for p in posts:
				if p.kind == YELLOW and p.waved:
					for z in director.zones:
						if _to(p.at, q.at()) < _to(p.at, z.y) and _to(p.at, z.y) < track.length * 0.5 and director.note(q).stopped <= 1.0:
							q.ai.yellow = true

func show_frame(dt: float, ear: Vector3) -> void:
	if off: return
	for p in posts:
		if p.man: p.man.show_frame(dt, ear)

## The same patterns for the screens. r: the cloth, stick on its left.
static func paint(c: CanvasItem, kind: int, r: Rect2) -> void:
	const TINT := [Color.TRANSPARENT, Color(0.02, 0.68, 0.22), Color(1.0, 0.88, 0.03), Color(0.89, 0.02, 0.02), Color(0.02, 0.21, 0.78),
			Color(0.045, 0.045, 0.05), Color(0.045, 0.045, 0.05), Color(0.95, 0.95, 0.95), Color(0.95, 0.95, 0.95)]
	if kind == NONE: return
	c.draw_rect(r, TINT[kind])
	var a := r.position
	var b := r.end
	if kind == PASSING:
		var w := 0.10 * r.size.y / r.size.normalized().dot(Vector2.RIGHT)      # measured down the side
		var u := 0.10 * r.size.y / r.size.normalized().dot(Vector2.DOWN)
		c.draw_colored_polygon(PackedVector2Array([a, a + Vector2(u, 0), Vector2(b.x, b.y - w), b, b - Vector2(u, 0), a + Vector2(0, w)]), TINT[YELLOW])
	elif kind == MECHANICAL:
		c.draw_circle(r.get_center(), r.size.y * 0.37, Color(0.99, 0.43, 0.01), true, -1.0, true)
	elif kind == CHEQUERED:
		var s := r.size / Vector2(6, 4)
		for i in 24:
			if (i % 6 + i / 6) % 2 == 0: c.draw_rect(Rect2(a + s * Vector2(i % 6, i / 6), s), TINT[BLACK])
	if kind in [BLACK, MECHANICAL]: c.draw_rect(r, Color(0.6, 0.62, 0.68), false, 1.0)
	c.draw_line(a - Vector2(1, 2), Vector2(a.x - 1, b.y + r.size.y * 0.45), Color(0.75, 0.76, 0.8), maxf(2.0, r.size.y * 0.09))
