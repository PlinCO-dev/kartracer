class_name KartPhysicsSolver
extends RefCounted
## Racing kart physics at a fixed 240 Hz. No engine physics bodies, no suspension, no nodes.
##
##   Chassis   Front and rear frame halves roll separately and are joined by a torsion spring and
##             damper. The tyres are the only other springs. Each contact can push but never pull,
##             so a wheel that runs out of load really leaves the floor.
##   Steering  Caster and scrub radius move the front contact patches up and down as the wheels
##             turn. Through the frame that unloads and lifts the inside rear tyre.
##   Rear      One solid axle: a single spin state shared by both rear tyres, no differential.
##   Tyres     Magic Formula with combined slip, load sensitivity and surface temperature.
##   Drive     Electric motor, or a two-stroke crank behind a centrifugal clutch, through a chain.
##   Brake     One hydraulic disc on the rear axle. Too much pressure locks both rear tyres.
##   Drift     A KartSetupResource of the DRIFT_SLEEVE kind swaps the rear tyres for plastic sleeves with a flat
##             friction curve, adds lock, front discs, a handbrake and a motor with a limiter. The slide itself is
##             nothing but these forces: no yaw rate or angle is ever set by hand. One thing is help, and can be
##             switched off in the setup: line_help pulls the way the kart travels into the corner it is steered at.
##
## Axes: x forward, y to the driver's right, yaw positive turning right. World: (px, py) metres.
## Everything is allocated in setup(); stepping allocates nothing.

const HZ := 240.0
const H := 1.0 / HZ
const MAX_DELTA := 0.05
const G := 9.81
const FL := 0
const FR := 1
const RL := 2
const RR := 3
const MF_C := 1.40
const T_AMB := 24.0
const T_START := 55.0      # out of the tyre warmers
const T_OPT := 78.0

# Controls, written by the owner each frame.
var steer := 0.0        # -1 left .. 1 right
var throttle := 0.0
var brake := 0.0
var handbrake := 0.0    # rear axle alone, on karts that have one
var own_hands := false  # a real racing wheel: nobody turns it into a slide but the player
var lean_y := 0.0       # driver torso offset, metres to the right
var lean_x := 0.0       # and forward

var arm_grip := 1.0     # share of arm stiffness on the wheel; drops while one hand re-grips

const LOCK := 1.7453293         # 100 degrees of wheel to the stop, either way
var lock_a := LOCK              # and on this kart: on the drift kart more turning angle takes more wheel
const COLUMN_I := 0.036         # wheel, column and front wheels seen from the rim, kg m2
const ARM_K := 62.0             # N m per radian the arms put up
const ARM_C := 1.75
const HAND_SLOW := 6.1086524   # fastest the arms turn the wheel: 350 degrees a second at 0 % steering
const HAND_FAST := 7.8539816   # and 450 at 100 %
const ARM_A := 110.0           # and how hard, rad/s2: about 0.07 s from still to full speed
const ARM_W := 24.0            # how briskly they start and stop that movement, rad/s, critically damped

# Steering column.
var wheel_a := 0.0
var wheel_v := 0.0
var arm_target := 0.0
var arm_v := 0.0
var column_torque := 0.0
var kick := 0.0
var _hold := 0.0
var _jolt := 0.0
var _way := 0.0
var _steer_ratio := 4.0

# Feel dials, 0 to 100. At 50 they leave the tyre model alone. Grip above 50 adds rubber and then
# holds the kart to the path its wheels point along, until at 100 it cannot slide at all.
var steering_pct := 50.0
var grip_pct := 50.0
var hold_on := 0.0       # 0 pure tyres, 1 no slide
var lat_max := 1.78      # what the kart can corner at, g
var response := 1.0      # speed of every steering reaction, 1 at 50 %
var _mu_scale := 1.0
var _rubber := 1.0       # grip of this kart's tyres against the usual ones
var _jack_on := 1.0
var _touch := 0.0        # time left since the last barrier contact
var _side := 0.0         # cornering force supplied by the hold, m/s2

func set_feel(steering: float, grip_value: float) -> void:
	steering_pct = clampf(steering, 0.0, 100.0)
	grip_pct = clampf(grip_value, 0.0, 100.0)
	response = pow(2.0, (steering_pct - 50.0) / 50.0)
	hold_on = clampf((grip_pct - 50.0) / 50.0, 0.0, 1.0)
	_mu_scale = lerpf(0.45, 1.0, grip_pct / 50.0) if grip_pct < 50.0 else 1.0 + 0.4 * hold_on
	lat_max = (1.78 * _mu_scale if grip_pct < 50.0 else lerpf(1.78, 2.9, hold_on)) * _rubber

## Drift kart: hard plastic sleeves over the rear tyres. They let go at a few degrees, then slide with the same
## friction at any speed, and heat does nothing for them.
const SLEEVE_FLOOR := 0.975    # grip of the hall's sealed concrete, where that friction is measured
const HANDS := 0.09            # seconds the hands are late
# How the assisted slide moves. Measured from the Battle Aero video: the nose turns at 30 degrees a second most of the
# time and hardly ever above 120, a slide is held for seconds, and the tail takes about two seconds from side to side.
const SWING := 0.92            # radians of slide that full steering and full throttle ask for, with LOCKS of turning angle
const LOCKS := 0.87266463      # 50 degrees
const BITE := 0.15              # share of the steering that corners without a slide,
const GRIPS := 0.05            # and the slip of the sleeves that takes, radians
const COAST := 0.62            # share of that left with the foot off
const OUT := 1.5              # how fast the tail goes out, rad/s,
const EASE := 1.4             # comes in when steered gently the other way,
const FLICK := 2.3             # and swings with a hard flick or the handbrake
const GLIDE := 1.3             # seconds a slide takes to die away by itself with the wheel let go, on the throttle,
const SETTLE := 0.9            # and off it
const CORNER := 12.5           # m/s2 of cornering that full steering asks for at most; below that it is a fixed radius
const DRIFT_ON := 3.0          # m/s2 the line help may take out of a bend when the wheel is let go: the kart glides on
const BRAKES_OFF := 0.75        # share of the line help that the brakes take away
const FLOW := 7.0              # how briskly the tail starts and stops moving, rad/s
const HOLD := 5.0              # and how closely the front tyres keep it there, rad/s
var sleeves := false

