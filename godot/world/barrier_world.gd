class_name BarrierWorld
extends Node3D
## Everything karts can hit, as Jolt bodies. Every barrier that is drawn is a
## body (BarrierBlock) that gives, slides and dents. Its shape follows the edge of the track in short
## pieces with ends that fall back at a shallow angle, so no seam ever offers an edge to catch on. Tyre
## stacks and bollards are tethered to the floor.

const PRIMARY := KartContactSolver.LAYER_PRIMARY_BARRIER
const SECONDARY := KartContactSolver.LAYER_SECONDARY_OBSTACLE
const KART := KartContactSolver.LAYER_KART
const LOW := KartContactSolver.LOW
const HIGH := KartContactSolver.HIGH
# The track is no longer safe when a barrier stands this far into a lane, or its row this far out of place.
const INTO := 0.8
const OUT := 3.5
const MEND := 2.5                        # seconds it takes to put the course back
const AWAY := 12.0                       # metres a kart has to be away before a part is repaired behind it
const HOMING := 0.9                      # and the seconds that takes
const WORN := 80                         # barriers that may be marked, dented or shoved at once
const TIDY := 300.0                      # seconds after the last touch until a barrier is put right
# kg for each 2 m of wall: least, most, step, to begin with. Blow-moulded kart blocks are 12 to 25 kg,
# the rest is ballast; beyond this a kart hardly shifts them.
const WEIGHT := [5.0, 150.0, 5.0, 20.0]
# How strongly a blow moves the row, in per cent: least, most, step, to begin with. It scales what the row takes
# of a blow. Nothing else holds the row back. The kart feels the same either way.
const PUSH := [25.0, 1000.0, 25.0, 200.0]

var track: TrackData
var hall: Hall
var hdpe := PhysicsMaterial.new()
var rubber := PhysicsMaterial.new()
var walls: Array[BarrierBlock] = []
var chain := BarrierChain.new()
var weight: float = WEIGHT[3]
var push: float = PUSH[3]
var clock := 0.0
var worn := {}                           # blocks that are not as new, the only ones that take up memory
var _sweep := 0.0
var _tick := 0
var _every := 1
var _lanes := {}                         # 4 m squares -> samples of the track in and around them, one a metre
var _from := {}                          # block -> where it was when the course is put back
var _mend := -1.0
var _home := {}                          # block -> [where it was, seconds since]: on its way back alone
var _busy := {}                          # blocks whose looks are still changing
var _tyres := {}                         # block -> tyres that lean on it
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
	_map_lanes()
	_floor()
	_walls()
	_solids()
	_stacks()
	_bollards()

## Put everything back where it stood, for a restart.
func reset() -> void:
	_let_go()
	for w in walls:
		_renew(w)
	_busy.clear()
	for b: RigidBody3D in homes:
		b.linear_velocity = Vector3.ZERO
		b.angular_velocity = Vector3.ZERO
		b.global_transform = homes[b]
		PhysicsServer3D.body_set_state(b.get_rid(), PhysicsServer3D.BODY_STATE_TRANSFORM, homes[b])

## As new, and what was kept for its looks is let go.
func _renew(w: BarrierBlock) -> void:
	w.put_back()
	if w.look:
		hall.mend(w.source, w.look)
		w.look = null
	for i in _tyres.get(w, []):
		hall.shift_tyre(i, Transform3D())
	_tyres.erase(w)
	_busy.erase(w)
	worn.erase(w)

## While somebody drives on: what was knocked about goes home and is as new, once the kart has left that part of the
## lap. Rows that hang together go together. at: the kart; i: its sample of the lap.
func repair(at: Vector2, i: int) -> void:
	if _mend >= 0.0: return
	var seen := {}
	for w: BarrierBlock in worn.keys():
		if seen.has(w) or _home.has(w): continue
		var group: Array[BarrierBlock] = [w]
		seen[w] = true
		var n := 0
		while n < group.size():
			for l in group[n].links:
				var o: BarrierBlock = l[0]
				if not seen.has(o) and o.moved() > 0.05:
					seen[o] = true
					group.append(o)
			n += 1
		if group.all(func(b: BarrierBlock) -> bool: return _left(b, at, i)):
			for b in group: _send_home(b)

func _left(w: BarrierBlock, at: Vector2, i: int) -> bool:
	if _home.has(w): return true
	var h := w.home.origin
	if at.distance_to(Vector2(h.x, h.z)) < AWAY or at.distance_to(Vector2(w.global_position.x, w.global_position.z)) < AWAY: return false
	if not w.has_meta("sample"): w.set_meta("sample", track.nearest(h.x, h.z))
	var d := absi(posmod(i - int(w.get_meta("sample")) + track.n / 2, track.n) - track.n / 2)
	return d * track.ds > AWAY

