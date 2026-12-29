class_name AiDriver
extends BotDriver
## A rival. Holds its grid lane off the start, files into the racing line from turn 1, and from then on
## follows the line at its own pace. It never steers into a space someone else is using, keeps a braking
## gap to whoever is in front, and pulls out to pass only when there is room beside them. How early it
## brakes, how close it follows and what it dares to pass on come from its `skill` and `nerve`. It hands
## over to AiWallRecovery when it has hit something.

const MARGIN := 0.80            # a kart's middle stays this far off the walls
const LONG := 2.08              # nose to tail
const WIDE := 1.44              # side by side, wheels all but touching
const STOP := 2.7               # braking it counts on, m/s2
## name: pace, skill, nerve. Skill 1 repeats the same lap for ever; nerve 0 waits, 1 goes for every gap.
const DRIVERS := {
	"Rook": [1.0, 0.95, 0.75], "Juno": [0.975, 0.75, 1.0], "Pike": [0.99, 0.95, 0.35], "Vale": [0.96, 0.6, 0.9],
	"Moss": [0.95, 0.85, 0.1], "Wren": [0.985, 0.8, 0.55], "Dane": [0.94, 0.45, 0.8], "Ivy": [0.965, 0.9, 0.25], "Cole": [0.93, 0.4, 0.45]}

var me: Racer
var field: Array[Racer] = []
var skill := 0.8
var nerve := 0.5
var shift := 0.0                # metres off the racing line, to the right
var boxed := false              # held up by someone
var yellow := false             # inside a local yellow: 70 % throttle, no passing
var let_by: Racer = null        # shown the passing flag for this one: hold the line, lift, and don't race it
var stop_now := false           # red flag
var pull_over := false          # black or mechanical flag
var cool_down := false          # past the chequered flag
var starting := false           # still in the grid lane
var recovery: AiWallRecovery
var _lane := 0.0
var _join := 1.0                # 0 in the grid lane, 1 on the racing line
var _give := 0.0                # moved over for a neighbour
var _side := 0.0                # passing on this side, 0 when not passing
var _mark: Racer = null         # the one being passed
var _hold := 0.0                # seconds before it may try again
var _react := 0.0
var _edge := 0.0                # side it pulls over to
var _over := 0.0                # seconds spent pulling over
var _stuck := 0.0               # seconds spent on this pass
var _clock := 0.0
var _slip := 0.0                # seconds left of a mistake: off the power, others may come by
var _next_slip := 20.0

func know(title: String) -> void:
	var d: Array = DRIVERS.get(title, [pace, skill, nerve])
	pace = d[0]
	skill = d[1]
	nerve = d[2]

func free_to_race() -> void:
	let_by = null
	stop_now = false
	pull_over = false
	cool_down = false

## Called on the grid. The lane is kept until turn 1.
func line_up(offset: float) -> void:
	free_to_race()
	starting = true
	_lane = offset
	_join = 0.0
	_give = 0.0
	_side = 0.0
	_mark = null
	_hold = 0.0
	shift = 0.0
	_clock = me.id * 7.3
	_slip = 0.0
	_next_slip = lerpf(12.0, 60.0, skill) + me.id * 1.7
	_react = lerpf(0.42, 0.12, skill) + 0.05 * sin(me.id * 5.1)

