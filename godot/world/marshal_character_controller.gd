class_name MarshalCharacterController
extends Node3D
## Stands, waits, looks and flags for a marshal: works out every joint of a humanoid Skeleton3D for each frame.
## Knows the bone names of Godot's humanoid profile, Mixamo and this game's own marshal, and takes proportions and
## rest pose from the skeleton, so any of them will do. Works in x forward (up-track), y up, z to the right.
##
## Tell it what to show with show_flag(), what there is to see with watch(), and call advance() for every frame.
## It answers with `stick`, `grip`, `tip_velocity` and `tip_spin` for whatever draws the flag.
## Tune it in scenes/marshal.tscn: every marshal is made from that scene.

signal flag_taken(kind: int)     # the hand is at the rack and has this one now

enum State { IDLE_WAITING, FETCHING, RAISING, FLAGGING }
enum Rest { SIDE, HIP, VEST, HEADSET }

@export_group("Standing")
@export var foot_apart := 0.24               ## Between the ankles, metres.
@export var foot_ahead := 0.12               ## One foot in front of the other, metres.
@export_range(0, 40) var toe_out := 17.0     ## Degrees.
@export_range(0, 30) var turned_to_traffic := 12.0  ## Hips and ribs against the feet, degrees.
@export_group("Weight shift")
@export var shift_every := Vector2(8, 18)    ## Shortest and longest wait, seconds.
@export var shift_time := Vector2(1.2, 1.8)  ## How long one takes, seconds.
@export_range(0.0, 0.05) var sway := 0.027   ## Hips off the middle, metres.
@export_range(0, 10) var hip_tilt := 4.0     ## Degrees, up on the side that carries.
@export_group("Breathing and fidgets")
@export var breaths := Vector2(14, 16)       ## A minute.
@export var fidget_every := Vector2(20, 45)  ## Seconds.
@export_group("Looking")
@export var look_radius := 32.0              ## How far off a kart is worth watching, metres.
@export var neck_speed := 8.0                ## Higher follows sooner.
@export var eye_speed := 14.0
@export_group("Flagging")
@export_range(0.25, 0.4) var raise_time := 0.32  ## Seconds from the side to up.
@export var fetch_time := 0.42               ## Seconds to the rack.
@export var wave_frequency := 1.0            ## Times the rate of the flag shown.
@export var wave_amplitude := Vector2(0.15, 0.055)  ## Of the hand, across and up, metres.
@export_range(0, 90) var stick_sweep := 66.0 ## Degrees to either side.
@export var tremor := 1.0                    ## Unsteadiness of an arm held out.
@export var ready_flag := 2                  ## In the hand while waiting, 0 for none.
@export_group("")
@export var random_seed := 0                 ## 0 for a different one each time.

const NAMES := {
	hips = ["Hips"], lumbar = ["Lumbar", "Spine"], chest = ["Chest", "Spine1"], thorax = ["Thorax", "UpperChest", "Spine2"],
	neck = ["Neck"], head = ["Head"],
	clav = ["Clavicle?", "*Shoulder"], upper = ["UpperArm?", "*UpperArm", "*Arm"], fore = ["ForeArm?", "*LowerArm", "*ForeArm"],
	hand = ["Hand?", "*Hand"], thigh = ["Thigh?", "*UpperLeg", "*UpLeg"], shank = ["Shank?", "*LowerLeg", "*Leg"], foot = ["Foot?", "*Foot"],
	eye = ["*Eye"]}
const TALL := 1.414              # shoulder height the places below are written for
const RACK := Vector3(-0.10, 0.90, 0.40)
const POLE := Vector3(-0.45, -1.0, 0.55)

var state := State.IDLE_WAITING
var held := 0                    # flag in the hand
var wanted := 0                  # flag to show, 0 for none
var waving := false
var urgency := 1.0
var rate := 0.9                  # waves a second
var board := false               # the other hand holds a board up
var track_side := 1.0            # +1: the track is on the marshal's right
var point_at := Vector3.INF      # world; the kart the flag is meant for
var phase := 0.0

