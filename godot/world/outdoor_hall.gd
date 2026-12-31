class_name OutdoorHall
extends BuiltHall
## The open air, round any outdoor track: worn asphalt with painted edges and curbs, grass, plastic barriers with
## a fence behind them, hoardings, floodlight masts, a grandstand, trees and low hills. Nothing here is baked: the
## sun stands high and everything that stands still gets its light from the shaders.

const AROUND := 95.0             # metres of land beyond the track
const CELL := 4.0                # of the land's mesh
const SUN := Vector3(0.129, 0.961, 0.243)
const SKYLIGHT := 0.36           # half of what the even light gives
const SUNLIGHT := Color(0.98, 0.93, 0.82)
const FENCE := 3.0               # behind the face of the barriers
const KERB_SHAPE := [Vector2(-0.02, 0.006), Vector2(0.12, 0.018), Vector2(0.62, 0.026), Vector2(0.84, 0.02), Vector2(0.95, 0.004)]      # beside the road, height

var _rng := RandomNumberGenerator.new()
var _light := touch()            # fewer things on a phone
var _x0 := 0.0
var _z0 := 0.0
var _nx := 0
var _nz := 0
var _far := PackedFloat32Array() # metres to the middle of the road, at the corners of the land's mesh
var _stand := []                 # where the grandstand is, and its heading
var _env: Environment
var _none: ImageTexture

static func touch() -> bool:
	return DisplayServer.is_touchscreen_available()

func build(t: TrackData) -> void:
	track = t
	_rng.seed = 77
	var b := t.box.grow(TrackMaker.RUN + 24.0)
	_rect = Vector4(b.position.x, b.position.y, b.size.x, b.size.y)
	info = {"rect": [_rect.x, _rect.y, _rect.z, _rect.w], "h": 12.0, "led_h": 50.0, "grid": [1, 1], "led": [0.0, 0.0],
			"blocks": _row(), "tyres": _tyres(), "columns": [], "big": []}
	add_child(roof)
	_measure()
	_stand = _stand_spot()
	info.columns = _masts()
	_floor()
	_land()
	_verge()
	_rubber()
	_edges()
	_kerbs()
	_slicks()
	_start()
	_racing_line()
	_cracks()
	_lights()
	_fence()
	_tufts()
	_trees()
	_grandstand()

func environment() -> Environment:
	if _env == null:
		var sky := Sky.new()
		var m := ShaderMaterial.new()
		m.shader = load("res://shaders/outdoor_sky.gdshader")
		sky.sky_material = m
		sky.radiance_size = Sky.RADIANCE_SIZE_128
		_env = Environment.new()
		_env.sky = sky
		_env.background_mode = Environment.BG_SKY
		_env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
		_env.ambient_light_energy = 0.9
		_env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
		_env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
		_env.tonemap_exposure = 1.1
		_env.tonemap_white = 5.0
		_env.fog_enabled = true
		_env.fog_light_color = Color("#b4ccd8")
		_env.fog_density = 0.0016
		_env.fog_sky_affect = 0.0
	return _env

func sun_energy() -> float:
	return 1.5

func far() -> float:
	return 620.0

func _share(m: ShaderMaterial) -> ShaderMaterial:
	if _even == null:
		_even = _flat(Color(0.62, 0.655, 0.70))
	super(m)
	m.set_shader_parameter("sun_light", Vector3(SUNLIGHT.r, SUNLIGHT.g, SUNLIGHT.b) * 0.62)
	m.set_shader_parameter("sun_dir", SUN)
	return m

# Barriers.

func _length() -> float:
	return 2.0

func _colour(q: int, _n: int) -> int:
	return 1 if q % 6 == 5 else 0