func think(dt: float) -> void:
	var k := me.body.solver
	var t := k.track
	var i := k.track_i
	var lap := t.n * t.ds
	var here := t.distance(k.px, k.py, i)
	var turn1: float = t.turns[0].a * t.ds if t.turns.size() else 0.0
	_clock += dt
	_react -= dt
	_hold -= dt
	boxed = false
	if starting and here > turn1 and here < lap * 0.5:
		starting = false
	if not starting:
		_join = minf(1.0, _join + dt * lerpf(0.55, 0.85, nerve))
	# An off moment now and then: slower for a while, and less tidy on the line.
	var wobble := sin(_clock * 0.61) * sin(_clock * 0.23 + 1.0)
	var pace_now := pace * (1.0 - (1.0 - skill) * 0.05 * maxf(0.0, wobble))
	var open := _open(t, i)
	_next_slip -= dt
	_slip -= dt
	if _next_slip < 0.0 and open > 14.0 and not starting:
		_slip = lerpf(3.2, 1.8, skill)
		_next_slip = lerpf(18.0, 75.0, skill)
	var room := t.wall - MARGIN
	# It steers at a point some way ahead, so that is where the room has to be.
	var ahead := (i + int((1.7 + maxf(k.u, 0.5) * 0.20) / t.ds)) % t.n
	var corner := _corner(t, i)
	var lo := -room
	var hi := room
	var front: Racer = null
	var front_gap := 1e9
	cap = 99.0
	var drift := _drift(k, t)
	# On the inside of a bend there is less road between two karts than along the middle of it.
	var bend := wrapf(t.heading((i + 4) % t.n) - t.heading((i - 2 + t.n) % t.n), -PI, PI) / (6.0 * t.ds)
	for o in field:
		if o == me or o.body.ghost:
			continue
		var ok := o.body.solver
		var gap := wrapf(t.distance(ok.px, ok.py, ok.track_i) - here, -lap / 2.0, lap / 2.0)
		if absf(gap) < 8.0:
			gap *= clampf(1.0 - bend * (k.track_n + ok.track_n) / 2.0, 0.6, 1.3)
		var reach := 6.0 + k.u * k.u / (2.0 * STOP)
		if gap < -8.0 or gap > reach:
			continue
		var side := ok.track_n - k.track_n
		var closing := k.u - ok.u
		var soon := side + clampf((_drift(ok, t) - drift) * 0.35, -0.7, 0.7)
		# A quicker rival has pulled out to pass, or I have just made a mistake: lift and let it go.
		if o.ai and o.ai._mark == me and absf(side) > 1.0 and gap < 1.6 and gap > -8.0 and open > (8.0 if gap < -LONG else 2.0) and (_slip > 0.0 or o.ai.pace > pace + lerpf(0.0, 0.02, nerve)):
			cap = minf(cap, maxf(t.line_v[i] * 0.72, ok.u - lerpf(2.2, 1.6, nerve)))
		if o == let_by and gap < 1.6:
			if gap > -LONG - 0.8 and absf(side) > 1.0 or open > 5.0:
				cap = minf(cap, maxf(t.line_v[i] * 0.55, ok.u - 3.2))        # there is room, or it is beside me
			else:
				cap = minf(cap, t.line_v[i] * 0.86)                         # keep it close for the next straight
		var space := WIDE + (0.30 if o.ai == null else 0.0) + lerpf(0.30, 0.12, nerve)
		# Next to me, or about to be: that side is theirs.
		if gap < LONG + 0.3 + maxf(0.0, closing) * 0.5 and gap > -LONG - 0.3 + minf(0.0, closing) * 0.5 and absf(side) > 0.75:
			# Between them and the wall they need a whole kart too.
			if side > 0.0: hi = minf(hi, minf(ok.track_n, room) - space)
			else: lo = maxf(lo, maxf(ok.track_n, -room) + space)
			# Side by side with a bend coming: one of the two lets the other in, never both or neither.
			if corner > 0.35 and not starting and absf(side) < 2.4 and not _stranded(o) and _yields(o, gap):
				cap = minf(cap, maxf(1.5, ok.u - 1.4))
				boxed = true
			continue
		# Pulled out far enough to go by: no reason to lift any more.
		if gap <= 0.3 or o == _mark and absf(side) > WIDE:
			continue
		# In front, or both of us are headed for the same piece of road.
		var merging := not starting and _join < 1.0 and gap < 6.0
		if absf(side) < WIDE or absf(soon) < WIDE - 0.1 or merging:
			var keep := LONG + 0.50 + k.u * lerpf(0.16, 0.05, nerve)
			if starting: keep += 0.4
			# Behind a standing kart, stop with room to steer round it.
			elif _stranded(o): keep += 1.6
			var passing := _side != 0.0 and absf(side) > 0.55 and signf(-side) == _side
			var free := maxf(0.0, gap - (LONG + 0.2 if passing else keep))
			var v := maxf(0.0, ok.u)
			cap = minf(cap, sqrt(v * v + 2.0 * STOP * free) if free > 0.0 else maxf(0.0, v - 0.8 - (keep - gap) * 0.5))
			if o == _mark and _stranded(o) and gap > LONG + 0.5:
				cap = maxf(cap, 2.0)           # creep out from behind it
			if absf(side) < WIDE and gap < front_gap:
				front = o
				front_gap = gap
	if cool_down:
		cap = minf(cap, maxf(4.0, t.line_v[i] * 0.62))
	if _slip > 0.0:
		cap = minf(cap, maxf(5.0, t.line_v[i] * 0.72))
	# --- passing
	var want := 0.0
	var free := not (let_by or stop_now or pull_over or cool_down)
	if _side == 0.0 and front and free and not starting and _join >= 1.0:
		var ok := front.body.solver
		boxed = boxed or cap < k.u + 0.5
		var edge := t.line_v[i] * pace_now - ok.u
		if _stranded(front) or front.ai and (front.ai._slip > 0.0 or front.ai.let_by == me or front.ai.cool_down) and open > 5.0 and not yellow or _hold <= 0.0 and not yellow and front_gap < lerpf(4.5, 7.5, nerve) and edge > lerpf(1.1, -0.3, nerve) and open > lerpf(20.0, 11.0, nerve):
			_side = _way_by(t, i, ok.track_n, front, room)
			_mark = front if _side != 0.0 else null
	if not free: _side = 0.0
	if _side != 0.0:
		var ok := _mark.body.solver
		var gap := wrapf(t.distance(ok.px, ok.py, ok.track_i) - here, -lap / 2.0, lap / 2.0)
		want = ok.track_n + _side * (WIDE + 0.32) - t.line_o[i]
		_stuck += dt
		if gap < -LONG - 0.6 or gap > 12.0 or _mark.body.ghost:
			_side = 0.0                    # by, or it got away
		elif not _stranded(_mark) and not (_mark.ai and _mark.ai.let_by == me and gap < LONG + 1.0) and (yellow or open <= 0.0 or _stuck > lerpf(4.0, 8.0, nerve)) or absf(want + t.line_o[i]) > room + 0.1:
			_side = 0.0
			_hold = lerpf(4.0, 1.2, nerve)
		if _side == 0.0:
			want = 0.0
			_mark = null
	if _side == 0.0:
		_stuck = 0.0
		_mark = null
		if pull_over:
			if _edge == 0.0: _edge = 1.0 if k.track_n > 0.0 else -1.0
			want = _edge * room - t.line_o[i]
		elif _slip > 0.0 and open > 0.0:
			# Runs wide while it sorts itself out, on the side it is on already.
			want = signf(t.line_o[i]) * (room - 0.15) - t.line_o[i]
	shift = move_toward(shift, want, dt * lerpf(1.3, 2.1, nerve) * (1.0 - 0.4 * corner))
	shift += (1.0 - skill) * 0.10 * wobble * dt if _join >= 1.0 and want == 0.0 else 0.0
	var raw := _raw(t, ahead)
	var there := (lo + hi) / 2.0 if lo > hi else clampf(raw, lo, hi)
	_give = move_toward(_give, there - raw, dt * 4.5)
	_over = _over + dt if pull_over else 0.0
	if not pull_over: _edge = 0.0
	# --- drive
	if stop_now or pull_over and (k.track_n * _edge > room - 0.35 or _over > 6.0):
		cap = minf(cap, maxf(0.0, k.u - 1.6))
	elif pull_over:
		cap = minf(cap, maxf(3.0, k.u - 1.0))
	var full := pace
	# Off the line the bends are tighter than the line speed allows for.
	pace = pace_now * (1.0 - 0.08 * minf(2.5, maxf(absf(k.track_n - t.line_o[i]) - 0.3, absf(_off(t, ahead) - t.line_o[ahead]))) * corner)
	drive(k, t)
	pace = full
	if _react > 0.0 and starting:
		throttle = 0.0
	if yellow:
		throttle = minf(throttle, 0.70)
	if cap <= 0.0:
		throttle = 0.0
		brake = maxf(brake, 0.25)
	elif recovery:
		recovery.adjust(self, dt)