## 100 is the venue setting, a 21.5 s perfect lap of Home Twelve. Torque off the line rises more gently
## than power, up to what a full race motor or an open engine gives.
var power_pct := 100.0
const DRIFT_DIAL := [50.0, 200.0, 5.0]      # least, most, step
var drift_power := 100.0
var drift_grip := 100.0
var _hold_on_dial := 1.0
var _swing := SWING
var torque_limit := 1.0  # race control can halve this

## The two dials of drift mode, 100 % as the setup has it. Power is torque and, less so, wheelspin; grip is how hard the
## sleeves hold and how hard the kart pulls into a corner.
func set_drift(power: float, hold: float) -> void:
	drift_power = clampf(power, DRIFT_DIAL[0], DRIFT_DIAL[1])
	drift_grip = clampf(hold, DRIFT_DIAL[0], DRIFT_DIAL[1])
	# More rubber also scrubs off more speed, so above 100 % it grows less than the pull into the corner does.
	_hold_on_dial = pow(drift_grip * 0.01, 0.5 if drift_grip > 100.0 else 1.0)
	set_power(power_pct)

func set_power(pct: float) -> void:
	power_pct = clampf(pct, 50.0, 500.0)
	if spec.is_empty():
		return
	var p := power_pct * 0.01
	if sleeves:
		# The setup's own limiter says how strong it is at the average dial.
		p = power_pct / float(KartSpecs.TIERS.average.power) * drift_power * 0.01
		_pw = spec.motor_power * p
		_tq = spec.motor_torque * p
		_mu_f = spec.mu * spec.front_grip * _hold_on_dial
		return
	if _kind == KartSpecs.ELECTRIC:
		_pw = spec.motor_power * p
		_tq = minf(spec.motor_torque * pow(p, 0.4), spec.get("torque_max", 30.0))
	else:
		_pw = spec.max_power * p
		_tq = 20.0
		# Intake restrictor: full torque low down, then no more than the power it lets through.
		_curve = PackedFloat64Array(KartSpecs.TORQUE_125)
		for i in range(1, _curve.size()):
			_curve[i] = minf(_curve[i], _pw / (i * 1000.0 * TAU / 60.0))

# Body state.
var px := 0.0
var py := 0.0
var yaw := 0.0
var u := 0.0            # forward speed
var v := 0.0            # speed to the right
var r := 0.0            # yaw rate
var heave := 0.0
var heave_v := 0.0
var pitch := 0.0        # nose down
var pitch_v := 0.0
var roll_f := 0.0       # front frame, right side down
var roll_fv := 0.0
var roll_r := 0.0       # rear frame
var roll_rv := 0.0
var axle_w := 0.0       # rear axle speed, rad/s
var engine_w := 0.0     # motor or crank speed, rad/s
var delta := 0.0        # angle one wheel on the centreline would need for the same turn

# Per wheel: FL FR RL RR.
var load := PackedFloat64Array([0, 0, 0, 0])
var gap := PackedFloat64Array([0, 0, 0, 0])      # daylight under the tyre, metres
var temp := PackedFloat64Array([T_AMB, T_AMB, T_AMB, T_AMB])
var slip := PackedFloat64Array([0, 0, 0, 0])     # combined slip, 1 = peak grip
var slip_raw := PackedFloat64Array([0, 0, 0, 0]) # |(slip ratio, slip angle)|, for sound
var wheel_w := PackedFloat64Array([0, 0, 0, 0])  # rad/s
var surface := PackedInt32Array([0, 0, 0, 0])    # surface ID under each tyre
var fx := PackedFloat64Array([0, 0, 0, 0])
var fy := PackedFloat64Array([0, 0, 0, 0])
var grip := PackedFloat64Array([1, 1, 1, 1])
var angle := PackedFloat64Array([0, 0, 0, 0])
var spin := PackedFloat64Array([0, 0, 0, 0])     # wheel rotation for display

# Readouts.
var ax := 0.0
var ay := 0.0
var steer_torque := 0.0
var drive_torque := 0.0
var clutch_slip := 0.0
var locked := false
var hit := 0.0          # strongest barrier impact since last read, m/s
var hit_x := 0.0
var hit_y := 0.0
var rub := 0.0          # sliding speed along the barrier
var steps := 0
var track_i := 0        # nearest centreline sample
var track_n := 0.0      # metres right of the centreline

# Previous step, for smooth drawing between steps.
var o_px := 0.0
var o_py := 0.0
var o_yaw := 0.0
var o_wheel := 0.0
var alpha := 0.0

var spec: Dictionary
var track: TrackData
var use_flex := true     # switches used by the tests
var use_jacking := true
var use_heat := true
var own_walls := true    # false when the engine's physics handles contact (KartContactSolver)

