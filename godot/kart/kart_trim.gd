class_name KartTrim
## Bodywork that sets the two quickest classes apart: a low spoiler on the Pro kart, a big wing on the Super. The end
## plates are in the team's colour.

static func make(level: String, team: Color) -> Node3D:
	var g := Node3D.new()
	var carbon := StandardMaterial3D.new()
	carbon.albedo_color = Color(0.035, 0.037, 0.042)
	carbon.roughness = 0.34
	carbon.metallic = 0.25
	var plate := StandardMaterial3D.new()
	plate.albedo_color = team
	plate.roughness = 0.3
	g.set_meta("plate", plate)
	for s in [-1.0, 1.0]:
		if level == "Pro":
			_strut(g, Vector3(-0.70, 0.19, s * 0.30), Vector3(-0.73, 0.45, s * 0.30), carbon)
			_box(g, Vector3(0.24, 0.13, 0.008), Vector3(-0.73, 0.465, s * 0.505), plate)
		else:
			# Two struts to a side carry it up into the clean air behind the driver's head.
			_strut(g, Vector3(-0.66, 0.16, s * 0.24), Vector3(-0.76, 0.86, s * 0.24), carbon)
			_strut(g, Vector3(-0.44, 0.17, s * 0.24), Vector3(-0.68, 0.62, s * 0.24), carbon)
			_box(g, Vector3(0.38, 0.22, 0.008), Vector3(-0.76, 0.90, s * 0.545), plate)
	if level == "Pro":
		_blade(g, 0.20, 1.0, Vector3(-0.73, 0.47, 0), 0.22, carbon)
	else:
		_blade(g, 0.27, 1.08, Vector3(-0.73, 0.87, 0), 0.10, carbon)
		_blade(g, 0.13, 1.08, Vector3(-0.885, 0.95, 0), 0.46, carbon)
	return g

static func _add(g: Node3D, m: Mesh, mat: Material) -> MeshInstance3D:
	var i := MeshInstance3D.new()
	i.mesh = m
	# On the surface, not as an override: a ghost puts its own material over it.
	m.surface_set_material(0, mat)
	g.add_child(i)
	return i

static func _box(g: Node3D, size: Vector3, at: Vector3, mat: Material) -> void:
	var b := BoxMesh.new()
	b.size = size
	var i := _add(g, b, mat)
	i.position = at

static func _strut(g: Node3D, a: Vector3, b: Vector3, mat: Material) -> void:
	var c := BoxMesh.new()
	c.size = Vector3(0.045, a.distance_to(b), 0.012)
	var i := _add(g, c, mat)
	i.position = (a + b) / 2
	i.rotation.z = Vector2(0, 1).angle_to(Vector2(b.x - a.x, b.y - a.y))

## A wing section: flat below, arched on top, pitched so that the back stands higher.
static func _blade(g: Node3D, chord: float, span: float, at: Vector3, pitch: float, mat: Material) -> void:
	var s := SurfaceTool.new()
	s.begin(Mesh.PRIMITIVE_TRIANGLES)
	var up := PackedVector2Array()
	var low := PackedVector2Array()
	for i in 13:
		var t := i / 12.0
		var th := 0.16 * chord * (1.4845 * sqrt(t) - 0.63 * t - 1.758 * t * t + 1.4215 * t * t * t - 0.5075 * t * t * t * t) * 1.2
		var bow := -0.20 * chord * t * (1.0 - t)
		up.append(Vector2(-t * chord, bow + th))
		low.append(Vector2(-t * chord, bow - th))
	var loop := up.duplicate()
	low.reverse()
	loop.append_array(low)
	for i in loop.size():
		var p := loop[i]
		var q := loop[(i + 1) % loop.size()]
		if p.distance_to(q) < 1e-5: continue
		for v: Vector3 in [Vector3(p.x, p.y, -span / 2), Vector3(q.x, q.y, -span / 2), Vector3(q.x, q.y, span / 2), Vector3(p.x, p.y, -span / 2), Vector3(q.x, q.y, span / 2), Vector3(p.x, p.y, span / 2)]:
			s.add_vertex(v)
	s.generate_normals()
	var i := _add(g, s.commit(), mat)
	i.position = at + Vector3(chord / 2, 0, 0)
	i.rotation.z = -pitch
