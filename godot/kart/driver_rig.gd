class_name DriverRig
extends RefCounted
## The driver's body. Hips pinned to the seat, spine and head on damped springs, two-bone IK to
## the wheel rim and the pedals. Runs once per rendered frame, never in the physics step.
## `lean` is the mass shift the kart was tuned with. DriverBiomechanics decides how the body looks and
## has no part in it, so how the driver moves can change without changing how the kart drives.
## Space: x forward, y up, z to the driver's right.

const SIDES: Array[String] = ["L", "R"]
const ELBOW := Vector2(6, 148)
const KNEE := Vector2(6, 140)
const GAZE := 0.26179939          # 15 degrees into the bend
const FLEX := 70.0             # wrist flexion and extension
const DEVIATE := 25.0          # wrist radial and ulnar deviation
const ROLL := 0.8             # how far a closed hand may roll round the tube
static var WRIST_AT := Vector3(0.0320, -0.0580, 0.0580)
static var ELBOW_OUT := 0.85       # radians out from straight down; the upper arms flare 20 degrees
const PIVOT := 78.0                # palm may swing this far behind fingers that stay closed
const SETTLE := 9.0               # wrist bend it accepts before the palm starts to follow   # wrist in rim space, right hand
const REGRIP_AT := 2.0071286   # 115 degrees
const REGRIP_TIME := 0.12
const CLAVICLE := 30.0
const SHOULDER := 118.0
const HIP := 100.0
## Seated as in the side-view photos: the pelvis is rolled back into the shell and the lower back lies along
## it, the chest rounds up out of it to upright, and the neck carries the head forward of the shoulders with the
## chin a little down, looking through the top of the visor.
const REST_HIPS := 0.66322512     # 38 degrees back
const REST_LUMBAR := 0.66322512
const REST_THORAX := 0.0
const REST_NECK := -0.55850536    # 32 forward
## The seating the kart was tuned with. Only the weight shift is worked out from it, so that how the driver
## is drawn never changes how the kart drives.
const LEAN_HIP := Vector3(-0.272, 0.186, 0.0)
const LEAN_LUMBAR := 0.57595865   # 33 degrees back
const LEAN_THORAX := 0.27925268   # 16
const LEAN_CHEST := Vector3(0.0, 0.21289, 0.0)
const LEAN_NECK := Vector3(0.022, 0.31599, 0.0)
const REST_HEAD := -0.20943951    # 12 forward
const REST_FOOT := 1.06465084
const REST_PRESS := 0.36651914

class Spring:
	var w: float
	var z: float
	var lo: float
	var hi: float
	var x := 0.0
	var v := 0.0
	func _init(ww: float, zz: float, l: float, h: float) -> void:
		w = ww
		z = zz
		lo = l
		hi = h
	func step(t: float, dt: float) -> float:
		var n := int(ceil(dt * 120.0))
		var h := dt / maxi(n, 1)
		for i in n:
			v += (w * w * (t - x) - 2.0 * z * w * v) * h
			x += v * h
			if x < lo:
				x = lo
				v = maxf(0.0, v)
			if x > hi:
				x = hi
				v = minf(0.0, v)
		return x

