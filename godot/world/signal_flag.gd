class_name SignalFlag
extends Node3D
## A flag on its stick. The cloth is a net of points held at their distances (Verlet), pinned to the stick.
## Air pushes on each patch by how square it stands to the wind it feels, its own movement included, so the
## cloth trails the stick, billows and folds over by itself; no wave is painted on.
## Only steps while someone can see it.

const NX := 10                   # along the free side
const NY := 7
const COUNT := NX * NY
const STICK := 1.20
const SLEEVE := 0.27             # where the cloth starts on the stick
const HZ := 120.0
const AIR := 6.2                 # half density x drag / cloth weight: 1.2 kg/m3, 1.25, 0.12 kg/m2
const SKIN := 0.035              # drag along the cloth
## Usual sizes: 60 x 80 cm, red and chequered 80 x 100.
const SIZE := {3: Vector2(1.0, 0.8), 8: Vector2(1.0, 0.8)}
static var _sheet: ArrayMesh
static var _links := {}

var kind := 0
var size := Vector2(0.8, 0.6)
var stick := Transform3D()       # world; y up the stick, origin at its foot
var corner := Vector3.INF        # world; where a hand holds the top free corner, INF for free
var body_at := Vector3.ZERO      # world; the marshal, for the cloth to stay off
var wind := Vector3.ZERO
var tip_velocity := Vector3.ZERO     # of the end of the stick, m/s; from whoever swings it
var tip_spin := Vector3.ZERO         # and the stick's angular acceleration, rad/s2
var p := PackedVector3Array()    # points, world
var _q := PackedVector3Array()   # and one step ago
var _mesh := MeshInstance3D.new()
var _mat := ShaderMaterial.new()
var _pole := Node3D.new()
var _ball: MeshInstance3D
var _left := 0.0
var _was := Transform3D()
var _clock := 0.0

func _init() -> void:
	p.resize(COUNT)
	_q.resize(COUNT)

func _ready() -> void:
	top_level = true
	_mat.shader = load("res://shaders/flag.gdshader")
	_mat.set_shader_parameter("weave", load("res://assets/cloth-n.jpg"))
	_mesh.mesh = sheet()
	_mesh.material_override = _mat
	_mesh.custom_aabb = AABB(Vector3.ONE * -2.2, Vector3.ONE * 4.4)
	add_child(_mesh)
	add_child(_pole)
	var c := CylinderMesh.new()
	c.top_radius = 0.010
	c.bottom_radius = 0.012
	c.height = STICK
	c.radial_segments = 10
	var b := SphereMesh.new()
	b.radius = 0.021
	b.height = 0.042
	b.radial_segments = 14
	b.rings = 8
	for q in [[c, STICK / 2, Color("#0a0a0b")], [b, STICK, Color("#0a0a0b")]]:
		var m := MeshInstance3D.new()
		m.mesh = q[0]
		m.position.y = q[1]
		var s := StandardMaterial3D.new()
		s.albedo_color = q[2]
		s.roughness = 0.25
		m.material_override = s
		_pole.add_child(m)
		_ball = m
	set_kind(0)

## A flat sheet, bent into shape by the shader.
static func sheet() -> ArrayMesh:
	if _sheet:
		return _sheet
	var s := SurfaceTool.new()
	s.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 4: s.set_custom_format(i, SurfaceTool.CUSTOM_RGBA_FLOAT)
	var nx := 24
	var ny := 16
	for j in ny:
		for i in nx:
			for c: Vector2 in [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 0), Vector2(1, 1), Vector2(0, 1)]:
				var uv := Vector2((i + c.x) / nx, (j + c.y) / ny)
				s.set_uv(uv)
				# Where it lies in its square of the net, and so how much the knots round it count.
				var g := uv * Vector2(NX - 1, NY - 1)
				var f := g - Vector2(mini(int(g.x), NX - 2), mini(int(g.y), NY - 2))
				s.set_custom(0, _spline(f.x))
				s.set_custom(1, _spline(f.y))
				s.set_custom(2, _slope(f.x))
				s.set_custom(3, _slope(f.y))
				s.set_normal(Vector3.BACK)
				s.set_tangent(Plane(1, 0, 0, 1))
				s.add_vertex(Vector3(i + c.x, j + c.y, 0) * 0.04)
	s.index()
	_sheet = s.commit()
	return _sheet

