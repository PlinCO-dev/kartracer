class_name GhostKart
extends Node3D
## A see-through kart that drives a recorded lap over again. Nothing can touch it, and it fades away close to the
## camera, so it never blocks the view.

const NEAR := 1.3
const FULL := 3.6                # metres from the camera
var tape: LapTape = null         # null: no ghost
var view := KartView.new()
var _k := KartPhysicsSolver.new()
var _v := 0.0
var _r := 0.0
var _kind := -1

func build(kind: int) -> void:
	if _kind < 0:
		add_child(view)
		view.build(kind)
		view.first_person(false)
	if kind != _kind:
		view.set_kind(kind)
		_k.setup(KartSpecs.all()[kind])
	_kind = kind

func tint(c: Color) -> void:
	view.set_ghost(false)
	view.tint = c
	view.set_ghost(true)

## t: seconds into the lap, below zero before it has begun.
func show_at(t: float, dt: float, eye: Vector3) -> void:
	visible = tape != null and t >= 0.0
	if not visible: return
	t = fmod(t, tape.time)
	var p := tape.at(t)
	var q := tape.at(minf(t + 0.1, tape.time))
	var d := Vector2(eye.x - p.x, eye.z - p.y).length()
	var show := smoothstep(NEAR, FULL, d)
	visible = show > 0.0
	if not visible: return
	view.fade(show)
	_k.px = p.x
	_k.py = p.y
	_k.yaw = p.z
	_k.wheel_a = p.w
	_k.o_px = p.x
	_k.o_py = p.y
	_k.o_yaw = p.z
	_k.o_wheel = p.w
	var v := Vector2(q.x - p.x, q.y - p.y).length() / 0.1
	var r := wrapf(q.z - p.z, -PI, PI) / 0.1
	if dt > 0.0:
		# The body leans with it: nothing of that is on the tape.
		_k.ax = lerpf(_k.ax, clampf((v - _v) / dt, -6.0, 4.0), minf(1.0, dt * 6.0))
		_v = v
		_r = lerpf(_r, r, minf(1.0, dt * 12.0))
		_k.ay = v * _r
		_k.throttle = clampf(_k.ax, 0.0, 1.0)
		_k.brake = clampf(-_k.ax * 0.3, 0.0, 1.0)
	_k.u = v
	_k.delta = p.w / _k._steer_ratio
	_k.spindles()
	for i in 4: _k.spin[i] = fmod(_k.spin[i] + v * dt / (KartView.RF if i < 2 else KartView.RR), TAU)
	if d > 13.0: view.pose_far(_k)
	else: view.pose(_k, dt, 0.0)