func _send_home(w: BarrierBlock) -> void:
	if w.moved() < 0.002:
		_renew(w)
		return
	_home[w] = [w.global_transform, 0.0]
	w.collision_layer = 0
	w.collision_mask = 0
	w.freeze = true
	chain.awake.erase(w)

func _go_home(dt: float) -> void:
	for w: BarrierBlock in _home.keys():
		var h: Array = _home[w]
		h[1] += dt
		if h[1] < HOMING:
			w.global_transform = (h[0] as Transform3D).interpolate_with(w.home, smoothstep(0.0, HOMING, h[1]))
			_busy[w] = true
			continue
		_solid_again(w)
		_home.erase(w)
		_renew(w)

func _solid_again(w: BarrierBlock) -> void:
	w.freeze = false
	w.collision_layer = PRIMARY
	w.collision_mask = KART | PRIMARY | KartContactSolver.LAYER_SOLID

## Now and then: barriers nobody has touched for a long time are put right, and when too many are worn, the
## ones left alone the longest. Never in front of the camera or next to a kart. Shoved ones hang together,
## so they go back together.
func tidy() -> void:
	var list := worn.keys()
	list.sort_custom(func(a: BarrierBlock, b: BarrierBlock) -> bool: return a.last < b.last)
	var karts := get_tree().get_nodes_in_group("kart")
	var cam := get_viewport().get_camera_3d()
	for w: BarrierBlock in list:
		if not worn.has(w) or _home.has(w):
			continue
		var old := clock - w.last > TIDY
		if not old and worn.size() <= WORN:
			break
		var group: Array[BarrierBlock] = [w]
		var i := 0
		while i < group.size():
			for l in group[i].links:
				var o: BarrierBlock = l[0]
				if not group.has(o) and o.moved() > 0.002: group.append(o)
			i += 1
		if group.all(func(b: BarrierBlock) -> bool: return _can_renew(b, karts, cam, old)):
			for b in group: _renew(b)

func _can_renew(w: BarrierBlock, karts: Array, cam: Camera3D, old: bool) -> bool:
	if not w.still() or clock - w.last < (TIDY if old else 10.0):
		return false
	var at := w.home.origin
	if cam and cam.global_position.distance_to(at) < 45.0 and (cam.is_position_in_frustum(at) or cam.global_position.distance_to(at) < 5.0):
		return false
	return karts.all(func(k: Node3D) -> bool: return k.global_position.distance_to(at) > 6.0)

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
	return hall._at(i % track.n, track.edge(i % track.n, side) * side, 0.0)

## kg for each 2 m of wall.
func set_weight(kg: float) -> void:
	weight = clampf(kg, WEIGHT[0], WEIGHT[1])
	for w in walls:
		w.weigh(weight)

## Per cent.
func set_push(pct: float) -> void:
	push = clampf(pct, PUSH[0], PUSH[1])
	for w in walls:
		w.push = sqrt(push / 100.0)

func _side_point(s: float, side: float) -> Vector3:
	var i := int(floor(s))
	return face(posmod(i, track.n), side).lerp(face(posmod(i + 1, track.n), side), s - i)

## One body for each barrier the hall draws, reaching half way to the next one on either side.
func _walls() -> void:
	var rows := {-1.0: [], 1.0: []}
	for b: Array in hall.blocks():
		var at: Vector3 = b[0]
		var known: Array = b[3] if b.size() > 3 else []      # its side and nearest sample, where the hall knows them
		var i: int = track.nearest(at.x, at.z) if known.is_empty() else track.follow(at.x, at.z, known[1])
		var s := i + ((at.x - track.x[i]) * track.tx[i] + (at.z - track.y[i]) * track.ty[i]) / track.ds
		rows[signf(track.offset(at.x, at.z, i)) if known.is_empty() else known[0]].append([s, b])
	for side: float in rows:
		var row: Array = rows[side]
		row.sort_custom(func(a, b) -> bool: return a[0] < b[0])
		var made: Array[BarrierBlock] = []
		var n := row.size()
		for q in n:
			var s: float = row[q][0]
			var s0: float = (row[(q - 1 + n) % n][0] - (track.n if q == 0 else 0) + s) / 2.0
			var s1: float = (row[(q + 1) % n][0] + (track.n if q == n - 1 else 0) + s) / 2.0
			made.append(_wall(row[q][1], side, s0, s1))
		for q in n:
			var a := made[q]
			var b := made[(q + 1) % n]
			var at: Vector3 = a.get_meta("end")
			var mine := a.home.affine_inverse() * at
			var its := b.home.affine_inverse() * at
			a.links.append([b, mine, its])
			b.links.append([a, its, mine])
			chain.join(a, b, at)
			# Rows stop each other, but the ones next to it overlap.
			a.add_collision_exception_with(b)
			a.add_collision_exception_with(made[(q + 2) % n])
	set_push(push)