var fit: Dictionary
var skel: Skeleton3D
var names: Array[String] = []
var idx := {}
var off: Array[Vector3] = []
var par := PackedInt32Array()
var ab: Array[Quaternion] = []
var at: Array[Vector3] = []
var bone := PackedInt32Array()
var ball: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var hand_tf: Array[Transform3D] = [Transform3D(), Transform3D()]   # hands in body space
var fore: Array[Vector3] = [Vector3.FORWARD, Vector3.FORWARD]          # forearm direction in hand space
var open := PackedFloat32Array([0.0, 0.0])      # 0 closed on the rim, 1 fingers off it
var tension := 0.0                               # 0 relaxed, 1 hanging on
var hold := PackedFloat32Array([PI, 0.0])        # where on the rim each hand is, wheel space
var moving := -1                                 # hand in the air, or -1
var regrips := 0
var targets: Array[Node3D] = []                  # LeftHandIKTarget, RightHandIKTarget
var pivot: Array[Quaternion] = [Quaternion.IDENTITY, Quaternion.IDENTITY]   # palm about the closed fingers
var _tilt := PackedFloat32Array([0.0, 0.0])
var _twist0: Array[float] = [INF, INF]
var reach := 0.0                                 # right hand: 0 on the wheel, 1 on the handbrake lever
var lever := Transform3D()                       # where that lever is held, body space
var _mt := 0.0
var _from := 0.0
var _to := 0.0
var _swivel := PackedFloat32Array([1.1, 1.1])   # elbow angle round the shoulder-wrist line
var _wheel := 0.0
var kart_roll := 0.0
var twist := PackedFloat32Array([0.0, 0.0])        # hand roll about the forearm, radians
const TWIST_SHARE := 0.5              # half at the forearm twist bone, the rest at the cuff
var _groll := PackedFloat32Array([0.0, 0.0])
var info := {"hand": 0.0, "heel": 0.0, "flex": 0.0, "dev": 0.0, "rib": 9.0, "elbow_y": 9.0, "elbow_min": 999.0, "elbow_max": 0.0, "knee_min": 999.0, "knee_max": 0.0, "hips": 0.0}
var bio: DriverBiomechanics     # how the body answers the forces; without one it only sways a little
var lean := Vector2.ZERO       # weight shift for the physics: x to the right, y forward, metres
var sway := Vector2.ZERO       # how far the shoulders are seen to move, for the camera
var view_yaw := 0.0
var view_roll := 0.0
var view_pitch := 0.0

var hip: Vector3
var wheel_at: Vector3
var heel: Vector3
var U: float
var FO: float
var TH: float
var SH: float
var s_roll := Spring.new(13, 0.5, deg_to_rad(-15), deg_to_rad(15))
var s_pitch := Spring.new(12, 0.55, deg_to_rad(-15), deg_to_rad(5))
var s_hpitch := Spring.new(9, 0.45, deg_to_rad(-28), deg_to_rad(30))
var s_yaw := Spring.new(8.5, 0.85, deg_to_rad(-58), deg_to_rad(58))
var s_seat := Spring.new(75, 0.35, -0.006, 0.006)
var s_thr := Spring.new(26, 0.9, 0, 1)
var s_brk := Spring.new(26, 0.9, 0, 1)
var _rest_thorax := Vector3.ZERO
var _lean_at := Vector3.ZERO      # neck in the pose the weight shift is worked out from
var _rest_lean := Vector3.ZERO
var _mid := Vector3.ZERO
var _end := Vector3.ZERO

func setup(f: Dictionary, s: Skeleton3D, rest := Quaternion.IDENTITY) -> void:
	fit = f
	skel = s
	hip = _v(f.hip)
	wheel_at = _v(f.wheel)
	heel = _v(f.heel)
	U = f.L.upper
	FO = f.L.fore
	TH = f.L.thigh
	SH = f.L.shank
	for b in f.bones:
		idx[b.name] = names.size()
		names.append(b.name)
		off.append(_v(b.at))
		par.append(idx.get(b.parent, -1))
		ab.append(Quaternion.IDENTITY)
		at.append(Vector3.ZERO)
		bone.append(s.find_bone(b.name) if s else -1)
	for i in 80:
		if i == 60:
			_twist0 = [INF, INF]
		update(0.016, rest, 0, 0, 0, 0, 0, 0, 0, 0)
	reset_info()
	_rest_thorax = at[idx.Neck]
	_rest_lean = _lean_at

func reset_info() -> void:
	for q in info:
		info[q] = 999.0 if q.ends_with("_min") or q == "rib" or q == "elbow_y" else 0.0

static func _v(a: Array) -> Vector3:
	return Vector3(a[0], a[1], a[2])

static func _yxz(x: float, y: float, z: float) -> Quaternion:
	return Quaternion(Vector3.UP, y) * Quaternion(Vector3.RIGHT, x) * Quaternion(Vector3.BACK, z)