var stick := Transform3D()       # y up the stick, origin where the hand holds it
var grip: Array[Transform3D] = [Transform3D(), Transform3D()]   # left, right
var cuff: Array[Vector3] = [Vector3.UP, Vector3.UP]             # wrist to elbow, in the frame of the grip
var tip_velocity := Vector3.ZERO     # of the end of the stick, world, m/s
var tip_spin := Vector3.ZERO         # angular acceleration of the stick, world, rad/s2
var stick_length := 1.2
var slide := 0.2                 # hand to the foot of the stick
var load_right := 0.5            # share of the weight on the right foot
var elbow := 0.0                 # bend of the flag arm, degrees
var gaze := Vector2.ZERO         # eyes: yaw to the left, pitch up
var facing := Vector2.ZERO       # head
var breath := 0.0                # 0 empty, 1 full

## Grip to wrist in the frame of the right grip. Rigs with hands of their own keep the default.
var wrist_offset := Vector3(0, 0, 0.08)
var turn_hands := true           # false: the hand bones just follow the forearm

var _rng := RandomNumberGenerator.new()
var _sk: Skeleton3D
var _to := Basis()               # from here to the skeleton's own axes
var _b := {}                     # role -> bone, limbs with 0 or 1 behind
var _par := PackedInt32Array()
var _rest_p := PackedVector3Array()
var _rest_q: Array[Quaternion] = []
var _d: Array[Quaternion] = []   # turned from rest
var _p := PackedVector3Array()
var _grow := PackedFloat32Array()
var _size := 1.0
var _len := {}
var _clock := 0.0
var _breath_at := 0.0
var _breath_len := 4.0
var _load := 1.0                 # -1 left, 1 right
var _load_from := 1.0
var _load_to := 1.0
var _shift := 1.0
var _shift_len := 1.5
var _next_shift := 5.0
var _next_fidget := 20.0
var _fidget_left := 0.0
var _rest := Rest.SIDE
var _off := Rest.SIDE
var _lead := -1.0                # the foot in front
var _brace := 0.0
var _lift := 0.0
var _wave := 0.0
var _go := 1.0
var _own_rate := 1.0
var _lag := Vector2.ZERO         # swing the shoulders and trunk have got to, and its speed
var _turn_v := Vector2.ZERO
var _seen := PackedVector3Array()
var _moves: Array[Dictionary] = [{}, {}]
var _hand: Array[Vector3] = [Vector3(0.04, 0.80, -0.30), Vector3(0.06, 0.79, 0.31)]
var _dir: Array[Vector3] = [Vector3.RIGHT, Vector3.RIGHT]
var _tip := Vector3.INF
var _axis := Vector3.ZERO
var _spin := Vector3.ZERO


## Finds the bones. Returns false if the skeleton is not a humanoid.
func setup(sk: Skeleton3D) -> bool:
	_sk = sk
	_b.clear()
	for role: String in NAMES:
		for k in 2:
			for pat: String in NAMES[role]:
				var one := not ("?" in pat or "*" in pat)
				var n := pat.replace("?", "LR"[k]).replace("*", ["Left", "Right"][k])
				var i := -1
				for pre: String in ["", "mixamorig_", "mixamorig:"]:
					if i < 0: i = sk.find_bone(pre + n)
				if i >= 0:
					_b[role if one else role + str(k)] = i
					break
	if not _b.has("thorax") and _b.has("chest"):
		_b.thorax = _b.chest
	for need in ["hips", "lumbar", "thorax", "neck", "head", "upper0", "upper1", "fore0", "fore1", "hand0", "hand1", "thigh0", "thigh1", "shank0", "shank1", "foot0", "foot1"]:
		if not _b.has(need):
			push_error("no bone for " + need)
			return false
	var right := sk.get_bone_global_rest(_b.upper1).origin - sk.get_bone_global_rest(_b.upper0).origin
	right = Vector3(right.x, 0, right.z).normalized()
	_to = Basis(Vector3.UP.cross(right), Vector3.UP, right)
	var back := _to.inverse()
	_par.clear()
	_rest_p.clear()
	_rest_q.clear()
	for i in sk.get_bone_count():
		var g := sk.get_bone_global_rest(i)
		_par.append(sk.get_bone_parent(i))
		_rest_p.append(back * g.origin)
		_rest_q.append((back * g.basis.orthonormalized()).get_rotation_quaternion())
	_d.resize(_par.size())
	_p.resize(_par.size())
	_grow.resize(_par.size())
	_size = _rest_p[_b.upper1].y / TALL
	for k in 2:
		for l in [["upper", "fore"], ["fore", "hand"], ["thigh", "shank"], ["shank", "foot"]]:
			_len[l[0] + str(k)] = _rest_p[_b[l[0] + str(k)]].distance_to(_rest_p[_b[l[1] + str(k)]])
	if random_seed:
		_rng.seed = random_seed
	else:
		_rng.randomize()
	# Nobody starts in step with anybody else.
	_clock = _rng.randf_range(0.0, 60.0)
	phase = _rng.randf_range(0.0, TAU)
	_own_rate = _rng.randf_range(0.93, 1.07)
	_breath_at = _rng.randf()
	_breath_len = 60.0 / _rng.randf_range(breaths.x, breaths.y)
	_load = [-1.0, 1.0][_rng.randi() % 2]
	_load_from = _load
	_load_to = _load
	_lead = [-1.0, 1.0][_rng.randi() % 2]
	_next_shift = _rng.randf_range(0.2, 1.0) * shift_every.y
	_next_fidget = _rng.randf_range(0.2, 1.0) * fidget_every.y
	_rest = [Rest.SIDE, Rest.HIP][_rng.randi() % 2]
	held = ready_flag
	return true