## Whoever is behind yields. Dead level, the one with less nerve does.
func _yields(o: Racer, gap: float) -> bool:
	# Shown the passing flag, it is always the slower one.
	if o == let_by: return true
	if o.ai and o.ai.let_by == me and gap < LONG: return false
	if o.ai == null:
		return gap > -0.6
	if absf(gap) > 0.5:
		return gap > 0.0
	return nerve < o.ai.nerve or nerve == o.ai.nerve and me.id > o.id

static func _stranded(o: Racer) -> bool:
	return o.body.solver.u < 2.5

## The side with room for a whole kart and nobody in it, the inside of the next bend first. 0 for none.
func _way_by(t: TrackData, i: int, at: float, who: Racer, room: float) -> float:
	var here := t.distance(me.body.solver.px, me.body.solver.py, i)
	var bend := 0.0
	for q in range(4, 40, 4): bend += t.line_k[(i + q) % t.n]
	for s: float in [signf(bend) if bend != 0.0 else 1.0, -signf(bend) if bend != 0.0 else -1.0]:
		var to := at + s * (WIDE + 0.32)
		if absf(to) > room - 0.25:
			continue
		var clear := true
		for o in field:
			if o == me or o == who or o.body.ghost:
				continue
			var ok := o.body.solver
			var gap := wrapf(t.distance(ok.px, ok.py, ok.track_i) - here, -t.n * t.ds / 2.0, t.n * t.ds / 2.0)
			if gap > -3.5 and gap < 8.0 and absf(ok.track_n - to) < WIDE:
				clear = false
		if clear:
			return s
	return 0.0

## Metres before the next bend or swing of the line, at most 24.
func _open(t: TrackData, i: int) -> float:
	for q in range(0, 48, 4):
		if _corner(t, (i + q) % t.n) > 0.35:
			return q * t.ds
	return 24.0

## 0 on a straight, 1 in or just before a real bend.
func _corner(t: TrackData, i: int) -> float:
	var most := 0.0
	for q in range(0, 20, 4): most = maxf(most, absf(t.line_k[(i + q) % t.n]))
	# A line that swings across the track is as good as a bend: no room to be anywhere else.
	var swing := absf(t.line_o[(i + 24) % t.n] - t.line_o[i]) / 2.6
	return clampf(maxf((most - 0.02) / 0.09, swing), 0.0, 1.0)

## Speed across the track, to the right.
static func _drift(k: KartPhysicsSolver, t: TrackData) -> float:
	var a := k.yaw - t.heading(k.track_i)
	return k.u * sin(a) + k.v * cos(a)

## Where it would like to be, before making room for anyone.
func _raw(t: TrackData, i: int) -> float:
	return lerpf(_lane, t.line_o[i] + shift, smoothstep(0.0, 1.0, _join))

func _off(t: TrackData, i: int) -> float:
	return clampf(_raw(t, i) + _give, MARGIN - t.wall, t.wall - MARGIN)