## Catmull-Rom weights of four knots in a row, and how they change along the way.
static func _spline(t: float) -> Color:
	return Color(-t * t * t + 2.0 * t * t - t, 3.0 * t * t * t - 5.0 * t * t + 2.0, -3.0 * t * t * t + 4.0 * t * t + t, t * t * t - t * t) * 0.5

static func _slope(t: float) -> Color:
	return Color(-3.0 * t * t + 4.0 * t - 1.0, 9.0 * t * t - 10.0 * t, -9.0 * t * t + 8.0 * t + 1.0, 3.0 * t * t - 2.0 * t) * 0.5

func set_kind(k: int) -> void:
	kind = k
	visible = k > 0
	size = SIZE.get(k, Vector2(0.8, 0.6))
	_mat.set_shader_parameter("kind", k)
	_mat.set_shader_parameter("aspect", size.x / size.y)
	if _ball:
		_ball.material_override.albedo_color = Color("#c00808") if k == 3 else Color("#e8c808") if k == 4 else Color("#0a0a0b")
	furl()

## Rolled round the stick, as it comes out of the rack. It opens by itself once it is swung.
func furl() -> void:
	var d := stick.basis.y
	var out := stick.basis.z
	for j in NY:
		for i in NX:
			var a := i * 1.9
			p[j * NX + i] = _on_stick(j) + (out.rotated(d, a) * 0.02 * minf(i, 1.0)) - d * 0.03 * i
	_q = p.duplicate()
	_was = stick
	_left = 0.0

func _on_stick(j: int, at := stick) -> Vector3:
	return at.origin + at.basis.y * (SLEEVE + size.y * (1.0 - float(j) / (NY - 1)))

## [first, second, length] of every tie, from the stick outwards. Bending ties only hold off folding.
static func links(sz: Vector2) -> Array:
	if _links.has(sz):
		return _links[sz]
	var a := PackedInt32Array()
	var b := PackedInt32Array()
	var l := PackedFloat32Array()
	var dx := sz.x / (NX - 1)
	var dy := sz.y / (NY - 1)
	for i in NX:
		for j in NY:
			for s: Vector2i in [Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1), Vector2i(1, -1), Vector2i(2, 0), Vector2i(0, 2)]:
				var u := i + s.x
				var v := j + s.y
				if u >= NX or v >= NY or v < 0:
					continue
				a.append(j * NX + i)
				b.append(v * NX + u)
				# A minus marks a bending tie.
				l.append(Vector2(s.x * dx, s.y * dy).length() * (-1.0 if maxi(s.x, s.y) == 2 else 1.0))
	_links[sz] = [a, b, l]
	return _links[sz]

## dt of drawing time. fine: near enough to be worth every step.
func advance(dt: float, fine := true) -> void:
	if kind == 0:
		_was = stick
		return
	var h := 1.0 / (HZ if fine else HZ / 2.0)
	_left = minf(_left + dt, 0.05)
	var n := int(_left / h)
	_left -= n * h
	# The stick does not move in straight pieces from frame to frame: it speeds up and slows down on the way.
	var bow := (tip_spin * 0.5 * pow(n * h, 2.0)).limit_length(0.10)
	for s in n:
		_clock += h
		var w := float(s + 1) / n
		var at := _was.interpolate_with(stick, w)
		var turn := bow * (w * w - w)
		if turn.length_squared() > 1e-10:
			at.basis = Basis(turn.normalized(), turn.length()) * at.basis
		_step(h, at)
	if n > 0:
		_was = stick
	draw()

func draw() -> void:
	global_transform = Transform3D(Basis(), stick.origin)
	_pole.global_transform = stick
	_mat.set_shader_parameter("net", _wide())

