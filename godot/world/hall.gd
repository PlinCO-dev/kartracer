class_name Hall
extends Node3D
## The indoor arena: floor, HDPE barriers, tyres, columns, walls, roof and light fixtures.
## Every light here is baked. The only live lights are for the karts.

const YELLOW := Color("#f0d312")
const RED := Color("#8a1e26")
var track: TrackData
var info: Dictionary
var floor_mat: ShaderMaterial
var line_mesh: MeshInstance3D
var _drawn := {}                # block -> [multimesh, number, its place, material]
var _tyre_mm: MultiMesh
var _tyre_at: Array[Transform3D] = []
var roof := Node3D.new()        # hidden from the top-down camera
var _rect := Vector4()
var rubber := TyreRubber.new()

## The hall a track belongs in.
static func of(t: TrackData) -> Hall:
	return OutdoorHall.new() if t.out else BuiltHall.new() if t.made else IndoorHall.new() if t.id == "indoor350" else Hall.new()

## Surroundings for the karts' own lighting. Null: the baked hall's.
func environment() -> Environment:
	return null

## How far there is anything to see, m.
func far() -> float:
	return 160.0

func sun_energy() -> float:
	return 1.5

## Rubber left by the tyres. Called for each kart sixty times a second.
func skid(k: KartPhysicsSolver) -> void:
	rubber.lay(k)

## For a restart.
func reset() -> void:
	rubber.clear()

func _rubber() -> void:
	add_child(rubber)
	rubber.setup(track)
	rubber.dress(floor_mat)

func build(t: TrackData) -> void:
	track = t
	info = JSON.parse_string(FileAccess.get_file_as_string("res://assets/hall.json"))
	var r: Array = info.rect
	_rect = Vector4(r[0], r[1], r[2], r[3])
	add_child(roof)
	_floor()
	_rubber()
	_kerbs()
	_shell()
	_start()
	_racing_line()
	_cracks()
	_tvs()

func _share(m: ShaderMaterial) -> ShaderMaterial:
	m.set_shader_parameter("hall_light", load("res://assets/hall_light.png"))
	m.set_shader_parameter("hall_rect", _rect)
	m.set_shader_parameter("led_grid", Vector2(info.grid[0], info.grid[1]))
	m.set_shader_parameter("led_half", Vector2(info.led[0], info.led[1]))
	m.set_shader_parameter("led_h", info.led_h)
	return m

func solid(tint := Color.WHITE, tex: Texture2D = null, gloss := 0.5, ground := 0.35) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/solid.gdshader")
	m.set_shader_parameter("tint", tint)
	m.set_shader_parameter("gloss", gloss)
	m.set_shader_parameter("ground", ground)
	if tex:
		m.set_shader_parameter("albedo_tex", tex)
	return _share(m)

func _mesh(mesh: Mesh, m: Material, at := Vector3.ZERO, parent: Node3D = self) -> MeshInstance3D:
	var i := MeshInstance3D.new()
	i.mesh = mesh
	i.material_override = m
	i.position = at
	i.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(i)
	return i

func _box(size: Vector3, m: Material, at: Vector3, parent: Node3D = self) -> MeshInstance3D:
	var b := BoxMesh.new()
	b.size = size
	return _mesh(b, m, at, parent)

func _many(mesh: Mesh, m: Material, xf: Array[Transform3D], parent: Node3D = self, colors := PackedColorArray()) -> MultiMesh:
	if xf.is_empty():
		return null
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = colors.size() > 0
	mm.mesh = mesh
	mm.instance_count = xf.size()
	for i in xf.size():
		mm.set_instance_transform(i, xf[i])
		if colors.size() > 0:
			mm.set_instance_color(i, colors[i])
	var n := MultiMeshInstance3D.new()
	n.multimesh = mm
	n.material_override = m
	n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(n)
	return mm

