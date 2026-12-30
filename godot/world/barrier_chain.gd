class_name BarrierChain
extends RefCounted
## What links the barriers. Each stands loose on the floor and is pinned to the next at both ends, with a
## little play. A kart moves the one it hits; that one takes up the play and drags or bends the next along,
## and so on, so a hit runs outwards, is largest where it came from and dies out as the floor and the
## joints use it up. Nothing holds a barrier but its neighbours and friction, until it has gone as far as
## its floor anchor lets it.
##
## step() runs once a physics tick, between the engine's contacts. Joints are soft constraints solved in
## pairs (equal and opposite, so no momentum appears or disappears) and implicit, so they are steady for
## any weight. Barriers asleep cost nothing.

const FLOOR := 0.4               # friction of plastic on concrete
const PLAY := 0.015              # metres a joint opens before it pulls
const BUTT := 0.004              # metres until the ends press on each other
const SIDE := 0.004              # play across the wall
const LINK := 70000.0            # N/m of a joint
const LINK_DAMP := 500.0
const TAUT := 0.05               # metres a joint gives, then it is as good as rigid
const TAUT_K := 500000.0
const FREE := 0.02               # radians a joint turns before it resists
const BEND := 2600.0             # N m per radian
const BEND_DAMP := 70.0
const FOLD := 0.26               # radians at which the corners meet
const FOLDED := 200000.0
const ANCHOR := 22000.0          # N/m once the slack of the anchor is gone
const ANCHOR_DAMP := 900.0
const EASE := 6.0                # how much faster it lets go again: straps and tyres swallow the rest
const HARD_K := 400000.0
const HARD_DAMP := 8000.0
const TRACKWARD := 0.02          # metres it may come towards the track
const ROUNDS := 4
const LONG := 24                 # joints at work; with more, half the rounds will do, as each starts from the last tick
const G := 9.81

class Joint:
	var a: BarrierBlock
	var b: BarrierBlock
	var ea: Vector2              # its end in a's body, x and z, at home turned into world axes
	var eb: Vector2
	var pull := 0.0              # N s of the last tick, to start from
	var side := 0.0
	var bend := 0.0
	# worked out once a tick
	var t := Vector2.ZERO
	var n := Vector2.ZERO
	var gt := 0.0
	var gn := 0.0
	var gb := 0.0
	var kb := 0.0
	var k := 0.0
	var at := 0.0
	var bt := 0.0
	var an := 0.0
	var bn := 0.0

var awake := {}

func wake(w: BarrierBlock) -> void:
	awake[w] = true

func join(a: BarrierBlock, b: BarrierBlock, at: Vector3) -> void:
	var j := Joint.new()
	j.a = a
	j.b = b
	var p := at - a.home.origin
	j.ea = Vector2(p.x, p.z)
	p = at - b.home.origin
	j.eb = Vector2(p.x, p.z)
	a.joints.append(j)
	b.joints.append(j)

static func _turned(e: Vector2, by: float) -> Vector2:
	var c := cos(by)
	var s := sin(by)
	return Vector2(c * e.x + s * e.y, -s * e.x + c * e.y)

func step(dt: float) -> void:
	if awake.is_empty():
		return
	var list: Array[BarrierBlock] = []
	for w: BarrierBlock in awake.keys():
		if w.sleeping:
			awake.erase(w)
			w.going = false
		elif w.going or w.linear_velocity != Vector3.ZERO or w.angular_velocity != Vector3.ZERO:
			w.going = true
			list.append(w)
		else:
			w.wait()
	var joints := {}
	for w in list:
		w.fetch()
	# Whoever stands next to one on the move is in it from this tick on, or it would act as a rock.
	for i in list.size():
		if not list[i].lively: continue
		for j: Joint in list[i].joints:
			var o := j.b if j.a == list[i] else j.a
			if not o.going:
				_rouse(o)
				o.fetch()
				list.append(o)
	for w in list:
		_anchor(w, dt)
		for j: Joint in w.joints: joints[j] = true
	var work: Array[Joint] = []
	for j: Joint in joints:
		for w: BarrierBlock in [j.a, j.b]:
			if not w.going: w.fetch_still()
		if _prepare(j): work.append(j)
	for r in (ROUNDS if work.size() < LONG else 2):
		for j in work: _solve(j, dt)
		work.reverse()
	# A steady pull sets the next one going once friction gives way for certain.
	for j in work:
		for w: BarrierBlock in [j.a, j.b]:
			if not w.going:
				# All that pulls on it, from both ends: a row can stand pressed together.
				var p := Vector2.ZERO
				var q := 0.0
				for o: Joint in w.joints:
					var s := -1.0 if o.a == w else 1.0
					p += (o.t * o.pull + o.n * o.side) * s
					q += ((o.at * o.pull + o.an * o.side if o.a == w else o.bt * o.pull + o.bn * o.side) + o.bend) * s
				# Twice, as its anchor may already be using up as much again the other way.
				var hold := 2.2 * FLOOR * w.weight_kg * G * dt
				if p.length() > hold or absf(q) > hold * w.length / 4.0:
					_rouse(w)
	# What a kart runs into next is not one barrier but all that hang on it.
	for w in list:
		w.felt = 1.0 / w.im
		w.felt_i = 1.0 / w.ii
	for j in work:
		var g := dt * (LINK_DAMP + dt * j.k)
		if j.a.going:
			var more := 1.0 / (1.0 / g + 0.5 * j.b.im)
			j.a.felt += more
			j.a.felt_i += more * j.ea.length_squared() * 0.5
		if j.b.going:
			var more := 1.0 / (1.0 / g + 0.5 * j.a.im)
			j.b.felt += more
			j.b.felt_i += more * j.eb.length_squared() * 0.5
	for w in list:
		w.settle(dt)