## The net as seen from the hand, with one more knot all round where it goes on straight past the edge.
## Done here to keep the shader simple.
func _wide() -> PackedVector3Array:
	var l := PackedVector3Array()
	l.resize((NX + 2) * (NY + 2))
	for j in range(-1, NY + 1):
		var b := clampi(j, 0, NY - 1)
		for i in range(-1, NX + 1):
			var a := clampi(i, 0, NX - 1)
			var k := p[b * NX + a] - stick.origin
			if i != a: k += k - (p[b * NX + (1 if i < 0 else NX - 2)] - stick.origin)
			if j != b: k += k - (p[(1 if j < 0 else NY - 2) * NX + a] - stick.origin)
			l[(j + 1) * (NX + 2) + i + 1] = k
	return l

func _step(h: float, at: Transform3D) -> void:
	var acc := PackedVector3Array()
	acc.resize(COUNT)
	var area0 := size.x * size.y / ((NX - 1) * (NY - 1))
	for j in NY - 1:
		for i in NX - 1:
			var a := j * NX + i
			var b := a + 1
			var c := a + NX
			var d := c + 1
			var n := (p[d] - p[a]).cross(p[b] - p[c])
			var two := n.length()
			if two < 1e-7:
				continue
			n /= two
			var v := (p[a] + p[b] + p[c] + p[d] - _q[a] - _q[b] - _q[c] - _q[d]) * (0.25 / h)
			# Air in a hall is never quite still.
			var r := wind + Vector3(sin(_clock * 3.1 + i), 0.0, cos(_clock * 2.3 + j * 1.7)) * 0.25 - v
			var vn := r.dot(n)
			var push := clampf(AIR * absf(vn) * two * 0.5 / area0, 0.0, 0.45 / h) * vn
			var f := (n * push + (r - n * vn) * SKIN * r.length()) * 0.25
			acc[a] += f
			acc[b] += f
			acc[c] += f
			acc[d] += f
	var hh := h * h
	var down := Vector3(0, -9.81, 0)
	for j in NY:
		var row := j * NX
		p[row] = _on_stick(j, at)
		_q[row] = p[row]
		for i in range(1, NX):
			var k := row + i
			# Points on an edge share fewer patches, and carry less cloth.
			var share := (1.0 if i < NX - 1 else 2.0) * (1.0 if j > 0 and j < NY - 1 else 2.0)
			var was := p[k]
			p[k] = was + (was - _q[k]) * 0.997 + (acc[k] * share + down) * hh
			_q[k] = was
	# Nothing hangs through the floor.
	for k in COUNT:
		if p[k].y < body_at.y - 0.20:
			p[k] = Vector3(lerpf(p[k].x, _q[k].x, 0.4), body_at.y - 0.20, lerpf(p[k].z, _q[k].z, 0.4))
	var held := corner != Vector3.INF
	var ties := links(size)
	var ta: PackedInt32Array = ties[0]
	var tb: PackedInt32Array = ties[1]
	var tl: PackedFloat32Array = ties[2]
	for pass_n in 2:
		for i in ta.size():
			var a := ta[i]
			var b := tb[i]
			var l := tl[i]
			var d := p[b] - p[a]
			var long := maxf(d.length(), 1e-5)
			var k: float
			if l < 0.0:
				if long > -l * 0.92:
					continue
				k = (long + l * 0.92) / long * 0.10
			else:
				k = (long - l) / long
			if a % NX == 0:
				if b % NX != 0:
					p[b] -= d * k
			else:
				p[a] += d * (k * 0.42)
				p[b] -= d * (k * 0.58)
		if held:
			p[NX - 1] = corner
			p[NX - 2] = p[NX - 2].lerp(corner.lerp(p[0], 1.0 / (NX - 1)), 0.3)
	# Off the marshal's chest and head.
	for k in COUNT:
		var d := p[k] - body_at
		d.y = 0.0
		var far := d.length()
		if far < 0.17 and p[k].y < body_at.y + 1.80 and k % NX:
			p[k] += d / maxf(far, 1e-4) * (0.17 - far)