func set_floor(asphalt: bool) -> void:
	floor_mat.set_shader_parameter("albedo_tex", load("res://assets/asphalt.jpg" if asphalt else "res://assets/concrete.jpg"))
	floor_mat.set_shader_parameter("normal_tex", load("res://assets/asphalt-n.jpg" if asphalt else "res://assets/concrete-n.jpg"))
	floor_mat.set_shader_parameter("tile", 3.2 if asphalt else 4.0)
	floor_mat.set_shader_parameter("gloss", 0.12 if asphalt else 1.0)
	floor_mat.set_shader_parameter("tint", Vector3(0.62, 0.62, 0.64) if asphalt else Vector3(0.81, 0.79, 0.74))
	track.set_floor(1 if asphalt else 0)

func _floor() -> void:
	floor_mat = ShaderMaterial.new()
	floor_mat.shader = load("res://shaders/floor.gdshader")
	_share(floor_mat)
	floor_mat.set_shader_parameter("light_tex", load("res://assets/floor_light.png"))
	floor_mat.set_shader_parameter("wear_tex", load("res://assets/floor_wear.png"))
	floor_mat.set_shader_parameter("barrier_tex", load("res://assets/barrier_map.png"))
	floor_mat.set_shader_parameter("detail_tex", load("res://assets/concrete-d.jpg"))
	set_floor(false)
	var p := PlaneMesh.new()
	p.size = Vector2(_rect.z, _rect.w)
	_mesh(p, floor_mat, Vector3(_rect.x + _rect.z / 2, 0, _rect.y + _rect.w / 2))

## Every barrier, for BarrierWorld to make a body of: [where its middle stands, length, what loosen() needs].
func blocks() -> Array:
	return info.blocks.map(func(b: Array) -> Array: return [Vector3(b[0], 0, b[1]), b[3], b])

## Gives a barrier a mesh of its own, fine enough to dent, in place of its share of the big one.
func loosen(b: Variant) -> MeshInstance3D:
	if not _drawn.has(b):
		return null
	var d: Array = _drawn[b]
	d[0].set_instance_transform(d[1], Transform3D(Basis.from_scale(Vector3.ONE * 0.0001), (d[2] as Transform3D).origin))
	var m := MeshInstance3D.new()
	m.mesh = unit(true)
	m.material_override = d[3].duplicate()
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(m)
	m.global_transform = d[2]
	return m

func mend(b: Variant, m: MeshInstance3D) -> void:
	var d: Array = _drawn[b]
	d[0].set_instance_transform(d[1], d[2])
	m.queue_free()

## Loose tyres that lean on a stretch of wall: their numbers.
func tyres_by(at: Vector3, reach: float) -> PackedInt32Array:
	var l := PackedInt32Array()
	for i in _tyre_at.size():
		if Vector2(_tyre_at[i].origin.x - at.x, _tyre_at[i].origin.z - at.z).length() < reach:
			l.append(i)
	return l

func shift_tyre(i: int, by: Transform3D) -> void:
	_tyre_mm.set_instance_transform(i, by * _tyre_at[i])

func barriers() -> void:
	var lists: Array = [[], [], [], []]
	var n := 0
	for b in info.blocks:
		var bs := Basis(Vector3.UP, -b[2]).scaled_local(Vector3(b[3], 1, 1))
		var k := int(b[4])
		n += 1
		if k == 0 and n % 11 == 3:
			k = 3
		_drawn[b] = [k, lists[k].size(), Transform3D(bs, Vector3(b[0], 0, b[1])), null]
		lists[k].append(_drawn[b][2])
	var one := unit()
	var mms := []
	for k in 4:
		var a: Array[Transform3D] = []
		a.assign(lists[k])
		mms.append(_many(one, block_mat(k), a))
	for b in _drawn:
		var k: int = _drawn[b][0]
		_drawn[b][0] = mms[k]
		_drawn[b][3] = block_mat(k)
	# Worn kart slicks stand behind the blocks; tractor tyres lie round the columns.
	var ty: Array[Transform3D] = []
	for q in info.tyres:
		ty.append(Transform3D((Basis(Vector3.UP, -q[2]) * Basis(Vector3.RIGHT, PI / 2)).scaled(Vector3.ONE * q[3]), Vector3(q[0], 0.2 * q[3], q[1])))
	_tyre_at = ty
	_tyre_mm = _many(_tyre([Vector2(0.12, -0.10), Vector2(0.19, -0.10), Vector2(0.20, -0.07), Vector2(0.187, 0.0), Vector2(0.20, 0.07), Vector2(0.19, 0.10)], 11), solid(Color("#1d1d1f"), null, 0.3), ty)
	var bt: Array[Transform3D] = []
	for q in info.big:
		bt.append(Transform3D(Basis(Vector3.UP, q[2]), Vector3(q[0], 0.24, q[1])))
	_many(_tyre([Vector2(0.36, -0.20), Vector2(0.62, -0.24), Vector2(0.76, -0.20), Vector2(0.80, 0.0), Vector2(0.76, 0.20), Vector2(0.62, 0.24), Vector2(0.36, 0.20), Vector2(0.33, 0.0), Vector2(0.36, -0.20)], 36, 0.045), solid(Color("#19191b"), null, 0.2), bt)