## Teal, and a white one now and then.
func block_mat(k: int) -> ShaderMaterial:
	if not _block_mats.has(k):
		_block_mats[k] = solid(Color("#e9e8e2") if k == 1 else Color("#0f9a80"), load("res://assets/barrier-white.jpg"), 0.6)
		_block_mats[k].shader = load("res://shaders/barrier_flex.gdshader")
	return _block_mats[k]

static var _pair := {}

## Two moulded blocks to a barrier: they are two metres long out here. A phone gets one long one until it is hit.
func unit(fine := false) -> ArrayMesh:
	if _light and not fine: return block_mesh()
	if not _pair.has(fine):
		var s := SurfaceTool.new()
		for x: float in [-0.25, 0.25]: s.append_from(block_mesh(fine), 0, Transform3D(Basis.from_scale(Vector3(0.5, 1, 1)), Vector3(x, 0, 0)))
		_pair[fine] = s.commit()
	return _pair[fine]

## Tyres lean on the back of the barriers where karts would leave the road.
func _tyres() -> Array:
	var out := []
	for c: Dictionary in track.turns:
		if absf(c.ang) < 0.7: continue
		var side: float = -c.sg
		var way := roundi((posmod(c.b - c.a, track.n) * 0.7 + 10.0 / track.ds))
		for q in range(0, way, maxi(1, roundi((1.3 if _light else 0.62) / track.ds))):
			var i := posmod(int(c.mid) + q, track.n)
			var p := _at(i, (track.edge(i, side) + 0.72) * side, 0.0)
			out.append([p.x, p.z, track.heading(i) + _rng.randf_range(-0.12, 0.12), 1.12])
	return out

# The land.

## How far every corner of the land's mesh is from the road.
func _measure() -> void:
	_x0 = track.box.position.x - AROUND
	_z0 = track.box.position.y - AROUND
	_nx = ceili((track.box.size.x + 2.0 * AROUND) / CELL) + 1
	_nz = ceili((track.box.size.y + 2.0 * AROUND) / CELL) + 1
	_far.resize(_nx * _nz)
	_far.fill(1e6)
	for i in range(0, track.n, 2):
		var a := int((track.x[i] - _x0) / CELL)
		var b := int((track.y[i] - _z0) / CELL)
		for q in range(b - 1, b + 3):
			for p in range(a - 1, a + 3):
				var d := Vector2(_x0 + p * CELL - track.x[i], _z0 + q * CELL - track.y[i]).length()
				if d < _far[q * _nx + p]: _far[q * _nx + p] = d
	# From there it spreads to its neighbours, once down and once up.
	var step := CELL
	var over := CELL * 1.36
	for q in _nz:
		for p in _nx:
			var at := q * _nx + p
			var d := _far[at]
			if p > 0: d = minf(d, _far[at - 1] + step)
			if q > 0:
				d = minf(d, _far[at - _nx] + step)
				if p > 0: d = minf(d, _far[at - _nx - 1] + over)
				if p < _nx - 1: d = minf(d, _far[at - _nx + 1] + over)
			_far[at] = d
	for q in range(_nz - 1, -1, -1):
		for p in range(_nx - 1, -1, -1):
			var at := q * _nx + p
			var d := _far[at]
			if p < _nx - 1: d = minf(d, _far[at + 1] + step)
			if q < _nz - 1:
				d = minf(d, _far[at + _nx] + step)
				if p < _nx - 1: d = minf(d, _far[at + _nx + 1] + over)
				if p > 0: d = minf(d, _far[at + _nx - 1] + over)
			_far[at] = d

## Metres to the middle of the road.
func away(x: float, z: float) -> float:
	var u := clampf((x - _x0) / CELL, 0.0, _nx - 1.001)
	var v := clampf((z - _z0) / CELL, 0.0, _nz - 1.001)
	var a := int(v) * _nx + int(u)
	u -= int(u)
	v -= int(v)
	return lerpf(lerpf(_far[a], _far[a + 1], u), lerpf(_far[a + _nx], _far[a + _nx + 1], u), v)