## kind 0 lowers the flag. waves: false holds it out still.
func show_flag(kind: int, waves := true, hurry := 1.0) -> void:
	wanted = kind
	waving = waves
	urgency = hurry

## Karts on their way here, world. Looks at the nearest and those with it, and up-track again once it is empty.
func watch(karts: PackedVector3Array) -> void:
	_seen = karts

func bone(role: String) -> Transform3D:
	var i: int = _b[role]
	return Transform3D(_to * Basis(_d[i] * _rest_q[i]), _to * _p[i])

## Only the clocks, for a marshal nobody can see.
func think(dt: float) -> void:
	_clock += dt
	_breath_at += dt / _breath_len
	if _breath_at >= 1.0:
		_breath_at = fmod(_breath_at, 1.0)
		_breath_len = 60.0 / _rng.randf_range(breaths.x, breaths.y)
	# In for two fifths of it, out for three.
	breath = 0.5 - 0.5 * cos(PI * (_breath_at / 0.4 if _breath_at < 0.4 else 1.0 + (_breath_at - 0.4) / 0.6))
	# Which flag is in the hand, and where the hand should be.
	var need := wanted if wanted > 0 else ready_flag
	var pose := "low"
	if held != need:
		pose = "rack"
		state = State.FETCHING
	elif wanted > 0:
		pose = "wave" if waving else "hold"
	_go_to(1, pose, fetch_time if pose == "rack" else raise_time if pose != "low" else 0.6)
	var there: float = _moves[1].t
	if state == State.FETCHING and pose == "rack" and there >= 1.0:
		held = need
		flag_taken.emit(held)
	elif pose != "rack":
		state = State.IDLE_WAITING if wanted == 0 else State.FLAGGING if there >= 1.0 else State.RAISING
	var up := pose in ["wave", "hold"]
	_lift = move_toward(_lift, 1.0 if up else 0.0, dt / raise_time)
	_brace = move_toward(_brace, 1.0 if up else 0.0, dt / (0.30 if up else 0.9))
	_wave = move_toward(_wave, 1.0 if pose == "wave" and there > 0.7 else 0.0, dt * 4.0)
	_go = move_toward(_go, urgency, dt * 1.5)
	phase = fmod(phase + dt * TAU * rate * wave_frequency * _own_rate * _go * maxf(_wave, 0.2), TAU)
	# Weight from one leg to the other, only while waiting.
	if _shift < 1.0:
		_shift = minf(1.0, _shift + dt / _shift_len)
		_load = lerpf(_load_from, _load_to, _ease(_shift))
	elif state == State.IDLE_WAITING:
		_next_shift -= dt
		if _next_shift <= 0.0:
			_next_shift = _rng.randf_range(shift_every.x, shift_every.y)
			_shift_len = _rng.randf_range(shift_time.x, shift_time.y)
			_load_from = _load
			_load_to = -signf(_load) * _rng.randf_range(0.94, 1.0)
			_shift = 0.0
			if _rng.randf() < 0.35:
				_rest = Rest.HIP if _rest == Rest.SIDE else Rest.SIDE
	# Now and then a hand to the vest or the headset.
	_fidget_left -= dt
	if state == State.IDLE_WAITING:
		_next_fidget -= dt
		if _next_fidget <= 0.0:
			_next_fidget = _rng.randf_range(fidget_every.x, fidget_every.y)
			_fidget_left = _rng.randf_range(1.6, 2.6)
			_off = [Rest.VEST, Rest.HEADSET][_rng.randi() % 2]
	else:
		_fidget_left = 0.0
	if _fidget_left <= 0.0:
		_off = Rest.SIDE if _lift > 0.0 else _rest
	_go_to(0, "board" if board and up else str(_off), 0.55 if not up else 0.35)
	for m in _moves:
		m.t = minf(1.0, m.t + dt / m.time)