## What a barrier is drawn with, a metre long.
func unit(fine := false) -> ArrayMesh:
	return block_mesh(fine)

static var _block := {}
var _block_mats := {}

## 0 yellow, 1 black, 2 red, 3 yellow with a dark panel.
func block_mat(k: int) -> ShaderMaterial:
	if not _block_mats.has(k):
		var tex: Texture2D = load("res://assets/barrier-%s.jpg" % ["yellow", "black", "yellow", "panel"][k])
		_block_mats[k] = solid(Color(1, 0.16, 0.12) if k == 2 else Color.WHITE, tex, 0.8 if k == 1 else 0.65)
		_block_mats[k].shader = load("res://shaders/barrier_flex.gdshader")
	return _block_mats[k]

## One moulded HDPE unit, a metre long: sides that lean in, a softened lip, and a top whose rounded tongue
## laps over the next block. A raised badge with a hand hole sits in the middle. fine: cut up small, to dent.
static func block_mesh(fine := false) -> ArrayMesh:
	if _block.has(fine):
		return _block[fine]
	var s := SurfaceTool.new()
	s.begin(Mesh.PRIMITIVE_TRIANGLES)
	var h := 0.47
	var tri := func(p: Array, uv: Array, c: Color) -> void:
		var n: Vector3 = (p[2] - p[0]).cross(p[1] - p[0]).normalized()
		for i in 3:
			s.set_color(c)
			s.set_normal(n)
			s.set_uv(uv[i])
			s.add_vertex(p[i])
	var quad := func(a: Vector3, b: Vector3, c: Vector3, d: Vector3, u0: Vector2, u1: Vector2, col := Color.WHITE) -> void:
		var t := [Vector2(u0.x, u1.y), Vector2(u1.x, u1.y), Vector2(u1.x, u0.y), Vector2(u0.x, u0.y)]
		# a to b is the long way.
		var nx := 14 if fine and (b - a).length() > 0.8 else 1
		var ny := 5 if nx > 1 and (d - a).length() > 0.2 else 1
		for ix in nx:
			for iy in ny:
				var p := []
				var uv := []
				for g: Vector2 in [Vector2(ix, iy), Vector2(ix + 1, iy), Vector2(ix + 1, iy + 1), Vector2(ix, iy + 1)]:
					var w := Vector2(g.x / nx, g.y / ny)
					p.append(a.lerp(b, w.x).lerp(d.lerp(c, w.x), w.y))
					uv.append((t[0] as Vector2).lerp(t[1], w.x).lerp((t[3] as Vector2).lerp(t[2], w.x), w.y))
				tri.call([p[0], p[2], p[1]], [uv[0], uv[2], uv[1]], col)
				tri.call([p[0], p[3], p[2]], [uv[0], uv[3], uv[2]], col)
	# Wall profile, half width against height.
	var prof := [Vector2(0.24, 0.0), Vector2(0.222, h - 0.045), Vector2(0.214, h - 0.014), Vector2(0.196, h)]
	var vs := [0.99, 0.12, 0.07, 0.03]
	for q in [1.0, -1.0]:
		for i in 3:
			var g := 0.006 if i == 0 else 0.004
			var lo: Vector2 = prof[i]
			var hi: Vector2 = prof[i + 1]
			quad.call(Vector3((-0.5 + g) * q, lo.y, lo.x * q), Vector3((0.5 - g) * q, lo.y, lo.x * q), Vector3((0.5 - g) * q, hi.y, hi.x * q), Vector3((-0.5 + g) * q, hi.y, hi.x * q), Vector2(0.01, vs[i + 1]), Vector2(0.99, vs[i]))
		quad.call(Vector3((0.5 - 0.006) * q, 0, 0.24 * q), Vector3((0.5 - 0.006) * q, 0, -0.24 * q), Vector3((0.5 - 0.006) * q, h - 0.01, -0.2 * q), Vector3((0.5 - 0.006) * q, h - 0.01, 0.2 * q), Vector2(0.02, 0.1), Vector2(0.06, 0.9), Color(0.5, 0.5, 0.5))
	var w := 0.196
	var steps := 10
	var bow := func(z: float) -> float: return 0.105 * (1.0 - (z / w) * (z / w))
	for i in steps:
		var z0 := -w + 2.0 * w * i / steps
		var z1 := -w + 2.0 * w * (i + 1) / steps
		var a := Vector3(-0.5 + bow.call(z0) - 0.004, h, z0)
		var b := Vector3(-0.5 + bow.call(z1) - 0.004, h, z1)
		var c := Vector3(0.5 + bow.call(z1), h + 0.007, z1)
		var d := Vector3(0.5 + bow.call(z0), h + 0.007, z0)
		quad.call(b, c, d, a, Vector2(0.06, 0.01), Vector2(0.94, 0.11))
		# Edge of the tongue.
		quad.call(c, c - Vector3(0, 0.03, 0), d - Vector3(0, 0.03, 0), d, Vector2(0.1, 0.02), Vector2(0.2, 0.06), Color(0.72, 0.72, 0.72))
	var ring := func(rx: float, rz: float, y: float, c: Color) -> void:
		var pts: Array = []
		for i in 20:
			var t := TAU * i / 20
			pts.append(Vector3(0.05 + signf(cos(t)) * (rx - rz) + cos(t) * rz, y, sin(t) * rz))
		for i in 20:
			tri.call([Vector3(0.05, y, 0), pts[i], pts[(i + 1) % 20]], [Vector2(0.3, 0.05), Vector2(0.35, 0.03), Vector2(0.35, 0.06)], c)
	ring.call(0.205, 0.082, h + 0.009, Color(0.80, 0.80, 0.80))
	ring.call(0.190, 0.069, h + 0.0105, Color(1.0, 1.0, 1.0))
	ring.call(0.085, 0.036, h + 0.012, Color(0.035, 0.032, 0.03))
	_block[fine] = s.commit()
	return _block[fine]