static func _hash(i: float, j: float) -> float:
	var s := sin(i * 127.1 + j * 311.7) * 43758.5453
	return s - floorf(s)

static func _noise(x: float, y: float) -> float:
	var i := floorf(x)
	var j := floorf(y)
	var u := x - i
	var v := y - j
	u = u * u * (3.0 - 2.0 * u)
	v = v * v * (3.0 - 2.0 * v)
	return lerpf(lerpf(_hash(i, j), _hash(i + 1, j), u), lerpf(_hash(i, j + 1), _hash(i + 1, j + 1), u), v)

## Height of the land: level round the track, low hills beyond.
func height(x: float, z: float, d: float) -> float:
	var e := track.half + TrackMaker.RUN + 6.0
	return smoothstep(e, e + 22.0, d) * (1.6 + 5.2 * _noise(x / 46.0 + 9.0, z / 46.0 + 3.0)) + smoothstep(e + 34.0, e + 78.0, d) * 6.0 * _noise(x / 70.0, z / 70.0)

func _wood(x: float, z: float) -> float:
	return _noise(x / 32.0 + 50.0, z / 32.0)

func _tint(x: float, z: float) -> Color:
	var q := 0.80 + 0.45 * _noise(x / 13.0, z / 13.0)
	var e := _noise(x / 21.0 + 40.0, z / 21.0)
	return Color(q * (1.06 + e * 0.3), q * (1.05 + e * 0.1), q * 0.92)

func _grass_mat() -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/grass.gdshader")
	m.set_shader_parameter("albedo_tex", load("res://assets/grass.jpg"))
	m.set_shader_parameter("light", Vector3(0.66, 0.72, 0.80))
	m.set_shader_parameter("sun_light", Vector3(SUNLIGHT.r, SUNLIGHT.g, SUNLIGHT.b) * 1.0)
	m.set_shader_parameter("sun_dir", SUN)
	return m

func _land() -> void:
	var v := PackedVector3Array()
	var c := PackedColorArray()
	var n := PackedVector3Array()
	var id := PackedInt32Array()
	for q in _nz:
		for p in _nx:
			var x := _x0 + p * CELL
			var z := _z0 + q * CELL
			var d := _far[q * _nx + p]
			v.append(Vector3(x, height(x, z, d) - 0.09, z))
			var t := _tint(x, z)
			c.append(t.darkened(0.42 * smoothstep(0.36, 0.55, _wood(x, z)) * smoothstep(track.half + 20.0, track.half + 30.0, d)))
	for q in _nz:
		for p in _nx:
			var at := q * _nx + p
			var gx := v[at + (1 if p < _nx - 1 else 0)].y - v[at - (1 if p > 0 else 0)].y
			var gz := v[at + (_nx if q < _nz - 1 else 0)].y - v[at - (_nx if q > 0 else 0)].y
			n.append(Vector3(-gx, 2.0 * CELL, -gz).normalized())
			if p < _nx - 1 and q < _nz - 1:
				id.append_array([at, at + 1, at + _nx + 1, at, at + _nx + 1, at + _nx])
	_mesh(_surface(v, n, c, PackedVector2Array(), id), _grass_mat())

func _surface(v: PackedVector3Array, n: PackedVector3Array, c: PackedColorArray, uv: PackedVector2Array, id: PackedInt32Array) -> ArrayMesh:
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = v
	a[Mesh.ARRAY_NORMAL] = n
	if c: a[Mesh.ARRAY_COLOR] = c
	if uv: a[Mesh.ARRAY_TEX_UV] = uv
	a[Mesh.ARRAY_INDEX] = id
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
	return m

