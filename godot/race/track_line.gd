class_name TrackLine
## The racing line: the path across the track that takes least time, and the speed a kart of a class can carry on it.
## The two hire karts keep the lines that came with their tracks; every other pairing is worked out here.

const G := 9.81

## What a kart can do, a touch under the real physics so that a person could drive it.
static func able(s: Dictionary) -> Dictionary:
	var lat: float = 2.30 * 0.87 * G * s.mu / 2.45
	# With power to spare a kart comes to every bend at the limit, so it needs a little in hand.
	if s.get("power", 0.0) > 6000.0: lat *= 0.92
	var f: float = s.get("force", 550.0) * 0.9
	var p: float = s.get("power", 3627.0) * 0.725
	return {"lat": lat, "stop": 8.0 * s.mu / 2.45, "pull": f / (s.mass_kart + s.mass_driver), "watts": p / (s.mass_kart + s.mass_driver), "vmax": s.get("vmax", 23.5) - 0.1}

## Speeds along a closed path, given how far apart its points are and how sharply it bends at each.
static func speeds(d: PackedFloat64Array, k: PackedFloat64Array, a: Dictionary) -> PackedFloat64Array:
	var m := d.size()
	var v := PackedFloat64Array()
	v.resize(m)
	var lat: float = a.lat
	var stop: float = a.stop
	var pull: float = a.pull
	var watts: float = a.watts
	var vmax: float = a.vmax
	for i in m: v[i] = minf(vmax, sqrt(lat / maxf(1e-5, absf(k[i]))))
	for q in 2 * m:
		var i := q % m
		var j := (i + 1) % m
		var w := v[i]
		var use := minf(1.0, w * w * absf(k[i]) / lat)
		var go := minf(minf(lat * 0.55 * sqrt(1.0 - use * use), pull), watts / maxf(w, 1.0)) - 0.17 - 0.0026 * w * w
		var to := sqrt(maxf(0.04, w * w + 2.0 * go * d[i]))
		if to < v[j]: v[j] = to
	for q in range(2 * m - 1, -1, -1):
		var j := q % m
		var i := (j + m - 1) % m
		var w := v[j]
		var use := minf(1.0, w * w * absf(k[j]) / lat)
		var to := sqrt(w * w + 2.0 * (stop * sqrt(1.0 - use * use) + 0.17) * d[i])
		if to < v[i]: v[i] = to
	return v

static func lap_time(d: PackedFloat64Array, v: PackedFloat64Array) -> float:
	var t := 0.0
	for i in d.size(): t += 2.0 * d[i] / (v[i] + v[(i + 1) % d.size()])
	return t

## The speeds of a kart on the line the track has.
static func suit(t: TrackData, s: Dictionary) -> void:
	var d := PackedFloat64Array()
	d.resize(t.n)
	for i in t.n:
		var j := (i + 1) % t.n
		d[i] = Vector2(t.line_x(j) - t.line_x(i), t.line_y(j) - t.line_y(i)).length()
	t.line_v = speeds(d, t.line_k, able(s))
	t.line_t = lap_time(d, t.line_v)

## The speeds for one of KartSpecs.all(). The hire karts have theirs in the track file.
static func fit(t: TrackData, kart: int) -> void:
	if kart < 2 and t.own_v.size():
		t.line_v = t.own_v.duplicate()
		t.line_t = t.own_t
	else: suit(t, KartSpecs.all()[kart])

## Finds the line itself: a few smooth paths of least bending, and the quickest of them for a kart in the middle of
## the range. Sets line_o and line_k.
static func find(t: TrackData, s: Dictionary) -> void:
	var m := maxi(24, roundi(minf(t.length, 330.0 + t.length * 0.2)))
	var h := t.length / m
	var cx := PackedFloat64Array(); var cy := PackedFloat64Array()
	var nx := PackedFloat64Array(); var ny := PackedFloat64Array()
	var lo := PackedFloat64Array(); var hi := PackedFloat64Array()
	var edge := t.half - 0.94
	for i in m:
		var f := i * h / t.ds
		var a := int(f) % t.n
		var b := (a + 1) % t.n
		var u := f - floorf(f)
		cx.append(lerpf(t.x[a], t.x[b], u))
		cy.append(lerpf(t.y[a], t.y[b], u))
		var w := Vector2(lerpf(t.tx[a], t.tx[b], u), lerpf(t.ty[a], t.ty[b], u)).normalized()
		nx.append(-w.y)
		ny.append(w.x)
		lo.append(-edge)
		hi.append(edge)
	# Tyre stacks on the track leave only the side with more room.
	for p: Array in t.props:
		if p[0] != "tyre": continue
		for i in m:
			var dx: float = p[1] - cx[i]
			var dy: float = p[2] - cy[i]
			var o := dx * nx[i] + dy * ny[i]
			if absf(dx * ny[i] - dy * nx[i]) < 2.6 and absf(o) < t.half + 0.5:
				if o > 0.0: hi[i] = maxf(lo[i] + 0.05, minf(hi[i], o - 1.3))
				else: lo[i] = minf(hi[i] - 0.05, maxf(lo[i], o + 1.3))
	var can := able(s)
	var top := 1e9
	var best := PackedFloat64Array()
	for lam: float in [0.0, 0.004, 0.02]:
		var o := _relax(m, h, lam, cx, cy, nx, ny, lo, hi)
		var g := _bends(m, o, cx, cy, nx, ny)
		var time := lap_time(g[0], speeds(g[0], g[1], can))
		if time < top:
			top = time
			best = o
	var g := _bends(m, best, cx, cy, nx, ny)
	t.line_o.resize(t.n)
	t.line_k.resize(t.n)
	for i in t.n:
		var f := i * t.ds / h
		var a := int(f) % m
		var b := (a + 1) % m
		t.line_o[i] = lerpf(best[a], best[b], f - floorf(f))
		t.line_k[i] = lerpf(g[1][a], g[1][b], f - floorf(f))