func _solve(root: Vector3, target: Vector3, l1: float, l2: float, pole: Vector3, lim: Vector2) -> float:
	var d := target - root
	var raw := maxf(d.length(), 1e-6)
	var near := sqrt(l1 * l1 + l2 * l2 + 2.0 * l1 * l2 * cos(deg_to_rad(lim.y)))
	var far := sqrt(l1 * l1 + l2 * l2 + 2.0 * l1 * l2 * cos(deg_to_rad(lim.x)))
	var q := clampf(raw, near, far)
	d /= raw
	var a := (l1 * l1 - l2 * l2 + q * q) / (2.0 * q)
	var h := sqrt(maxf(0.0, l1 * l1 - a * a))
	var p := (pole - d * pole.dot(d)).normalized()
	_mid = root + d * a + p * h
	_end = root + d * q
	return rad_to_deg(acos(clampf((q * q - l1 * l1 - l2 * l2) / (2.0 * l1 * l2), -1.0, 1.0)))

static func _cone(dir: Vector3, axis: Vector3, deg: float) -> Vector3:
	var m := deg_to_rad(deg)
	if dir.angle_to(axis) <= m:
		return dir
	return axis.rotated(axis.cross(dir).normalized(), m)

func _limb(root: Vector3, mid: Vector3, end: Vector3, bend: float, i1: int, i2: int) -> void:
	var a := (root - mid).normalized()
	var f := (end - mid).normalized()
	var x := f - a * f.dot(a)
	x = (x.normalized() if x.length_squared() > 1e-8 else Vector3.RIGHT) * bend
	var z := x.cross(a).normalized()
	ab[i1] = Basis(x, a, z).orthonormalized().get_rotation_quaternion()
	var y2 := (mid - end).normalized()
	ab[i2] = Basis(y2.cross(z).normalized(), y2, z).orthonormalized().get_rotation_quaternion()

func _place(n: int) -> Vector3:
	var p := par[n]
	at[n] = ab[p] * off[n] + at[p]
	return at[n]

func _rib_gap(p: Vector3) -> float:
	var t: int = idx.Thorax
	var q := ab[t].inverse() * (p - at[t])
	var a := 0.122
	var c := 0.177
	var r := Vector2((q.x - 0.008) / a, q.z / c).length()
	return (r - 1.0) * Vector2(q.x, q.z).length() / maxf(r, 1e-6)

## Keep nine and three while the wheel is inside its normal range. Past 115 degrees the hand that has
## been carried too far lets go, swings over in an arc and takes a fresh hold; the other stays on.
func _shuffle(dt: float, wheel_a: float) -> void:
	if reach > 0.0:
		# The other hand keeps the wheel, wherever it goes. Coming back, this one takes hold where it is comfortable.
		if moving >= 0:
			hold[moving] = _to
			open[moving] = 0.0
			moving = -1
		if reach >= 1.0: hold[1] = 0.0 if absf(wheel_a) < 1.2 else wheel_a - signf(wheel_a) * 0.45
		open[1] = sin(PI * reach)
		if reach > 0.99: open[1] = 0.0
		return
	if open[1] > 0.0 and moving != 1: open[1] = 0.0
	if moving >= 0:
		_mt += dt / REGRIP_TIME
		var t := clampf(_mt, 0.0, 1.0)
		hold[moving] = lerpf(_from, _to, t * t * (3.0 - 2.0 * t))
		open[moving] = sin(PI * t)
		if _mt >= 1.0:
			hold[moving] = _to
			open[moving] = 0.0
			moving = -1
		return
	var best := -1
	var most := 0.0
	for k in 2:
		var home := PI if k == 0 else 0.0
		# Where the hand is now, as an angle from its own side of the kart.
		var away := (hold[k] - home) - wheel_a
		var off := hold[k] - home
		if absf(away) > REGRIP_AT and absf(away) > most:
			most = absf(away)
			best = k
			_to = home + wheel_a + signf(away) * -0.45
		elif best < 0 and absf(off) > 0.01 and absf(wheel_a) < 0.7:
			best = k
			_to = home
	if best >= 0:
		moving = best
		_mt = 0.0
		_from = hold[best]
		regrips += 1