## Turned shape from a profile of (radius, height); lug lifts every other segment into a tread bar.
func _tyre(prof: Array, seg: int, lug := 0.0) -> ArrayMesh:
	var s := SurfaceTool.new()
	s.begin(Mesh.PRIMITIVE_TRIANGLES)
	s.set_smooth_group(0)
	var rmax := 0.0
	for p in prof: rmax = maxf(rmax, p.x)
	for i in seg:
		var a := TAU * i / seg
		var b := TAU * (i + 1) / seg
		var ea := 1.0 + (lug if i % 4 < 2 else 0.0)
		var eb := 1.0 + (lug if (i + 1) % 4 < 2 else 0.0)
		for k in prof.size() - 1:
			var p: Vector2 = prof[k]
			var q: Vector2 = prof[k + 1]
			var rim := rmax * 0.93
			var pa := p.x * (ea if p.x > rim else 1.0)
			var pb := p.x * (eb if p.x > rim else 1.0)
			var qa := q.x * (ea if q.x > rim else 1.0)
			var qb := q.x * (eb if q.x > rim else 1.0)
			var v := [Vector3(cos(a) * pa, p.y, sin(a) * pa), Vector3(cos(b) * pb, p.y, sin(b) * pb), Vector3(cos(b) * qb, q.y, sin(b) * qb), Vector3(cos(a) * qa, q.y, sin(a) * qa)]
			for j in [0, 1, 2, 0, 2, 3]:
				s.add_vertex(v[j])
	s.generate_normals()
	return s.commit()

