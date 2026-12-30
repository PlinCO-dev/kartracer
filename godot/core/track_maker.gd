class_name TrackMaker
## Turns a drawing into a track. A drawing is a closed loop of corners, each with a radius, so a layout is always
## straights joined by clean arcs: {name, w: width, f: how far along the last straight the line is, pts: [[x, y,
## radius]], props: [[what, x, y]]}. Metres, seen from above, y down. The same as in the original game, share codes too.

const DS := 0.5
const HALL := Vector2(165.0, 115.0)      # the biggest hall
const LONGEST := 650.0
const LAND := Vector2(330.0, 230.0)      # and the most outdoors
const FARTHEST := 1500.0
const RUN := 7.5                         # grass beside the road, at most
const KERB := 0.95                       # width of a curb outdoors, where it lies beside the road
const CORNERS := 40
const PROPS := 40
const CELL := 0.25
const SLICK := 1.6                       # radius of a slick patch
const WET := 0.45                        # and its grip

static func _num(v: Variant, lo: float, hi: float, or_else: float) -> float:
	return clampf(float(v), lo, hi) if (v is float or v is int) and is_finite(float(v)) else or_else

## Whatever was read, as a drawing that can be used, or {} if there is nothing in it. Codes come from other people.
static func clean(d: Variant) -> Dictionary:
	if not d is Dictionary or not d.get("pts") is Array or d.pts.size() < 3:
		return {}
	var out := {"name": String(d.get("name", "")).strip_edges().left(24), "w": _num(d.get("w"), 5.5, 11.0, 7.0), "f": _num(d.get("f"), 0.05, 0.95, 0.5), "env": "out" if str(d.get("env")) == "out" else "in", "pts": [], "props": []}
	if out.name == "": out.name = "My track"
	for p: Variant in d.pts.slice(0, CORNERS):
		if not p is Array or p.size() < 3: return {}
		out.pts.append([_num(p[0], -170, 170, 0), _num(p[1], -120, 120, 0), _num(p[2], 3, 40, 8)])
	var props: Variant = d.get("props", [])
	for p: Variant in (props.slice(0, PROPS) if props is Array else []):
		if p is Array and p.size() > 2: out.props.append(["slick" if str(p[0]) == "slick" else "tyre", _num(p[1], -170, 170, 0), _num(p[2], -120, 120, 0)])
	return out

## The same for the same layout, whatever it is called: best laps are filed under it.
static func id_of(d: Dictionary) -> String:
	return "t" + JSON.stringify([d.w, d.f, d.pts, d.props] + (["out"] if d.get("env") == "out" else [])).sha256_text().left(12)

static func encode(d: Dictionary) -> String:
	var tenths := func(a: Array) -> Array: return a.map(func(v: float) -> int: return roundi(v * 10.0))
	var s := JSON.stringify([1, d.name, d.w, d.f, d.pts.map(tenths), d.props.map(func(p: Array) -> Array: return [p[0][0], roundi(p[1] * 10.0), roundi(p[2] * 10.0)]), 1 if d.get("env") == "out" else 0])
	return "KR1." + Marshalls.utf8_to_base64(s).replace("+", "-").replace("/", "_").replace("=", "")

## {} if it is not a track code.
static func decode(code: String) -> Dictionary:
	var at := code.find("KR1.")
	if at < 0 or code.length() > 6000: return {}
	var b := ""
	for c in code.substr(at + 4):
		if c in "\n\r": continue           # a mail may have broken the line
		if not (c >= "a" and c <= "z" or c >= "A" and c <= "Z" or c >= "0" and c <= "9" or c in "-_"): break
		b += c
	b = b.replace("-", "+").replace("_", "/")
	if b.length() % 4 == 1: return {}
	while b.length() % 4: b += "="
	var j := JSON.new()
	if j.parse(Marshalls.base64_to_utf8(b)) != OK or not j.data is Array: return {}
	var a: Array = j.data
	if a.size() < 6 or not a[0] is float or a[0] != 1.0 or not a[4] is Array or not a[5] is Array: return {}
	var full := func(p: Variant, from: int) -> Variant:
		if not p is Array or p.size() < 3: return null
		var q: Array = p.duplicate()
		for i in range(from, 3):
			if not (q[i] is float): return null
			q[i] = q[i] / 10.0
		return q
	var props := []
	for p: Variant in a[5]:
		var q: Variant = full.call(p, 1)
		if q: props.append(["slick" if str(q[0]) == "s" else "tyre", q[1], q[2]])
	return clean({"name": str(a[1]), "w": a[2], "f": a[3], "pts": a[4].map(func(p: Variant) -> Variant: return full.call(p, 0)), "props": props, "env": "out" if a.size() > 6 and a[6] is float and a[6] == 1.0 else "in"})

