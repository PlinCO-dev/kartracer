class_name PadMap
## Which control of a gamepad or racing wheel does what. Every kind of device has its own list, kept between visits; until
## one is changed it goes by the standard layout. The menu always uses the d-pad or left stick, A and B.
##
## A control is {"k": "b", "i": button} or {"k": "a", "i": axis, "rest": value let go, "full": value all the way}. Axes of the
## standard layout have no "full": KartInputProvider.pedal() finds out where they rest.

const ACTIONS := {
	"steer": ["Steering", "Steer fully to the right and hold it"],
	"gas": ["Throttle", "Press the throttle all the way and hold it"],
	"brake": ["Brake", "Press the brake all the way and hold it"],
	"camera": ["Camera", "Press the button for the camera"],
	"reset": ["Back on track", "Press the button that puts you back on the track"],
	"pause": ["Pause", "Press the button for the pause"],
	"map": ["Map", "Press the button for the map"],
	"order": ["Running order", "Press the button for the running order"],
	"hand": ["Handbrake", "Press the button for the drift kart's handbrake"],
	"power": ["Power mode", "Press the button for the drift kart's power mode"],
}
const STEPS := ["steer", "gas", "brake", "camera", "reset", "pause"]      # one after another
const FACE := {"pad": ["A", "B", "X", "Y"], "sony": ["Cross", "Circle", "Square", "Triangle"], "nintendo": ["Bottom button", "Right button", "Left button", "Top button"]}
var pretend := {}              # device: name. Tests have no real ones; a name with "raw" in it has no standard layout
var _own := {}                 # name: {action: controls}
var _usual := {}

func devices() -> Array:
	return pretend.keys() if pretend else Array(Input.get_connected_joypads())

func name_of(d: int) -> String:
	return pretend[d] if pretend.has(d) else Input.get_joy_name(d)

func known(d: int) -> bool:
	return not "raw" in pretend[d] if pretend.has(d) else Input.is_joy_known(d)

func is_own(d: int) -> bool:
	return _own.has(name_of(d))

## {action: controls} of this device.
func of(d: int) -> Dictionary:
	var n := name_of(d)
	if _own.has(n): return _own[n]
	var id := n + ("" if known(d) else "?")
	if not _usual.has(id): _usual[id] = _standard(d)
	return _usual[id]

func _standard(d: int) -> Dictionary:
	var out := {"steer": [_axis(JOY_AXIS_LEFT_X, 0.0, 1.0)], "gas": [{"k": "a", "i": JOY_AXIS_TRIGGER_RIGHT}, _button(JOY_BUTTON_A)], "brake": [{"k": "a", "i": JOY_AXIS_TRIGGER_LEFT}, _button(JOY_BUTTON_B)],
			"camera": [_button(JOY_BUTTON_Y)], "reset": [_button(JOY_BUTTON_BACK)], "pause": [_button(JOY_BUTTON_START)], "map": [], "order": [], "hand": [_button(JOY_BUTTON_RIGHT_SHOULDER)], "power": [_button(JOY_BUTTON_DPAD_UP)]}
	if KartInputProvider.is_wheel(name_of(d)):
		out.gas = [{"k": "a", "i": JOY_AXIS_TRIGGER_RIGHT if known(d) else 2}]
		out.brake = [{"k": "a", "i": JOY_AXIS_TRIGGER_LEFT if known(d) else 3}]
	return out

static func _button(i: int) -> Dictionary:
	return {"k": "b", "i": i}

static func _axis(i: int, rest: float, full: float) -> Dictionary:
	return {"k": "a", "i": i, "rest": rest, "full": full}

## The same button, or the same axis pushed the same way.
static func same(a: Dictionary, b: Dictionary) -> bool:
	return a.k == b.k and a.i == b.i and (a.k == "b" or signf(a.get("full", 1.0) - a.get("rest", 0.0)) == signf(b.get("full", 1.0) - b.get("rest", 0.0)))

## Is this button or axis in use on this device?
func used(d: int, k: String, i: int) -> bool:
	return of(d).values().any(func(l: Array) -> bool: return l.any(func(c: Dictionary) -> bool: return c.k == k and c.i == i))

## Give an action its control. One that had it takes over the old one instead, so that nothing is left without.
func assign(d: int, action: String, c: Dictionary) -> void:
	var m: Dictionary = of(d).duplicate(true)
	var old: Array = m[action].filter(func(o: Dictionary) -> bool: return not same(o, c))
	for q: String in m:
		if q == action or m[q].is_empty(): continue
		var whole := q == "steer" or action == "steer"         # steering takes an axis both ways
		m[q] = m[q].filter(func(o: Dictionary) -> bool: return not (o.k == c.k and o.i == c.i if whole else same(o, c)))
		if m[q].is_empty() and not whole: m[q] = old
	m[action] = [c]
	_own[name_of(d)] = m
	write()