## Shoulder, elbow and wrist. The hand is fixed to the rim; the elbow may swing on the circle that
## the two bones allow, and settles where the wrist is least bent and the ribs are clear.
func _arm(k: int, sd: float, dt: float, wheel_q: Quaternion, iT: int) -> void:
	var n := SIDES[k]
	var c: int = idx["Clavicle" + n]
	var up: int = idx["UpperArm" + n]
	var fo: int = idx["ForeArm" + n]
	var ha: int = idx["Hand" + n]
	var fr := Rim.frame(hold[k], k == 1)
	# In the air the hand follows an arc towards the driver, clear of the rim and the other hand.
	var air := open[k] if k == 0 or reach <= 0.0 else 0.0
	fr.origin += Vector3(0, 0, 0.085) * air + fr.basis.x * sd * 0.03 * air
	var hb := Basis(wheel_q) * fr.basis
	var at_rim := wheel_q * fr.origin + wheel_at
	if k == 1 and reach > 0.0:
		# Out round the rim first, then down onto the grip.
		var t := reach * reach * (3.0 - 2.0 * reach)
		hb = Basis(hb.get_rotation_quaternion().slerp(lever.basis.get_rotation_quaternion(), t))
		at_rim = at_rim.lerp(lever.origin, t) + Vector3(-0.045, 0.0, 0.05) * sin(PI * reach)
	var wl := Vector3(WRIST_AT.x * sd, WRIST_AT.y, WRIST_AT.z)
	var along := -wl.normalized()
	_place(c)
	var best := INF
	var b_mid := Vector3.ZERO
	var b_end := Vector3.ZERO
	var b_flex := 0.0
	var b_roll := 0.0
	var b_sw := _swivel[k]
	var b_f := 0.0
	var b_d := 0.0
	var span := minf(1.0, dt * 9.0)
	var tgt := hb * (Basis(Vector3.UP, _groll[k]) * wl) + at_rim
	var a := 0.0
	while a <= CLAVICLE:
		ab[c] = ab[iT] * Quaternion(Vector3.UP, sd * deg_to_rad(a))
		_place(up)
		if at[up].distance_to(tgt) <= (U + FO) * 0.90:
			break
		a += 3.0
	var bone_dir := (tgt - at[up]).normalized()
	# Elbows hang low beside the ribs with the forearms rising to the wheel. The arm that pushes over
	# the top of the wheel lifts its elbow outwards; the one that pulls tucks towards the hip.
	var turn := clampf(_wheel / 1.75, -1.0, 1.0) * sd
	var rest := ELBOW_OUT + (0.45 * -turn if turn < 0.0 else -0.25 * turn)
	for q in 7:
		var sw := clampf(_swivel[k] + (q - 3) * 0.4 * span, rest - 0.9, rest + 0.95)
		var pole := Vector3(-0.12, -cos(sw), sd * sin(sw))
		var flex := _solve(at[up], tgt, U, FO, pole, ELBOW)
		var f := hb.inverse() * (_end - _mid).normalized()
		# Bend at the wrist about the rim, then the sideways part.
		var flat := Vector2(f.x, f.z)
		var ang := wrapf(atan2(along.x, along.z) - atan2(flat.x, flat.y), -PI, PI)
		var roll := clampf(-ang * 0.5, -ROLL, ROLL)
		var fe := rad_to_deg(ang + roll)
		var dv := rad_to_deg(asin(clampf(along.y, -1, 1)) - asin(clampf(f.y, -1, 1)))
		var gap := _rib_gap(_mid)
		var cost := maxf(0.0, absf(fe) - FLEX * 0.8) * 0.12 + maxf(0.0, absf(dv) - DEVIATE * 0.6) * 0.3 + maxf(0.0, 0.07 - gap) * 120.0 + absf(sw - rest) * 0.55 + maxf(0.0, _mid.y - at[up].y + 0.02) * 20.0 + maxf(0.0, 0.27 - absf(_mid.z)) * 25.0
		if cost < best:
			best = cost
			b_mid = _mid
			b_end = _end
			b_flex = flex
			b_roll = roll
			b_sw = sw
			b_f = fe
			b_d = dv
	_swivel[k] = b_sw
	_groll[k] = lerpf(_groll[k], b_roll, minf(1.0, dt * 18.0))
	# The fingers never leave the rim. When the wheel has turned further than the wrist likes, the
	# palm swings round behind them, as it does in life, so the wrist itself stays near straight.
	var want := signf(b_d) * clampf(absf(b_d) - SETTLE, 0.0, PIVOT)
	_tilt[k] = lerpf(_tilt[k], want, minf(1.0, dt * 22.0))
	var over := _tilt[k]
	var grip_b := hb * Basis(Vector3.UP, _groll[k])
	var side := (Basis(Vector3.UP, _groll[k]).inverse() * along).cross(Vector3.UP).normalized()
	pivot[k] = Quaternion(side, -deg_to_rad(over))
	var wrist := grip_b * (pivot[k] * wl) + at_rim
	var fl := _solve(at[up], wrist, U, FO, (b_mid - (at[up] + b_end) * 0.5), ELBOW)
	hand_tf[k] = Transform3D(grip_b, at_rim)
	fore[k] = grip_b.inverse() * (_end - _mid).normalized()
	_limb(at[up], _mid, _end, 1.0, up, fo)
	at[fo] = _mid
	at[ha] = _end
	ab[ha] = ab[fo]
	# Radius over ulna: the forearm carries most of the hand's roll along its length, so the sleeve
	# twists evenly instead of pinching at the wrist.
	var tw: int = idx["ForearmTwist" + n]
	var axis := (_end - _mid).normalized()
	var out := grip_b * (pivot[k] * Vector3.RIGHT) * sd
	out = (out - axis * out.dot(axis)).normalized()
	var ref := ab[fo] * Vector3.BACK * sd
	twist[k] = ref.signed_angle_to(out, axis)
	if is_inf(_twist0[k]):
		_twist0[k] = twist[k]
	twist[k] = wrapf(twist[k] - _twist0[k], -PI, PI)
	at[tw] = ab[fo] * off[tw] + at[fo]
	ab[tw] = Quaternion(axis, clampf(twist[k], -1.9, 1.9) * TWIST_SHARE) * ab[fo]
	info["twist"] = maxf(info.get("twist", 0.0), absf(twist[k]))
	if open[k] < 0.02:
		info.hand = maxf(info.hand, _end.distance_to(wrist))
	info.elbow_min = minf(info.elbow_min, fl)
	info.elbow_max = maxf(info.elbow_max, fl)
	info.flex = maxf(info.flex, absf(b_f))
	info.dev = maxf(info.dev, absf(b_d) - absf(over))
	info["over"] = maxf(info.get("over", 0.0), absf(over))
	info.rib = minf(info.rib, _rib_gap(_mid))
	info.elbow_y = minf(info.elbow_y, _mid.y)

