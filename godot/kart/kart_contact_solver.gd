class_name KartContactSolver
extends RigidBody3D
## The kart as a Jolt body. KartPhysicsSolver works out what the tyres, motor and steering do; Jolt
## works out every contact. One solver step runs inside each physics tick (240 Hz): the velocity Jolt
## left after the last contacts goes in, the tyres act on it, and the result goes back to Jolt, which
## moves the body. Wheels are part of the solver, not colliders, and only ever feel the track surface,
## so a tyre can never climb a wall or hook another kart.
##
## Kart space: x forward, y up, z to the driver's right. Signals give hit positions in the usual
## Godot sense (-z forward, x right).

signal barrier_impact(normal_impulse: float, slide_speed: float, material_type: String, world_pos: Vector3, wall_normal: Vector3)
signal kart_collision(normal_impulse: float, slide_speed: float, local_hit_pos: Vector3, other_kart: Node3D)

const LAYER_TRACK := 1 << 0              # Layer 1
const LAYER_KART := 1 << 1               # Layer 2
const LAYER_PRIMARY_BARRIER := 1 << 2    # Layer 3
const LAYER_SECONDARY_OBSTACLE := 1 << 3 # Layer 4
const LAYER_SOLID := 1 << 4              # Layer 5: pillars, railings, marshals' stands, behind the barriers
const LOW := 0.05
const HIGH := 0.35
const BLOW := 8                          # ticks
const TAP := 15.0                        # N s

var solver := KartPhysicsSolver.new()
var ghost := false                       # out of contact with other karts, by order of the race director
var hold := false                        # keep still: countdown, menus
var _warp := false
var _vel := Vector3.ZERO                 # what was handed to Jolt last tick
var _spin := 0.0
var _before := Vector3.ZERO              # velocity one tick earlier, before any contact
var _tick := -1
var _hit := []                           # a blow on a barrier under way: ticks left, N s so far, hardest, what, where, into
var _blow := Vector3(-1, 0, 0)           # closing speed, slide, against a wall or not

func _init() -> void:
	solver.own_walls = false
	collision_layer = LAYER_KART
	collision_mask = LAYER_KART | LAYER_PRIMARY_BARRIER | LAYER_SECONDARY_OBSTACLE | LAYER_SOLID
	custom_integrator = true
	can_sleep = false
	gravity_scale = 0.0
	continuous_cd = true
	contact_monitor = true
	max_contacts_reported = 8
	# The floor holds the kart up through the tyres in the solver, so the body itself stays level.
	axis_lock_linear_y = true
	axis_lock_angular_x = true
	axis_lock_angular_z = true
	var m := PhysicsMaterial.new()
	m.friction = 0.16
	m.rough = false
	m.bounce = 0.10
	physics_material_override = m

func setup(spec: Dictionary, track: TrackData) -> void:
	solver.setup(spec, track)
	add_to_group("kart")
	_body(spec)

## Another setup while the kart is moving.
func swap(spec: Dictionary) -> void:
	solver.swap(spec)
	_body(spec)

func _body(spec: Dictionary) -> void:
	mass = solver._m
	center_of_mass_mode = CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = Vector3(0, (LOW + HIGH) / 2, 0)
	inertia = Vector3(12, solver._izz, 12)
	for c in get_children():
		if c is CollisionShape3D:
			c.free()
	# One convex hull right round the bodywork, as long and as wide as the kart that is drawn.
	var pts := PackedVector3Array()
	for p: Array in spec.outline:
		for s in [-1.0, 1.0]:
			for y in [LOW, HIGH]:
				pts.append(Vector3(p[0], y, p[1] * s))
	var hull := ConvexPolygonShape3D.new()
	hull.points = pts
	hull.margin = 0.03
	var cs := CollisionShape3D.new()
	cs.shape = hull
	add_child(cs)

func place(x: float, y: float, heading: float) -> void:
	solver.place(x, y, heading)
	_warp = true
	global_transform = Transform3D(Basis(Vector3.UP, -heading), Vector3(x, 0, y))
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO

func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	var k := solver
	if _warp:
		_warp = false
		state.transform = Transform3D(Basis(Vector3.UP, -k.yaw), Vector3(k.px, 0, k.py))
		state.linear_velocity = Vector3.ZERO
		state.angular_velocity = Vector3.ZERO
	var f := state.transform.basis.x
	k.px = state.transform.origin.x
	k.py = state.transform.origin.z
	k.yaw = atan2(f.z, f.x)
	k.o_px = k.px
	k.o_py = k.py
	k.o_yaw = k.yaw
	k.o_wheel = k.wheel_a
	if hold:
		state.linear_velocity = Vector3.ZERO
		state.angular_velocity = Vector3.ZERO
		_vel = Vector3.ZERO
		_spin = 0.0
		k.u = 0.0
		k.v = 0.0
		k.r = 0.0
	_before = _vel
	_tick = Engine.get_physics_frames()
	_contacts(state)
	var v := state.linear_velocity
	var ch := cos(k.yaw)
	var sh := sin(k.yaw)
	k.u = ch * v.x + sh * v.z
	k.v = -sh * v.x + ch * v.z
	k.r = -state.angular_velocity.y
	if _blow.x >= 0.0:
		k.struck(_blow.x, _blow.y, -(state.angular_velocity.y - _spin), _blow.z > 0.0)
	k.step()
	# step() has already moved the kart on by one tick with these same velocities; Jolt now does the
	# same move for real, and says next tick where contact let it go.
	ch = cos(k.o_yaw)
	sh = sin(k.o_yaw)
	if hold:
		k.px = k.o_px
		k.py = k.o_py
		k.yaw = k.o_yaw
		return
	_vel = Vector3((k.px - k.o_px) * k.HZ, 0.0, (k.py - k.o_py) * k.HZ)
	_spin = -k.r
	state.linear_velocity = _vel
	state.angular_velocity = Vector3(0, _spin, 0)

