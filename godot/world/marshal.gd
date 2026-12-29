class_name Marshal
extends Node3D
## A marshal on a stand. Faces the traffic (x forward, y up, z to the right), watches the karts, takes flags
## from the rack and either waves them or holds them up flat.
## Waving is a figure of eight: long strokes down across the middle, short loops up at the ends. How fast
## and how wide says how urgent it is. Held still, the free corner is in the other hand so that the whole flag shows.

const WRIST := Vector3(0.032, -0.058, 0.058)     # from the middle of the grip, right hand
const CUFF := Vector3(0.4428, -0.5921, 0.6733)     # which way the cuff points in the model, right hand
const UPPER := 0.32736
const FORE := 0.25696
const THIGH := 0.4312
const SHANK := 0.43296
const LIFT := 0.26               # height of the stand
## Turns a second, for each flag at full urgency.
const RATE := {1: 0.80, 2: 1.05, 3: 0.95, 4: 0.90, 5: 0.7, 6: 0.7, 7: 0.85, 8: 0.75}
static var _look: ShaderMaterial
static var _names := PackedStringArray()

var number := 0
var flag := SignalFlag.new()
var want := 0                    # flag it has been told to show, 0 for none
var waved := false
var urgent := 1.0
var watch := Vector3.INF         # what it is looking at, world
var phase := 0.0
var up := 0.0                    # 0 hand at the rack, 1 flag up
var sk: Skeleton3D
var gloves: Array[MeshInstance3D] = []
var board := Node3D.new()
var _num := Label3D.new()
var _back := Label3D.new()
var _seen := VisibleOnScreenNotifier3D.new()
var _id := {}
var _par := PackedInt32Array()
var _off: Array[Vector3] = []
var _own: Array[Quaternion] = []
var _ab: Array[Quaternion] = []
var _at: Array[Vector3] = []
var _hand: Array[Vector3] = [Vector3(0.05, 0.80, -0.30), Vector3(0.05, 0.80, 0.30)]
var _dir: Array[Vector3] = [Vector3.RIGHT, Vector3.RIGHT]
var _wave := 0.0
var _go := 0.0
var _eyes := Vector2.ZERO
var _clock := 0.0
var _foot_y := 0.0

static func look() -> ShaderMaterial:
	if _look == null:
		_look = ShaderMaterial.new()
		_look.shader = load("res://shaders/marshal.gdshader")
		var suit: ShaderMaterial = load("res://materials/mat_driver_suit.tres")
		for q in ["normal_tex", "detail_normal_tex"]:
			_look.set_shader_parameter(q, suit.get_shader_parameter(q))
	return _look

## hall lends its baked light to the stand.
func build(n: int, hall: Hall) -> void:
	number = n
	var src: Node3D = load("res://assets/models/marshal.glb").instantiate()
	add_child(src)
	for m: MeshInstance3D in src.find_children("*", "MeshInstance3D", true, false):
		m.material_override = look()
		m.custom_aabb = AABB(Vector3(-1.2, -0.3, -1.2), Vector3(2.4, 2.6, 2.4))
	sk = src.find_children("*", "Skeleton3D", true, false)[0]
	for s in ["GloveL", "GloveR"]:
		var g: MeshInstance3D = src.find_child(s, true, false)
		g.material_override = look().duplicate()
		gloves.append(g)
	for i in sk.get_bone_count():
		_id[sk.get_bone_name(i)] = i
		_par.append(sk.get_bone_parent(i))
		_off.append(sk.get_bone_rest(i).origin)
		_own.append(sk.get_bone_rest(i).basis.get_rotation_quaternion())
		_ab.append(Quaternion.IDENTITY)
		_at.append(Vector3.ZERO)
	_foot_y = sk.get_bone_global_rest(_id.FootL).origin.y
	add_child(flag)
	_seen.aabb = AABB(Vector3(-1.6, -0.3, -1.6), Vector3(3.2, 3.2, 3.2))
	add_child(_seen)
	_stand(hall)
	_board()
	_clock = n * 2.7
	step(0.016)

