extends SceneTree
## godot --headless --path godot -s test/dials.gd
## Every dial must change how the kart drives, on every kind of control, over its whole range.
var fails := 0

func ok(c: bool, n: String, i := "") -> void:
	print(("  ok   " if c else "  FAIL ") + n + ("   " + i if i else ""))
	if not c: fails += 1

func rising(a: Array, by: float) -> bool:
	for i in a.size() - 1:
		if a[i + 1] < a[i] * by: return false
	return true

func show(at: Array, v: Array, f: String) -> String:
	var s := PackedStringArray()
	for i in at.size(): s.append(("%d%% " + f) % [at[i], v[i]])
	return ", ".join(s)

func kart(kind: int, s: float, g: float, p := 100.0) -> KartPhysicsSolver:
	var k := KartPhysicsSolver.new()
	k.set_power(p)                       # before setup, as when the player changes karts
	k.setup(KartSpecs.all()[kind])
	k.set_feel(s, g)
	return k

## Wheel angle a quarter of a second after steering starts, at a steady 40 km/h.
func turned(src: int, amount: float, pct: float, touch := false) -> float:
	var k := kart(0, pct, 62.5)
	k.place(0, 0, 0, 11.1)
	var p := KartInputProvider.new()
	p.source = src
	for f in 15:
		if src == KartInputProvider.Source.KEYS: p._keys[KEY_RIGHT] = true
		p.touch_steer = amount
		p.update(1.0 / 60, k)
		k.steer = p.steer
		k.u = 11.1
		k.advance(1.0 / 60)
	p.free()
	return rad_to_deg(k.wheel_a)

func _init() -> void:
	var at := [0, 25, 50, 75, 100]
	ok(rising(at.map(func(q): return turned(KartInputProvider.Source.KEYS, 0, q)), 1.12), "steering dial, keys", show(at, at.map(func(q): return turned(KartInputProvider.Source.KEYS, 0, q)), "%.0f deg"))
	for a: float in [0.4, 1.0]:
		var v := at.map(func(q): return turned(KartInputProvider.Source.TOUCH, a, q))
		ok(rising(v, 1.04) and v[4] > v[0] * 1.6, "steering dial, stick or thumb %d%% over" % (a * 100), show(at, v, "%.0f deg"))
	var g := at.map(func(q: float) -> float:
		var k := kart(0, 55, q)
		k.place(0, 0, 0, 12.5)
		k.steer = 0.55
		var m := 0.0
		for j in 240:
			k.throttle = 0.6
			k.step()
			m = maxf(m, absf(k.u * k.r) / 9.81)
		return m)
	ok(rising(g, 1.08), "grip dial", show(at, g, "%.2f g"))
	var pw := [50, 100, 200, 300, 500]
	for kind in 2:
		var v := pw.map(func(q: float) -> float:
			var k := kart(kind, 55, 62.5, q)
			k.place(0, 0, 0)
			k.throttle = 1.0
			for j in 240 * 6: k.step()
			return k.u * 3.6)
		ok(rising(v, 1.08), "power dial, " + KartSpecs.all()[kind].name, "speed after 6 s: " + show(pw, v, "%.0f km/h"))
	print("%d failed" % fails)
	quit(1 if fails else 0)
