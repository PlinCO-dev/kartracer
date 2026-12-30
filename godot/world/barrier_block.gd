class_name BarrierBlock
extends RigidBody3D
## One plastic barrier, standing loose on the floor and pinned to the next one at both ends (BarrierChain
## works out what they do to each other). It stays where it was shoved until it is tidied or the race
## restarts. Asleep, and free of cost, until something touches it or a neighbour pulls on it.

const DENTS := 4
const DENT_LEAST := 45.0         # N s
const DENT_FULL := 1500.0        # N s that fold a heavy one all the way
const DENT_MOST := 0.16          # metres
const REACH := 2.6               # metres from a kart to the middle of what it can touch
const FASTEST := 30.0            # m/s

var length := 1.0
var home := Transform3D()        # x away from the track, z along the wall
var push := 1.0                  # how much of a blow it takes, 1 for just what the kart gave
var links: Array = []            # [neighbour, my end, its end], ends in body space
var joints: Array = []           # BarrierChain.Joint, one for each end
var weight_kg := 1.0
# For BarrierChain, in the plane of the floor (x and z), good for one tick:
var out := Vector2.ZERO          # away from the track
var at := Vector2.ZERO
var turn := 0.0                  # from how it stood
var v := Vector2.ZERO
var w := 0.0
var im := 0.0                    # one over mass and inertia; none while it stands still
var ii := 0.0
var look: MeshInstance3D         # its own mesh, once it has one
var source: Variant              # what the hall draws it from
var dents: Array[Vector4] = []   # along, height, depth, radius, in body space
var wear: BarrierWear            # marks on it, once it has any
var last := 0.0                  # BarrierWorld's clock when it was last touched
var _rubs := {}                  # part of a kart -> [from, to, N s, slide m/s, tyre, seconds since, rows]
var fresh := 0.0                 # seconds since the last blow, for the plastic springing back
var changed := false
var lively := false              # and by enough to set others going
var _quiet := 0
var slow := 0.0                  # seconds it has hardly moved, asleep or not
var felt := 1.0                  # the mass a kart runs into
var felt_i := 1.0
var _v := Vector2.ZERO           # as handed to the engine last tick
var _w := 0.0
var going := false               # on the move, or set going by a neighbour

signal touched(b: BarrierBlock)

func _init() -> void:
	custom_integrator = true
	can_sleep = true
	gravity_scale = 0.0
	axis_lock_linear_y = true
	axis_lock_angular_x = true
	axis_lock_angular_z = true
	center_of_mass_mode = CENTER_OF_MASS_MODE_CUSTOM

## kg for each 2 m of wall.
func weigh(kg: float) -> void:
	weight_kg = maxf(1.0, kg * length / 2.0)
	felt = weight_kg
	felt_i = _inertia()
	_tell()

func _inertia() -> float:
	return weight_kg * (length * length + 0.25) / 12.0

func _tell() -> void:
	if absf(mass - felt) > 0.001 or absf(inertia.y - felt_i) > 0.001:
		mass = felt
		inertia = Vector3.ONE * felt_i

## karts: where they are, for push only counts when one of them did it.
func fetch(karts := PackedVector2Array()) -> void:
	var xf := global_transform
	at = Vector2(xf.origin.x, xf.origin.z)
	turn = _turn(xf.basis)
	im = 1.0 / weight_kg
	ii = 1.0 / _inertia()
	# A blow changed its speed as if it had the mass karts feel. All of that blow goes into this one, and
	# the joints share it out.
	# push makes it more or less than that, but only what a kart did, not a pillar or another row.
	var dv := Vector2(linear_velocity.x, linear_velocity.z) - _v
	var dw := angular_velocity.y - _w
	var more := 1.0
	if absf(dv.x) + absf(dv.y) + absf(dw) > 0.02:
		for k in karts:
			if k.distance_squared_to(at) < REACH * REACH: more = push
	v = (_v + dv * mass * im * more).limit_length(FASTEST)
	w = clampf(_w + dw * inertia.y * ii * more, -FASTEST, FASTEST)
	lively = v.length() + absf(w) > 0.06

func fetch_still() -> void:
	fetch()
	v = Vector2.ZERO
	w = 0.0
	im = 0.0
	ii = 0.0

func _turn(b: Basis) -> float:
	var x := home.basis.x
	return atan2(b.x.x * x.z - b.x.z * x.x, b.x.x * x.x + b.x.z * x.z)