func forget(d: int) -> void:
	_own.erase(name_of(d))
	write()

func write() -> void:
	Keep.write_all("controllers", _own)

func read() -> void:
	_own = {}
	var all := Keep.read_all("controllers")
	for n: String in all:
		if not all[n] is Dictionary: continue
		var m := {}
		for q: String in ACTIONS:
			m[q] = []
			var l: Variant = all[n].get(q)
			for c: Variant in (l if l is Array else []):
				var ok := _sound(c)
				if ok and not (q == "steer" and ok.k == "b"): m[q].append(ok)
		# Saved before the drift kart: its buttons where they usually are, if those are still free.
		for q: String in ["hand", "power"]:
			if all[n].has(q): continue
			for c: Dictionary in [_button(JOY_BUTTON_RIGHT_SHOULDER if q == "hand" else JOY_BUTTON_DPAD_UP)]:
				if not m.values().any(func(l: Array) -> bool: return l.any(func(o: Dictionary) -> bool: return same(o, c))): m[q].append(c)
		# A file that lost its driving controls is of no use.
		if m.steer and m.gas and m.brake: _own[n] = m

static func _sound(c: Variant) -> Dictionary:
	if not c is Dictionary or not c.get("k") in ["a", "b"] or not c.get("i") is float: return {}
	var i := int(c.i)
	if c.k == "b": return _button(i) if i >= 0 and i < JOY_BUTTON_MAX else {}
	if i < 0 or i >= JOY_AXIS_MAX: return {}
	if not c.has("full"): return {"k": "a", "i": i}
	if not c.full is float or not c.get("rest") is float or absf(c.full - c.rest) < 0.2: return {}
	return _axis(i, clampf(c.rest, -1.0, 1.0), clampf(c.full, -1.0, 1.0))

## What the player reads on the device.
func told(d: int, action: String) -> String:
	var l: Array = of(d)[action]
	return " or ".join(l.map(func(c: Dictionary) -> String: return _name(d, c, action == "steer"))) if l else "not set"

func _name(d: int, c: Dictionary, steer: bool) -> String:
	if not known(d):
		return "%s %d" % ["button" if c.k == "b" else "axis", c.i + 1]
	var n := name_of(d).to_lower()
	var sony := "ps3" in n or "ps4" in n or "ps5" in n or "sony" in n or "playstation" in n or "dualsense" in n or "dualshock" in n
	var make := "sony" if sony else "nintendo" if "nintendo" in n or "switch" in n or "joy-con" in n else "pad"
	if c.k == "a":
		if KartInputProvider.is_wheel(n) and steer: return "wheel"
		var up: bool = c.get("full", 1.0) > c.get("rest", 0.0)
		match c.i:
			JOY_AXIS_LEFT_X: return "left stick" if steer else "left stick " + ("right" if up else "left")
			JOY_AXIS_RIGHT_X: return "right stick" if steer else "right stick " + ("right" if up else "left")
			JOY_AXIS_LEFT_Y: return "left stick " + ("down" if up else "up")
			JOY_AXIS_RIGHT_Y: return "right stick " + ("down" if up else "up")
			JOY_AXIS_TRIGGER_LEFT: return "L2" if sony else "left trigger"
			JOY_AXIS_TRIGGER_RIGHT: return "R2" if sony else "right trigger"
		return "axis %d" % (c.i + 1)
	if c.i <= JOY_BUTTON_Y: return FACE[make][c.i]
	return {JOY_BUTTON_BACK: "Share" if sony else "Back" if make == "pad" else "minus", JOY_BUTTON_GUIDE: "guide", JOY_BUTTON_START: "Options" if sony else "Start" if make == "pad" else "plus",
			JOY_BUTTON_LEFT_STICK: "left stick press", JOY_BUTTON_RIGHT_STICK: "right stick press", JOY_BUTTON_LEFT_SHOULDER: "L1" if sony else "left bumper", JOY_BUTTON_RIGHT_SHOULDER: "R1" if sony else "right bumper",
			JOY_BUTTON_DPAD_UP: "d-pad up", JOY_BUTTON_DPAD_DOWN: "d-pad down", JOY_BUTTON_DPAD_LEFT: "d-pad left", JOY_BUTTON_DPAD_RIGHT: "d-pad right"}.get(c.i, "button %d" % (c.i + 1))