## The centreline, turns and what is wrong with it. Quick enough to call while a corner is being dragged. A track
## needs finish() before it can be driven.
static func shape(d: Dictionary) -> TrackData:
	var t := TrackData.new()
	t.id = id_of(d)
	t.title = d.name
	t.made = true
	t.out = d.get("env") == "out"
	t.half = d.w / 2.0
	t.wall = t.half
	t.props = d.props
	var pts: Array = d.pts
	var n := pts.size()
	var at := PackedVector2Array()
	for p: Array in pts: at.append(Vector2(p[0], p[1]))
	var span := PackedFloat64Array()
	var dir := PackedVector2Array()
	for i in n:
		var v := at[(i + 1) % n] - at[i]
		span.append(maxf(v.length(), 1e-6))
		dir.append(v / span[i])
	# A corner takes this much of the straights on either side; too much for the room there is, and it gets tighter.
	var turn := PackedFloat64Array()
	var tan_ := PackedFloat64Array()
	var cut := PackedFloat64Array()
	for i in n:
		var a := dir[(i + n - 1) % n]
		var b := dir[i]
		turn.append(atan2(a.cross(b), a.dot(b)))
		tan_.append(tan(minf(absf(turn[i]), 3.0) / 2.0))
		cut.append(pts[i][2] * tan_[i])
	var fit := PackedFloat64Array()
	for i in n:
		var e := (i + n - 1) % n
		fit.append(minf(1.0, minf(span[e] * 0.995 / (cut[i] + cut[e] + 1e-9), span[i] * 0.995 / (cut[i] + cut[(i + 1) % n] + 1e-9))))
	var rad := PackedFloat64Array()
	for i in n:
		cut[i] *= fit[i]
		rad.append(cut[i] / tan_[i] if tan_[i] > 1e-6 else 1e6)
	var raw := PackedVector2Array()
	var from := cut[n - 1]
	var start: Vector2 = at[n - 1] + dir[n - 1] * (from + (span[n - 1] - cut[0] - from) * d.f)
	raw.append(start)
	for i in n:
		if absf(turn[i]) < 1e-3:
			raw.append(at[i])
			continue
		var a := dir[(i + n - 1) % n]
		var sg := signf(turn[i])
		var mid := at[i] - a * cut[i] + Vector2(-a.y, a.x) * sg * rad[i]
		var k := maxi(2, ceili(absf(turn[i]) * rad[i] / 0.25))
		for j in k + 1:
			var h := a.angle() + turn[i] * j / k
			raw.append(mid + Vector2(sin(h), -cos(h)) * sg * rad[i])
	raw.append(start)
	var far := PackedFloat64Array([0.0])
	for i in range(1, raw.size()): far.append(far[i - 1] + raw[i].distance_to(raw[i - 1]))
	t.length = far[-1]
	t.n = maxi(24, roundi(t.length / DS))
	t.ds = t.length / t.n
	var j := 0
	for i in t.n:
		var s := i * t.ds
		while far[j + 1] < s: j += 1
		var p := raw[j].lerp(raw[j + 1], (s - far[j]) / maxf(far[j + 1] - far[j], 1e-9))
		t.x.append(p.x)
		t.y.append(p.y)
	var bend := PackedFloat64Array()
	for i in t.n:
		var a := (i + t.n - 1) % t.n
		var b := (i + 1) % t.n
		var v := Vector2(t.x[b] - t.x[a], t.y[b] - t.y[a]).normalized()
		t.tx.append(v.x)
		t.ty.append(v.y)
	for i in t.n:
		var a := Vector2(t.tx[(i + t.n - 2) % t.n], t.ty[(i + t.n - 2) % t.n])
		var b := Vector2(t.tx[(i + 2) % t.n], t.ty[(i + 2) % t.n])
		bend.append(atan2(a.cross(b), a.dot(b)) / (4.0 * t.ds))
	t.turns = _turns(t, bend)
	var lo := Vector2(INF, INF)
	var hi := -lo
	for i in t.n:
		lo = lo.min(Vector2(t.x[i], t.y[i]))
		hi = hi.max(Vector2(t.x[i], t.y[i]))
	t.box = Rect2(lo, hi - lo).grow(t.half)
	_check(t, turn, rad)
	return t

