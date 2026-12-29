class_name AiWallRecovery
extends Node3D
## Keeps a rival off the walls and gets it going again after a hit. Two feelers look ahead and out;
## after a scrape it steers away on part throttle, and if it is stuck it backs off for a moment.

const REACH := 1.8
var body: KartContactSolver
var wall_scrape_timer := 0.0
var last_wall_normal := Vector3.ZERO     # points into the wall
var _stuck := 0.0
var _reverse := 0.0
var _feelers: Array[RayCast3D] = []

func setup(b: KartContactSolver) -> void:
	body = b
	b.add_child(self)
	position = Vector3(0.55, 0.2, 0)
	for s: float in [-1.0, 1.0]:
		var r := RayCast3D.new()
		var a := deg_to_rad(28.0) * s
		r.position.z = 0.42 * s
		r.target_position = Vector3(cos(a), 0, sin(a)) * REACH
		r.collision_mask = KartContactSolver.LAYER_PRIMARY_BARRIER | KartContactSolver.LAYER_SECONDARY_OBSTACLE
		r.enabled = false                # cast by hand, once per decision
		add_child(r)
		_feelers.append(r)
	b.barrier_impact.connect(func(imp: float, slide: float, _m: String, _p: Vector3, n: Vector3) -> void:
		if slide > 0.5 or imp > 50.0:
			wall_scrape_timer = 0.35
			last_wall_normal = n)

func adjust(d: AiDriver, dt: float) -> void:
	var k := body.solver
	if _reverse > 0.0:
		_reverse -= dt
		d.throttle = -0.6
		d.brake = 0.0
		d.steer = _away() * -0.85
		return
	var most := KartInputProvider.max_steer(k)
	for i in 2:
		var r := _feelers[i]
		r.force_raycast_update()
		if r.is_colliding():
			var near := 1.0 - r.global_position.distance_to(r.get_collision_point()) / REACH
			# Only what the kart is actually heading into; running beside a wall is normal here.
			var into := clampf(-r.get_collision_normal().dot(body.global_basis.x) * 2.0, 0.0, 1.0)
			d.steer += (1.0 if i == 0 else -1.0) * near * into * 0.6 * most
	wall_scrape_timer = maxf(0.0, wall_scrape_timer - dt)
	if wall_scrape_timer > 0.0:
		d.steer = _away() * 0.85 * most
		d.throttle = minf(d.throttle, 0.55)
	d.steer = clampf(d.steer, -1.0, 1.0)
	_stuck = _stuck + dt if k.speed() < 0.8 and not body.hold and (wall_scrape_timer > 0.0 or d.throttle > 0.2) else 0.0
	if _stuck > 0.6:
		_stuck = 0.0
		_reverse = 0.75

## Steering is positive to the right here, so a wall on the right means steer left.
func _away() -> float:
	var s := signf(body.global_basis.z.dot(last_wall_normal))
	return -s if s != 0.0 else 1.0
