class_name PadLearner
## Finds out which control the player means: waits until everything has been let go, takes what is pressed and held,
## and learns where it rests once it is let go again. Pedals of wheels rest at -1, 0 or 1, and a browser reports 0 for
## one that has not been touched yet.

enum { QUIET, ASK, LET_GO, DONE, GAVE_UP }
const PATIENCE := 8.0
const HOLD := 0.3
var pads: PadMap
var dev := 0
var action := ""
var phase := QUIET
var found := {}
var left := PATIENCE           # seconds to go
var _clock := 0.0
var _still := 0.0
var _axes := PackedFloat32Array()
var _from := PackedFloat32Array()
var _stuck := []               # buttons that are down all the time, as some wheels have

func _init(map: PadMap, d: int, what: String) -> void:
	pads = map
	dev = d
	action = what
	_axes = _read()

func _read() -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for i in JOY_AXIS_MAX: out.append(Input.get_joy_axis(dev, i))
	return out

func _down() -> Array:
	return range(JOY_BUTTON_MAX).filter(func(i: int) -> bool: return Input.is_joy_button_pressed(dev, i))

func step(dt: float) -> void:
	if phase >= DONE: return
	if not dev in pads.devices():
		phase = GAVE_UP
		return
	_clock += dt
	var now := _read()
	var moved := 0.0
	for i in now.size(): moved = maxf(moved, absf(now[i] - _axes[i]))
	_axes = now
	_still = _still + dt if moved < 0.03 else 0.0
	match phase:
		QUIET:
			var idle := _down().is_empty() and (not pads.known(dev) or Array(now).all(func(v: float) -> bool: return absf(v) < 0.3))
			if idle and _still > 0.25 or _clock > 2.0:
				_from = now
				_stuck = _down()
				phase = ASK
				_clock = 0.0
		ASK:
			left = PATIENCE - _clock
			_look(now, dt)
			if phase == ASK and left <= 0.0: phase = GAVE_UP
		LET_GO:
			var gone := false
			if found.k == "b": gone = not found.i in _down()
			else: gone = absf(now[found.i] - found.full) > 0.5 * absf(found.full - found.rest) and _still > 0.15
			if gone or _clock > 4.0: _finish(now, gone)

var _held := 0.0
func _look(now: PackedFloat32Array, dt: float) -> void:
	var c := {}
	var most := 0.5
	for i in now.size():
		var by := absf(now[i] - _from[i])
		if by > most and (action == "steer" or not _steers(i)):
			most = by
			c = PadMap._axis(i, _from[i], now[i])
	if c.is_empty() and action != "steer":
		# Some triggers are a button as well; the axis counts if it moves at all.
		for i: int in _down():
			if not i in _stuck:
				c = PadMap._button(i)
				break
	var same: bool = not c.is_empty() and not found.is_empty() and PadMap.same(c, found)
	# A button may be tapped.
	if c.is_empty() and not found.is_empty() and found.k == "b":
		phase = DONE
		return
	_held = _held + dt if same else 0.0
	found = c
	if same and _held >= HOLD and (c.k == "b" or _still >= HOLD * 0.7):
		phase = LET_GO
		_clock = 0.0

func _steers(axis: int) -> bool:
	return pads.of(dev).steer.any(func(c: Dictionary) -> bool: return c.i == axis)

func _finish(now: PackedFloat32Array, gone: bool) -> void:
	if found.k == "a":
		if gone: found.rest = now[found.i]
		found.rest = _snap(found.rest)
		found.full = _snap(found.full)
		if action == "steer":
			found.full = signf(found.full - found.rest)
			found.rest = 0.0
	phase = DONE

static func _snap(v: float) -> float:
	return 0.0 if absf(v) < 0.2 else signf(v) if absf(v) > 0.85 else v