func _rouse(w: BarrierBlock) -> void:
	w.sleeping = false
	w.going = true
	awake[w] = true
	w.touched.emit(w)            # the engine only tells of those it woke itself

## The anchor's strap comes tight, and nothing comes out onto the track. Worked in as extra mass, which the
## engine is told of too (felt), so a kart runs into it at once.
func _anchor(w: BarrierBlock, dt: float) -> void:
	var d := (w.at.x - w.home.origin.x) * w.out.x + (w.at.y - w.home.origin.z) * w.out.y
	var m := w.weight_kg
	var speed := w.v.dot(w.out)
	var force := 0.0
	var k := 0.0
	var c := ANCHOR_DAMP
	if d < -TRACKWARD:
		k = HARD_K if d < -TRACKWARD * 3.0 else ANCHOR * 2.0
		force = k * (d + TRACKWARD)
	elif d > w.give:
		w.deepest = maxf(w.deepest, d)
		k = ANCHOR
		force = k * (d - w.give)
		if d < w.deepest:
			force -= EASE * ANCHOR * (w.deepest - d)
			k *= 1.0 + EASE
		elif d > w.limit:
			k = HARD_K
			force += k * (d - w.limit)
			if speed > 0.0: c = HARD_DAMP
		if force <= 0.0:
			force = 0.0
			k = 0.0
	if k > 0.0:
		m += dt * c + dt * dt * k
		# A tight strap holds along the wall just as much.
		w.v = (w.v * w.weight_kg - w.out * (dt * force)) / m
	w.im = 1.0 / m

func _prepare(j: Joint) -> bool:
	var a := j.a
	var b := j.b
	var ra := _turned(j.ea, a.turn)
	var rb := _turned(j.eb, b.turn)
	var gap := b.at + rb - a.at - ra
	j.t = (ra - rb).normalized()
	j.n = Vector2(-j.t.y, j.t.x)
	var e := gap.dot(j.t)
	j.gt = maxf(e - PLAY, 0.0) + minf(e + BUTT, 0.0)
	e = gap.dot(j.n)
	j.gn = signf(e) * maxf(absf(e) - SIDE, 0.0)
	e = maxf(absf(j.gt), absf(j.gn))
	j.k = LINK if e < TAUT else (LINK * TAUT + TAUT_K * (e - TAUT)) / e
	e = b.turn - a.turn
	var over := maxf(absf(e) - FREE, 0.0)
	j.gb = signf(e) * over
	j.kb = BEND
	if absf(e) > FOLD:
		j.kb = (BEND * over + FOLDED * (absf(e) - FOLD)) / over
	j.at = ra.y * j.t.x - ra.x * j.t.y
	j.bt = rb.y * j.t.x - rb.x * j.t.y
	j.an = ra.y * j.n.x - ra.x * j.n.y
	j.bn = rb.y * j.n.x - rb.x * j.n.y
	# Start from the last tick's answer, as long as it still pulls the same way.
	if j.gt * j.pull >= 0.0: j.pull = 0.0
	if j.gn * j.side >= 0.0: j.side = 0.0
	if j.gb * j.bend >= 0.0: j.bend = 0.0
	if j.gt == 0.0 and j.gn == 0.0 and j.gb == 0.0:
		return false
	var p := j.t * j.pull + j.n * j.side
	a.v -= p * a.im
	b.v += p * b.im
	a.w -= (j.at * j.pull + j.an * j.side + j.bend) * a.ii
	b.w += (j.bt * j.pull + j.bn * j.side + j.bend) * b.ii
	return true

func _solve(j: Joint, dt: float) -> void:
	var a := j.a
	var b := j.b
	var soft := 1.0 / (dt * (LINK_DAMP + dt * j.k))
	var back := j.k / (LINK_DAMP + dt * j.k)
	var im := a.im + b.im
	if j.gt != 0.0:
		var speed := (b.v - a.v).dot(j.t) + b.w * j.bt - a.w * j.at
		var was := j.pull
		var l := was - (speed + back * j.gt + soft * was) / (im + a.ii * j.at * j.at + b.ii * j.bt * j.bt + soft)
		j.pull = minf(l, 0.0) if j.gt > 0.0 else maxf(l, 0.0)
		l = j.pull - was
		a.v -= j.t * (l * a.im)
		b.v += j.t * (l * b.im)
		a.w -= j.at * l * a.ii
		b.w += j.bt * l * b.ii
	if j.gn != 0.0:
		var speed := (b.v - a.v).dot(j.n) + b.w * j.bn - a.w * j.an
		var was := j.side
		var l := was - (speed + back * j.gn + soft * was) / (im + a.ii * j.an * j.an + b.ii * j.bn * j.bn + soft)
		j.side = minf(l, 0.0) if j.gn > 0.0 else maxf(l, 0.0)
		l = j.side - was
		a.v -= j.n * (l * a.im)
		b.v += j.n * (l * b.im)
		a.w -= j.an * l * a.ii
		b.w += j.bn * l * b.ii
	if j.gb != 0.0:
		var c := BEND_DAMP + dt * j.kb
		soft = 1.0 / (dt * c)
		var was := j.bend
		var l := was - (b.w - a.w + j.kb / c * j.gb + soft * was) / (a.ii + b.ii + soft)
		j.bend = minf(l, 0.0) if j.gb > 0.0 else maxf(l, 0.0)
		l = j.bend - was
		a.w -= l * a.ii
		b.w += l * b.ii