# Constants copied out of the spec so that stepping never touches a Dictionary.
var _m := 0.0
var _mt := 0.0
var _a := 0.0
var _b := 0.0
var _h := 0.0
var _ht := 0.0
var _izz := 0.0
var _ixf := 0.0
var _ixr := 0.0
var _iyy := 0.0
var _kt := 0.0
var _ct := 0.0
var _kf := 0.0
var _cf := 0.0
var _jack := 0.0
var _jack0 := 0.0
var _smax := 0.0
var _acker := 0.0        # half the front track over the wheelbase
var _rf := 0.0
var _rr := 0.0
var _mu := 0.0
var _mu_f := 0.0
var _ls := 0.0
var _ap := 0.0
var _ap_f := 0.0
var _kp := 0.0
var _iax := 0.0
var _bmax := 0.0
var _cda := 0.0
var _crr := 0.0
var _kind := 0
var _tq := 0.0
var _pw := 0.0
var _wmax := 0.0
var _je := 0.0
var _ratio := 0.0
var _regen := 0.0
var _eff := 0.0
var _idle := 0.0
var _lim := 0.0
var _con := 0.0
var _cmax := 0.0
var _d0 := 0.0
var _d1 := 0.0
var _mfb := 0.0
var _bind := 1.0
var _n0 := 0.0
var _curve := PackedFloat64Array()
var _trail := 0.044
var _assist := 0.0
var _heat := true
var _smu := 0.0          # sleeves: sliding friction, the little more before they let go, and the slip where they do
var _shold := 1.0
var _sslip := 0.06
var _bfront := 0.0
var _hmax := 0.0
var _revs := 1.0
var _ramp := 0.0
var _trim := 0.0         # the hands' correction by feel, radians
var _aim := 0.0          # the slide the driver is holding, radians, and how fast it is moving
var _aim_v := 0.0
var _guide := 0.0        # most the line help may do, what it is doing, and the cornering of the tyres alone, m/s2
var _lead := 0.0
var _radius := 4.5       # of a corner at full lock, m
var _bends := 0.0
var _rear := 0.0         # side force of the sleeves as the driver feels it in the seat, N
var _felt := 0.0         # side force of the front tyres across the kart, without that of their brakes
var _gas := 0.0          # where the motor controller has got to
var _pedal := PackedFloat64Array()
var _x := PackedFloat64Array([0, 0, 0, 0])
var _y := PackedFloat64Array([0, 0, 0, 0])
var _sag := PackedFloat64Array([0, 0, 0, 0])
var _bx := PackedFloat64Array()
var _by := PackedFloat64Array()
var _acc := 0.0
var _tfx := 0.0
var _tfy := 0.0
var _slope := 0.0
var _k := PackedFloat64Array([0, 0, 0, 0])

func setup(s: Dictionary, t: TrackData = null) -> void:
	spec = s
	track = t
	sleeves = s.get("sleeves", false)
	_trail = s.get("trail", 0.044)
	_assist = s.get("assist", 0.0)
	_guide = s.get("line_help", 0.0)
	_heat = s.get("heat", true)
	_smu = s.get("sleeve_mu", 0.4)
	_shold = s.get("sleeve_hold", 1.0)
	_sslip = s.get("sleeve_slip", 0.06)
	_bfront = s.get("brake_front", 0.0)
	_hmax = s.get("hand_max", 0.0)
	_revs = s.get("revs", 1.0)
	_ramp = s.get("ramp", 0.0)
	_pedal = s.get("pedal", PackedFloat64Array())
	_m = s.mass_kart + s.mass_driver
	_mt = s.mass_torso
	_b = s.wheelbase * s.front_share
	_a = s.wheelbase - _b
	_h = s.cg_h
	_ht = s.torso_h
	_izz = s.izz
	_ixf = s.ixx_f
	_ixr = s.ixx_r
	_iyy = s.iyy
	_kt = s.tyre_k
	_ct = s.tyre_c
	_kf = s.frame_k
	_cf = s.frame_c
	# Contact patch height change per radian of steer: outside wheel up, inside wheel down.
	_jack = s.scrub * sin(s.caster)
	_jack0 = s.scrub * sin(s.kpi)
	_smax = s.steer_max
	lock_a = LOCK * _smax / LOCKS if sleeves else LOCK
	_steer_ratio = lock_a / _smax
	# More turning angle: a tighter corner, and a slide that can be held further out.
	_radius = s.get("radius", 4.5) * sqrt(tan(LOCKS) / tan(_smax))
	_swing = SWING * _smax / LOCKS
	_acker = s.track_f * 0.5 / s.wheelbase * s.get("ackermann", 1.0)
	_rf = s.r_f
	_rr = s.r_r
	_mu = s.mu
	_mu_f = s.mu * s.front_grip
	_rubber = s.mu / 2.45
	set_feel(steering_pct, grip_pct)
	_ls = s.load_sens
	_ap = s.alpha_p
	_ap_f = s.alpha_p_f
	_kp = s.kappa_p
	_bmax = s.brake_max
	_cda = 0.5 * 1.2 * s.cda
	_crr = s.roll_res
	_kind = s.kind
	_ratio = s.ratio
	_eff = s.eff
	_iax = s.axle_i
	if _kind == KartSpecs.ELECTRIC:
		_wmax = s.motor_rpm * TAU / 60.0
		_je = s.motor_j
		_regen = s.regen
	else:
		_je = s.engine_j
		_idle = s.idle * TAU / 60.0
		_lim = s.limit * TAU / 60.0
		_con = s.clutch_on * TAU / 60.0
		_cmax = s.clutch_max
		_d0 = s.drag0
		_d1 = s.drag1
	set_power(power_pct)
	_bind = s.axle_bind
	_mfb = tan(PI / (2.0 * MF_C))
	_n0 = _m * G * 0.25
	_x[FL] = _a
	_x[FR] = _a
	_x[RL] = -_b
	_x[RR] = -_b
	_y[FL] = -s.track_f * 0.5
	_y[FR] = s.track_f * 0.5
	_y[RL] = -s.track_r * 0.5
	_y[RR] = s.track_r * 0.5
	var nf := _m * G * _b / (_a + _b) * 0.5
	var nr := _m * G * _a / (_a + _b) * 0.5
	_sag[FL] = nf / _kt
	_sag[FR] = nf / _kt
	_sag[RL] = nr / _kt
	_sag[RR] = nr / _kt
	# Points on the bodywork that can meet a barrier.
	_bx = PackedFloat64Array()
	_by = PackedFloat64Array()
	for p: Array in s.outline:
		_bx.append_array([p[0], p[0]])
		_by.append_array([-p[1], p[1]])

## Another setup on the kart while it is moving: nothing of its motion is lost.
func swap(s: Dictionary) -> void:
	var was := [u, v, r, heave, pitch, roll_f, roll_r, axle_w, wheel_a / _steer_ratio]
	setup(s, track)
	heave = was[3]
	pitch = was[4]
	roll_f = was[5]
	roll_r = was[6]
	axle_w = was[7]
	engine_w = axle_w * _ratio
	wheel_a = clampf(was[8] * _steer_ratio, -lock_a, lock_a)
	o_wheel = wheel_a
	arm_target = wheel_a