## What stands behind the barriers and does not give: pillars, marshals' stands and the railing, 2.4 m in from
## the walls of the hall. Karts and barriers only get there in a big crash.
func _solids() -> void:
	var f := _static(KartContactSolver.LAYER_SOLID, rubber)
	var post := BoxShape3D.new()
	post.size = Vector3(0.5, 1.0, 0.5)
	for p: Array in hall.info.get("columns", []):
		_shape(f, post, Transform3D(Basis(), Vector3(p[0], 0.5, p[1])))
	var stand := BoxShape3D.new()
	# A little more than is drawn, as a heavy row digs in.
	stand.size = Vector3(1.36, 1.0, 1.36)
	for q in FlagControl.sites(track, hall):
		var i: int = q[0]
		var o: float = (track.edge(i, q[1]) + FlagControl.OFF) * q[1]
		_shape(f, stand, Transform3D(Basis(Vector3.UP, -track.heading(i)), Vector3(track.x[i] - track.ty[i] * o, 0.5, track.y[i] + track.tx[i] * o)))
	var r: Array = hall.info.rect
	for k in 4:
		var s := BoxShape3D.new()
		s.size = Vector3(2.4, 1.0, r[3]) if k < 2 else Vector3(r[2], 1.0, 2.4)
		_shape(f, s, Transform3D(Basis(), [Vector3(r[0] + 1.2, 0.5, r[1] + r[3] / 2), Vector3(r[0] + r[2] - 1.2, 0.5, r[1] + r[3] / 2),
				Vector3(r[0] + r[2] / 2, 0.5, r[1] + 1.2), Vector3(r[0] + r[2] / 2, 0.5, r[1] + r[3] - 1.2)][k]))

func _wall(from: Array, side: float, s0: float, s1: float) -> BarrierBlock:
	var a := _side_point(s0, side)
	var b := _side_point(s1, side)
	var z := (b - a).normalized()
	var out := Vector3(-z.z, 0, z.x) * side
	var body := BarrierBlock.new()
	body.length = (b - a).length()
	body.source = from[2]
	body.collision_layer = PRIMARY
	body.collision_mask = KART | PRIMARY | KartContactSolver.LAYER_SOLID
	body.physics_material_override = hdpe
	body.center_of_mass = Vector3(0, (LOW + HIGH) / 2, 0)
	body.out = Vector2(out.x, out.z)
	body.home = Transform3D(Basis(out, Vector3.UP, out.cross(Vector3.UP)), (a + b) / 2 + out * 0.24)
	body.set_meta("end", b + out * 0.24)
	var back := body.home.affine_inverse()
	var n := maxi(1, int(ceil((s1 - s0) * track.ds / 1.05)))
	for i in n:
		var p := _side_point(lerpf(s0, s1, float(i) / n), side)
		var q := _side_point(lerpf(s0, s1, float(i + 1) / n), side)
		var zz := (q - p).normalized()
		var o := Vector3(-zz.z, 0, zz.x) * side
		_shape(body, _segment((q - p).length()), back * Transform3D(Basis(o, Vector3.UP, o.cross(Vector3.UP)), (p + q) / 2))
	body.weigh(weight)
	add_child(body)
	body.global_transform = body.home
	body.sleeping = true
	body.touched.connect(func(w: BarrierBlock) -> void: _busy[w] = true)
	body.sleeping_state_changed.connect(func() -> void:
		if not body.sleeping:
			_busy[body] = true
			chain.wake(body))
	walls.append(body)
	return body

## Where the track cannot be raced on any more: a sample of the lap, or -1.
func unsafe() -> int:
	if _mend >= 0.0:
		return -1
	for w: BarrierBlock in worn:
		var gone := w.moved()
		if gone < INTO:
			continue
		if gone > OUT:
			return track.nearest(w.home.origin.x, w.home.origin.z)
		for z: float in [-0.5, 0.0, 0.5]:
			var p := w.global_transform * Vector3(0, 0, z * w.length)
			for i: int in _lanes.get(Vector2i(floori(p.x / 4.0), floori(p.z / 4.0)), []):
				if Vector2(p.x - track.x[i], p.z - track.y[i]).length() < track.wall + 0.24 - INTO:
					return i
	return -1

func _map_lanes() -> void:
	for i in range(0, track.n, maxi(1, int(1.0 / track.ds))):
		var c := Vector2i(floori(track.x[i] / 4.0), floori(track.y[i] / 4.0))
		for a in range(-1, 2):
			for b in range(-1, 2):
				var k := c + Vector2i(a, b)
				if not _lanes.has(k): _lanes[k] = []
				_lanes[k].append(i)