func _stand(hall: Hall) -> void:
	var dark := hall.solid(Color("#25272c"), null, 0.3)
	hall._box(Vector3(0.92, LIFT - 0.03, 0.92), dark, Vector3(0, -LIFT / 2 - 0.015, 0), self)
	hall._box(Vector3(0.96, 0.03, 0.96), hall.solid(Hall.YELLOW, null, 0.3), Vector3(0, -0.015, 0), self)
	hall._box(Vector3(0.86, 0.004, 0.86), dark, Vector3(0, 0.002, 0), self)
	# Rack with the other flags rolled up in it.
	var tube := CylinderMesh.new()
	tube.top_radius = 0.075
	tube.bottom_radius = 0.075
	tube.height = 0.52
	tube.radial_segments = 14
	hall._mesh(tube, dark, Vector3(-0.22, 0.26, 0.40), self)
	var roll := CylinderMesh.new()
	roll.top_radius = 0.014
	roll.bottom_radius = 0.026
	roll.height = 0.46
	roll.radial_segments = 8
	var tints := [Color("#08a834"), Color("#fee105"), Color("#d00606"), Color("#0b37c4"), Color("#111114"), Color("#e8e8e8")]
	for i in tints.size():
		var a := TAU * i / tints.size()
		var lean := Vector3(cos(a), 0, sin(a))
		var m := hall._mesh(roll, hall.solid(tints[i], null, 0.2), Vector3(-0.22, 0.68, 0.40) + lean * 0.055, self)
		m.basis = Basis(Quaternion(Vector3.UP, (Vector3.UP + lean * 0.16).normalized()))
	# Number of the post, on the front of the stand.
	var l := _text(str(number), 150, Color("#f0d312"))
	l.position = Vector3(0.4615, -LIFT / 2 - 0.01, 0)
	l.rotation.y = PI / 2
	add_child(l)
	_back = _text("MARSHAL", 90, Color("#101114"))
	_back.pixel_size = 0.00115
	add_child(_back)

func _text(s: String, fs: int, c: Color) -> Label3D:
	var l := Label3D.new()
	l.text = s
	l.font = load("res://assets/saira-condensed-latin-900-normal.woff2")
	l.font_size = fs
	l.pixel_size = 0.0014
	l.outline_size = 0
	l.modulate = c
	l.double_sided = false
	return l

## White board with a kart's number, shown with the black and the mechanical flag.
func _board() -> void:
	var b := BoxMesh.new()
	b.size = Vector3(0.012, 0.27, 0.36)
	var m := MeshInstance3D.new()
	m.mesh = b
	var s := StandardMaterial3D.new()
	s.albedo_color = Color("#f2f2ee")
	s.roughness = 0.6
	m.material_override = s
	board.add_child(m)
	_num = _text("", 210, Color("#0a0a0b"))
	_num.position.x = 0.008
	_num.rotation.y = PI / 2
	board.add_child(_num)
	board.visible = false
	add_child(board)

## kind: 0 puts the flag away. who: kart number for the board.
func signal_flag(kind: int, wave := true, urgency := 1.0, who := 0) -> void:
	want = kind
	waved = wave
	urgent = urgency
	if who > 0:
		_num.text = str(who)

func on_screen() -> bool:
	return _seen.is_on_screen()

## Called for every drawn frame. ear: the camera.
func show_frame(dt: float, ear: Vector3) -> void:
	var far := ear.distance_to(global_position)
	if on_screen() and far < 90.0:
		step(dt, far < 28.0)
	else:
		_think(dt)

func _think(dt: float) -> void:
	_clock += dt
	if want != flag.kind:
		up = move_toward(up, 0.0, dt * 3.2)
		if up <= 0.0 and _hand[1].distance_to(Vector3(-0.10, 0.90, 0.40)) < 0.12 or not on_screen():
			flag.set_kind(want)
	elif want > 0:
		up = move_toward(up, 1.0, dt * 2.4)
	_wave = move_toward(_wave, 1.0 if waved and up > 0.5 else 0.0, dt * 3.0)
	_go = move_toward(_go, urgent, dt * 1.5)
	phase = fmod(phase + dt * TAU * RATE.get(flag.kind, 0.8) * _go * maxf(_wave, 0.2), TAU)

