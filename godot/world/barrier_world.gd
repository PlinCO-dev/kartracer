class_name BarrierWorld
extends Node3D
## Everything karts can hit, as Jolt bodies. Walls are chains of convex segments at bumper height, each
## with ends that fall back at a shallow angle, so no seam ever offers an edge to catch on. The outsides of the corners are separate sprung blocks that give up to 15 cm. Tyre
## stacks and bollards are tethered to the floor.

const PRIMARY := KartContactSolver.LAYER_PRIMARY_BARRIER
const SECONDARY := KartContactSolver.LAYER_SECONDARY_OBSTACLE
const KART := KartContactSolver.LAYER_KART
const LOW := KartContactSolver.LOW
const HIGH := KartContactSolver.HIGH
const PER_CORNER := 4                    # sprung blocks on the outside of each turn

var track: TrackData
var hall: Hall
var hdpe := PhysicsMaterial.new()
var rubber := PhysicsMaterial.new()
var sprung: Array[RigidBody3D] = []
var stacks: Array[RigidBody3D] = []
var bollards: Array[RigidBody3D] = []
var homes := {}                          # body -> resting transform

func build(t: TrackData, h: Hall) -> void:
	track = t
	hall = h
	hdpe.friction = 0.15
	hdpe.rough = false
	hdpe.bounce = 0.08
	hdpe.absorbent = false
	rubber.friction = 0.65
	rubber.bounce = 0.22
	_floor()
	var taken := _corners()
	_walls(taken)
	_stacks()
	_bollards()

## Put everything back where it stood, for a restart.
func reset() -> void:
	for b: RigidBody3D in homes:
		b.linear_velocity = Vector3.ZERO
		b.angular_velocity = Vector3.ZERO
		b.global_transform = homes[b]

func _static(layer: int, mat: PhysicsMaterial) -> StaticBody3D:
	var b := StaticBody3D.new()
	b.collision_layer = layer
	b.collision_mask = 0
	b.physics_material_override = mat
	add_child(b)
	return b

func _shape(b: CollisionObject3D, s: Shape3D, xf := Transform3D()) -> void:
	var c := CollisionShape3D.new()
	c.shape = s
	c.transform = xf
	b.add_child(c)

func _floor() -> void:
	var f := _static(KartContactSolver.LAYER_TRACK, null)
	var s := BoxShape3D.new()
	var r: Array = hall.info.rect
	s.size = Vector3(r[2], 0.2, r[3])
	_shape(f, s, Transform3D(Basis(), Vector3(r[0] + r[2] / 2, -0.1, r[1] + r[3] / 2)))

## Point on the face of a wall. side -1 left, 1 right.
func face(i: int, side: float) -> Vector3:
	return hall._at(i % track.n, track.wall * side, 0.0)

## The blocks karts run into hardest: outside of each turn, from its middle to its end. Returns the
## stretches of wall they stand in for, as [side, first sample, last sample].
func _corners() -> Array:
	var taken: Array = []
	var blocks: Array = hall.info.blocks
	for t in track.turns:
		var side := -signf(t.sg)
		var mid := face(int(t.mid) + int(2.0 / track.ds), side)
		# Nearest whole blocks to that point on that side.
		var near: Array = []
		for b in blocks:
			var i := track.nearest(b[0], b[1])
			if signf(track.offset(b[0], b[1], i)) != side:
				continue
			var d := Vector2(b[0] - mid.x, b[1] - mid.z).length()
			if d < 4.0:
				near.append([d, b, i])
		near.sort_custom(func(a, b) -> bool: return a[0] < b[0])
		var lo := 1 << 30
		var hi := -1
		for q in near.slice(0, PER_CORNER):
			var b: Array = q[1]
			if hall.loose.has(b):
				continue
			hall.loose[b] = true
			sprung.append(_sprung(b, side, q[2]))
			var half := int(ceil(b[3] * 0.5 / track.ds))
			lo = mini(lo, q[2] - half)
			hi = maxi(hi, q[2] + half)
		if hi >= 0 and hi - lo < 40:
			taken.append([side, lo, hi])
	return taken