## wheel_q: rim orientation in body space. lat, acc: m/s². look: angle to the next apex.
func update(dt: float, wheel_q: Quaternion, wheel_a: float, torque: float, throttle: float, brake: float, lat_a: float, acc_a: float, look: float, bump: float) -> void:
	var lat := clampf(lat_a / 9.81, -2.4, 2.4)
	var acc := clampf(acc_a / 9.81, -1.8, 1.5)
	var roll := s_roll.step(-lat * 0.105, dt)
	var pitch := s_pitch.step(acc * (0.06 if acc > 0.0 else 0.13), dt)
	var hp := s_hpitch.step(acc * 0.17, dt)
	var yaw := s_yaw.step(clampf(look * 0.45 + wheel_a * 0.12, -GAZE, GAZE), dt)
	var bp := s_seat.step(bump * 0.004, dt)
	var thr := s_thr.step(clampf(throttle, 0, 1), dt)
	var brk := s_brk.step(clampf(brake, 0, 1), dt)
	var iH: int = idx.Hips
	var iL: int = idx.Lumbar
	var iT: int = idx.Thorax
	var iN: int = idx.Neck
	var iHd: int = idx.Head
	var chest := _yxz(roll * 0.45, 0, LEAN_LUMBAR + pitch * 0.45) * LEAN_CHEST + (LEAN_HIP + Vector3(0, bp, 0))
	_lean_at = _yxz(roll, -yaw * 0.1, LEAN_THORAX + pitch) * LEAN_NECK + chest
	var move := _lean_at - _rest_lean
	lean = Vector2(move.z, move.x) * 0.75
	at[iH] = hip + Vector3(0, bp, 0)
	ab[iH] = _yxz(0, 0, REST_HIPS)
	at[iL] = at[iH]
	if bio:
		# Rotations here are about x forward, y up, z right, so leaning back is positive.
		var tr := bio.torso_roll
		var tp := -bio.torso_pitch
		var np := -bio.head_pitch
		var hy := bio.head_yaw
		ab[iL] = _yxz(tr * DriverBiomechanics.SPINE_SHARE, 0, REST_LUMBAR + tp * DriverBiomechanics.SPINE_SHARE)
		_place(iT)
		at[iT] += Vector3(bio.chest_shift.z, bio.chest_shift.y, bio.chest_shift.x)
		ab[iT] = _yxz(tr + bio.chest_shake_roll, -hy * 0.1, REST_THORAX + tp)
		_place(iN)
		var hr := tr + bio.head_roll
		ab[iN] = _yxz(lerpf(tr, hr, 0.5) + bio.neck_roll, -hy * 0.45, REST_NECK + tp * 0.5 + np * DriverBiomechanics.NECK_SHARE - bio.neck_pitch)
		_place(iHd)
		at[iHd] += Vector3(bio.head_shift.z, bio.head_shift.y, bio.head_shift.x)
		ab[iHd] = _yxz(hr - kart_roll + bio.neck_roll * DriverBiomechanics.HEAD_FOLLOW, -hy, REST_HEAD + tp * 0.25 + np - bio.neck_pitch * DriverBiomechanics.HEAD_FOLLOW)
	else:
		ab[iL] = _yxz(roll * 0.45, 0, REST_LUMBAR + pitch * 0.45)
		_place(iT)
		ab[iT] = _yxz(roll, -yaw * 0.1, REST_THORAX + pitch)
		_place(iN)
		ab[iN] = _yxz(roll * 0.5, -yaw * 0.45, REST_NECK + pitch * 0.5 + hp * 0.3)
		_place(iHd)
		# The eyes keep the horizon: the neck takes out the lean, whatever the body does.
		ab[iHd] = _yxz(-kart_roll, -yaw, REST_HEAD + hp * 0.25)
	move = at[iN] - _rest_thorax
	sway = Vector2(move.z, move.x) * 0.75
	info.hips = bp
	var pull := clampf(absf(lat) * 0.42 + absf(torque) / 26.0, 0.0, 1.0)
	tension = lerpf(tension, pull, 1.0 - exp(-dt * 14.0))
	_wheel = wheel_a
	_shuffle(dt, wheel_a)
	for k in 2:
		var sd := -1.0 if k == 0 else 1.0
		var n := SIDES[k]
		_arm(k, sd, dt, wheel_q, iT)
		var th: int = idx["Thigh" + n]
		var sh: int = idx["Shank" + n]
		var ft: int = idx["Foot" + n]
		var press := thr if k == 1 else brk
		var phi := REST_FOOT - REST_PRESS * press
		var cc := cos(phi)
		var ss := sin(phi)
		var hz := heel.z * sd
		_place(th)
		var foot: Dictionary = fit.foot
		var tgt := Vector3(heel.x + foot.back * cc - foot.down * ss, heel.y + foot.back * ss + foot.down * cc, hz)
		ball[k] = Vector3(heel.x + foot.ball * cc, heel.y + foot.ball * ss, hz)
		var knee := _solve(at[th], tgt, TH, SH, Vector3(0.25, 1.0, sd * 0.34), KNEE)
		var ld := (_mid - at[th]).normalized()
		_mid = at[th] + _cone(ld, Vector3(0.8, 0.5, sd * 0.33).normalized(), HIP) * TH
		_limb(at[th], _mid, _end, -1.0, th, sh)
		at[sh] = _mid
		at[ft] = _end
		ab[ft] = Quaternion(Vector3.BACK, phi)
		info.heel = maxf(info.heel, _end.distance_to(tgt))
		info.knee_min = minf(info.knee_min, knee)
		info.knee_max = maxf(info.knee_max, knee)
	if skel:
		for i in names.size():
			if bone[i] < 0:
				continue
			var p := par[i]
			skel.set_bone_pose_rotation(bone[i], (ab[i] if p < 0 else (ab[p].inverse() * ab[i])).normalized())
			if p < 0:
				skel.set_bone_pose_position(bone[i], at[i])
			elif i == iT or i == iHd:
				skel.set_bone_pose_position(bone[i], ab[p].inverse() * (at[i] - at[p]))
	view_yaw = yaw
	view_roll = 0.0
	view_pitch = pitch * 0.4 + hp * 0.4