func place(x: float, y: float, heading: float, speed := 0.0) -> void:
	px = x
	py = y
	yaw = heading
	o_px = x
	o_py = y
	o_yaw = heading
	u = speed
	v = 0.0
	r = 0.0
	heave = 0.0
	heave_v = 0.0
	pitch = 0.0
	pitch_v = 0.0
	roll_f = 0.0
	roll_fv = 0.0
	roll_r = 0.0
	roll_rv = 0.0
	delta = 0.0
	wheel_a = 0.0
	wheel_v = 0.0
	arm_target = 0.0
	arm_v = 0.0
	steer_torque = 0.0
	_hold = 0.0
	_jolt = 0.0
	_gas = 0.0
	_trim = 0.0
	_aim = 0.0
	_aim_v = 0.0
	_bends = 0.0
	_lead = 0.0
	_rear = 0.0
	axle_w = speed / _rr
	engine_w = axle_w * _ratio
	if _kind == KartSpecs.TWO_STROKE:
		engine_w = maxf(engine_w, _idle)
	_acc = 0.0
	hit = 0.0
	for i in 4:
		load[i] = _sag[i] * _kt
		slip[i] = 0.0
		temp[i] = T_START
	if track:
		track_i = track.nearest(px, py)

## Advance by one rendered frame. Long frames are clamped so that a stall slows time instead of
## throwing the kart; the remainder carries over so 30, 60 and 144 fps all run the same steps.
func advance(dt: float) -> void:
	_acc += clampf(dt, 0.0, MAX_DELTA)
	while _acc >= H:
		_acc -= H
		o_px = px
		o_py = py
		o_yaw = yaw
		o_wheel = wheel_a
		step()
	alpha = _acc / H

func speed() -> float:
	return sqrt(u * u + v * v)

## Most drive torque available at the present revs, N·m.
func full_torque() -> float:
	return maxf(1.0, minf(_tq, _pw / maxf(absf(engine_w), 1.0)))

func rpm() -> float:
	return engine_w * 60.0 / TAU

## Steering wheel, column and direct linkage. No power assistance: whatever the front tyres and the
## floor do comes back up the column, and the driver's arms are the only spring and damper there.
func _column() -> void:
	var want := _drift_hands() if sleeves and not own_hands and _assist > 0.0 else clampf(steer, -1.0, 1.0) * lock_a
	# The arms ease into a movement, run at a human top speed, and ease out of it.
	var top := lerpf(HAND_SLOW, HAND_FAST, steering_pct * 0.01)
	var brisk := ARM_W
	var hard := ARM_A
	if sleeves:
		# A drifter lets the wheel run through the hands.
		top *= 2.5
		hard *= 3.0
		brisk *= 1.6
	var was := arm_v
	arm_v = clampf(arm_v + clampf(brisk * brisk * (want - arm_target) - 2.0 * brisk * arm_v, -hard, hard) * H, -top, top)
	arm_target += arm_v * H
	var sat := steer_torque / _steer_ratio
	# Kicks: front tyres on ridges, joints and rough paint. Phase follows distance, so a kerb
	# hammers faster the faster it is crossed.
	_way += u * H
	kick = 0.0
	for i in 2:
		if load[i] <= 0.0:
			continue
		var amp := 0.35
		if surface[i] == 2:
			amp = 21.0
		elif surface[i] == 3:
			amp = 0.9
		elif surface[i] == 4:
			amp = 5.0
		var sg := -1.0 if i == FL else 1.0
		kick += sg * amp * minf(load[i] / 400.0, 1.6) * clampf(absf(u) / 5.0, 0.0, 1.0) * (0.55 * sin(_way * 11.4 + i * 2.1) + 0.35 * sin(_way * 17.3 + i) + 0.5 * sin(_way * TAU / 0.14))
	kick += _jolt
	_jolt *= 0.90
	# Muscles learn the steady load within a tenth of a second; anything faster gets through.
	_hold += (-sat - _hold) * (H / 0.09)
	var k := ARM_K * arm_grip
	column_torque = k * (arm_target - wheel_a) - ARM_C * arm_grip * (wheel_v - arm_v) + COLUMN_I * arm_grip * (arm_v - was) / H + _hold + sat + kick
	wheel_v += column_torque / COLUMN_I * H
	wheel_a += wheel_v * H
	if absf(wheel_a) > lock_a:
		wheel_a = signf(wheel_a) * lock_a
		wheel_v *= -0.2
	delta = wheel_a / _steer_ratio

## Where the tail is meant to be. The steering moves it, never at once: a slide builds, is held, and dies away slowly
## when the wheel is let go. A little the other way only draws it in. It takes a hard flick, or the handbrake, to throw
## the kart across.
func _slide_aim(ask: float) -> void:
	var gas := clampf(throttle, 0.0, 1.0)
	var hard := maxf(smoothstep(0.55, 0.9, absf(ask)), handbrake)
	# The first few degrees of steering corner on what the sleeves hold, the rest asks for a slide.
	var far := pow(clampf((absf(ask) - BITE) / (1.0 - BITE), 0.0, 1.0), 0.6)
	var goal := signf(ask) * (GRIPS * minf(absf(ask) / BITE, 1.0) + (_swing - GRIPS) * far * lerpf(COAST, 1.0, gas))
	# On the handbrake a half turn of the wheel is enough to throw the tail right out.
	goal = lerpf(goal, signf(ask) * _swing * 1.1 * smoothstep(0.03, 0.5, absf(ask)), handbrake)
	var fast := 0.0
	var idle := absf(_aim) / lerpf(SETTLE, GLIDE, minf(gas * 1.5, 1.0)) + 0.10
	if ask * _aim < 0.0:
		fast = lerpf(EASE, FLICK, hard)
	elif absf(goal) > absf(_aim):
		fast = lerpf(OUT, FLICK, handbrake)
	# Wound on less than the slide needs, or not at all, the tail drifts back on its own.
	fast = lerpf(idle, maxf(fast, idle), smoothstep(0.02, 0.25, absf(ask)))
	var want := clampf((goal - _aim) * FLOW * 0.5, -fast, fast)
	_aim_v += (want - _aim_v) * minf(1.0, FLOW * 2.0 * H)
	_aim += _aim_v * H