static func _ease(t: float) -> float:
	return t * t * t * (t * (t * 6.0 - 15.0) + 10.0)

func _go_to(k: int, pose: String, time: float) -> void:
	if _moves[k].get("pose") != pose:
		_moves[k] = {pose = pose, t = 1.0 if _moves[k].is_empty() else 0.0, time = time, from = _hand[k], dir = _dir[k], slide = slide}

## One frame.
func advance(dt: float) -> void:
	think(dt)
	_look(dt)
	# The trunk swings after the hand, and past it.
	var s1 := sin(phase)
	var s2 := sin(phase * 2.0)
	var wide := _wave * lerpf(0.70, 1.0, clampf(_go, 0.0, 1.0))
	var h := minf(dt, 0.05)
	_lag.y += (90.0 * (s1 * wide - _lag.x) - 11.0 * _lag.y) * h
	_lag.x = clampf(_lag.x + _lag.y * h, -1.3, 1.3)
	_trunk()
	_legs()
	_reach_hands(s1, s2, wide)
	_write()
	_tell(dt)

func _look(dt: float) -> void:
	var here := global_position
	var near := look_radius
	var lead := Vector3.INF
	for q in _seen:
		if q.distance_to(here) < near:
			near = q.distance_to(here)
			lead = q
	# With nobody coming: up-track, with a glance about.
	var aim := Vector2(0.22 * sin(_clock * 0.31) + 0.10 * sin(_clock * 0.83), -0.03)
	if lead != Vector3.INF:
		var sum := Vector3.ZERO
		var n := 0
		for q in _seen:
			if q.distance_to(lead) < 5.0:
				sum += q
				n += 1
		var v := global_transform.affine_inverse() * (sum / n) - Vector3(0, 1.62 * _size, 0)
		aim = Vector2(clampf(atan2(-v.z, v.x), -1.45, 1.45), clampf(atan2(v.y, Vector2(v.x, v.z).length()), -0.6, 0.3))
	# Eyes first, as far as they turn; the head comes after them without overshooting.
	gaze = gaze.lerp(aim, 1.0 - exp(-dt * eye_speed))
	var left := minf(dt, 0.1)
	while left > 0.0:
		var h := minf(left, 0.02)
		_turn_v += ((gaze - facing) * neck_speed * neck_speed - _turn_v * 2.0 * neck_speed) * h
		facing += _turn_v * h
		left -= h
	facing = facing.clamp(Vector2(-1.25, -0.5), Vector2(1.25, 0.3))
	gaze = facing + (gaze - facing).clamp(Vector2(-0.45, -0.35), Vector2(0.45, 0.35))

func _yaw(a: float) -> Quaternion: return Quaternion(Vector3.UP, a)
func _roll(a: float) -> Quaternion: return Quaternion(Vector3.RIGHT, a)      # right side down
func _pitch(a: float) -> Quaternion: return Quaternion(Vector3.BACK, a)      # back

func _ankle(k: int) -> Vector3:
	var sd := 1.0 if k else -1.0
	var front := 1.0 if sd == _lead else -1.0
	var step := _ease(_brace) if front > 0.0 else 0.0
	var v := Vector3(front * foot_ahead / 2 + 0.07 * step, 0.0, sd * foot_apart / 2) * _size
	v = _yaw(-track_side * deg_to_rad(turned_to_traffic)) * v
	v.y = _rest_p[_b["foot" + str(k)]].y + (0.035 * sin(PI * _brace) if front > 0.0 else 0.0)
	return v