static func _bends(m: int, o: PackedFloat64Array, cx: PackedFloat64Array, cy: PackedFloat64Array, nx: PackedFloat64Array, ny: PackedFloat64Array) -> Array:
	var p := PackedVector2Array()
	for i in m: p.append(Vector2(cx[i] + nx[i] * o[i], cy[i] + ny[i] * o[i]))
	var d := PackedFloat64Array()
	var k := PackedFloat64Array()
	for i in m:
		d.append(p[i].distance_to(p[(i + 1) % m]))
		var a := p[i] - p[(i + m - 2) % m]
		var b := p[(i + 2) % m] - p[i]
		k.append(atan2(a.cross(b), a.dot(b)) / maxf(0.01, 0.5 * (a.length() + b.length())))
	return [d, k]

static func _relax(m: int, h: float, lam: float, cx: PackedFloat64Array, cy: PackedFloat64Array, nx: PackedFloat64Array, ny: PackedFloat64Array, lo: PackedFloat64Array, hi: PackedFloat64Array) -> PackedFloat64Array:
	var o := PackedFloat64Array()
	o.resize(m)
	for st: int in [8, 4, 2, 1]:
		var n := m / st
		if n < 8: continue
		var id := PackedInt32Array()
		var x := PackedFloat64Array()
		var y := PackedFloat64Array()
		for q in n:
			var i := q * m / n
			id.append(i)
			x.append(cx[i] + nx[i] * o[i])
			y.append(cy[i] + ny[i] * o[i])
		var l2 := lam * (st * h) * (st * h)
		var den := 6.0 + 2.0 * l2
		for it in (160 if st > 1 else 90):
			for q in n:
				var i := id[q]
				var a := (q + n - 1) % n
				var b := (q + 1) % n
				var c := (q + n - 2) % n
				var e := (q + 2) % n
				var px := ((4.0 + l2) * (x[a] + x[b]) - x[c] - x[e]) / den
				var py := ((4.0 + l2) * (y[a] + y[b]) - y[c] - y[e]) / den
				var v := (px - cx[i]) * nx[i] + (py - cy[i]) * ny[i]
				v = clampf(o[i] + 1.45 * (v - o[i]), lo[i], hi[i])
				o[i] = v
				x[q] = cx[i] + nx[i] * v
				y[q] = cy[i] + ny[i] * v
		if st > 1:
			for q in n:
				var a := id[q]
				var b := id[q + 1] if q + 1 < n else m
				var to := o[b % m]
				for i in range(a + 1, b): o[i] = o[a] + (to - o[a]) * (i - a) / float(b - a)
	return o

## The search in tools/perfect_lap.gd finds laps about this much quicker than the line's own speeds.
const FASTER := 1.03

static func perfect_time(t: TrackData) -> float:
	return t.line_t / FASTER

## The line driven that much faster, as a lap to chase where nobody has searched for a better one.
static func tape(t: TrackData, s: Dictionary) -> LapTape:
	var out := LapTape.new()
	var times := PackedFloat64Array([0.0])
	for i in t.n:
		var j := (i + 1) % t.n
		var d := Vector2(t.line_x(j) - t.line_x(i), t.line_y(j) - t.line_y(i)).length()
		times.append(times[i] + 2.0 * d / (t.line_v[i] + t.line_v[j]) / FASTER)
	out.time = times[t.n]
	var i := 0
	var q := 0
	while q / out.rate < out.time:
		var at := q / out.rate
		while times[i + 1] < at: i += 1
		var u := (at - times[i]) / (times[i + 1] - times[i])
		var j := (i + 1) % t.n
		var a := (i + t.n - 2) % t.n
		var b := (i + 3) % t.n
		out.x.append(lerpf(t.line_x(i), t.line_x(j), u))
		out.y.append(lerpf(t.line_y(i), t.line_y(j), u))
		out.yaw.append(atan2(t.line_y(b) - t.line_y(a), t.line_x(b) - t.line_x(a)))
		out.wheel.append(atan(s.wheelbase * t.line_k[i]) * 3.3)
		out.v.append(lerpf(t.line_v[i], t.line_v[j], u) * FASTER)
		out.slide.append(0.0)
		out.hit.append(0)
		q += 1
	return out