## The cornering that full lock asks for at this speed, m/s2.
func full_lock() -> float:
	var sp := speed()
	return minf(sp * sp / _radius, CORNER * drift_grip * 0.01)

## The line help: a slide that still drives into the corner. Sleeves alone only follow a bend once the tail has come round,
## and then run wide. This pulls the way the kart travels, not its nose, round the radius the steering asks for, at once
## and for as long as the wheel is held. Full lock holds the same radius at any speed up to where CORNER is reached, so
## without the brake the kart meets the inside of the corner. The brake and the handbrake let go of it: then it slides on
## wide. Wheel let go, it glides on nearly straight, tail still out.
func _keep_line() -> void:
	var sp := speed()
	if sp < 1.0:
		_lead = 0.0
		return
	_bends += ((u * ay - v * ax) / sp - _bends) * (H / 0.04)
	var most := _guide * drift_grip * 0.01 * smoothstep(1.0, 3.5, sp) * clampf((load[FL] + load[FR] + load[RL] + load[RR]) / (_m * G), 0.0, 1.0)
	most *= 1.0 - BRAKES_OFF * maxf(handbrake, smoothstep(0.1, 0.6, brake))
	var ask := clampf(steer, -1.0, 1.0)
	var bend := ask * full_lock()
	if bend * (bend - _bends) < 0.0 or absf(ask) < 0.02: most = minf(most, DRIFT_ON)
	# Thrown across, the tail has to come round first; a pull the other way would only leave it hanging out behind.
	most *= 1.0 - 0.6 * smoothstep(0.1, 0.4, atan2(v, u) * signf(ask)) * smoothstep(0.02, 0.25, absf(ask))
	if _touch > 0.0 or u < 0.0:
		most = 0.0
		_lead = 0.0
	_lead += (clampf(bend - _bends, -most, most) - _lead) * (H / 0.22)
	ax -= _lead * v / sp
	ay += _lead * u / sp

## Where a drifter's hands hold the wheel. Left alone the front wheels run true with the way they travel, which is
## opposite lock in a slide. What they are turned beyond that is the side force it takes to carry what the sleeves do to
## the tail and to bring the nose to where it is meant to be. Works through the front tyres alone.
func _drift_hands() -> float:
	var ask := clampf(steer, -1.0, 1.0)
	var sp := speed()
	var on := smoothstep(0.8, 2.5, sp) * smoothstep(0.0, 0.6, _assist)
	var plain := ask * _smax
	var out := -atan2(v, u)          # nose to the right of the way it goes
	if on <= 0.0 or u < -0.5 * sp:
		_trim = 0.0
		_aim = clampf(out, -_swing, _swing)
		_aim_v = 0.0
		return plain * _steer_ratio
	var path := (u * ay - v * ax) / maxf(sp * sp, 4.0)
	_slide_aim(ask)
	# Judged at the rear axle: with no slide left there the kart runs straight on, instead of turning for ever.
	var tail := atan2(_b * r - v, maxf(u, 1.0))
	_rear += (fy[RL] + fy[RR] - _rear) * (H / 0.03)
	var firm := HOLD * (0.5 + 0.625 * _assist)
	var turn := firm * firm * clampf(_aim - tail, -0.5, 0.5) + 2.0 * firm * (_aim_v - (r - path))
	var need := (turn * _izz + _rear * _b) / _a
	var most := maxf(1.0, _mu_f * _mu_scale * (load[FL] + load[FR]))
	# The hands feel in the wheel what the front tyres really give, and trim.
	_trim = clampf(_trim + (need - _felt) / most * _ap_f * H / 0.4, -0.2, 0.2)
	var side := clampf(need / maxf(0.35, cos(delta)) / most, -0.93, 0.93)
	var sl := tan(asin(side) / MF_C) / _mfb * _ap_f
	# The hands are a moment late, so they go for where the front will be heading by then.
	var held := atan2(v + _a * r, maxf(u, 0.05)) + (path - r) * HANDS + sl + _trim
	return clampf(lerpf(plain, held, on), -_smax, _smax) * _steer_ratio

## Ackermann: both front wheels point square to a line from one turning centre on the rear axle, so
## the inside one turns further. At full lock 37 and 23 degrees, 30 on average.
func spindles() -> void:
	var t := tan(delta)
	angle[FL] = atan(t / (1.0 + _acker * t))
	angle[FR] = atan(t / (1.0 - _acker * t))

## Magic Formula on normalised slip. The peak sits at 1 and grip falls away gently beyond it.
func _mf(s: float) -> float:
	return sin(MF_C * atan(_mfb * s))

func _heat_grip(t: float) -> float:
	var d := (t - T_OPT) / (62.0 if t < T_OPT else 48.0)
	return maxf(0.72, 1.0 - 0.09 * d * d)

