class_name KartInputProvider
extends Node
## One place for every way of driving. Reads touch pedals and virtual wheel, tilt, keyboard,
## gamepad and racing wheel, and answers with steer, throttle and brake. Whatever was used last
## steers; pedals from any source always count, so a second idle device can never block the drive.

signal pause_pressed
signal camera_pressed
signal reset_pressed
signal telemetry_pressed
signal marshal_pressed
signal order_pressed
signal feel_step(steering: float, grip: float, power: float)
signal barrier_step(kg: float)
signal push_step(pct: float)
signal touch_mode(on: bool)

enum Source { NONE, KEYS, PAD, WHEEL, TOUCH, TILT }

var steer := 0.0
var throttle := 0.0
var brake := 0.0
var look := Vector2.ZERO     # right stick, down is positive
var source := Source.NONE
var help := true             # eases wheelspin and lock-up
var advanced := false        # keys for the settings used in testing
var drift := false           # drift mode: the front wheels catch the slide by themselves
var tilt := false:
	set(on):
		tilt = on
		tilt_ok = false
		_tilt0 = 0.0
		if _motion: _motion.want(on)
var reverse := false
var _back := 0.0
var tilt_ok := false         # the sensor has answered; until then the thumb wheel stays
var _motion: JavaScriptObject   # the engine has no motion sensors in a browser, so the page reads them
var touch_steer := 0.0       # written by the on-screen controls
var touch_throttle := 0.0
var touch_brake := 0.0
var touch_active := false
var touch_ui := false
var pads := PadMap.new()     # which button does what
var latest := 0              # the controller touched last
var deaf := false            # a button is being picked for something: it does nothing else
var _on := {}                # axes that count as pressed buttons right now

var _keys := {}
var _kt := 0.0
var _kb := 0.0
var _ks := 0.0
var _as := 0.0              # stick, thumb or tilt after the steering dial
var _rest := {}              # resting value of each axis, learnt per device
var _moved := {}
var _tilt0 := 0.0

const SLOW := 15.0 / 3.6     # full lock up to here, m/s
const FAST := 25.5           # top speed
const LEAST := 13.0 / 30.0   # share of full lock left there
const TURN := 1.36           # key held: full lock takes three quarters of a second
const CROSS := 3.2           # swapping sides
const BACK := 1.95           # let go

const SLIDE := 0.60          # radians the tail hangs out with full steering, in drift mode
const SLIDE_FROM := 0.35     # share of the steering where a slide begins
const SLIDE_SURE := 0.65     # and where nothing else is left


const STEER_L := [KEY_LEFT, KEY_A]
const STEER_R := [KEY_RIGHT, KEY_D]
const GAS := [KEY_UP, KEY_W]
const BRAKE := [KEY_DOWN, KEY_S, KEY_SPACE]

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	pads.read()
	touch_ui = DisplayServer.is_touchscreen_available()
	if OS.has_feature("web"):
		_motion = JavaScriptBridge.get_interface("KartTilt")

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		_keys.clear()

func _input(e: InputEvent) -> void:
	if e is InputEventKey:
		if e.pressed and get_viewport().gui_get_focus_owner() is LineEdit: return      # typing, not driving
		var c: int = e.physical_keycode if e.physical_keycode else e.keycode
		# Repeats count as pressed, so a key held through a focus change comes back by itself.
		if e.pressed:
			_keys[c] = true
			if c in STEER_L or c in STEER_R or c in GAS or c in BRAKE:
				source = Source.KEYS
				_set_touch(false)
			if not e.echo:
				match c:
					KEY_ESCAPE, KEY_P: pause_pressed.emit()
					KEY_C: camera_pressed.emit()
					KEY_R: reset_pressed.emit()
					KEY_M, KEY_TAB: marshal_pressed.emit()
					KEY_L: order_pressed.emit()
				if advanced: match c:
					KEY_T: telemetry_pressed.emit()
					KEY_1: feel_step.emit(-2.5, 0, 0)
					KEY_2: feel_step.emit(2.5, 0, 0)
					KEY_3: feel_step.emit(0, -2.5, 0)
					KEY_4: feel_step.emit(0, 2.5, 0)
					KEY_5: feel_step.emit(0, 0, -10)
					KEY_6: feel_step.emit(0, 0, 10)
					KEY_7: barrier_step.emit(-BarrierWorld.WEIGHT[2])
					KEY_8: barrier_step.emit(BarrierWorld.WEIGHT[2])
					KEY_9: push_step.emit(-BarrierWorld.PUSH[2])
					KEY_0: push_step.emit(BarrierWorld.PUSH[2])
		else:
			_keys.erase(c)
	elif e is InputEventScreenTouch:
		_set_touch(true)
	elif e is InputEventJoypadButton and e.pressed:
		latest = e.device
		if deaf: return
		if advanced and e.button_index == JOY_BUTTON_X and not pads.used(e.device, "b", JOY_BUTTON_X): telemetry_pressed.emit()
		_act(e.device, func(c: Dictionary) -> bool: return c.k == "b" and c.i == e.button_index)
	elif e is InputEventJoypadMotion:
		if absf(e.axis_value) > 0.5: latest = e.device
		if deaf: return
		_act(e.device, func(c: Dictionary) -> bool:
			if c.k != "a" or c.i != e.axis: return false
			var id := "%d %d %s" % [e.device, c.i, c.get("full", 1.0) > c.get("rest", 0.0)]
			var v := travel(e.device, c, e.axis_value)
			var was: bool = _on.get(id, false)
			_on[id] = v > (0.35 if was else 0.55)
			return _on[id] and not was)

