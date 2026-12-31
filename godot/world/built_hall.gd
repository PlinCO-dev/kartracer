class_name BuiltHall
extends Hall
## A hall for any track: as big as it needs to be, with the same barriers, floor and fittings as the baked one, and
## even light in place of the baked light.

const MARGIN := 8.5              # metres from the track to the walls
const BLOCK := 1.157             # length of a barrier
const PX := 0.2                  # metres to a pixel of the floor's maps

var _even: ImageTexture

func build(t: TrackData) -> void:
	track = t
	var b := t.box.grow(MARGIN)
	_rect = Vector4(b.position.x, b.position.y, b.size.x, b.size.y)
	info = {"rect": [_rect.x, _rect.y, _rect.z, _rect.w], "h": 6.6, "led_h": 5.9, "grid": [maxi(3, roundi(b.size.x / 10.3)), maxi(3, roundi(b.size.y / 8.8))], "led": [1.3, 0.2],
			"blocks": _row(), "tyres": [], "columns": _columns(b), "big": []}
	add_child(roof)
	_floor()
	_maps()
	_rubber()
	_kerbs()
	_slicks()
	_shell()
	_start()
	_racing_line()
	_cracks()
	_tvs()

## Barriers end to end along both edges: [x, z, heading, length, colour].
func _row() -> Array:
	var out := []
	for side: float in [-1.0, 1.0]:
		var at := PackedVector2Array()
		var far := PackedFloat64Array([0.0])
		for i in track.n + 1:
			var p := _at(i % track.n, (track.edge(i % track.n, side) + 0.24) * side, 0.0)
			at.append(Vector2(p.x, p.z))
			if i: far.append(far[i - 1] + at[i].distance_to(at[i - 1]))
		var n := maxi(8, roundi(far[-1] / _length()))
		var l := far[-1] / n
		var spot := func(s: float) -> Vector2:
			var i := clampi(far.bsearch(s) - 1, 0, track.n - 1)
			return at[i].lerp(at[i + 1], (s - far[i]) / maxf(far[i + 1] - far[i], 1e-6))
		for q in n:
			var a: Vector2 = spot.call(q * l)
			var b: Vector2 = spot.call((q + 1) * l)
			var m := (a + b) / 2.0
			out.append([m.x, m.y, (b - a).angle(), l, _colour(q, n), side, clampi(far.bsearch((q + 0.5) * l) - 1, 0, track.n - 1)])
	return out

func _length() -> float:
	return BLOCK

func _colour(q: int, n: int) -> int:
	return [0, 1, 0, 2][q % 4] if q < n - n % 2 else 0

func blocks() -> Array:
	return info.blocks.map(func(b: Array) -> Array: return [Vector3(b[0], 0, b[1]), b[3], b, [b[5], b[6]]])

## Pillars every 12 m or so, wherever there is no track.
func _columns(b: Rect2) -> Array:
	var out := []
	var nx := maxi(2, roundi(b.size.x / 12.0))
	var ny := maxi(2, roundi(b.size.y / 12.0))
	for i in range(1, nx):
		for j in range(1, ny):
			var p := b.position + b.size * Vector2(float(i) / nx, float(j) / ny)
			var clear := true
			for q in range(0, track.n, 2):
				if Vector2(track.x[q], track.y[q]).distance_to(p) < track.wall + 1.1:
					clear = false
					break
			if clear: out.append([p.x, p.y])
	return out

func _share(m: ShaderMaterial) -> ShaderMaterial:
	if _even == null:
		_even = _flat(Color(0.60, 0.60, 0.59))
	m.set_shader_parameter("hall_light", _even)
	m.set_shader_parameter("hall_rect", _rect)
	m.set_shader_parameter("led_grid", Vector2(info.grid[0], info.grid[1]))
	m.set_shader_parameter("led_half", Vector2(info.led[0], info.led[1]))
	m.set_shader_parameter("led_h", info.led_h)
	return m

func _flat(c: Color) -> ImageTexture:
	var i := Image.create_empty(1, 1, false, Image.FORMAT_RGB8)
	i.fill(c)
	return ImageTexture.create_from_image(i)

## What the floor mirrors, and the soft shade at the foot of the barriers.
func _maps() -> void:
	var w := ceili(_rect.z / PX)
	var h := ceili(_rect.w / PX)
	var stand := Image.create_empty(w, h, false, Image.FORMAT_RGBA8)
	var shade := Image.create_empty(w, h, false, Image.FORMAT_L8)
	shade.fill(Color.WHITE)
	var paint := [Color(0.86, 0.72, 0.08), Color(0.06, 0.06, 0.07), Color(0.62, 0.10, 0.09)]
	for b: Array in info.blocks:
		var along := Vector2.from_angle(b[2])
		for i in range(-3, 4):
			for j in range(-2, 3):
				var p := (Vector2(b[0], b[1]) + along * i * 0.17 + along.orthogonal() * j * 0.11 - Vector2(_rect.x, _rect.y)) / PX
				if p.x >= 0 and p.y >= 0 and p.x < w and p.y < h:
					stand.set_pixel(int(p.x), int(p.y), paint[b[4]])
					shade.set_pixel(int(p.x), int(p.y), Color(0.25, 0.25, 0.25))
	stand.generate_mipmaps()
	shade.resize(w / 3, h / 3, Image.INTERPOLATE_BILINEAR)
	var light := Image.create_empty(shade.get_width(), shade.get_height(), false, Image.FORMAT_RGB8)
	for y in shade.get_height():
		for x in shade.get_width():
			var v := 0.60 * (0.55 + 0.45 * shade.get_pixel(x, y).r)
			light.set_pixel(x, y, Color(v, v, v * 0.985))
	floor_mat.set_shader_parameter("light_tex", ImageTexture.create_from_image(light))
	floor_mat.set_shader_parameter("wear_tex", _flat(Color.BLACK))
	floor_mat.set_shader_parameter("barrier_tex", ImageTexture.create_from_image(stand))

func _slicks() -> void:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.8, 1.0])
	g.colors = PackedColorArray([Color(1, 1, 1, 1), Color(1, 1, 1, 0.9), Color(1, 1, 1, 0)])
	var tex := GradientTexture2D.new()
	tex.gradient = g
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(1.0, 0.5)
	var m := StandardMaterial3D.new()
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = Color(0.05, 0.08, 0.11, 0.62)
	m.albedo_texture = tex
	m.roughness = 0.06
	m.metallic = 0.3
	var p := PlaneMesh.new()
	p.size = Vector2.ONE * TrackMaker.SLICK * 2.0
	for q: Array in track.props:
		if q[0] == "slick": _mesh(p, m, Vector3(q[1], 0.007, q[2]))
