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
var roof := Node3D.new()        # hidden from the top-down camera
var _rect := Vector4()

func build(t: TrackData) -> void:
	track = t
	info = JSON.parse_string(FileAccess.get_file_as_string("res://assets/hall.json"))
	var r: Array = info.rect
	_rect = Vector4(r[0], r[1], r[2], r[3])
	add_child(roof)
	_floor()
	_barriers()
	_kerbs()
	_shell()
	_start()
	_racing_line()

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

func _many(mesh: Mesh, m: Material, xf: Array[Transform3D], parent: Node3D = self, colors := PackedColorArray()) -> void:
	if xf.is_empty():
		return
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

func set_floor(asphalt: bool) -> void:
	floor_mat.set_shader_parameter("albedo_tex", load("res://assets/asphalt.jpg" if asphalt else "res://assets/concrete.jpg"))
	floor_mat.set_shader_parameter("normal_tex", load("res://assets/asphalt-n.jpg" if asphalt else "res://assets/concrete-n.jpg"))
	floor_mat.set_shader_parameter("tile", 3.2 if asphalt else 5.5)
	floor_mat.set_shader_parameter("gloss", 0.12 if asphalt else 1.0)
	floor_mat.set_shader_parameter("tint", Vector3(0.62, 0.62, 0.64) if asphalt else Vector3(0.92, 0.91, 0.90))
	track.base_surface = SurfaceAudioProfile.ASPHALT if asphalt else SurfaceAudioProfile.CONCRETE

func _floor() -> void:
	floor_mat = ShaderMaterial.new()
	floor_mat.shader = load("res://shaders/floor.gdshader")
	_share(floor_mat)
	floor_mat.set_shader_parameter("light_tex", load("res://assets/floor_light.png"))
	floor_mat.set_shader_parameter("wear_tex", load("res://assets/floor_wear.png"))
	floor_mat.set_shader_parameter("barrier_tex", load("res://assets/barrier_map.png"))
	set_floor(false)
	var p := PlaneMesh.new()
	p.size = Vector2(_rect.z, _rect.w)
	_mesh(p, floor_mat, Vector3(_rect.x + _rect.z / 2, 0, _rect.y + _rect.w / 2))

func _barriers() -> void:
	# One moulded unit: a box with softened edges, so the light catches its lip.
	var sides := _unit(0.5, 0.46, 0.03)
	var lists: Array = [[], [], []]
	for b in info.blocks:
		var bs := Basis(Vector3.UP, -b[2]).scaled_local(Vector3(b[3], 1, 1))
		lists[int(b[4])].append(Transform3D(bs, Vector3(b[0], 0, b[1])))
	var ye: Texture2D = load("res://assets/barrier-yellow.jpg")
	var bk: Texture2D = load("res://assets/barrier-black.jpg")
	var mats := [solid(Color.WHITE, ye, 0.7), solid(Color.WHITE, bk, 0.8), solid(Color(1, 0.16, 0.12), ye, 0.7)]
	for k in 3:
		var a: Array[Transform3D] = []
		a.assign(lists[k])
		_many(sides, mats[k], a)
	var ty: Array[Transform3D] = []
	for q in info.tyres:
		ty.append(Transform3D(Basis(Vector3.UP, -q[2]) * Basis(Vector3.RIGHT, PI / 2), Vector3(q[0], 0.27, q[1])))
	_many(_tyre(0.28, 0.17, 0.2, 14), solid(Color("#1b1b1d"), null, 0.25), ty)