func _act(d: int, meant: Callable) -> void:
	var m := pads.of(d)
	for q: Array in [["pause", pause_pressed], ["camera", camera_pressed], ["reset", reset_pressed], ["map", marshal_pressed], ["order", order_pressed]]:
		if m[q[0]].any(meant): q[1].emit()

## How far a control is pressed, 0 to 1.
func travel(d: int, c: Dictionary, raw: float) -> float:
	if c.k == "b": return 1.0 if Input.is_joy_button_pressed(d, c.i) else 0.0
	if not c.has("full"): return pedal(d, c.i, raw)
	return clampf(((raw - c.rest) / (c.full - c.rest) - 0.05) / 0.92, 0.0, 1.0)

func pressed(d: int, action: String) -> float:
	var v := 0.0
	for c: Dictionary in pads.of(d)[action]: v = maxf(v, travel(d, c, Input.get_joy_axis(d, c.i) if c.k == "a" else 0.0))
	return v

## Steering of one controller before any of the help, -1 to 1.
func steering(d: int) -> float:
	var s := 0.0
	var wheel := is_wheel(pads.name_of(d))
	for c: Dictionary in pads.of(d).steer:
		var v: float = Input.get_joy_axis(d, c.i) * signf(c.full)
		s = v if wheel else stick(v)
	if not wheel:
		if Input.is_joy_button_pressed(d, JOY_BUTTON_DPAD_LEFT) and not pads.used(d, "b", JOY_BUTTON_DPAD_LEFT): s = -1.0
		if Input.is_joy_button_pressed(d, JOY_BUTTON_DPAD_RIGHT) and not pads.used(d, "b", JOY_BUTTON_DPAD_RIGHT): s = 1.0
	return s

func _set_touch(on: bool) -> void:
	if on != touch_ui:
		touch_ui = on
		touch_mode.emit(on)
	if on and source != Source.TILT:
		source = Source.TOUCH

func _any(l: Array) -> float:
	for k in l:
		if _keys.has(k):
			return 1.0
	return 0.0

static func is_wheel(name: String) -> bool:
	var n := name.to_lower()
	for w in ["wheel", "g29", "g27", "g920", "g923", "g pro racing", "t300", "t248", "t150", "tmx", "fanatec", "simucube", "moza", "driving force", "momo", "thrustmaster t"]:
		if w in n:
			return true
	return false

## Axis as a 0..1 pedal, measured from where it rested when first seen. Handles pedals that
## idle at -1, 0 or +1 and ignores noise.
func pedal(dev: int, axis: int, raw: float) -> float:
	var id := dev * 32 + axis
	if not _rest.has(id):
		_rest[id] = raw if absf(raw) > 0.85 else 0.0
	var r: float = _rest[id]
	if absf(raw - r) > 0.25:
		_moved[id] = true
	if not _moved.has(id):
		return 0.0
	var v := absf(raw - r) / (2.0 if absf(r) > 0.85 else 1.0)
	return clampf((v - 0.05) / 0.92, 0.0, 1.0)

static func stick(v: float, dead := 0.10, curve := 1.5) -> float:
	var a := absf(v)
	return 0.0 if a < dead else signf(v) * pow((a - dead) / (1.0 - dead), curve)