func _kerbs() -> void:
	var s := SurfaceTool.new()
	s.begin(Mesh.PRIMITIVE_TRIANGLES)
	for side in 2:
		var sg := 1.0 if side == 1 else -1.0
		for i in track.n:
			var j := (i + 1) % track.n
			if track.kerb[side][i] < 0.5 or track.kerb[side][j] < 0.5:
				continue
			var o0 := (track.half - 0.62) * sg
			var o1 := (track.half - 0.02) * sg
			var u0 := i * track.ds
			var u1 := u0 + track.ds
			var a := _at(i, o0, 0.006)
			var b := _at(j, o0, 0.006)
			var c := _at(j, o1, 0.022)
			var d := _at(i, o1, 0.022)
			var q := [[a, u0, 0.0], [b, u1, 0.0], [c, u1, 1.0], [a, u0, 0.0], [c, u1, 1.0], [d, u0, 1.0]]
			if sg < 0.0:
				q.reverse()
			for v in q:
				s.set_normal(Vector3.UP)
				s.set_uv(Vector2(v[1], v[2]))
				s.add_vertex(v[0])
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/kerb.gdshader")
	_mesh(s.commit(), _share(m))

func _at(i: int, o: float, h: float) -> Vector3:
	return Vector3(track.x[i] - track.ty[i] * o, h, track.y[i] + track.tx[i] * o)