func _trunk() -> void:
	var w := _load * (1.0 - 0.6 * _ease(_brace))
	var s := _lag.x
	var hip: int = _b.hips
	_d[hip] = _yaw(-0.10 * s) * _roll(-deg_to_rad(hip_tilt) * w) * _pitch(-0.045)
	var at := _rest_p[hip] + Vector3(0.0, 0.0, sway * _size * w + 0.004 * sin(_clock * 0.9) + 0.030 * s)
	# As high as the legs allow: the one that carries almost straight, the other with a loose knee.
	var top := [0.0, 0.0]
	for k in 2:
		var n := str(k)
		var joint := at + _d[hip] * (_rest_p[_b["thigh" + n]] - _rest_p[hip])
		var foot := _ankle(k)
		var own := clampf(0.5 + 0.5 * w * (1.0 if k else -1.0), 0.0, 1.0)
		var long: float = (_len["thigh" + n] + _len["shank" + n]) * lerpf(0.985, 0.992, own)
		top[k] = foot.y + sqrt(long * long - (foot.x - joint.x) ** 2 - (foot.z - joint.z) ** 2) - (joint.y - at.y)
	at.y = -log(exp(-250.0 * (top[0] - at.y)) + exp(-250.0 * (top[1] - at.y))) / 250.0 + at.y - 0.006 * _ease(_brace)
	_p[hip] = at
	# A spine is not a post: in at the waist, round at the shoulders. The ribs lean over the leg that carries.
	var up := _ease(_lift)
	var turn := _yaw(-0.20 * s - track_side * 0.09 * up) * _roll(0.05 * s + deg_to_rad(2.4) * w) * _pitch(-0.075 - 0.03 * up + 0.014 * breath)
	_grow.fill(1.0)
	for i in _par.size():
		var a := _par[i]
		if a < 0:
			if i != hip:
				_d[i] = Quaternion.IDENTITY
				_p[i] = _rest_p[i]
			continue
		_d[i] = _d[a]
		if i == hip:
			continue
		_place(i)
		if i == _b.lumbar:
			_d[i] = _d[hip].slerp(turn, 0.5) * _pitch(0.05)
		elif i == _b.thorax:
			_d[i] = turn
			_grow[i] = 1.0 + 0.012 * breath
		elif i == _b.get("chest", -1):
			_d[i] = _d[_b.lumbar].slerp(turn, 0.6)
		elif i == _b.neck:
			_d[i] = turn.slerp(Quaternion.IDENTITY, 0.4) * _yaw(facing.x * 0.4) * _pitch(facing.y * 0.3 - 0.05)
		elif i == _b.head:
			_d[i] = _yaw(facing.x) * _pitch(facing.y)
		elif i == _b.get("eye0", -1) or i == _b.get("eye1", -1):
			_d[i] = _yaw(gaze.x) * _pitch(gaze.y)
	var mid := (_ankle(0).z + _ankle(1).z) / 2
	load_right = 0.5 + (_p[_b.hips].z * 0.4 + _p[_b.thorax].z * 0.35 + _p[_b.neck].z * 0.25 - mid) / absf(_ankle(1).z - _ankle(0).z)

func _place(i: int) -> void:
	var a := _par[i]
	_p[i] = _p[a] + _d[a] * (_rest_p[i] - _rest_p[a]) * _grow[a]

## Two bones from root to end. Returns the joint between them; the end is pulled in if out of reach.
static func joint(root: Vector3, end: Vector3, a: float, b: float, pole: Vector3) -> Vector3:
	var d := end - root
	var l := clampf(d.length(), absf(a - b) + 0.05, (a + b) * 0.995)
	d = d.normalized()
	var x := (a * a - b * b + l * l) / (2.0 * l)
	var side := (pole - d * pole.dot(d)).normalized()
	return root + d * x + side * sqrt(maxf(0.0, a * a - x * x))

## Axes of both bones: y towards the root, z the hinge. fold: which way the far end folds when it is straight.
static func _frames(root: Vector3, mid: Vector3, end: Vector3, fold: Vector3, bend: float) -> Array[Basis]:
	var a := (root - mid).normalized()
	var f := (end - mid).normalized()
	var x := (f - a * f.dot(a)) * bend
	if x.length_squared() < 1e-5:
		x = fold - a * fold.dot(a)
	x = x.normalized()
	var z := x.cross(a).normalized()
	var y := -f
	return [Basis(x, a, z), Basis(y.cross(z).normalized(), y, z)]