func step(dt: float, fine := true) -> void:
	_think(dt)
	var k := flag.kind
	var busy := want != k or up < 0.02 and k > 0
	var lift := smoothstep(0.0, 1.0, up)
	var card := k in [5, 6]
	# Right hand and stick.
	var h := Vector3(0.05, 0.80, 0.31)
	var d := Vector3(1.0, 0.05, 0.0)
	var slide := 0.10
	if busy:
		h = Vector3(-0.10, 0.90, 0.40)
		d = Vector3(0.10, 1.0, 0.0)
	elif k > 0:
		var on := Vector3(0.36, 1.34, 0.24)
		var od := Vector3(0.30, 1.0, 0.0)
		if card:
			on = Vector3(0.26, 1.38, 0.40)
			od = Vector3(0.15, 0.12, 1.0)              # stick level, so the cloth hangs open under it
		elif not waved:
			on = Vector3(0.28, 1.00, 0.36)
			od = Vector3(0.02, 1.0, 0.0)
			slide = 0.27
		h = Vector3(-0.10, 0.90, 0.40).lerp(on, lift)
		d = Vector3(0.10, 1.0, 0.0).lerp(od, lift)
	var soft := 1.0 - exp(-dt * 11.0)
	_hand[1] = _hand[1].lerp(h, soft)
	_dir[1] = _dir[1].lerp(d, soft).normalized()
	_slide = lerpf(_slide, slide, soft)
	var s1 := sin(phase)
	var s2 := sin(phase * 2.0)
	var wide := _wave * lerpf(0.70, 1.0, clampf(_go, 0.0, 1.0)) * lift
	var hand := _hand[1] + Vector3(0.05 * s2, -0.055 * s2, 0.15 * s1) * wide
	var tip := _dir[1]
	if wide > 0.0:
		tip = tip.rotated(Vector3.RIGHT, deg_to_rad(66.0) * s1 * wide)
		tip = tip.rotated(Vector3.BACK, -deg_to_rad(20.0) * s2 * wide)
	# Left hand: at the side, on the free corner, or holding the board.
	var lh := Vector3(0.04, 0.80, -0.30)
	var ld := Vector3(1.0, 0.05, 0.0)
	var pinned := k > 0 and not waved and not card and not busy and lift > 0.75
	if pinned:
		lh = hand + tip * (SignalFlag.SLEEVE + flag.size.y - _slide) + Vector3(0.02, -0.01, -flag.size.x * 0.97)
		ld = Vector3(0.0, 1.0, 0.0)
	elif card and lift > 0.3 and not busy:
		lh = Vector3(0.36, 1.10, -0.26)
		ld = Vector3(0.0, 1.0, 0.0)
	_hand[0] = _hand[0].lerp(lh, soft)
	_dir[0] = _dir[0].lerp(ld, soft).normalized()
	_body(dt, hand, tip, s1 * wide)
	board.visible = card and lift > 0.3 and not busy
	board.position = _hand[0] + Vector3(0.03, 0.17, 0.0)
	var g := global_transform
	flag.stick = g * Transform3D(Basis(Quaternion(Vector3.UP, tip)), hand - tip * _slide)
	flag.corner = g * _hand[0] if pinned and _hand[0].distance_to(lh) < 0.10 else Vector3.INF
	flag.body_at = g.origin
	flag.advance(dt, fine)

var _slide := 0.1

func _place(i: int) -> Vector3:
	_at[i] = _ab[_par[i]] * _off[i] + _at[_par[i]]
	return _at[i]

## Two bones from root to end. Returns the joint between them; the end is pulled in if out of reach.
static func _joint(root: Vector3, end: Vector3, a: float, b: float, pole: Vector3) -> Vector3:
	var d := end - root
	var l := clampf(d.length(), absf(a - b) + 0.05, (a + b) * 0.995)
	d = d.normalized()
	var x := (a * a - b * b + l * l) / (2.0 * l)
	var side := (pole - d * pole.dot(d)).normalized()
	return root + d * x + side * sqrt(maxf(0.0, a * a - x * x))

static func _limb(root: Vector3, mid: Vector3, end: Vector3, bend: float) -> Array[Quaternion]:
	var a := (root - mid).normalized()
	var f := (end - mid).normalized()
	var x := f - a * f.dot(a)
	x = (x.normalized() if x.length_squared() > 1e-8 else Vector3.RIGHT) * bend
	var z := x.cross(a).normalized()
	var y2 := (mid - end).normalized()
	return [Basis(x, a, z).orthonormalized().get_rotation_quaternion(), Basis(y2.cross(z).normalized(), y2, z).orthonormalized().get_rotation_quaternion()]