## Velocity the kart brought into this tick's contacts, whichever kart Jolt handles first.
func before() -> Vector3:
	return _before if _tick == Engine.get_physics_frames() else _vel

## For DriverBiomechanics: steering -1..1, sideways slide of the rear tyres 0..1, share of wheels on a kerb.
func driver_telemetry() -> Vector3:
	var k := solver
	var moving := clampf(absf(k.u) / 4.0, 0.0, 1.0)
	var curb := 0.0
	for i in 4:
		if k.surface[i] == SurfaceAudioProfile.KERB and k.load[i] > 0.0:
			curb += 0.25
	# A drifter steers against the slide, so the wheel says nothing about where the head and the body go.
	return Vector3(0.0 if k.sleeves else k.wheel_a / KartPhysicsSolver.LOCK, clampf((maxf(k.slip[2], k.slip[3]) - 0.6) / 0.9, 0.0, 1.0) * moving, curb * moving)

func _contacts(state: PhysicsDirectBodyState3D) -> void:
	var peak_imp := 0.0
	var peak_slide := 0.0
	var mat := "none"
	var struck: Node3D
	var hit_pos := Vector3.ZERO
	var into_wall := Vector3.ZERO
	var closing := 0.0
	var solid := false
	var soft := false
	solver.rub = 0.0
	for i in state.get_contact_count():
		var other := state.get_contact_collider_object(i) as CollisionObject3D
		if not other:
			continue
		var layer := other.collision_layer
		var is_kart := (layer & LAYER_KART) != 0
		var is_primary := (layer & LAYER_PRIMARY_BARRIER) != 0
		var is_secondary := (layer & (LAYER_SECONDARY_OBSTACLE | LAYER_SOLID)) != 0
		if not (is_kart or is_primary or is_secondary):
			continue
		if other.is_in_group("bollard"):
			soft = true
			continue
		solid = true
		var normal := state.get_contact_local_normal(i)
		var impulse := state.get_contact_impulse(i)
		var pos := state.get_contact_collider_position(i)
		var lp := state.transform.affine_inverse() * pos
		var local := Vector3(lp.z, lp.y, -lp.x)
		# 1. No contact may lift or dive the kart.
		if absf(normal.y) > 0.01:
			state.linear_velocity.y = 0.0
			state.angular_velocity.x *= 0.15 if is_kart else 0.20
			state.angular_velocity.z *= 0.15 if is_kart else 0.20
		# 2. Split the blow into into-the-wall and along-the-wall.
		var flat := Vector3(normal.x, 0.0, normal.z).normalized()
		var push := absf(impulse.dot(flat))
		var rel := state.get_contact_local_velocity_at_position(i) - state.get_contact_collider_velocity_at_position(i)
		rel.y = 0.0
		var along := rel - flat * rel.dot(flat)
		var slide := along.length()
		closing = maxf(closing, push / mass)
		if is_kart:
			# Rubber on rubber behind the driver drags, so a tap on the rear corner turns the kart a little.
			if local.z > 0.35 and slide > 1.5:
				state.apply_impulse(-along.normalized() * push * 0.15, pos - state.transform.origin)
			if push > 40.0 or slide > 0.5:
				kart_collision.emit(push, slide, local, other)
		else:
			if other is BarrierBlock:
				other.rubbed(solver.get_instance_id() & 0xffffff, pos, push, slide, lp.x)
			if push <= peak_imp and slide <= peak_slide:
				continue
			peak_imp = maxf(peak_imp, push)
			peak_slide = maxf(peak_slide, slide)
			mat = "hdpe" if is_primary else "rubber_tire"
			if is_primary:
				struck = other
			hit_pos = pos
			into_wall = -flat
	peak_imp = _gather(peak_imp, struck, hit_pos, into_wall)
	if mat != "none":
		barrier_impact.emit(peak_imp, peak_slide, mat, hit_pos, into_wall)
	_blow = Vector3(closing, peak_slide, 1.0 if mat != "none" else 0.0) if solid else Vector3(-1, 0, 0)
	if soft and not solid:
		# Bollards fold; the kart carries on exactly as it was.
		state.linear_velocity = _vel
		state.angular_velocity = Vector3(0, _spin, 0)

## A light barrier jumps away and the kart catches it again, so one blow comes as several small ones. They
## count as one: what BLOW ticks add up to is told once, at the end. Leaning on a wall is never a blow.
func _gather(push: float, other: Node3D, at: Vector3, into: Vector3) -> float:
	if _hit.is_empty():
		if other == null or push < TAP:
			return push
		_hit = [BLOW, 0.0, 0.0, null, at, into]
	_hit[0] -= 1
	_hit[1] += push
	if other and push > _hit[2]:
		_hit[2] = push
		_hit[3] = other
		_hit[4] = at
		_hit[5] = into
	if _hit[0] > 0:
		return minf(push, TAP)
	var all: float = _hit[1]
	if _hit[3] is BarrierBlock:
		_hit[3].struck(all, _hit[4], _hit[5])
	_hit = []
	return all