## Combined-slip tyre force in the wheel's own axes. Results in _tfx, _tfy, _slope.
func _tyre(i: int, n: float, vlong: float, vlat: float, wr: float) -> void:
	# Below 3 m/s slip is measured against a floor speed, which turns the tyre into a damper.
	var ref := maxf(absf(vlong), 3.0)
	var kx := (wr - vlong) / ref / _kp
	var ap := _ap_f if i < 2 else _ap
	var sleeve := sleeves and i > 1
	if sleeve:
		_sleeve(n * _smu * grip[i] * _hold_on_dial / SLEEVE_FLOOR, vlong, vlat, wr, i)
		return
	var ky := -vlat / ref / ap
	var s := sqrt(kx * kx + ky * ky)
	slip[i] = s
	slip_raw[i] = sqrt(kx * kx * _kp * _kp + ky * ky * ap * ap)
	var mu := (_mu_f if i < 2 else _mu) * _mu_scale * grip[i] * clampf(1.0 - _ls * (n / _n0 - 1.0), 0.75, 1.15)
	if use_heat and _heat:
		mu *= _heat_grip(temp[i])
	# A tyre dragged along without turning smears its surface and holds less.
	mu *= 1.0 - 0.13 * clampf((absf(kx) - 3.0) / 5.0, 0.0, 1.0)
	var peak := mu * n
	var f := _mfb * MF_C if s < 1e-4 else _mf(s) / s
	_tfx = peak * f * kx
	_tfy = peak * f * ky
	# How fast the long force falls as the wheel speeds up; used to solve the axle implicitly.
	_slope = peak * f / (ref * _kp)
	if use_heat and _heat:
		var vs := sqrt((wr - vlong) * (wr - vlong) + vlat * vlat)
		var power := sqrt(_tfx * _tfx + _tfy * _tfy) * vs
		temp[i] += (power * 1.25 - (temp[i] - T_AMB) * (4.0 + 0.42 * absf(vlong))) * H / (150.0 if i < 2 else 230.0)

## Plastic on a smooth floor: it holds up to a small slip, then lets go and drags straight against the way it slides,
## always equally hard. most: the sliding friction, N.
func _sleeve(most: float, vlong: float, vlat: float, wr: float, i: int) -> void:
	# A slide can go sideways or backwards, so slip is measured against the whole speed.
	var ref := maxf(sqrt(vlong * vlong + vlat * vlat), 2.0) * _sslip
	var kx := (wr - vlong) / ref
	var ky := -vlat / ref
	var s := sqrt(kx * kx + ky * ky)
	var f := _shold * (1.5 - 0.5 * s * s) if s < 1.0 else (1.0 + (_shold - 1.0) * exp(-(s - 1.0) * 1.6)) / s
	_tfx = most * f * kx
	_tfy = most * f * ky
	_slope = most * f / ref
	# For sound and marks on the same scale as a rubber tyre: sliding for good well past the peak.
	slip[i] = s if s < 1.0 else 1.0 + minf(s - 1.0, 14.0) * 0.16
	slip_raw[i] = slip[i] * _ap