static func _turns(t: TrackData, k: PackedFloat64Array) -> Array:
	var st := 0
	while st < t.n and absf(k[st]) > 0.012: st += 1
	var all := []
	var cur := {}
	for q in t.n:
		var i := (st + q) % t.n
		if absf(k[i]) <= 0.012: continue
		var sg := signf(k[i])
		if cur and cur.sg == sg and q - cur.b <= 2.5 / t.ds:
			cur.b = q
			cur.ang += k[i] * t.ds
		else:
			cur = {"sg": sg, "a": q, "b": q, "ang": k[i] * t.ds}
			all.append(cur)
	var out := []
	for c: Dictionary in all:
		if absf(c.ang) > 0.2:
			out.append({"a": (st + c.a) % t.n, "b": (st + c.b) % t.n, "mid": (st + roundi((c.a + c.b) / 2.0)) % t.n, "sg": c.sg, "ang": c.ang})
	out.sort_custom(func(p: Dictionary, q: Dictionary) -> bool: return p.mid < q.mid)
	for i in out.size(): out[i].n = i + 1
	return out

static func _check(t: TrackData, turn: PackedFloat64Array, rad: PackedFloat64Array) -> void:
	# Two lanes need room for a barrier each between them. Squares as wide as that room, so only neighbours are compared.
	var need := t.half * 2.0 + 1.1
	var squares := {}
	for i in range(0, t.n, 2):
		var c := Vector2i(floori(t.x[i] / need), floori(t.y[i] / need))
		if not squares.has(c): squares[c] = PackedInt32Array()
		squares[c].append(i)
	var bad := {}
	for c: Vector2i in squares:
		for ox in range(-1, 2):
			for oy in range(-1, 2):
				if not squares.has(c + Vector2i(ox, oy)): continue
				for i: int in squares[c]:
					for j: int in squares[c + Vector2i(ox, oy)]:
						if j <= i: continue
						var far := Vector2(t.x[i] - t.x[j], t.y[i] - t.y[j]).length()
						if far < need and mini(j - i, t.n - j + i) * t.ds > maxf(need, far) * 1.75:
							bad[i] = true
							bad[j] = true
	if bad: t.problems.append({"type": "overlap", "at": bad.keys(), "text": "Two parts of the track touch. Move them apart."})
	var tight := []
	for i in turn.size():
		if absf(turn[i]) > 0.15 and rad[i] < t.half + 0.7: tight.append(i)
	if tight: t.problems.append({"type": "tight", "corners": tight, "text": "A corner is too tight for the track width. Widen its radius or give it more room."})
	if t.length < 60.0: t.problems.append({"type": "short", "text": "The lap is under 60 m. Stretch it out."})
	var most := FARTHEST if t.out else LONGEST
	var room := LAND if t.out else HALL
	if t.length > most: t.problems.append({"type": "long", "text": "The lap is over %d m. Take some out." % int(most)})
	if maxf(t.box.size.x, t.box.size.y) > room.x or minf(t.box.size.x, t.box.size.y) > room.y:
		t.problems.append({"type": "big", "text": "The track is bigger than the grounds, %d by %d m." % [int(room.x), int(room.y)] if t.out else "The track is bigger than the hall, %d by %d m. Outdoors there is more room." % [int(room.x), int(room.y)]})