## A band along the whole lap. across: for a sample, [offset, height] from left to right, the same number everywhere.
func _band(across: Callable, m: Material, tinted := false, long := 1.0) -> void:
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var c := PackedColorArray()
	var uv := PackedVector2Array()
	var id := PackedInt32Array()
	var w := 0
	for i in track.n + 1:
		var l: Array = across.call(i % track.n)
		w = l.size()
		for k in w:
			var p := _at(i % track.n, l[k].x, l[k].y)
			v.append(p)
			n.append(Vector3.UP)
			if tinted: c.append(_tint(p.x, p.z))
			uv.append(Vector2(i * track.ds / long, float(k) / (w - 1)))
		if i == track.n: break
		for k in w - 1:
			var a := i * w + k
			id.append_array([a, a + w, a + w + 1, a, a + w + 1, a + 1])
	_mesh(_surface(v, n, c, uv, id), m)

## Grass from the edge of the road to behind the barriers.
func _verge() -> void:
	var m := _grass_mat()
	_band(func(i: int) -> Array:
		var e := -track.edge(i, -1.0)
		return [Vector2(e - 0.9, -0.012), Vector2((e - track.half) / 2.0, -0.012), Vector2(-track.half - 0.05, -0.012), Vector2(-track.half + 0.03, 0.0)], m, true)
	_band(func(i: int) -> Array:
		var e := track.edge(i, 1.0)
		return [Vector2(track.half - 0.03, 0.0), Vector2(track.half + 0.05, -0.012), Vector2((e + track.half) / 2.0, -0.012), Vector2(e + 0.9, -0.012)], m, true)

# The road.

func set_floor(_asphalt: bool) -> void:
	super(true)
	floor_mat.set_shader_parameter("tint", Vector3(0.98, 0.96, 0.94))
	floor_mat.set_shader_parameter("mirror", 0.0)

func _floor() -> void:
	floor_mat = ShaderMaterial.new()
	floor_mat.shader = load("res://shaders/floor.gdshader")
	_share(floor_mat)
	_none = ImageTexture.create_from_image(Image.create_empty(1, 1, false, Image.FORMAT_RGBA8))
	floor_mat.set_shader_parameter("light_tex", _flat(Color(1.0, 0.985, 0.95)))
	floor_mat.set_shader_parameter("wear_tex", _flat(Color.BLACK))
	floor_mat.set_shader_parameter("barrier_tex", _none)
	set_floor(true)
	_band(func(_i: int) -> Array: return [Vector2(-track.half + 0.2, 0.0), Vector2(0, 0), Vector2(track.half - 0.2, 0.0)], floor_mat)

## White lines along both sides, scuffed by tyres.
func _edges() -> void:
	var img := Image.create_empty(256, 32, false, Image.FORMAT_RGB8)
	img.fill(Color("#e4e4de"))
	for q in 420:
		var at := Vector2i(_rng.randi() % 250, _rng.randi() % 31)
		var g := _rng.randf_range(0.45, 0.8)
		img.fill_rect(Rect2i(at, Vector2i(1 + _rng.randi() % 7, 1)), Color(g, g, g))
	img.generate_mipmaps()
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_texture = ImageTexture.create_from_image(img)
	m.albedo_color = Color(0.93, 0.93, 0.92)
	for s: float in [-1.0, 1.0]:
		var a := s * (track.half - 0.115)
		_band(func(_i: int) -> Array: return [Vector2(a - 0.086, 0.0), Vector2(a + 0.086, 0.0)], m, false, 3.0)