func step() -> void:
	steps += 1
	_column()
	spindles()

	# Vertical: four unilateral tyre springs under a twisting frame.
	# The steering's levering effect fades as the inside rear runs out of weight to give, because the
	# frame flexes instead of carrying the wheel up.
	var spare := clampf((minf(load[RL], load[RR]) - 25.0) / 150.0, 0.0, 1.0)
	_jack_on += (spare - _jack_on) * 0.12
	var jk := _jack * _jack_on if use_jacking else 0.0
	var jk0 := _jack0 * _jack_on if use_jacking else 0.0
	var fz := 0.0
	var mp := 0.0
	var mrf := 0.0
	var mrr := 0.0
	for i in 4:
		var front := i < 2
		var rl := roll_f if front else roll_r
		var rv := roll_fv if front else roll_rv
		var c := _sag[i] - heave + pitch * _x[i] + rl * _y[i]
		if front:
			# Steering right drops the right contact patch and raises the left one. The inside wheel
			# turns further, so it drops more than the other one rises.
			c += jk * sin(angle[i]) * (1.0 if i == FR else -1.0) + jk0 * (1.0 - cos(angle[i]))
		var n := 0.0
		if c > 0.0:
			n = maxf(0.0, _kt * c + _ct * (-heave_v + pitch_v * _x[i] + rv * _y[i]))
			gap[i] = 0.0
		else:
			gap[i] = -c
		load[i] = n
		fz += n
		mp -= n * _x[i]
		if front:
			mrf -= n * _y[i]
		else:
			mrr -= n * _y[i]

	# Horizontal tyre forces.
	var sf_x := 0.0
	var sf_y := 0.0
	var mz := 0.0
	var align := 0.0
	_felt = 0.0
	var rear_x := 0.0
	var rear_k := 0.0
	var ch := cos(yaw)
	var sh := sin(yaw)
	var wr := axle_w * _rr
	for i in 4:
		if track:
			var cx := px + ch * _x[i] - sh * _y[i]
			var cy := py + sh * _x[i] + ch * _y[i]
			# A contact patch is some 15 cm long, so grip changes over that length, not at once.
			grip[i] += (track.grip_at(cx, cy) - grip[i]) * 0.3
			surface[i] = track.surface_at(cx, cy)
		# Grass is soft: it holds a kart back, the more the faster it goes.
		var crr := _crr if surface[i] != 4 else _crr + 0.11 + 0.014 * absf(u)
		# Rear tyres share one axle. Their soft sidewalls wind up and take part of the difference in
		# path length before the tread has to slide.
		var vx := u - r * _y[i] * (1.0 if i < 2 else _bind)
		var vy := v + r * _x[i]
		if i < 2:
			var ca := cos(angle[i])
			var sa := sin(angle[i])
			var vl := vx * ca + vy * sa
			var vt := -vx * sa + vy * ca
			_tyre(i, load[i], vl, vt, vl)
			var rf := -crr * load[i] * clampf(vl * 2.0, -1.0, 1.0)
			if _bfront > 0.0 and brake > 0.0:
				# Front discs, never quite to locking. What they take is gone from the side grip.
				var whole := maxf(1.0, _mu_f * _mu_scale * grip[i] * load[i])
				var stop := minf(brake * _bmax * _bfront * 0.5 / _rf, 0.75 * whole)
				_tfy = clampf(_tfy, -1.0, 1.0) if whole <= 1.0 else clampf(_tfy, -sqrt(whole * whole - stop * stop), sqrt(whole * whole - stop * stop))
				rf -= stop * clampf(vl * 2.0, -1.0, 1.0)
			fx[i] = rf * ca - _tfy * sa
			fy[i] = rf * sa + _tfy * ca
			_felt += _tfy * ca
			align -= _tfy * (_trail + 0.02 * maxf(0.0, 1.0 - slip[i]))   # caster trail plus pneumatic trail
			wheel_w[i] = vl / _rf
			spin[i] = fposmod(spin[i] + wheel_w[i] * H, TAU)
		else:
			_tyre(i, load[i], vx, vy, wr)
			rear_x += _tfx
			rear_k += _slope
			_k[i] = _slope
			fx[i] = _tfx - crr * load[i] * clampf(vx * 2.0, -1.0, 1.0)
			fy[i] = _tfy
			wheel_w[i] = axle_w
			spin[i] = fposmod(spin[i] + axle_w * H, TAU)
		sf_x += fx[i]
		sf_y += fy[i]
		mz += _x[i] * fy[i] - _y[i] * fx[i]
	steer_torque = align

	# Aerodynamic drag.
	sf_x -= _cda * u * absf(u)
	# Axle and kart push on each other through the tyres, so both ends of that push are solved
	# together: soft enough to be stable at any grip, with no added inertia.
	var soft := 1.0 / (1.0 + rear_k * H / _m)
	var others := (sf_x - rear_x) / _m + r * v
	var w0 := axle_w
	_drive((rear_x - rear_k * H * others) * soft, rear_k * soft)
	var push := (rear_x + rear_k * ((axle_w - w0) * _rr - H * others)) * soft - rear_x
	if rear_k > 0.0:
		for i in range(2, 4):
			var df := push * _k[i] / rear_k
			fx[i] += df
			mz -= _y[i] * df
		sf_x += push
	# Planar motion in body axes.
	ax = sf_x / _m
	ay = sf_y / _m
	if _guide > 0.0 and sleeves: _keep_line()
	u += (ax + r * v) * H
	v += (ay - r * u) * H
	r += mz / _izz * H
	_side = 0.0
	_touch = maxf(0.0, _touch - H)
	if hold_on > 0.0 and _touch <= 0.0 and not sleeves:
		# Rear axle follows the front wheels: no sideways slip at the rear, yaw set by the steering,
		# up to the cornering limit for this setting.
		var cap := lat_max * G / maxf(absf(u), 2.0)
		var turn := clampf(u * tan(delta) / (_a + _b), -cap, cap)
		var k := minf(1.0, hold_on * hold_on * (70.0 + 50.0 * minf(response, 2.0)) * H) * clampf(absf(u) - 0.5, 0.0, 1.0)
		r += (turn - r) * k
		var dv := (r * _b - v) * k
		v += dv
		_side = dv / H
		ay += _side

	# Frame. Cornering force acts at floor level, mass sits above it; the driver's torso moves the
	# centre of mass, so leaning out loads the outside tyres.
	var mt := _mt * G
	var ml := -_h * (sf_y + _m * clampf(_side, -9.0, 9.0) * 0.5) * (1.0 - 0.2 * hold_on) + mt * lean_y - _mt * (_ht - _h) * ay * 0.35
	# With the mass this low the inside tyres go light but stay on the floor. The last few percent of
	# weight can never be levered off them, whatever a slide or a barrier does to the kart.
	var tip := 0.78 * _m * G * absf(_y[RR])
	ml = clampf(ml, -tip, tip)
	var twist := 0.0
	if use_flex:
		twist = _kf * (roll_f - roll_r) + _cf * (roll_fv - roll_rv)
	else:
		twist = 60000.0 * (roll_f - roll_r) + 90.0 * (roll_fv - roll_rv)
	heave_v += (fz / _m - G) * H
	var squat := clampf(-_h * sf_x + mt * lean_x, -0.5 * _m * G * _b, 0.5 * _m * G * _a)
	pitch_v += (mp + squat) / _iyy * H
	roll_fv += (mrf + ml * 0.36 - twist) / _ixf * H
	roll_rv += (mrr + ml * 0.64 + twist) / _ixr * H
	heave += heave_v * H
	pitch += pitch_v * H
	roll_f += roll_fv * H
	roll_r += roll_rv * H

	yaw += r * H
	ch = cos(yaw)
	sh = sin(yaw)
	px += (ch * u - sh * v) * H
	py += (sh * u + ch * v) * H
	if track:
		_barriers()