## Puts the course back in front of everybody: the barriers slide home, out of contact while they do.
func mend() -> void:
	_mend = 0.0
	_from.clear()
	for w in walls:
		if w.moved() > 0.002:
			_from[w] = w.global_transform
			w.collision_layer = 0
			w.collision_mask = 0
			w.freeze = true
	chain.awake.clear()

## True once everything is back.
func mended(dt: float) -> bool:
	if _mend < 0.0:
		return true
	_mend += dt
	var t := smoothstep(0.0, 1.0, _mend / MEND)
	for w: BarrierBlock in _from:
		w.global_transform = (_from[w] as Transform3D).interpolate_with(w.home, t)
		_busy[w] = true
	if _mend < MEND:
		return false
	_let_go()
	reset()
	return true

func _let_go() -> void:
	for w: BarrierBlock in _from: _solid_again(w)
	for w: BarrierBlock in _home: _solid_again(w)
	_from.clear()
	_home.clear()
	_mend = -1.0

func _physics_process(dt: float) -> void:
	if _home: _go_home(dt)
	if chain.awake.is_empty():
		_every = 1
		return
	# The engine does contacts at every tick; what the joints do to a long row is worked out less often.
	_tick += 1
	if _tick % _every: return
	var karts := PackedVector2Array()
	for k: Node3D in get_tree().get_nodes_in_group("kart"):
		karts.append(Vector2(k.global_position.x, k.global_position.z))
	chain.step(dt * _every, karts)
	_every = 1 if chain.busy < 20 else 2 if chain.busy < 90 else 3

## Looks follow the bodies. Only barriers that have been touched cost anything.
func _process(dt: float) -> void:
	clock += dt
	_sweep += dt
	if _sweep > 5.0:
		_sweep = 0.0
		tidy()
	for w: BarrierBlock in _busy.keys():
		w.fresh += dt
		w.mark(dt)
		if not w.still(): w.last = clock
		if w.look == null:
			if w.moved() < 0.002 and w.dents.is_empty() and w.wear == null:
				if w.sleeping: _busy.erase(w)
				continue
			worn[w] = true
			w.look = hall.loosen(w.source)
			if w.look == null:             # nothing is drawn, as in some tests
				_busy.erase(w)
				continue
			w.look.set_meta("at", w.home.affine_inverse() * w.look.global_transform)
			w.look.reparent(w)
			w.look.transform = w.look.get_meta("at")
			if not _tyres.has(w):
				_tyres[w] = hall.tyres_by(w.home.origin + w.home.basis.x * 0.45, w.length * 0.5 + 0.12)
			w.changed = true
		for i in _tyres[w]:
			hall.shift_tyre(i, w.global_transform * w.home.affine_inverse())
		var m: ShaderMaterial = w.look.material_override
		if w.wear and w.wear.show(dt):
			m.set_shader_parameter("wear_tex", w.wear.texture)
			m.set_shader_parameter("wear_face", -signf((w.look.get_meta("at") as Transform3D).basis.z.x))
			m.set_shader_parameter("wear_turn", signf((w.look.get_meta("at") as Transform3D).basis.x.z))
		if w.changed:
			w.changed = false
			_show_dents(w, m)
		var spring := 0.7 * exp(-w.fresh * 9.0) * cos(w.fresh * 38.0)
		m.set_shader_parameter("dent_spring", spring if w.fresh < 0.6 else 0.0)
		if w.still() and w.fresh > 0.7 and w._rubs.is_empty() and not (w.wear and w.wear.dirty):
			_busy.erase(w)

## From the body's axes to the mesh's: the long side is x there, the thickness z.
func _show_dents(w: BarrierBlock, m: ShaderMaterial) -> void:
	var list: Array[Vector4] = [Vector4(), Vector4(), Vector4(), Vector4()]
	var at: Transform3D = w.look.get_meta("at")
	var ax := at.basis.x.normalized()
	var az := at.basis.z.normalized()
	for i in w.dents.size():
		var d := w.dents[i]
		var p := Vector3(0, 0, d.x) - Vector3(at.origin.x, 0, at.origin.z)
		list[i] = Vector4(p.dot(ax), d.y, d.z * signf(az.x), d.w)
	m.set_shader_parameter("dents", list)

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
	var spots: Array[Vector3] = []
	for p in track.props:
		if p[0] == "tyre": spots.append(Vector3(p[1], 0, p[2]))
	for t in track.turns:
		# Just before the turn on its inside, where the line is on the far side of the track.
		var i := (int(t.a) - int(3.0 / track.ds) + track.n) % track.n
		var side := signf(t.sg)
		if not track.made and absf(track.line_o[i] - track.wall * side) >= 3.6:
			spots.append(hall._at(i, (track.wall - 0.36) * side, 0.0))
	for at in spots:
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
			var at := hall._at(i, (track.edge(i, t.sg) - 0.28) * signf(t.sg), 0.0)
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