func _body(dt: float, hand: Vector3, tip: Vector3, swing: float) -> void:
	# Weight goes from foot to foot with the flag, and drifts when there is nothing to do.
	var idle := 0.014 * sin(_clock * 0.45) + 0.006 * sin(_clock * 1.1)
	var breath := sin(_clock * 1.5) * 0.006
	var iH: int = _id.Hips
	_at[iH] = _off[iH] + Vector3(0.0, -0.022 - 0.008 * absf(swing), idle + 0.035 * swing)
	_ab[iH] = Quaternion(Vector3.UP, -0.10 * swing)
	var turn := Quaternion(Vector3.UP, -0.20 * swing - 0.05 * _wave) * Quaternion(Vector3.RIGHT, 0.05 * swing - idle * 0.8) * Quaternion(Vector3.BACK, -0.05 * smoothstep(0.0, 1.0, up) + breath)
	_ab[_id.Lumbar] = Quaternion.IDENTITY.slerp(turn, 0.5)
	_place(_id.Lumbar)
	_ab[_id.Thorax] = turn
	_place(_id.Thorax)
	# Eyes on the karts.
	var aim := Vector2.ZERO
	if watch != Vector3.INF:
		var v := global_transform.affine_inverse() * watch - Vector3(0, 1.62, 0)
		aim = Vector2(clampf(atan2(-v.z, v.x), -1.25, 1.25), clampf(atan2(v.y, Vector2(v.x, v.z).length()), -0.6, 0.3))
	else:
		aim.x = 0.35 * sin(_clock * 0.31)
	_eyes = _eyes.lerp(aim, 1.0 - exp(-dt * 6.0))
	var face := func(share: float) -> Quaternion: return Quaternion(Vector3.UP, _eyes.x * share) * Quaternion(Vector3.BACK, _eyes.y * share)
	_ab[_id.Neck] = turn.slerp(Quaternion.IDENTITY, 0.4) * face.call(0.4)
	_place(_id.Neck)
	_ab[_id.Head] = face.call(1.0)
	_place(_id.Head)
	for k in 2:
		var n := "R" if k else "L"
		var sd := 1.0 if k else -1.0
		var h := hand if k else _hand[0]
		var c: int = _id["Clavicle" + n]
		var u: int = _id["UpperArm" + n]
		var f: int = _id["ForeArm" + n]
		# A raised arm takes the shoulder up with it.
		_ab[c] = _ab[_par[c]] * _own[c] * Quaternion(Vector3.RIGHT, -sd * 0.22 * smoothstep(1.0, 1.5, h.y))
		_place(c)
		_place(u)
		var y := tip if k else _dir[0]
		var z := _at[u] - h
		z = (z - y * z.dot(y)).normalized()
		var grip := Basis(y.cross(z), y, z)
		var wrist := h + grip * Vector3(WRIST.x * sd, WRIST.y, WRIST.z)
		var mid := _joint(_at[u], wrist, UPPER, FORE, Vector3(-0.45, -1.0, sd * 0.55))
		var end := mid + (wrist - mid).normalized() * FORE
		var q := _limb(_at[u], mid, end, 1.0)
		_ab[u] = q[0]
		_ab[f] = q[1]
		_at[f] = mid
		for e in ["ForearmTwist" + n, "Hand" + n]:
			if _id.has(e):
				_ab[_id[e]] = q[1]
		gloves[k].transform = Transform3D(grip, h + end - wrist)
		var arm := grip.inverse() * (mid - end).normalized()
		var gm: ShaderMaterial = gloves[k].material_override
		var bq := Quaternion(Vector3(CUFF.x * sd, CUFF.y, CUFF.z).normalized(), arm)
		gm.set_shader_parameter("wrist", Vector3(WRIST.x * sd, WRIST.y, WRIST.z))
		gm.set_shader_parameter("bend", Vector4(bq.x, bq.y, bq.z, bq.w))
		var t: int = _id["Thigh" + n]
		var s: int = _id["Shank" + n]
		_place(t)
		var foot := Vector3(-0.01 + 0.04 * k, _foot_y, sd * 0.155)
		var knee := _joint(_at[t], foot, THIGH, SHANK, Vector3(1.0, 0.0, sd * 0.18))
		q = _limb(_at[t], knee, foot, -1.0)
		_ab[t] = q[0]
		_ab[s] = q[1]
		_ab[_id["Foot" + n]] = Quaternion(Vector3.UP, -sd * 0.16)
	for i in _ab.size():
		var a := _par[i]
		sk.set_bone_pose_rotation(i, (_ab[i] if a < 0 else _ab[a].inverse() * _ab[i]).normalized())
	sk.set_bone_pose_position(iH, _at[iH])
	var tx := Transform3D(Basis(_ab[_id.Thorax]), _at[_id.Thorax])
	_back.transform = tx * Transform3D(Basis(Vector3.UP, -PI / 2), Vector3(-0.135, 0.235, 0))