func _shell() -> void:
	var w := _rect.z
	var d := _rect.w
	var cx := _rect.x + w / 2
	var cz := _rect.y + d / 2
	var h: float = info.h
	var dark := StandardMaterial3D.new()
	dark.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dark.albedo_color = Color("#101014")
	var ceil := PlaneMesh.new()
	ceil.size = Vector2(w, d)
	ceil.flip_faces = true
	_mesh(ceil, dark, Vector3(cx, h, cz), roof)
	var red := solid(RED, null, 0.15, 0.2)
	var grey := solid(Color("#54565b"), null, 0.15, 0.0)
	var steel := solid(Color("#b9bdc2"), null, 0.4, 0.2)
	for k in 4:
		var side := k % 2 == 0
		var len := w if side else d
		var g := Node3D.new()
		g.position = Vector3(cx, 0, _rect.y if k == 0 else _rect.y + d) if side else Vector3(_rect.x if k == 1 else _rect.x + w, 0, cz)
		g.rotation.y = [0.0, PI / 2, PI, -PI / 2][k]
		roof.add_child(g)
		_box(Vector3(len, h, 0.2), red, Vector3(0, h / 2, 0), g)
		_box(Vector3(len, 1.5, 0.06), grey, Vector3(0, 2.0, 0.12), g)
		_box(Vector3(len, 1.7, 0.08), solid(Color("#34353a"), null, 0.1, 0.0), Vector3(0, h - 0.85, 0.12), g)
		_box(Vector3(len - 1, 0.05, 0.34), solid(Color("#8f9296"), null, 1.0), Vector3(0, 1.06, 2.4), g)
		_box(Vector3(len - 1, 0.09, 0.30), solid(Color("#141518"), null, 0.6), Vector3(0, 0.99, 2.4), g)
		_dress(g, len, k)
		var rails: Array[Transform3D] = []
		var pil: Array[Transform3D] = []
		var q := -len / 2 + 1
		while q < len / 2 - 1:
			rails.append(Transform3D(Basis(), Vector3(q, 0.52, 2.4)))
			q += 0.6
		q = -len / 2 + 4
		while q < len / 2:
			pil.append(Transform3D(Basis(), Vector3(q, h / 2, 0.15)))
			q += 8.5
		var rb := BoxMesh.new()
		rb.size = Vector3(0.035, 1.04, 0.035)
		_many(rb, solid(Color("#1c1d20"), null, 0.2), rails, g)
		var pb := BoxMesh.new()
		pb.size = Vector3(0.6, h, 0.35)
		_many(pb, red, pil, g)
	# Roof beams, a duct, and the fixtures themselves.
	var led := StandardMaterial3D.new()
	led.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	led.albedo_color = Color(5.5, 5.45, 5.2)
	var nx := int(info.grid[0])
	var ny := int(info.grid[1])
	var fx: Array[Transform3D] = []
	for i in nx:
		for j in ny:
			fx.append(Transform3D(Basis(), Vector3(_rect.x + w * (i + 0.5) / nx, info.led_h, _rect.y + d * (j + 0.5) / ny)))
	var lb := BoxMesh.new()
	lb.size = Vector3(info.led[0] * 2, 0.06, info.led[1] * 2)
	if info.get("fixtures", true):
		_many(lb, led, fx, roof)
	var beam := StandardMaterial3D.new()
	beam.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	beam.albedo_color = Color("#3c0f14")
	for j in range(1, ny):
		_box(Vector3(w, 0.5, 0.26), beam, Vector3(cx, h - 0.92, _rect.y + d * j / ny), roof)
	for j in range(1, nx, 2):
		_box(Vector3(0.26, 0.42, d), beam, Vector3(_rect.x + w * j / nx, h - 0.88, cz), roof)
	var joist: Array[Transform3D] = []
	var web: Array[Transform3D] = []
	var x := _rect.x
	while x < _rect.x + w:
		joist.append(Transform3D(Basis(), Vector3(x, h - 0.05, cz)))
		joist.append(Transform3D(Basis(), Vector3(x, h - 0.62, cz)))
		var z := _rect.y
		var up_ := true
		while z < _rect.y + d:
			web.append(Transform3D(Basis(Vector3(0, 0, 1), Vector3(0, 0.57, 0.62 if up_ else -0.62), Vector3(1, 0, 0)), Vector3(x, h - 0.335, z + 0.31)))
			z += 0.62
			up_ = not up_
		x += 2.6
	var jb := BoxMesh.new()
	jb.size = Vector3(0.07, 0.05, d)
	var jm := StandardMaterial3D.new()
	jm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	jm.albedo_color = Color("#24252a")
	jm.cull_mode = BaseMaterial3D.CULL_DISABLED
	_many(jb, jm, joist, roof)
	var wq := QuadMesh.new()
	wq.size = Vector2(0.03, 1.0)
	_many(wq, jm, web, roof)
	# Air ducts and a sprinkler main run the length of the hall under the joists.
	var pale := StandardMaterial3D.new()
	pale.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	pale.albedo_color = Color("#4b4a4a")
	for q in [[0.27, 0.32], [0.71, 0.32], [0.46, 0.06], [0.93, 0.06]]:
		var c := CylinderMesh.new()
		c.top_radius = q[1]
		c.bottom_radius = q[1]
		c.height = w
		c.radial_segments = 12
		var i := _mesh(c, pale if q[1] > 0.1 else beam, Vector3(cx, h - 0.75 - q[1], _rect.y + d * q[0]), roof)
		i.rotation.z = PI / 2
	var lo: Array[Transform3D] = []
	var up: Array[Transform3D] = []
	for c in info.columns:
		lo.append(Transform3D(Basis(), Vector3(c[0], 0.9, c[1])))
		up.append(Transform3D(Basis(), Vector3(c[0], 1.8 + (h - 1.8) / 2, c[1])))
	var c1 := BoxMesh.new()
	c1.size = Vector3(0.3, 1.8, 0.3)
	_many(c1, solid(YELLOW, null, 0.3), lo)
	var c2 := BoxMesh.new()
	c2.size = Vector3(0.28, h - 1.8, 0.28)
	_many(c2, solid(Color("#c9cacb"), null, 0.2, 0.0), up, roof)