## Red and white, raised, beside the road: narrow where they begin and end.
func _kerbs() -> void:
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var uv := PackedVector2Array()
	var id := PackedInt32Array()
	var w := KERB_SHAPE.size()
	for side in 2:
		var on: Array = track.kerb[side]
		var sg := 1.0 if side else -1.0
		# Samples to the nearest end.
		var deep := PackedInt32Array()
		for i in track.n:
			var e := 0
			while e < 10 and on[posmod(i + e, track.n)] and on[posmod(i - e, track.n)]: e += 1
			deep.append(e)
		for i in track.n:
			var j := (i + 1) % track.n
			if not on[i] or not on[j]: continue
			var first := v.size()
			for q in [i, j]:
				var thin := minf(1.0, deep[q] / 8.0)
				for p: Vector2 in KERB_SHAPE:
					v.append(_at(q, sg * (track.half + p.x * (0.3 + 0.7 * thin)), p.y * (0.4 + 0.6 * thin)))
					n.append(Vector3.UP)
					uv.append(Vector2((i + (1 if q == j else 0)) * track.ds, p.x))
			for k in w - 1:
				var a := first + k
				id.append_array([a, a + w, a + w + 1, a, a + w + 1, a + 1] if side else [a, a + w + 1, a + w, a, a + 1, a + w + 1])
	if id.is_empty(): return
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/kerb.gdshader")
	_mesh(_surface(v, n, PackedColorArray(), uv, id), _share(m))

func _gate() -> float:
	return maxf(track.edge(0, -1.0), track.edge(0, 1.0)) + 0.9

# What stands round it.

## Floodlight masts: every 60 m or so, clear of the other lanes, the marshals and the grandstand.
func _masts() -> Array:
	var out := []
	for i in range(roundi(20.0 / track.ds), track.n, roundi(62.0 / track.ds)):
		for side: float in [1.0, -1.0]:
			var o := track.edge(i, side) + 5.0
			var p := _at(i, o * side, 0.0)
			if away(p.x, p.z) < o - 1.5 or _by_stand(p, 27.0): continue
			out.append([p.x, p.z])
			break
	return out

func _by_stand(p: Vector3, reach: float) -> bool:
	return _stand.size() > 0 and Vector2(p.x - _stand[0].x, p.z - _stand[0].z).length() < reach

func _ground(x: float, z: float) -> float:
	return height(x, z, away(x, z)) - 0.09

func _lights() -> void:
	var pole: Array[Transform3D] = []
	var foot: Array[Transform3D] = []
	var lamp: Array[Transform3D] = []
	var bar: Array[Transform3D] = []
	for c: Array in info.columns:
		var y := _ground(c[0], c[1])
		pole.append(Transform3D(Basis(), Vector3(c[0], y + 5.5, c[1])))
		foot.append(Transform3D(Basis(), Vector3(c[0], y + 0.8, c[1])))
		var i := track.nearest(c[0], c[1])
		var turn := Basis(Vector3.UP, -track.heading(i))
		bar.append(Transform3D(turn, Vector3(c[0], y + 11.0, c[1])))
		for q: float in [-1.1, -0.4, 0.4, 1.1]: lamp.append(Transform3D(turn, Vector3(c[0], y + 11.2, c[1]) + turn.x * q))
	var tube := func(r: float, h: float) -> CylinderMesh:
		var m := CylinderMesh.new()
		m.top_radius = r
		m.bottom_radius = r
		m.height = h
		m.radial_segments = 10
		m.rings = 1
		return m
	var grey := solid(Color("#8f979c"), null, 0.3, 0.0)
	_many(tube.call(0.075, 11.0), grey, pole, roof)
	_many(tube.call(0.18, 1.6), solid(YELLOW, null, 0.3), foot, roof)
	_many(_cube(Vector3(2.6, 0.08, 0.08)), grey, bar, roof)
	_many(_cube(Vector3(0.42, 0.26, 0.3)), solid(Color("#33383c"), null, 0.4, 0.0), lamp, roof)

func _cube(size: Vector3) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = size
	return b