func _sprung(b: Array, side: float, i: int) -> RigidBody3D:
	# Local x points away from the track, z along the wall.
	var out := Vector3(-track.ty[i] * side, 0, track.tx[i] * side)
	var along := Vector3(cos(b[2]), 0, sin(b[2]))
	along = (along - out * along.dot(out)).normalized()
	out = Vector3.UP.cross(along) * signf(Vector3.UP.cross(along).dot(out))
	var bs := Basis(out, Vector3.UP, out.cross(Vector3.UP))
	var at := Vector3(b[0], 0.0, b[1])
	var body := RigidBody3D.new()
	body.mass = 45.0
	body.can_sleep = true
	body.collision_layer = PRIMARY
	body.collision_mask = KART
	body.physics_material_override = hdpe
	body.gravity_scale = 0.0
	body.center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	body.center_of_mass = Vector3(0, (LOW + HIGH) / 2, 0)
	_shape(body, _segment(b[3]), Transform3D(Basis(), Vector3(-0.24, 0, 0)))
	var m := MeshInstance3D.new()
	m.mesh = Hall.block_mesh()
	m.material_override = hall.block_mat(int(b[4]))
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	m.transform = Transform3D(bs.inverse(), Vector3.ZERO) * Transform3D(Basis(Vector3.UP, -b[2]).scaled_local(Vector3(b[3], 1, 1)), Vector3.ZERO)
	body.add_child(m)
	add_child(body)
	body.global_transform = Transform3D(bs, at)
	homes[body] = body.global_transform
	var j := _joint(body, Transform3D(bs, at))
	for ax in ["y", "z"]:
		_limit(j, "linear", ax, 0.0, 0.0)
	for ax in ["x", "y", "z"]:
		_limit(j, "angular", ax, 0.0, 0.0)
	_limit(j, "linear", "x", 0.0, 0.15)
	_spring(j, "linear", "x", 12000.0, 1250.0)
	return body

func _joint(body: RigidBody3D, at: Transform3D) -> Generic6DOFJoint3D:
	var anchor := _static(0, null)
	anchor.global_transform = at
	var j := Generic6DOFJoint3D.new()
	add_child(j)
	j.global_transform = at
	j.node_a = j.get_path_to(anchor)
	j.node_b = j.get_path_to(body)
	return j

func _limit(j: Generic6DOFJoint3D, kind: String, ax: String, lo: float, hi: float) -> void:
	var u := "distance" if kind == "linear" else "angle"
	j.set("%s_limit_%s/enabled" % [kind, ax], true)
	j.set("%s_limit_%s/lower_%s" % [kind, ax, u], lo)
	j.set("%s_limit_%s/upper_%s" % [kind, ax, u], hi)

func _spring(j: Generic6DOFJoint3D, kind: String, ax: String, k: float, c: float) -> void:
	j.set("%s_spring_%s/enabled" % [kind, ax], true)
	j.set("%s_spring_%s/stiffness" % [kind, ax], k)
	j.set("%s_spring_%s/damping" % [kind, ax], c)
	j.set("%s_spring_%s/equilibrium_point" % [kind, ax], 0.0)

func _walls(taken: Array) -> void:
	for side: float in [-1.0, 1.0]:
		var wall := _static(PRIMARY, hdpe)
		var i := 0
		while i < track.n:
			var j := mini(i + 2, track.n)
			var skip := false
			for t in taken:
				if t[0] == side:
					for w in [-track.n, 0, track.n]:
						skip = skip or (i + w >= t[1] and j + w <= t[2])
			if not skip:
				var a := face(i, side)
				var b := face(j, side)
				var d := b - a
				if d.length() > 0.02:
					var z := d.normalized()
					var out := Vector3(-z.z, 0, z.x) * side
					_shape(wall, _segment(d.length()), Transform3D(Basis(out, Vector3.UP, out.cross(Vector3.UP)), (a + b) / 2))
			i = j

## A length of wall seen from above: face at x = 0, body behind it, both ends tapered back.
static func _segment(l: float, h0 := LOW, h1 := HIGH) -> ConvexPolygonShape3D:
	var pts := PackedVector3Array()
	for p in [[0.0, l / 2], [0.02, l / 2 + 0.11], [0.40, l / 2 + 0.11], [0.48, l / 2]]:
		for s in [-1.0, 1.0]:
			for y in [h0, h1]:
				pts.append(Vector3(p[0], y, p[1] * s))
	var c := ConvexPolygonShape3D.new()
	c.points = pts
	c.margin = 0.005
	return c