## Curbs, grip and the racing line: all a track needs to be driven on.
static func finish(t: TrackData) -> void:
	t.kerb = [[], []]
	for side: Array in t.kerb:
		side.resize(t.n)
		side.fill(0)
	for c: Dictionary in t.turns:
		var ins := 1 if c.sg > 0 else 0
		var l := posmod(c.b - c.a, t.n)
		if t.out:
			# All along the inside, and outside where karts run wide on the way out.
			for q in range(-roundi(3.0 / t.ds), l + roundi(2.0 / t.ds) + 1): t.kerb[ins][posmod(c.a + q, t.n)] = 1
			if absf(c.ang) > 0.6:
				for q in range(roundi(l * 0.75), l + roundi(13.0 / t.ds) + 1): t.kerb[1 - ins][posmod(c.a + q, t.n)] = 1
			continue
		for q in range(roundi(l * 0.2), int(l * 0.85) + 1): t.kerb[ins][posmod(c.a + q, t.n)] = 1
		if absf(c.ang) > 0.9:
			for q in range(l, l + roundi(5.0 / t.ds) + 1): t.kerb[1 - ins][posmod(c.a + q, t.n)] = 1
	TrackLine.find(t, KartSpecs.all()[0])
	TrackLine.suit(t, KartSpecs.all()[0])
	if t.out:
		_verges(t)
		_grass(t)
	else: _grip(t)
	_wet(t)

## Outdoors the barriers stand back. Each side goes as wide as it can without crossing the inside of a bend or
## coming near another part of the lap: half way to whatever is nearest on that side.
static func _verges(t: TrackData) -> void:
	const Q := 4
	var m := ceili(t.n / float(Q))
	t.run = []
	for side: float in [-1.0, 1.0]:
		var room := PackedFloat64Array()
		for a in m:
			var i := a * Q
			var px := t.x[i]
			var py := t.y[i]
			var nx := -t.ty[i] * side
			var ny := t.tx[i] * side
			var top := t.half + RUN + 1.0
			for j in range(0, t.n, Q):
				var dx := t.x[j] - px
				var dy := t.y[j] - py
				var on := dx * nx + dy * ny
				if on <= 0.0: continue
				var d2 := dx * dx + dy * dy
				if d2 > 4.0 and d2 < 2.0 * on * top: top = d2 / (2.0 * on)
			room.append(clampf(top - t.half - 1.0, 0.0, RUN))
		# The narrowest within ten metres, and gentle changes from there.
		var low := PackedFloat64Array()
		for a in m:
			var v := RUN
			for q in range(-5, 6): v = minf(v, room[posmod(a + q, m)])
			low.append(v)
		var soft := PackedFloat64Array()
		for a in m:
			var v := 0.0
			for q in range(-5, 6): v += low[posmod(a + q, m)]
			soft.append(v / 11.0)
		var out := PackedFloat64Array()
		for i in t.n:
			var a := i / Q
			var wide := float(mini(Q, t.n - a * Q))
			out.append(lerpf(soft[a], soft[(a + 1) % m], (i - a * Q) / wide))
		t.run.append(out)

static func _sheet(t: TrackData, cell: float, margin: float, grip: float, what: int) -> void:
	t.g_cell = cell
	t.g_x = t.box.position.x - margin
	t.g_y = t.box.position.y - margin
	t.g_w = ceili((t.box.size.x + 2.0 * margin) / cell)
	t.g_h = ceili((t.box.size.y + 2.0 * margin) / cell)
	t.g.resize(t.g_w * t.g_h)
	t.g.fill(grip)
	t.surf.resize(t.g_w * t.g_h)
	t.surf.fill(what)