## A wire fence on the outside of the circuit, with hoardings on it.
func _fence() -> void:
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var uv := PackedVector2Array()
	var id := PackedInt32Array()
	var post: Array[Transform3D] = []
	var boards := 0
	var says := ["KARTRACER", track.title.to_upper(), "SLOW DOWN", "KARTRACER", "NO CONTACT", track.title.to_upper()]
	var step := maxi(1, roundi(2.5 / track.ds))
	var board := solid(Color("#15171b"), null, 0.3, 0.0)
	for side: float in [-1.0, 1.0]:
		var was := Vector3.INF
		var k := 0
		var run_ := 0.0
		for q in range(0, track.n + step, step):
			var i := mini(q, track.n) % track.n
			var o := track.edge(i, side)
			var p := _at(i, (o + FENCE) * side, 0.0)
			var far_ := _at(i, (o + 15.0) * side, 0.0)
			if away(far_.x, far_.z) < o + 11.5 or away(p.x, p.z) < o + FENCE - 1.2 or _by_stand(p, 0.0):
				was = Vector3.INF
				k = 0
				continue
			post.append(Transform3D(Basis(), p + Vector3(0, 1.25, 0)))
			if was != Vector3.INF:
				var a := v.size()
				v.append_array([was, p, p + Vector3(0, 2.5, 0), was + Vector3(0, 2.5, 0)])
				var l := was.distance_to(p)
				uv.append_array([Vector2(run_, 2.5) * 5.0, Vector2(run_ + l, 2.5) * 5.0, Vector2(run_ + l, 0) * 5.0, Vector2(run_, 0) * 5.0])
				for e in 4: n.append(Vector3.UP)
				id.append_array([a, a + 1, a + 2, a, a + 2, a + 3])
				run_ += l
				k += 1
				if k % 11 == 5 and boards < (10 if _light else 22):
					# Readable from the road.
					var g := Node3D.new()
					var along := (p - was) * side * -1.0
					g.position = (p + was) / 2.0 - along.normalized().cross(Vector3.UP) * 0.1 * -1.0
					g.rotation.y = -atan2(along.z, along.x)
					roof.add_child(g)
					_box(Vector3(5.6, 1.15, 0.06), board, Vector3(0, 1.45, 0), g)
					var t := Label3D.new()
					t.text = says[boards % says.size()]
					t.font = load("res://assets/saira-condensed-latin-900-normal.woff2")
					t.font_size = 150
					t.pixel_size = 0.0052
					t.outline_size = 0
					t.double_sided = false
					t.modulate = YELLOW if boards % 2 else Color("#e6e6e0")
					t.position = Vector3(0, 1.45, 0.05)
					g.add_child(t)
					boards += 1
			was = p
	_many(_cube(Vector3(0.055, 2.55, 0.055)), solid(Color("#2a5445"), null, 0.2, 0.0), post, roof)
	if id.is_empty(): return
	var net := Image.create_empty(64, 64, false, Image.FORMAT_RGBA8)
	net.fill(Color(0.20, 0.30, 0.26, 0.0))
	for q in 64:
		for e in 4:
			net.set_pixel((q + e) % 64, q, Color(0.20, 0.30, 0.26, 0.9))
			net.set_pixel((63 - q + e) % 64, q, Color(0.20, 0.30, 0.26, 0.9))
	net.generate_mipmaps()
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.albedo_texture = ImageTexture.create_from_image(net)
	_mesh(_surface(v, n, PackedColorArray(), uv, id), m, Vector3.ZERO, roof)

## Pictures cut out of a sheet, crossed in pairs or threes. cell: which part of the sheet.
func _card(ways: int, cell: Rect2) -> ArrayMesh:
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var uv := PackedVector2Array()
	var id := PackedInt32Array()
	for q in ways:
		var d := Vector3(cos(PI * q / ways), 0, sin(PI * q / ways)) / 2.0
		var a := v.size()
		v.append_array([-d, d, d + Vector3.UP, -d + Vector3.UP])
		for e in 4: n.append(Vector3.UP)
		uv.append_array([Vector2(cell.position.x, cell.end.y), cell.end, Vector2(cell.end.x, cell.position.y), cell.position])
		id.append_array([a, a + 1, a + 2, a, a + 2, a + 3])
	return _surface(v, n, PackedColorArray(), uv, id)