## Three-high stacks in the pockets the racing line never uses, half a kart off the wall.
func _stacks() -> void:
	var s := CylinderShape3D.new()
	s.radius = 0.28
	s.height = 0.60
	var mesh := hall._tyre([Vector2(0.13, -0.09), Vector2(0.25, -0.095), Vector2(0.28, -0.06), Vector2(0.28, 0.06), Vector2(0.25, 0.095), Vector2(0.13, 0.09)], 18)
	var mat := hall.solid(Color("#1c1c1e"), null, 0.3)
	var band := hall.solid(Color("#e8e6df"), null, 0.3)
	for t in track.turns:
		# Just before the turn on its inside, where the line is on the far side of the track.
		var i := (int(t.a) - int(3.0 / track.ds) + track.n) % track.n
		var side := signf(t.sg)
		if absf(track.line_o[i] - track.wall * side) < 3.6:
			continue
		var at := hall._at(i, (track.wall - 0.36) * side, 0.0)
		var b := RigidBody3D.new()
		b.mass = 35.0
		b.linear_damp = 2.5
		b.angular_damp = 4.0
		b.gravity_scale = 0.0
		b.collision_layer = SECONDARY
		b.collision_mask = KART
		b.physics_material_override = rubber
		_shape(b, s, Transform3D(Basis(), Vector3(0, 0.30, 0)))
		for q in 3:
			var m := MeshInstance3D.new()
			m.mesh = mesh
			m.material_override = band if q == 1 else mat
			m.position.y = 0.1 + q * 0.2
			m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			b.add_child(m)
		add_child(b)
		b.global_position = at
		homes[b] = b.global_transform
		var j := _joint(b, b.global_transform)
		for ax in ["x", "z"]:
			_limit(j, "linear", ax, -0.35, 0.35)
			_spring(j, "linear", ax, 4500.0, 800.0)
			_limit(j, "angular", ax, 0.0, 0.0)
		_limit(j, "linear", "y", 0.0, 0.0)
		stacks.append(b)

## Bendy posts at the apexes, a hand's width off the wall.
func _bollards() -> void:
	var s := CapsuleShape3D.new()
	s.radius = 0.045
	s.height = 0.78
	var post := CylinderMesh.new()
	post.top_radius = 0.036
	post.bottom_radius = 0.045
	post.height = 0.74
	post.radial_segments = 14
	var ring := CylinderMesh.new()
	ring.top_radius = 0.043
	ring.bottom_radius = 0.045
	ring.height = 0.09
	ring.radial_segments = 14
	var foot := CylinderMesh.new()
	foot.top_radius = 0.10
	foot.bottom_radius = 0.12
	foot.height = 0.03
	var orange := hall.solid(Color("#f0560f"), null, 0.4)
	var white := hall.solid(Color("#e9e9e4"), null, 0.4)
	for t in track.turns:
		for q: float in [-2.4, 0.0, 2.4]:
			var i := (int(t.mid) + int(q / track.ds) + track.n) % track.n
			var at := hall._at(i, (track.wall - 0.28) * signf(t.sg), 0.0)
			var b := RigidBody3D.new()
			b.mass = 3.0
			b.collision_layer = SECONDARY
			b.collision_mask = KART
			b.gravity_scale = 0.0
			b.add_to_group("bollard")
			_shape(b, s, Transform3D(Basis(), Vector3(0, 0.42, 0)))
			for part in [[post, orange, 0.40], [ring, white, 0.50], [ring, white, 0.66]]:
				var m := MeshInstance3D.new()
				m.mesh = part[0]
				m.material_override = part[1]
				m.position.y = part[2]
				m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				b.add_child(m)
			hall._mesh(foot, hall.solid(Color("#1a1a1c"), null, 0.2), at + Vector3(0, 0.015, 0))
			add_child(b)
			b.global_position = at
			homes[b] = b.global_transform
			var j := _joint(b, b.global_transform)
			for ax in ["x", "y", "z"]:
				_limit(j, "linear", ax, 0.0, 0.0)
			_limit(j, "angular", "y", 0.0, 0.0)
			for ax in ["x", "z"]:
				_limit(j, "angular", ax, -1.2, 1.2)
				_spring(j, "angular", ax, 85.0, 8.0)
			bollards.append(b)