## Asphalt, its curbs, and grass everywhere else.
static func _grass(t: TrackData) -> void:
	const FINE := 0.33
	_sheet(t, FINE, RUN + 6.0, 0.47, SurfaceAudioProfile.GRASS)
	var across := ceili((t.half + KERB) / 0.22)
	for i in t.n:
		var j := (i + 1) % t.n
		for u: float in [0.0, 0.5]:
			var cx := lerpf(t.x[i], t.x[j], u) - t.g_x
			var cy := lerpf(t.y[i], t.y[j], u) - t.g_y
			var nx := -t.ty[i]
			var ny := t.tx[i]
			var o := t.line_o[i]
			for q in range(-across, across + 1):
				var m := q * 0.22
				var over := absf(m) - t.half
				if over > 0.0 and (over > KERB or t.kerb[1 if m > 0.0 else 0][i] == 0): continue
				var at := int((cy + ny * m) / FINE) * t.g_w + int((cx + nx * m) / FINE)
				var off := (m - o) / 1.3
				t.surf[at] = 0 if over <= 0.0 else SurfaceAudioProfile.KERB
				t.g[at] = 0.96 + 0.04 / (1.0 + off * off * off * off) if over <= 0.0 else 0.92

static func _grip(t: TrackData) -> void:
	_sheet(t, CELL, 2.0, 0.86, SurfaceAudioProfile.DUST)
	var across := ceili((t.half + 0.2) / 0.18)
	for i in t.n:
		var j := (i + 1) % t.n
		for u: float in [0.0, 0.25, 0.5, 0.75]:
			var c := Vector2(lerpf(t.x[i], t.x[j], u), lerpf(t.y[i], t.y[j], u))
			var side := Vector2(-lerpf(t.ty[i], t.ty[j], u), lerpf(t.tx[i], t.tx[j], u))
			var o := lerpf(t.line_o[i], t.line_o[j], u)
			for q in range(-across, across + 1):
				var m := q * 0.18
				var p := c + side * m
				var a := int((p.x - t.g_x) / CELL)
				var b := int((p.y - t.g_y) / CELL)
				var at := b * t.g_w + a
				var off := (m - o) / 1.15
				var line := exp(-off * off)
				var edge := maxf(0.0, (absf(m) - (t.half - 1.5)) / 1.5)
				var r := sin((a >> 2) * 12.9898 + (b >> 2) * 78.233) * 43758.5453
				var dust := clampf(edge * 1.1 + 0.35 * (r - floorf(r)) - line * 1.6, 0.0, 1.0)
				var on: bool = t.half - absf(m) < 0.62 and t.kerb[1 if m > 0.0 else 0][i] == 1
				t.surf[at] = SurfaceAudioProfile.KERB if on else SurfaceAudioProfile.DUST if dust > 0.42 else 0
				t.g[at] = 0.96 if on else 0.96 + 0.04 * line - 0.1 * dust

static func _wet(t: TrackData) -> void:
	for p: Array in t.props:
		if p[0] != "slick": continue
		var cell := t.g_cell
		var r := ceili(SLICK / cell)
		for b in range(-r, r + 1):
			for a in range(-r, r + 1):
				var x := int((p[1] - t.g_x) / cell) + a
				var y := int((p[2] - t.g_y) / cell) + b
				if Vector2(a, b).length() * cell < SLICK and x >= 0 and y >= 0 and x < t.g_w and y < t.g_h: t.g[y * t.g_w + x] = WET

## A loop nobody has seen before: points shaken about an oval until one passes every check.
static func surprise(out := false) -> Dictionary:
	for _q in 300:
		var n := randi_range(7, 12)
		var pts := []
		for i in n:
			var a := TAU * i / n + randf_range(-0.17, 0.17)
			var r := randf_range(0.5, 1.05)
			pts.append([roundf(cos(a) * (95 if out else 44) * r), roundf(sin(a) * (62 if out else 31) * r), (11.0 if out else 5.0) + randi_range(0, 6)])
		var d := {"name": "Surprise", "env": "out" if out else "in", "w": 8.5 if out else 7.0, "f": 0.5, "pts": pts, "props": []}
		var t := shape(d)
		if t.problems.is_empty() and t.length > 130.0 and t.turns.size() > 5: return d
	return clean({"name": "Oval", "env": "out" if out else "in", "w": 8.0, "f": 0.5, "pts": [[24, 14, 11], [24, -14, 11], [-24, -14, 11], [-24, 14, 11]]})