## Motor or engine, clutch, chain, brake and axle inertia, solved together and implicitly.
func _drive(rear_x: float, rear_k: float) -> void:
	var kk := rear_k * _rr * _rr
	var road := -rear_x * _rr
	var inertia := _iax
	var t_ax := 0.0
	clutch_slip = 0.0
	var stop_max := brake * _bmax * (1.0 - _bfront) + handbrake * _hmax
	if throttle < 0.0:
		# Reverse: a slow, gentle drive on either kart, for backing out of trouble.
		engine_w = maxf(_idle, 0.0)
		drive_torque = throttle * 20.0
		t_ax = throttle * 170.0 * clampf(1.0 + axle_w * _rr / 1.8, 0.0, 1.0)
	elif _kind == KartSpecs.ELECTRIC:
		engine_w = axle_w * _ratio
		var w := absf(engine_w)
		var t := minf(_tq, _pw / maxf(w, 1.0)) * clampf((_wmax - w) / (_wmax * 0.05), 0.0, 1.0) * throttle * torque_limit
		if sleeves:
			# The controller turns the pedal into axle speed, with all the torque there is until it gets close. So a
			# steady half throttle is a steady wheelspin. A hard ramp makes the gentle modes gentle.
			var ask := _pedal[int(clampf(throttle, 0.0, 1.0) * 32.0)] if _pedal else throttle
			_gas = ask if _ramp <= 0.0 or ask < _gas else minf(ask, _gas + _ramp * H)
			var band := _wmax * 0.10
			t = minf(_tq, _pw / maxf(w, 1.0)) * clampf((_gas * _wmax * _revs * sqrt(drift_power * 0.01) - engine_w) / band, 0.0, 1.0) * torque_limit
			if handbrake > 0.3: t = 0.0        # the lever cuts the motor
		if throttle < 0.03:
			t = -_regen * clampf(engine_w / 60.0, -1.0, 1.0)
		drive_torque = t
		t_ax = t * _ratio * (_eff if t > 0.0 else 1.0)
		inertia += _je * _ratio * _ratio
	else:
		var krpm := clampf(engine_w * 60.0 / TAU / 1000.0, 0.0, 14.99)
		var k := int(krpm)
		var full := _curve[k] + (_curve[k + 1] - _curve[k]) * (krpm - k)
		var open := throttle
		if engine_w < _idle:
			open = maxf(open, clampf((_idle - engine_w) / 40.0, 0.0, 0.6))
		if engine_w > _lim:
			open = 0.0
		var drag := (_d0 + _d1 * engine_w) * (1.0 - open)
		var te := full * open * torque_limit - drag
		var cap := _cmax * clampf((engine_w * engine_w - _con * _con) / (_con * _con * 1.9), 0.0, 1.0)
		var w_in := axle_w * _ratio
		var rel := engine_w - w_in
		# Torque that would bring crank and sprocket to one speed within this step.
		var i_ax := (_iax + H * kk) / (_ratio * _ratio)
		var need := (rel / H + te / _je - road / _ratio / i_ax) / (1.0 / _je + 1.0 / i_ax)
		var tc := clampf(need, -cap, cap)
		engine_w = maxf(0.0, engine_w + (te - tc) / _je * H)
		clutch_slip = rel
		drive_torque = tc
		t_ax = tc * _ratio * (_eff if tc > 0.0 else 1.0)
	if hold_on > 0.0 and not sleeves:
		# Neither wheelspin nor lock-up at full grip: drive and brake stay inside what the tyres carry.
		var most := _mu * _mu_scale * 0.85 * (load[RL] + load[RR]) * _rr
		t_ax = lerpf(t_ax, clampf(t_ax, -most, most), hold_on)
		stop_max = lerpf(stop_max, minf(stop_max, most), hold_on)
	var den := inertia + H * kk
	var w1 := axle_w + H * (t_ax + road) / den
	var bt := H * stop_max / den
	if absf(w1) <= bt:
		w1 = 0.0
	else:
		w1 -= signf(w1) * bt
	axle_w = w1
	locked = (brake > 0.05 or handbrake > 0.05) and absf(axle_w * _rr) < 0.15 * absf(u) and absf(u) > 0.8

## Interlocking HDPE blocks: they give, absorb most of the blow, and drag on the bodywork.
func _barriers() -> void:
	track_i = track.follow(px, py, track_i)
	track_n = track.offset(px, py, track_i)
	if not own_walls:
		return
	rub = 0.0
	if absf(track_n) < track.wall - 1.3:
		return
	var ch := cos(yaw)
	var sh := sin(yaw)
	var ix := 0.0
	var iy := 0.0
	var iz := 0.0
	for k in _bx.size():
		var rx := ch * _bx[k] - sh * _by[k]
		var ry := sh * _bx[k] + ch * _by[k]
		var wx := px + rx
		var wy := py + ry
		var i := track.follow(wx, wy, track_i)
		var n := track.offset(wx, wy, i)
		var pen := absf(n) - track.edge(i, n)
		if pen <= 0.0:
			continue
		var sg := -signf(n)
		var nx := -track.ty[i] * sg
		var ny := track.tx[i] * sg
		var vx := ch * u - sh * v - r * ry
		var vy := sh * u + ch * v + r * rx
		var vn := vx * nx + vy * ny
		var tx := -ny
		var ty := nx
		var vt := vx * tx + vy * ty
		# Loading is stiff, unloading is soft: most of the energy stays in the plastic.
		var f := (42000.0 * pen + 500000.0 * pen * pen) * (1.0 if vn < 0.0 else 0.22) - (2600.0 * vn if vn < 0.0 else 0.0)
		if -vn > hit:
			hit = -vn
			hit_x = wx
			hit_y = wy
		var ft := -clampf(vt * 900.0, -0.11 * f, 0.11 * f)
		rub = maxf(rub, absf(vt))
		var jx := (nx * f + tx * ft) * H
		var jy := (ny * f + ty * ft) * H
		ix += jx
		iy += jy
		iz += rx * jy - ry * jx
	if ix != 0.0 or iy != 0.0:
		_touch = 0.12
		u += (ch * ix + sh * iy) / _m
		v += (-sh * ix + ch * iy) / _m
		r += iz / _izz
		# Pods and bumpers are long and smooth and the blocks give, so a side touch is spread along
		# the kart: it soaks up the swing and lays a glancing kart along the wall, not into it.
		var off := wrapf(yaw - track.heading(track_i), -PI, PI)
		r -= r * minf(1.0, 16.0 * H)
		if absf(off) < 1.25 and off * track_n > 0.0:
			r -= off * 70.0 * H * maxf(clampf(u / 6.0, 0.0, 1.0), 0.3 * maxf(throttle, 0.0))
		_jolt = clampf(_jolt + iz * 0.4, -14.0, 14.0)

## Contact settled by the engine. closing and slide in m/s, spin is the yaw rate the blow added.
## Along a wall the long smooth bumper soaks up swing and lays a glancing kart parallel to it.
func struck(closing: float, slide: float, spin: float, wall: bool) -> void:
	_touch = 0.12
	hit = maxf(hit, closing)
	_jolt = clampf(_jolt + spin * _izz * 0.4, -14.0, 14.0)
	if not wall:
		return
	rub = maxf(rub, slide)
	r -= r * minf(1.0, 16.0 * H)
	if track:
		var off := wrapf(yaw - track.heading(track_i), -PI, PI)
		if absf(off) < 1.25 and off * track_n > 0.0:
			r -= off * 70.0 * H * maxf(clampf(u / 6.0, 0.0, 1.0), 0.3 * maxf(throttle, 0.0))

## Total kinetic energy, for the tests.
func energy() -> float:
	return 0.5 * _m * (u * u + v * v) + 0.5 * _izz * r * r