## Chamfered block, one metre long, uv on the long faces covering the photo.
func _unit(h: float, d: float, c: float) -> ArrayMesh:
	var s := SurfaceTool.new()
	s.begin(Mesh.PRIMITIVE_TRIANGLES)
	var x := 0.5
	var z := d / 2
	var quad := func(a: Vector3, b: Vector3, e: Vector3, f: Vector3, u0: Vector2, u1: Vector2) -> void:
		var n := (e - a).cross(b - a).normalized()
		var pts := [a, b, e, a, e, f]
		var uv := [Vector2(u0.x, u1.y), Vector2(u1.x, u1.y), Vector2(u1.x, u0.y), Vector2(u0.x, u1.y), Vector2(u1.x, u0.y), Vector2(u0.x, u0.y)]
		for i in [0, 2, 1, 3, 5, 4]:
			s.set_normal(-n)
			s.set_uv(uv[i])
			s.add_vertex(pts[i])
	var g := 0.012
	for q in [1.0, -1.0]:
		quad.call(Vector3(-x * q + g * q, 0, z * q), Vector3(x * q - g * q, 0, z * q), Vector3(x * q - g * q, h - c, z * q), Vector3(-x * q + g * q, h - c, z * q), Vector2(0.02, 0.08), Vector2(0.98, 0.98))
		quad.call(Vector3(-x * q + g * q, h - c, z * q), Vector3(x * q - g * q, h - c, z * q), Vector3(x * q - g * q, h, (z - c) * q), Vector3(-x * q + g * q, h, (z - c) * q), Vector2(0.1, 0.12), Vector2(0.9, 0.16))
		quad.call(Vector3((x - g) * q, 0, z * q), Vector3((x - g) * q, 0, -z * q), Vector3((x - g) * q, h - 0.01, -z * q), Vector3((x - g) * q, h - 0.01, z * q), Vector2(0.3, 0.2), Vector2(0.6, 0.9))
	quad.call(Vector3(-x + g, h, z - c), Vector3(x - g, h, z - c), Vector3(x - g, h, -z + c), Vector3(-x + g, h, -z + c), Vector2(0.1, 0.14), Vector2(0.9, 0.3))
	return s.commit()

func _tyre(r: float, inner: float, w: float, seg: int) -> ArrayMesh:
	var s := SurfaceTool.new()
	s.begin(Mesh.PRIMITIVE_TRIANGLES)
	s.set_smooth_group(0)
	var prof := [Vector2(inner, -w * 0.4), Vector2(r * 0.9, -w / 2), Vector2(r, -w * 0.3), Vector2(r, w * 0.3), Vector2(r * 0.9, w / 2), Vector2(inner, w * 0.4), Vector2(inner, -w * 0.4)]
	for i in seg:
		var a := TAU * i / seg
		var b := TAU * (i + 1) / seg
		for k in prof.size() - 1:
			var p: Vector2 = prof[k]
			var q: Vector2 = prof[k + 1]
			var v := [Vector3(cos(a) * p.x, p.y, sin(a) * p.x), Vector3(cos(b) * p.x, p.y, sin(b) * p.x), Vector3(cos(b) * q.x, q.y, sin(b) * q.x), Vector3(cos(a) * q.x, q.y, sin(a) * q.x)]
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
		_box(Vector3(len - 1, 0.06, 0.2), steel, Vector3(0, 1.05, 2.4), g)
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
	_many(lb, led, fx, roof)
	var beam := StandardMaterial3D.new()
	beam.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	beam.albedo_color = Color("#3a1216")
	for j in range(1, ny):
		_box(Vector3(w, 0.4, 0.4), beam, Vector3(cx, h - 0.25, _rect.y + d * j / ny), roof)
	var joist: Array[Transform3D] = []
	var x := _rect.x
	while x < _rect.x + w:
		joist.append(Transform3D(Basis(), Vector3(x, h - 0.08, cz)))
		x += 2.2
	var jb := BoxMesh.new()
	jb.size = Vector3(0.07, 0.12, d)
	var jm := StandardMaterial3D.new()
	jm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	jm.albedo_color = Color("#24252a")
	_many(jb, jm, joist, roof)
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
	var z := track.half + 0.75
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

func _racing_line() -> void:
	var s := SurfaceTool.new()
	s.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in track.n:
		var j := (i + 1) % track.n
		if i % 4 > 1:
			continue
		var a := (track.line_v[(i + 4) % track.n] ** 2 - track.line_v[i] ** 2) / (8.0 * track.ds)
		var c := Color("#2fd26a") if a > 0.3 else Color("#ff4336") if a < -1.2 else Color("#f0d312")
		c.a = 0.8
		var o := track.line_o[i]
		var p := track.line_o[j]
		var q := [_at(i, o - 0.07, 0.03), _at(j, p - 0.07, 0.03), _at(j, p + 0.07, 0.03), _at(i, o - 0.07, 0.03), _at(j, p + 0.07, 0.03), _at(i, o + 0.07, 0.03)]
		for v in q:
			s.set_color(c)
			s.add_vertex(v)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.vertex_color_use_as_albedo = true
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	line_mesh = _mesh(s.commit(), m)
	line_mesh.visible = false