## Friction, and to sleep once it is done moving.
func settle(dt: float) -> void:
	var drag := BarrierChain.FLOOR * weight_kg * BarrierChain.G * dt
	v = v.move_toward(Vector2.ZERO, drag * im)
	w = move_toward(w, 0.0, drag * length / 4.0 * ii)
	_quiet = _quiet + 1 if v.length() < 0.004 and absf(w) < 0.006 else 0
	_v = v
	_w = w
	_tell()
	linear_velocity = Vector3(v.x, 0, v.y)
	angular_velocity = Vector3(0, w, 0)
	if _quiet > 12:
		going = false
		_rest()

## Awake for the engine, but nothing moves it.
func wait() -> void:
	_quiet += 1
	if _quiet > 12:
		_rest()

func _rest() -> void:
	_quiet = 0
	_v = Vector2.ZERO
	_w = 0.0
	felt = weight_kg
	felt_i = _inertia()
	_tell()
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	sleeping = true

## Lets it lie, with nobody near.
func rest() -> void:
	going = false
	_rest()

## Asleep, or as good as: one wedged against a pillar is woken by it over and over.
func still() -> bool:
	return sleeping or slow > BarrierChain.LAZY

func moved() -> float:
	return (global_position - home.origin).length()

func put_back() -> void:
	_quiet = 0
	_v = Vector2.ZERO
	_w = 0.0
	felt = weight_kg
	felt_i = _inertia()
	_tell()
	for j: BarrierChain.Joint in joints:
		j.pull = 0.0
		j.side = 0.0
		j.bend = 0.0
	clean()
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	going = false
	if global_transform != home:         # setting it wakes it
		global_transform = home
		# Told at once, or a restart between two frames is undone by where the engine still has it.
		PhysicsServer3D.body_set_state(get_rid(), PhysicsServer3D.BODY_STATE_TRANSFORM, home)
	sleeping = true

## No dents, no marks, and nothing left in memory of them.
func clean() -> void:
	dents.clear()
	_rubs.clear()
	wear = null

## A kart is leaning on it. Called for every contact of every physics step. x: how far forward on the kart.
func rubbed(kart: int, where: Vector3, push: float, slide: float, x: float) -> void:
	if push < 0.2:
		return
	var z := (global_transform.affine_inverse() * where).z
	var key := kart * 32 + int((x + 2.0) * 4.0)
	var r: Array = _rubs.get(key, [])
	if r.is_empty() or r[5] > 0.15 or absf(z - r[1]) > 0.5:
		var tyre := x > -0.80 and x < -0.38
		r = [z, z, 0.0, 0.0, tyre, 0.0, BarrierWear.rows(tyre, randi())]
		_rubs[key] = r
	r[1] = z
	r[2] += push
	r[3] = maxf(r[3], slide)
	r[5] = 0.0
	touched.emit(self)

## Puts what has been rubbed since the last frame on the picture.
func mark(dt: float) -> void:
	for key in _rubs.keys():
		var r: Array = _rubs[key]
		if r[2] > 0.0:
			if wear == null:
				wear = BarrierWear.new()
			wear.rub(r[0], r[1], r[2], r[3], r[6], r[4])
			r[0] = r[1]
			r[2] = 0.0
			r[3] = 0.0
		r[5] += dt
		if r[5] > 0.3:
			_rubs.erase(key)

## A kart has hit it. where in world space, into pointing into the wall.
func struck(impulse: float, where: Vector3, into: Vector3) -> void:
	if impulse < DENT_LEAST:
		return
	# A light one gets out of the way, a heavy one has to take it.
	var takes := minf(0.4 + 0.9 * sqrt(weight_kg / (weight_kg + 160.0)), 1.0)
	var depth := DENT_MOST * takes * sqrt(minf((impulse - DENT_LEAST) / DENT_FULL, 1.0)) * signf(into.dot(global_basis.x))
	var mine := (global_transform.affine_inverse() * where).z
	fold(where, depth)
	# Near a joint the next one folds with it.
	for l in links:
		if absf((l[1] as Vector3).z - mine) < 0.45:
			l[0].fold(where, depth)

func fold(where: Vector3, depth: float) -> void:
	var z := (global_transform.affine_inverse() * where).z
	var slot := -1
	for q in dents.size():
		if absf(dents[q].x - z) < 0.30:
			slot = q
	if slot >= 0:
		# Hit in the same place, it folds a little further.
		var old := dents[slot]
		old.z = signf(depth) * clampf(maxf(absf(old.z), absf(depth)) + 0.08 * minf(absf(old.z), absf(depth)), 0.0, DENT_MOST)
		dents[slot] = old
	else:
		if dents.size() >= DENTS:
			var least := 0
			for q in DENTS:
				if absf(dents[q].z) < absf(dents[least].z): least = q
			dents.remove_at(least)
		dents.append(Vector4(z, 0.27, depth, 0.36 + absf(depth) * 2.0))
	fresh = 0.0
	changed = true
	touched.emit(self)