func _limb(roles: Array, k: int, root: Vector3, mid: Vector3, end: Vector3, bend: float) -> void:
	var i: int = _b[roles[0] + str(k)]
	var j: int = _b[roles[1] + str(k)]
	var e: int = _b[roles[2] + str(k)]
	var was := _frames(_rest_p[i], _rest_p[j], _rest_p[e], Vector3.RIGHT, bend)
	var now := _frames(root, mid, end, Vector3.RIGHT, bend)
	_d[i] = (now[0] * was[0].inverse()).orthonormalized().get_rotation_quaternion()
	_d[j] = (now[1] * was[1].inverse()).orthonormalized().get_rotation_quaternion()
	_p[i] = root
	_p[j] = mid
	_p[e] = end

func _legs() -> void:
	for k in 2:
		var n := str(k)
		var sd := 1.0 if k else -1.0
		var t: int = _b["thigh" + n]
		_place(t)
		var foot := _ankle(k)
		var turn := _yaw(-track_side * deg_to_rad(turned_to_traffic) - sd * deg_to_rad(toe_out))
		_limb(["thigh", "shank", "foot"], k, _p[t], joint(_p[t], foot, _len["thigh" + n], _len["shank" + n], turn * Vector3.RIGHT), foot, -1.0)
		_d[_b["foot" + n]] = turn

func _shoulder(k: int) -> Vector3:
	var t: int = _b.thorax
	return _p[t] + _d[t] * (_rest_p[_b["upper" + str(k)]] - _rest_p[t])

## Where a hand goes, how the stick lies in it, and how far up the stick it holds.
func _pose(k: int) -> Array:
	match _moves[k].pose:
		"rack": return [RACK * _size, Vector3(0.10, 1.0, 0.0), 0.10]
		"wave": return [Vector3(0.36, 1.34, 0.24) * _size, Vector3(0.30, 1.0, 0.0), 0.10]
		"hold":
			# Arm out and up, stick across it so that the cloth hangs open, all of it turned to the one it is for.
			var a := 0.0
			if point_at != Vector3.INF:
				var v := global_transform.affine_inverse() * point_at
				a = clampf(atan2(-v.z, v.x), -0.6, 0.6)
			var t := _clock * tremor
			var shake := Vector3(sin(t * 57.0) * 0.0011 + sin(t * 2.3) * 0.004, sin(t * 51.0 + 1.0) * 0.0012 + sin(t * 1.7) * 0.006, 0.0) * minf(tremor, 3.0)
			var from := Vector3(0.03, TALL, 0.20)
			return [(from + _yaw(a) * (Vector3(0.327, 0.455, 0.229) + shake)) * _size, _yaw(a) * Vector3(0.02 + shake.x * 2.0, 0.12 + shake.y * 2.0, 1.0), 0.10]
		"board": return [Vector3(0.36, 1.10, -0.26) * _size, Vector3.UP, 0.0]
		"low": return [_shoulder(1) + Vector3(0.060, -0.578, 0.095) * _size, Vector3(0.82, 0.50, 0.04 - 0.12 * track_side), 0.20]
	match int(_moves[k].pose):
		Rest.HIP: return [Vector3(0.075, 1.005, -0.215) * _size, Vector3(0.75, 0.25, 0.60), 0.0]
		Rest.VEST: return [Vector3(0.185, 1.235, -0.075) * _size + Vector3(0, 0.012 * sin(_clock * 7.0), 0), Vector3(0.0, 0.9, 0.5), 0.0]
		Rest.HEADSET: return [_p[_b.head] + _d[_b.head] * Vector3(0.05, 0.085, -0.165) * _size, Vector3(0.25, 1.0, 0.1), 0.0]
	return [_shoulder(0) + Vector3(0.050, -0.612, -0.085) * _size, Vector3(1.0, 0.0, 0.05), 0.0]

