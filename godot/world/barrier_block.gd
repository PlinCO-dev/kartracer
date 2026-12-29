class_name BarrierBlock
extends RigidBody3D
## One plastic barrier, standing on the floor and strapped to the next one at both ends. A knock makes it
## give and come back; a harder one shoves it, and it stays where it was shoved until the restart. How
## far depends on its weight: the kart has to get that mass moving and drag it over the floor.
## Asleep, and free of cost, until something touches it or a neighbour pulls on it.

const FLOOR := 0.5               # friction of plastic on concrete
const STRAP := 1500.0            # N, what the straps take before they slip
const SPRINGY := 0.04            # metres it gives before it starts to slide for good
const LINK := 90000.0            # N/m between neighbours
const STIFF := 8000.0            # N/m per kg at most, or light barriers would rattle
const GIVE := 0.45               # as far as it can be pushed
const STOP := 220000.0           # N/m beyond that, and against coming onto the track
const DENTS := 4
const DENT_LEAST := 45.0         # N s
const DENT_FULL := 500.0        # N s that fold it all the way
const DENT_MOST := 0.16          # metres

var length := 1.0
var home := Transform3D()        # x away from the track, z along the wall
var rest := Vector2.ZERO         # where it has been shoved to, in home axes
var rest_turn := 0.0
var links: Array = []            # [neighbour, my end, its end], ends in body space
var look: MeshInstance3D         # its own mesh, once it has one
var source: Variant              # what the hall draws it from
var dents: Array[Vector4] = []   # along, height, depth, radius, in body space
var wear: BarrierWear            # marks on it, once it has any
var last := 0.0                  # BarrierWorld's clock when it was last touched
var _rubs := {}                  # part of a kart -> [from, to, N s, slide m/s, tyre, seconds since, rows]
var fresh := 0.0                 # seconds since the last blow, for the plastic springing back
var changed := false
var _quiet := 0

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
	mass = maxf(1.0, kg * length / 2.0)
	var i := mass * (length * length + 0.25) / 12.0
	inertia = Vector3(i, i, i)

## Newtons it takes to make it slide for good.
func grip() -> float:
	return STRAP * length / 2.0 + FLOOR * mass * 9.81

func moved() -> float:
	return (global_position - home.origin).length()

func put_back() -> void:
	rest = Vector2.ZERO
	rest_turn = 0.0
	clean()
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	global_transform = home
	sleeping = true

## No dents, no marks, and nothing left in memory of them.
func clean() -> void:
	dents.clear()
	_rubs.clear()
	wear = null

## A kart is leaning on it. Called for every contact of every physics step. x: how far forward on the kart.
func rubbed(kart: int, at: Vector3, push: float, slide: float, x: float) -> void:
	if push < 0.2:
		return
	var z := (global_transform.affine_inverse() * at).z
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

func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	var dt := state.step
	var xf := state.transform
	var v := state.linear_velocity
	var spin := state.angular_velocity.y
	var out := home.basis.x
	var along := home.basis.z
	var d := xf.origin - home.origin
	var p := Vector2(d.dot(out), d.dot(along))
	var vel := Vector2(v.dot(out), v.dot(along))
	var turn := (home.basis.inverse() * xf.basis).get_euler().y
	var hold_n := grip()
	var k := hold_n / SPRINGY
	# Floor and straps: springy at first, then they slip and the resting place goes along.
	var e := p - rest
	if e.length() > SPRINGY:
		rest = p - e.normalized() * SPRINGY
		rest.x = clampf(rest.x, 0.0, GIVE)
		e = p - rest
	var f := -e.limit_length(SPRINGY) * k - vel * 0.9 * sqrt(k * mass)
	var most := SPRINGY * 2.0 / length
	var et := turn - rest_turn
	if absf(et) > most:
		rest_turn = turn - signf(et) * most
		et = signf(et) * most
	var kt := k * length * length / 12.0
	var i := mass * (length * length + 0.25) / 12.0
	var torque := -et * kt - spin * 0.9 * sqrt(kt * i)
	var far := maxf(p.x - GIVE, 0.0) + minf(p.x + 0.01, 0.0)
	if far != 0.0:
		var ks := minf(STOP, STIFF * mass)
		f.x -= far * ks + (vel.x * 0.5 * sqrt(ks * mass) if signf(vel.x) == signf(far) else 0.0)
	var push := out * f.x + along * f.y
	for l in links:
		var o: BarrierBlock = l[0]
		var arm: Vector3 = xf.basis * (l[1] as Vector3)
		var arm2: Vector3 = o.global_basis * (l[2] as Vector3)
		var gap: Vector3 = o.global_position + arm2 - xf.origin - arm
		var here := v + Vector3(spin * arm.z, 0, -spin * arm.x)
		var there := o.linear_velocity + Vector3(o.angular_velocity.y * arm2.z, 0, -o.angular_velocity.y * arm2.x) if not o.sleeping else Vector3.ZERO
		var kl := minf(LINK, STIFF * minf(mass, o.mass))
		var pull := gap * kl + (there - here) * 0.4 * sqrt(kl * minf(mass, o.mass))
		pull.y = 0.0
		# Only a barrier on the move wakes the next one, or two at rest would keep each other up.
		if o.sleeping and here.length() > 0.02 and pull.length() > 0.1 * o.grip():
			o.sleeping = false
		push += pull
		torque += arm.z * pull.x - arm.x * pull.z
	# Done moving: to sleep, until the next kart or a tug from next door.
	_quiet = _quiet + 1 if v.length() < 0.004 and absf(spin) < 0.006 and state.get_contact_count() == 0 else 0
	if _quiet > 40:
		_quiet = 0
		state.linear_velocity = Vector3.ZERO
		state.angular_velocity = Vector3.ZERO
		state.sleeping = true
		return
	state.linear_velocity = v + push / mass * dt
	state.angular_velocity = Vector3(0, spin + torque / i * dt, 0)

## A kart has hit it. at in world space, into pointing into the wall.
func struck(impulse: float, at: Vector3, into: Vector3) -> void:
	if impulse < DENT_LEAST:
		return
	var depth := DENT_MOST * sqrt(minf((impulse - DENT_LEAST) / DENT_FULL, 1.0)) * signf(into.dot(global_basis.x))
	var mine := (global_transform.affine_inverse() * at).z
	fold(at, depth)
	# Near a joint the next one folds with it.
	for l in links:
		if absf((l[1] as Vector3).z - mine) < 0.45:
			l[0].fold(at, depth)

func fold(at: Vector3, depth: float) -> void:
	var z := (global_transform.affine_inverse() * at).z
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