## Most tyre angle keys, sticks, thumbs and tilt may ask for, as a share of full lock. All 30 degrees
## up to 15 km/h, then easing down to 13 at top speed. A real racing wheel is not limited.
static func max_steer(k: KartPhysicsSolver) -> float:
	var sp := absf(k.u)
	var f := 1.0 - clampf((sp - SLOW) / (FAST - SLOW), 0.0, 1.0)
	var m := lerpf(LEAST, 1.0, f * f * f)
	# When the tail is out and the driver steers into it, the slide angle comes on top: the tyres then
	# point where the kart is going, not further into the corner.
	if sp > 3.0 and k.steer * k.v > 0.0:
		m += absf(atan2(k.v, sp)) / k._smax
	return minf(m, 1.0)

## Drift mode. A little steering is ordinary steering. More of it asks for a slide, and says how far the tail should
## hang out and to which side. A drifter's hands do the rest: the front wheels point where the kart is going, and
## just enough off it to get to that angle and stay.
static func drift_steer(want: float, k: KartPhysicsSolver) -> float:
	var sp := k.speed()
	var plain := want * max_steer(k)
	k.slide_hold = 0.0
	if k.u < 1.5 or sp < 2.0:
		return plain
	var out := -atan2(k.v, k.u)                                     # nose to the right of where it goes
	var asked := smoothstep(SLIDE_FROM, SLIDE_SURE, absf(want))
	k.slide_aim = signf(want) * asked * lerpf(0.5, 1.0, inverse_lerp(SLIDE_FROM, 1.0, absf(want))) * SLIDE
	k.slide_hold = maxf(asked, smoothstep(0.10, 0.2, absf(out)))
	var path := (k.u * k.ay - k.v * k.ax) / (sp * sp)               # how fast that way turns
	var turn := path + clampf((k.slide_aim - out) * 6.0, -2.4, 2.4)
	# Side force the front tyres have to give: balance the rear ones and turn the kart.
	var rear: float = (k.fy[2] + k.fy[3]) * k._b + k._y[2] * k.fx[2] + k._y[3] * k.fx[3]
	var need: float = (rear + (turn - k.r) * k._izz * 10.0) / k._a
	var most: float = maxf(1.0, k._mu_f * k._mu_scale * (k.load[0] + k.load[1]))
	var slip: float = tan(asin(clampf(need / most, -0.96, 0.96)) / k.MF_C) / k._mfb * k._ap_f
	# The hands are a moment late, so they go for where the front will be heading by then.
	var catch: float = (atan2(k.v + k._a * k.r, k.u) + (path - k.r) * 0.03 + slip) / k._smax
	return clampf(lerpf(plain * 0.6, catch, k.slide_hold), -1.0, 1.0)

## And the right foot keeps the rear wheels spinning just enough.
static func drift_gas(want: float, k: KartPhysicsSolver) -> float:
	var over: float = k.axle_w * k._rr - k.u - absf(k.v - k._b * k.r) - 1.2
	return want * clampf(1.0 - over * 0.7, 0.0, 1.0)

## How fast a held key moves the steering, in shares of full lock per second.
static func key_rate(k: KartPhysicsSolver, useful: float, base: float) -> float:
	return base * k.response * lerpf(1.0, clampf(useful * 1.25, 0.75, 1.0), k.hold_on)

## Tilt in radians, to the right positive, as a share of full lock: all of it at 30 degrees, nothing in
## the first one and a half, so a phone held level goes straight.
static func tilt_steer(roll: float) -> float:
	return signf(roll) * clampf((absf(roll) - 0.026) * 2.0, 0.0, 1.0)

## What tilt steering is waiting for: "", "ask" (the next tap asks for permission), "wait", "denied".
func tilt_trouble() -> String:
	if not tilt or tilt_ok:
		return ""
	return str(_motion.state()) if _motion else "wait"

## Where tilt points the wheel now, -1 to 1.
func tilt_now() -> float:
	return _tilt0

func tilting() -> bool:
	return tilt and tilt_ok

## The steering dial on anything analogue. Low settings calm the middle and slow the hands, high ones
## bite early and follow the thumb at once. Neutral at 50 %.
func _analogue(v: float, k: KartPhysicsSolver, dt: float) -> float:
	var want := signf(v) * pow(minf(absf(v), 1.0), pow(k.response, -0.8))
	_as = move_toward(_as, want, 4.0 * k.response * k.response * dt)
	return _as