func _reach_hands(s1: float, s2: float, wide: float) -> void:
	for k in 2:
		var m := _moves[k]
		var go := _pose(k)
		var t := _ease(m.t)
		var sd := 1.0 if k else -1.0
		# Out round the body, not through it.
		_hand[k] = m.from.lerp(go[0], t) + Vector3(0.05, 0.0, 0.09 * sd) * sin(PI * t) * _size
		var a: Vector3 = m.dir.normalized()
		var b: Vector3 = go[1].normalized()
		_dir[k] = a.slerp(b, t).normalized() if a.dot(b) > -0.98 else (a.lerp(b, t) + Vector3(0, 0.1, 0)).normalized()
		if k: slide = lerpf(m.slide, go[2], t)
		var hand := _hand[k]
		var y := _dir[k]
		if k and wide > 0.0:
			# A figure of eight: once across for every twice up and down.
			hand += Vector3(0.05 * s2, -wave_amplitude.y * s2, wave_amplitude.x * s1) * wide * _size
			y = y.rotated(Vector3.RIGHT, deg_to_rad(stick_sweep) * s1 * wide).rotated(Vector3.BACK, -deg_to_rad(20.0) * s2 * wide)
		_arm(k, hand, y)

func _arm(k: int, hand: Vector3, y: Vector3) -> void:
	var n := str(k)
	var sd := 1.0 if k else -1.0
	var u: int = _b["upper" + n]
	if _b.has("clav" + n):
		var c: int = _b["clav" + n]
		_place(c)
		# A raised arm takes the shoulder up with it, and so does a full chest.
		_d[c] = _d[_par[c]] * _roll(-sd * (0.26 * smoothstep(0.95, 1.6, hand.y / _size) + 0.020 * breath))
	_place(u)
	var z := _p[u] - hand
	z = (z - y * z.dot(y)).normalized()
	var hold := Basis(y.cross(z), y, z)
	var off := Vector3(wrist_offset.x * sd, wrist_offset.y, wrist_offset.z)
	var wrist := hand + hold * off
	var mid := joint(_p[u], wrist, _len["upper" + n], _len["fore" + n], Vector3(POLE.x, POLE.y, POLE.z * sd))
	var end: Vector3 = mid + (wrist - mid).normalized() * _len["fore" + n]
	_limb(["upper", "fore", "hand"], k, _p[u], mid, end, 1.0)
	if turn_hands:
		# At rest the palm is down: thumb forward, fingers away from the body.
		var flat := Basis(Vector3.RIGHT.cross(Vector3(0, 0, -sd)), Vector3.RIGHT, Vector3(0, 0, -sd))
		_d[_b["hand" + n]] = (hold * flat.inverse()).orthonormalized().get_rotation_quaternion()
	else:
		_d[_b["hand" + n]] = _d[_b["fore" + n]]
	grip[k] = Transform3D(hold, hand + end - wrist)
	cuff[k] = hold.inverse() * (mid - end).normalized()
	if k:
		elbow = 180.0 - rad_to_deg((_p[u] - mid).angle_to(end - mid))

## Everything not worked out above goes along with the bone it hangs on.
func _write() -> void:
	var mine := {}
	for r in _b: mine[_b[r]] = true
	for i in _par.size():
		var a := _par[i]
		if a >= 0 and not mine.has(i):
			_d[i] = _d[a]
			_place(i)
		var q := (_to * Basis(_d[i] * _rest_q[i])).get_rotation_quaternion()
		if a < 0:
			_sk.set_bone_pose_position(i, _to * _p[i])
			_sk.set_bone_pose_rotation(i, q)
			_sk.set_bone_pose_scale(i, Vector3.ONE)
			continue
		var pq := (_to * Basis(_d[a] * _rest_q[a])).get_rotation_quaternion()
		_sk.set_bone_pose_rotation(i, (pq.inverse() * q).normalized())
		if i == _b.hips:
			_sk.set_bone_pose_position(i, pq.inverse() * (_to * (_p[i] - _p[a])))
		_sk.set_bone_pose_scale(i, Vector3.ONE * _grow[i] / _grow[a])

func _tell(dt: float) -> void:
	stick = grip[1]
	var g := global_transform
	var axis := (g.basis * stick.basis.y).normalized()
	var tip := g * stick.origin + axis * (stick_length - slide)
	if _tip != Vector3.INF and dt > 1e-5:
		tip_velocity = (tip - _tip) / dt
		var spin := _axis.cross(axis) / dt
		tip_spin = (spin - _spin) / dt
		_spin = spin
	_tip = tip
	_axis = axis