## Banners in black frames, notices, a roller door and screens: the wall as the photographs show it, with
## this game's own names on it.
func _dress(g: Node3D, len: float, k: int) -> void:
	var black := solid(Color("#101114"), null, 0.35, 0.0)
	var frame := solid(Color("#2c2e33"), null, 0.5, 0.0)
	var words := [["KARTRACER", track.title.to_upper(), "SLOW DOWN", "PIT ENTRY"], ["KARTRACER", "KEEP LEFT", track.title.to_upper()], [track.title.to_upper(), "KARTRACER", "NO CONTACT", "START  FINISH"], ["KARTRACER", "SLOW DOWN", track.title.to_upper()]][k] as Array
	var n := words.size()
	for i in n:
		var x := len * ((i + 0.5) / n - 0.5) + (1.7 if i % 2 else -1.2)
		var bw := 7.4 if i % 2 == 0 else 5.6
		_box(Vector3(bw, 1.45, 0.05), black, Vector3(x, 3.75, 0.24), g)
		for s in [-1.0, 1.0]:
			_box(Vector3(bw + 0.2, 0.07, 0.12), frame, Vector3(x, 3.75 + s * 0.79, 0.27), g)
			_box(Vector3(0.07, 1.65, 0.12), frame, Vector3(x + s * (bw / 2 + 0.07), 3.75, 0.27), g)
		var warn: bool = words[i] in ["SLOW DOWN", "NO CONTACT", "KEEP LEFT"]
		var l := Label3D.new()
		l.text = words[i]
		l.font = load("res://assets/saira-condensed-latin-900-normal.woff2")
		l.font_size = 150
		l.pixel_size = 0.0055
		l.modulate = YELLOW if warn else Color("#d9d9d4") if i % 2 else Color("#d2343c")
		l.outline_size = 0
		l.position = Vector3(x, 3.75, 0.34)
		g.add_child(l)
		# Framed notices at eye level.
		for q in 3:
			var px := x + (q - 1) * 1.7
			_box(Vector3(0.62, 0.86, 0.03), black, Vector3(px, 1.95, 0.17), g)
			_box(Vector3(0.52, 0.76, 0.035), solid([Color("#3a4a5e"), Color("#a9aaa6"), Color("#7b2a2e")][(q + i) % 3], null, 0.3, 0.0), Vector3(px, 1.95, 0.175), g)
	if k % 2 == 0:
		var white := solid(Color("#c4c5c3"), null, 0.4, 0.15)
		_box(Vector3(3.6, 2.9, 0.06), white, Vector3(len * 0.12, 1.45, 0.16), g)
		var slats: Array[Transform3D] = []
		for i in 14:
			slats.append(Transform3D(Basis(), Vector3(len * 0.12, 0.12 + i * 0.2, 0.2)))
		var sb := BoxMesh.new()
		sb.size = Vector3(3.6, 0.02, 0.02)
		_many(sb, solid(Color("#7d7e7d"), null, 0.2, 0.0), slats, g)

## Timing screens hung on a few columns near the track.
func _tvs() -> void:
	var at := 0
	for i in info.columns.size():
		if i % 7 != 2:
			continue
		var c: Array = info.columns[i]
		at += 1
		for s in [-1.0, 1.0]:
			_box(Vector3(1.24, 0.74, 0.05), solid(Color("#0b0c0e"), null, 0.8, 0.0), Vector3(c[0], 2.75, c[1] + s * 0.22), roof)
			var m := StandardMaterial3D.new()
			m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			m.albedo_color = Color(0.05, 0.16, 0.34) if at % 2 else Color(0.09, 0.10, 0.13)
			_box(Vector3(1.16, 0.66, 0.05), m, Vector3(c[0], 2.75, c[1] + s * 0.226), roof)
			var l := Label3D.new()
			l.text = track.title.to_upper() + "\nLIVE TIMING" if at % 2 else "KARTRACER\nNEXT HEAT"
			l.font = load("res://assets/saira-condensed-latin-700-normal.woff2")
			l.font_size = 64
			l.pixel_size = 0.0036
			l.outline_size = 0
			l.position = Vector3(c[0], 2.75, c[1] + s * 0.254)
			l.rotation.y = 0.0 if s > 0 else PI
			roof.add_child(l)