func update(dt: float, k: KartPhysicsSolver) -> void:
	var useful := 1.0 if drift else max_steer(k)
	# Keyboard: ramped so a tap is a small correction and a hold is a full corner.
	var want := (_any(STEER_R) - _any(STEER_L)) * useful
	var rate := TURN if not drift and (signf(want) == signf(_ks) or _ks == 0.0) else CROSS
	_ks = move_toward(_ks, want, key_rate(k, useful, rate if want != 0.0 else BACK) * dt)
	_kt = move_toward(_kt, _any(GAS), (5.0 if _any(GAS) > 0.0 else 12.0) * dt)
	# A key cannot be pressed by halves, so held down it means a firm press just short of locking,
	# and less while turning. Analogue pedals keep their whole travel and can lock the axle.
	var firm := 0.38 * (1.0 - 0.6 * minf(1.0, absf(steer) * 2.0))
	_kb = move_toward(_kb, _any(BRAKE) * firm, (2.2 if _any(BRAKE) > 0.0 else 8.0) * dt)

	var pad_s := 0.0
	var pad_t := 0.0
	var pad_b := 0.0
	var pad_src := Source.PAD
	look = Vector2.ZERO
	for d: int in pads.devices():
		var wheel := is_wheel(pads.name_of(d))
		var s := steering(d)
		var t := pressed(d, "gas")
		var b := pressed(d, "brake")
		# Wheels are left out: some have a pedal on these axes.
		if not wheel and not pads.used(d, "a", JOY_AXIS_RIGHT_X) and not pads.used(d, "a", JOY_AXIS_RIGHT_Y):
			var l := Vector2(Input.get_joy_axis(d, JOY_AXIS_RIGHT_X), Input.get_joy_axis(d, JOY_AXIS_RIGHT_Y))
			if l.length() > look.length(): look = l
		if absf(s) > absf(pad_s):
			pad_s = s
			pad_src = Source.WHEEL if wheel else Source.PAD
		pad_t = maxf(pad_t, t)
		pad_b = maxf(pad_b, b)
	if absf(pad_s) > 0.08 or pad_t > 0.1 or pad_b > 0.1:
		source = pad_src
		_set_touch(false)

	if tilt:
		var roll := INF
		if _motion:
			var r: Variant = _motion.roll()
			if r != null: roll = float(r)
		else:
			var g := Input.get_accelerometer()
			if g.length() > 3.0: roll = atan2(g.x, Vector2(g.y, g.z).length())
		if roll != INF:
			tilt_ok = true
			_tilt0 = lerpf(_tilt0, tilt_steer(roll), minf(1.0, dt * 14.0))
	match source:
		Source.TOUCH, Source.TILT:
			steer = _analogue(_tilt0 if tilting() else touch_steer, k, dt) * useful
		Source.PAD:
			steer = _analogue(pad_s, k, dt) * useful
		Source.WHEEL:
			steer = pad_s
		_:
			steer = _ks
	# Held brake at a standstill backs the kart off a barrier.
	_back = _back + dt if absf(k.u) < 0.6 + 1.6 * float(reverse) and maxf(_any(BRAKE), maxf(pad_b, touch_brake)) > 0.5 and maxf(_kt, maxf(pad_t, touch_throttle)) < 0.1 else 0.0
	reverse = _back > 0.35
	throttle = maxf(_kt, maxf(pad_t, touch_throttle))
	brake = maxf(_kb, maxf(pad_b, touch_brake))
	# A resting foot on the brake must not kill the drive.
	if brake < 0.06:
		brake = 0.0
	if reverse:
		throttle = -0.45
		brake = 0.0
		return
	if drift:
		# Somebody at a real wheel catches it alone.
		k.slide_hold = 0.0
		if source != Source.WHEEL: steer = drift_steer(steer, k)
		if help: throttle = drift_gas(throttle, k)
		return
	if help and k.hold_on < 0.95:
		# Catch the tail: if the kart turns more than the wheels ask for, wind some lock off.
		var delta := steer * k._smax
		var turn := k.u * delta / (1.05 + 0.0052 * k.u * k.u)
		var excess := k.r - turn
		if absf(k.u) > 3.0 and excess * signf(k.r) > 0.45:
			steer = clampf(steer - clampf((excess - 0.45 * signf(k.r)) * 0.22, -0.48, 0.48) * (1.0 - k.hold_on), -1.0, 1.0)
		# Judge by the tyres that carry the kart. The inside one is meant to be light and slipping.
		var sl := k.load[2] * k.load[2] + k.load[3] * k.load[3] + 1.0
		var spin := (k.slip[2] * k.load[2] * k.load[2] + k.slip[3] * k.load[3] * k.load[3]) / sl
		if throttle > 0.0 and brake == 0.0:
			throttle *= clampf(1.0 - (spin - 0.52) * 1.1, 0.12, 1.0)
		if brake > 0.0:
			# Hold the rear tyres near their peak instead of letting the axle stop.
			brake *= clampf(1.0 - (spin - 0.8) * 0.8, 0.22, 1.0) * lerpf(1.0, 0.72, absf(steer))