func _cut_out(tex: String, bright: float, at: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	m.alpha_scissor_threshold = at
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.vertex_color_use_as_albedo = true
	m.albedo_texture = load(tex)
	m.albedo_color = Color(bright, bright, bright)
	return m

## Longer blades beside the road, most of them close to it.
func _tufts() -> void:
	var xf: Array[Transform3D] = []
	var c := PackedColorArray()
	for q in (2200 if _light else 9000):
		var side := 1 if _rng.randf() > 0.5 else 0
		var i := _rng.randi() % track.n
		var sg := 1.0 if side else -1.0
		var from := TrackMaker.KERB + 0.08 if track.kerb[side][i] else 0.08
		var wide: float = track.run[side][i] - 0.25
		if wide <= from: continue
		var o := from + pow(_rng.randf(), 1.6) * (wide - from)
		var w := _rng.randf_range(0.16, 0.32)
		xf.append(Transform3D(Basis(Vector3.UP, _rng.randf() * 3.0).scaled(Vector3(w, _rng.randf_range(0.07, 0.19), w)), _at(i, sg * (track.half + o), -0.016)))
		c.append(Color(_rng.randf_range(0.8, 1.0), _rng.randf_range(0.82, 1.0), _rng.randf_range(0.6, 0.8)))
	_many(_card(2, Rect2(0, 0, 1, 1)), _cut_out("res://assets/tuft.webp", 1.2, 0.35), xf, self, c)

func _trees() -> void:
	var xf: Array = [[], [], [], []]
	var c: Array = [PackedColorArray(), PackedColorArray(), PackedColorArray(), PackedColorArray()]
	var want := 220 if _light else 520
	var w := (_nx - 1) * CELL
	var h := (_nz - 1) * CELL
	for q in want * 14:
		if want == 0: break
		var x := _x0 + _rng.randf() * w
		var z := _z0 + _rng.randf() * h
		var d := away(x, z)
		if d < track.half + TrackMaker.RUN + 12.0 or _wood(x, z) < 0.4 or _by_stand(Vector3(x, 0, z), 34.0): continue
		var k := _rng.randi() % 4
		var tall := _rng.randf_range(3.0, 6.0) if k == 3 else _rng.randf_range(8.0, 14.0)
		var s := _rng.randf_range(0.95, 1.15)
		xf[k].append(Transform3D(Basis(Vector3.UP, _rng.randf() * 3.0).scaled(Vector3(tall * s, tall, tall * s)), Vector3(x, height(x, z, d) - 0.25, z)))
		var g := _rng.randf_range(0.78, 1.0)
		c[k].append(Color(g * _rng.randf_range(0.9, 1.0), g, g * 0.9))
		want -= 1
	for k in 4:
		var l: Array[Transform3D] = []
		l.assign(xf[k])
		_many(_card(3, Rect2((k % 2) / 2.0, (k / 2) / 2.0, 0.5, 0.5)), _cut_out("res://assets/trees.webp", 1.7, 0.42), l, roof, c[k])

## Level ground beside a straight stretch near the line, big enough for the grandstand: [where, heading].
func _stand_spot() -> Array:
	for q in range(0, track.n, roundi(6.0 / track.ds)):
		var i := (q + roundi(10.0 / track.ds)) % track.n
		if absf(wrapf(track.heading((i + 30) % track.n) - track.heading(posmod(i - 30, track.n)), -PI, PI)) > 0.1: continue
		for side: float in [1.0, -1.0]:
			var o := track.edge(i, side) + 5.5
			var c := _at(i, o * side, 0.0)
			var t := Vector3(track.tx[i], 0, track.ty[i])
			var out := Vector3(-track.ty[i], 0, track.tx[i]) * side
			var ok := true
			for l: float in [-21.0, -10.0, 0.0, 10.0, 21.0]:
				for d: float in [0.0, 9.0]:
					var p := c + t * l + out * d
					if away(p.x, p.z) < track.edge(i, side) + 4.0 + d * 0.6: ok = false
			if ok: return [c, -track.heading(i) + (0.0 if side > 0.0 else PI)]
	return []

func _grandstand() -> void:
	if _stand.is_empty(): return
	const LONG := 40.0
	var g := Node3D.new()
	g.position = _stand[0]
	g.rotation.y = _stand[1]
	roof.add_child(g)
	var step: Array[Transform3D] = []
	var shade := PackedColorArray()
	var box := func(at: Vector3, size: Vector3, c: Color) -> void:
		step.append(Transform3D(Basis.from_scale(size), at))
		shade.append(c)
	var body: Array[Transform3D] = []
	var worn := PackedColorArray()
	var head: Array[Transform3D] = []
	var skin := PackedColorArray()
	var coats := [Color("#c7362e"), Color("#2c56a8"), Color("#e8e6df"), Color("#23262b"), Color("#e3b62a"), Color("#3d7b56"), Color("#8a8f98"), Color("#d77f35")]
	var faces := [Color("#e1b48f"), Color("#8d5b3c"), Color("#c98f66"), Color("#f0cbaa")]
	for i in 8:
		box.call(Vector3(0, 0.25 + i * 0.24, i * 0.85), Vector3(LONG, 0.5 + i * 0.48, 0.85), Color("#a9a9a5") if i % 2 else Color("#9c9d9a"))
		var e := -LONG / 2.0 + 0.6
		while e < LONG / 2.0:
			if _rng.randf() < (0.4 if _light else 0.66):
				var y := 0.5 + i * 0.48
				var x := e + _rng.randf() * 0.1
				body.append(Transform3D(Basis(Vector3.UP, _rng.randf() - 0.5).scaled(Vector3(0.42, 0.64, 0.30)), Vector3(x, y + 0.36, i * 0.85 + 0.1)))
				worn.append(coats[_rng.randi() % coats.size()].srgb_to_linear())
				head.append(Transform3D(Basis(), Vector3(x, y + 0.80, i * 0.85 + 0.08)))
				skin.append(faces[_rng.randi() % faces.size()].srgb_to_linear())
			e += 0.62
	for i in 6: box.call(Vector3(-LONG / 2.0 + i * 8.0, 3.6, 7.3), Vector3(0.22, 7.2, 0.22), Color("#d7dadb"))
	box.call(Vector3(0, 7.3, 3.1), Vector3(LONG + 2.0, 0.18, 10.4), Color("#dfe2e2"))
	box.call(Vector3(0, 7.05, -2.1), Vector3(LONG + 2.0, 0.7, 0.12), Color("#0d7a66"))
	box.call(Vector3(0, 3.2, 7.6), Vector3(LONG, 6.4, 0.15), Color("#c9cbc8"))
	for i in shade.size(): shade[i] = shade[i].srgb_to_linear()
	_many(_cube(Vector3.ONE), solid(Color.WHITE, null, 0.1, 0.0), step, g, shade)
	var round_ := SphereMesh.new()
	round_.radius = 0.5
	round_.height = 1.0
	round_.radial_segments = 8
	round_.rings = 4
	_many(round_, solid(Color.WHITE, null, 0.05, 0.0), body, g, worn)
	var ball := round_.duplicate() as SphereMesh
	ball.radius = 0.115
	ball.height = 0.25
	_many(ball, solid(Color.WHITE, null, 0.1, 0.0), head, g, skin)
	var l := Label3D.new()
	l.text = track.title.to_upper()
	l.font = load("res://assets/saira-condensed-latin-900-normal.woff2")
	l.font_size = 150
	l.pixel_size = 0.0036
	l.outline_size = 0
	l.modulate = Color("#e6e6e0")
	l.position = Vector3(0, 7.05, -2.17)
	l.rotation.y = PI
	g.add_child(l)
