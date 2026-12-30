class_name LapTape
extends RefCounted
## One lap as it was driven: where the kart was, which way it pointed and what the driver did, so many times a
## second. A ghost follows it, the coach compares it with the perfect lap, and the best one is saved.

const RATE := 30.0
const STEP := [100.0, 100.0, 1000.0, 100.0, 100.0]      # saved in cm, cm, mrad, centiradians of wheel, cm/s
var rate := RATE
var time := 0.0                              # of the whole lap
var x := PackedFloat32Array()
var y := PackedFloat32Array()
var yaw := PackedFloat32Array()
var wheel := PackedFloat32Array()            # the steering wheel, radians
var v := PackedFloat32Array()
var slide := PackedFloat32Array()            # how far the kart points away from where it is going, radians
var hit := PackedByteArray()                 # touched a barrier

## t: seconds since the line.
func add(k: KartPhysicsSolver, t: float, touched := false) -> void:
	if touched and hit.size():
		hit[-1] = 1
	while x.size() <= t * rate:
		x.append(k.px)
		y.append(k.py)
		yaw.append(k.yaw)
		wheel.append(k.wheel_a)
		v.append(k.speed())
		slide.append(absf(atan2(k.v, k.u)) if k.u > 3.0 else 0.0)
		hit.append(1 if touched else 0)

## Where the kart was t seconds into the lap: x, y, heading and wheel.
func at(t: float) -> Vector4:
	var f := clampf(t * rate, 0.0, x.size() - 1.001)
	var i := int(f)
	var a := f - i
	return Vector4(lerpf(x[i], x[i + 1], a), lerpf(y[i], y[i + 1], a), lerp_angle(yaw[i], yaw[i + 1], a), lerpf(wheel[i], wheel[i + 1], a))

## The same lap by place: for each sample of the track the time, speed, metres right of the middle, slide and
## whether a barrier was touched there. Time only ever goes forward, however the kart moved.
func by_place(t: TrackData) -> Dictionary:
	var o := {"t": PackedFloat32Array(), "v": PackedFloat32Array(), "n": PackedFloat32Array(), "slide": PackedFloat32Array(), "hit": PackedByteArray()}
	for q: String in o: o[q].resize(t.n)
	var i := t.nearest(x[0], y[0])
	var far := t.distance(x[0], y[0], i)
	if far > t.length / 2.0: far -= t.length
	var done := 0                            # samples of the track filled in
	var pt := 0.0
	var pf := minf(far, 0.0)
	var pv := v[0]
	var pn := t.offset(x[0], y[0], i)
	for q in x.size() + 1:
		var last := q == x.size()
		var now_t := time if last else q / rate
		var now := t.length
		var nv := pv
		var nn := pn
		if not last:
			i = t.follow(x[q], y[q], i)
			var d := t.distance(x[q], y[q], i)
			now = maxf(pf, pf + wrapf(d - fposmod(pf, t.length), -t.length / 2.0, t.length / 2.0))
			nv = v[q]
			nn = t.offset(x[q], y[q], i)
		while done < t.n and done * t.ds <= now:
			var f := clampf((done * t.ds - pf) / maxf(now - pf, 0.001), 0.0, 1.0)
			o.t[done] = lerpf(pt, now_t, f)
			o.v[done] = lerpf(pv, nv, f)
			o.n[done] = lerpf(pn, nn, f)
			o.slide[done] = slide[mini(q, x.size() - 1)]
			o.hit[done] = hit[mini(q, x.size() - 1)]
			done += 1
		if now > pf or q == 0:
			pt = now_t
			pf = now
			pv = nv
			pn = nn
	return o

## Ten times a second, in whole numbers: enough for a ghost, small enough to keep.
func pack() -> Dictionary:
	var f: Array[int] = []
	var by := maxi(1, roundi(rate / 10.0))
	for i in range(0, x.size(), by):
		for q in 5:
			f.append(roundi([x, y, yaw, wheel, v][q][i] * STEP[q]))
	return {"time": snappedf(time, 0.001), "rate": rate / by, "f": f}

## null if it is not a lap.
static func unpack(d: Variant) -> LapTape:
	if not d is Dictionary or not d.get("f") is Array or not d.get("time") is float or d.f.size() < 100 or d.f.size() % 5:
		return null
	var o := LapTape.new()
	o.time = d.time
	o.rate = clampf(float(d.get("rate", 10.0)), 1.0, 60.0)
	for i in range(0, d.f.size(), 5):
		for q in 5:
			[o.x, o.y, o.yaw, o.wheel, o.v][q].append(float(d.f[i + q]) / STEP[q])
		o.slide.append(0.0)
		o.hit.append(0)
	return o