## Hairline cracks: thin dark ribbons that wander across the slab and fade at both ends.
func _cracks() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var s := SurfaceTool.new()
	s.begin(Mesh.PRIMITIVE_TRIANGLES)
	for n in 46:
		var i := rng.randi() % track.n
		var p := _at(i, rng.randf_range(-track.half, track.half), 0.0035)
		var a := rng.randf() * TAU
		var steps := rng.randi_range(12, 44)
		for k in steps:
			a += rng.randfn(0.0, 0.22)
			var q := p + Vector3(cos(a), 0, sin(a)) * rng.randf_range(0.05, 0.14)
			var side := Vector3(-sin(a), 0, cos(a)) * rng.randf_range(0.0012, 0.0032)
			var f := 0.62 * sin(PI * (k + 0.5) / steps)
			for v in [p - side, q - side, q + side, p - side, q + side, p + side]:
				s.set_color(Color(0.07, 0.065, 0.06, f))
				s.add_vertex(v)
			p = q
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.vertex_color_use_as_albedo = true
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	_mesh(s.commit(), m)

func _start() -> void:
	var g := Node3D.new()
	g.position = Vector3(track.x[0], 0, track.y[0])
	g.rotation.y = -track.heading(0)
	add_child(g)
	var img := Image.create(4, 32, false, Image.FORMAT_RGB8)
	for i in 4:
		for j in 32:
			img.set_pixel(i, j, Color("#141414") if (i + j) % 2 else Color("#dcdcd6"))
	var pm := PlaneMesh.new()
	pm.size = Vector2(0.8, track.half * 2)
	var sm := StandardMaterial3D.new()
	sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sm.albedo_texture = ImageTexture.create_from_image(img)
	sm.albedo_color = Color(0.78, 0.77, 0.74)
	sm.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	_mesh(pm, sm, Vector3(0, 0.008, 0), g)
	var up := Node3D.new()
	g.add_child(up)
	roof.visibility_changed.connect(func() -> void: up.visible = roof.visible)
	var steel := solid(Color("#a9adb2"), null, 0.5)
	var z := _gate()
	for s in [-1.0, 1.0]:
		_box(Vector3(0.2, 4.1, 0.2), steel, Vector3(0, 2.05, s * z), up)
	_box(Vector3(0.24, 1.0, z * 2), solid(Color("#141518"), null, 0.3, 0.0), Vector3(0, 3.6, 0), up)
	for s in [-1.0, 1.0]:
		var l := Label3D.new()
		l.text = "KARTRACER"
		l.font = load("res://assets/saira-condensed-latin-900-normal.woff2")
		l.font_size = 160
		l.pixel_size = 0.0045
		l.modulate = YELLOW
		l.outline_size = 0
		l.position = Vector3(s * 0.13, 3.6, 0)
		l.rotation.y = s * PI / 2
		up.add_child(l)

## From the middle of the road to the posts over the start line.
func _gate() -> float:
	return track.half + 0.75

func _racing_line() -> void:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.vertex_color_use_as_albedo = true
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	line_mesh = _mesh(ArrayMesh.new(), m)
	line_mesh.visible = false
	draw_line_of(track.line_o, track.line_v)

## The line on the floor: green for power, yellow for holding it, red for braking. For each sample of the track
## off: metres right of the middle, v: speed there.
func draw_line_of(off: Variant, v: Variant) -> void:
	var s := SurfaceTool.new()
	s.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in track.n:
		var j := (i + 1) % track.n
		if i % 4 > 1:
			continue
		var a: float = (v[(i + 4) % track.n] ** 2 - v[i] ** 2) / (8.0 * track.ds)
		var c := Color("#2fd26a") if a > 0.3 else Color("#ff4336") if a < -1.2 else Color("#f0d312")
		c.a = 0.8
		var o: float = off[i]
		var p: float = off[j]
		var q := [_at(i, o - 0.07, 0.03), _at(j, p - 0.07, 0.03), _at(j, p + 0.07, 0.03), _at(i, o - 0.07, 0.03), _at(j, p + 0.07, 0.03), _at(i, o + 0.07, 0.03)]
		for at: Vector3 in q:
			s.set_color(c)
			s.add_vertex(at)
	line_mesh.mesh = s.commit()
