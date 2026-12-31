class_name KartView
extends Node3D
## Draws one kart and driver from the solver's state. Kart space: x forward, y up, z right.

const RF := 0.131
const RR := 0.140
var rig := DriverRig.new()
var bio: DriverBiomechanics
var body := Node3D.new()
var spin := Node3D.new()
var column := Node3D.new()
var pitman := Node3D.new()
var pit_base := Basis.IDENTITY
var rods: Array[Node3D] = []
var wheels: Array[Node3D] = []
var hubs: Array[Node3D] = []
var pedals: Array[Node3D] = []
var hands: Array[Node3D] = []
var hand_sk: Array[Skeleton3D] = []
var hand_mesh: Array[MeshInstance3D] = []
var ik: Array[Node3D] = []
var hf: Dictionary
var _hb: Array = [[], []]          # bone index, parent, rest offset, open angle
var suit: MeshInstance3D
var collar: MeshInstance3D
var hood: MeshInstance3D
var helmet: Node3D
## Name in the menu, files in assets/models/helmets and assets/textures/helmets, metal in the paint, colour of a band over the crown.
const HELMETS := [["Team colours", "", 0.0], ["Qualifier", "qualifier", 0.0], ["PRO20", "pro20", 0.0], ["RZ-56", "rz56", 0.0, Color("#c4de08")], ["Rift", "rift", 0.3], ["K1 Sport", "k1", 0.0], ["SK-6", "sk6", 0.0]]
var helmet_kind := 0
var _team_helmet: Node3D
var _eyes := false
var electric: Node3D
var stroke: Node3D
var dash: Label3D
var dash2: Label3D
var b_speed: Label3D
var b_rpm: Label3D
var b_lap: Label3D
var wheel_a: Node3D
var wheel_b: Node3D
var fit: Dictionary
var eye := Vector3.ZERO
var _bank := 0.0
var _phase := 0.0
var _t := 0.0

static var _mats := {}
var paint := ShaderMaterial.new()
var suits: Array[ShaderMaterial] = []
var plates: Array[Label3D] = []
var ghost := false
var tint := Color(0.42, 0.98, 1.0)    # edge of the ghost
var _ghost_mat: ShaderMaterial
var _team := Color(0.094, 0.408, 0.871)
const INK := Color(0.05, 0.053, 0.06)
var lever: HandLever         # only on a drift kart
var _extra: Node3D            # bodywork only some classes have

static func mat(n: String) -> StandardMaterial3D:
	if _mats.has(n):
		return _mats[n]
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	var p: Array = {"paint": [0.22, 0.0], "paintv": [0.2, 0.0], "plastic": [0.5, 0.0], "frame": [0.3, 0.55], "metal": [0.3, 0.85], "seat": [0.36, 0.72], "rubber": [0.82, 0.0], "grip": [0.7, 0.0], "alloy": [0.36, 0.75], "cloth": [0.92, 0.0], "visor": [0.06, 0.8]}[n]
	m.roughness = p[0]
	m.metallic = p[1]
	match n:
		"paint":
			m.albedo_texture = load("res://assets/livery.png")
			m.cull_mode = BaseMaterial3D.CULL_DISABLED
		"seat":
			m.albedo_color = Color(0.62, 0.63, 0.65)
			m.cull_mode = BaseMaterial3D.CULL_DISABLED
			m.normal_enabled = true
			m.normal_texture = load("res://assets/seat_n.png")
			m.normal_scale = 0.5
			m.uv1_scale = Vector3(1.1, 0.9, 1)
		"cloth":
			m.normal_enabled = true
			m.normal_texture = load("res://assets/cloth-n.jpg")
			m.normal_scale = 0.8
			m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.vertex_color_is_srgb = true
	_mats[n] = m
	return m

func _dress(n: Node) -> void:
	if n is MeshInstance3D:
		for i in n.mesh.get_surface_count():
			var o: Material = n.mesh.surface_get_material(i)
			n.set_surface_override_material(i, paint if o.resource_name == "paint" else mat(o.resource_name))
	for c in n.get_children():
		_dress(c)

func build(kind: int) -> void:
	fit = JSON.parse_string(FileAccess.get_file_as_string("res://assets/driver_fit.json"))
	eye = DriverRig._v(fit.eye)
	paint.shader = load("res://shaders/paint.gdshader")
	paint.set_shader_parameter("livery", load("res://assets/livery.png"))
	add_child(body)
	var seat := Node3D.new()
	seat.name = "SeatMountPoint"
	seat.position = DriverRig._v(fit.hip)
	body.add_child(seat)
	var src: Node = load("res://assets/kart.glb").instantiate()
	_dress(src)
	var take := func(n: String, to: Node3D) -> Node3D:
		var q: Node3D = src.find_child(n, true, false)
		q.get_parent().remove_child(q)
		q.owner = null
		to.add_child(q)
		return q
	take.call("Body", body)
	electric = take.call("Electric", body)
	stroke = take.call("TwoStroke", body)
	column.position = DriverRig._v(fit.wheel)
	column.basis = Basis(Vector3(0, 0, 1), Vector3(sin(fit.tilt), cos(fit.tilt), 0), Vector3(-cos(fit.tilt), sin(fit.tilt), 0))
	body.add_child(column)
	column.add_child(spin)
	take.call("SteeringWheel", spin)
	# Pitman arm on the foot of the column, and a tie rod from it to each steering arm.
	var ln: Dictionary = fit.link
	pitman.position = Vector3(ln.pit[0], ln.pit[1], 0)
	pit_base = Basis(Vector3(0, 0, 1), Vector3(sin(ln.col), cos(ln.col), 0), Vector3(-cos(ln.col), sin(ln.col), 0))
	pitman.basis = pit_base
	body.add_child(pitman)
	take.call("Pitman", pitman)
	for i in 2:
		var rod := Node3D.new()
		rod.add_child(src.find_child("TieRod", true, false).duplicate())
		add_child(rod)
		rods.append(rod)
	for k in 2:
		var p := Node3D.new()
		p.position = Vector3(fit.pedal[0], fit.pedal[1], fit.heel[2] * (1 if k else -1))
		body.add_child(p)
		take.call("PedalR" if k else "PedalL", p)
		pedals.append(p)
		# Targets ride on the wheel itself, so chassis motion can never separate hand and rim.
		var t := Node3D.new()
		t.name = "RightHandIKTarget" if k else "LeftHandIKTarget"
		t.transform = Rim.frame(0.0 if k else PI, k == 1)
		spin.add_child(t)
		ik.append(t)
	# Dash readouts, one set per steering wheel.
	wheel_b = take.call("SteeringWheelB", spin)
	wheel_a = spin.get_node("SteeringWheel")
	dash = _digits(wheel_a, Vector3(0, 0.074, 0.0175), 96, Color("#d6f5df"))
	dash2 = _digits(wheel_a, Vector3(0, 0.046, 0.0175), 44, Color("#f0d312"))
	var ink := Color("#14170f")
	b_speed = _digits(wheel_b, Vector3(-0.031, 0.0905, 0.0202), 52, ink)
	b_rpm = _digits(wheel_b, Vector3(0.021, 0.0905, 0.0202), 66, ink)
	b_lap = _digits(wheel_b, Vector3(0.012, 0.0695, 0.0202), 66, ink)
	_digits(wheel_b, Vector3(0, 0.0455, 0.0190), 30, Color("#e9e9e4")).text = "KARTRACER TIMING"
	_digits(wheel_b, Vector3(0, -0.1135, 0.0176), 40, Color("#c9ccd0")).text = "KARTRACER"
	set_wheel(0)
	# Wheels sit in kart space, not on the tilting body: only the solver may lift them.
	for i in 4:
		var hub := Node3D.new()
		# A front hub turns about its kingpin, with the wheel out on the end of the stub axle.
		var sd := 1.0 if i % 2 else -1.0
		var z: float = (ln.kingpin[2] if i < 2 else 0.59) * sd
		hub.position = Vector3(0.6 if i < 2 else -0.46, RF if i < 2 else RR, z)
		add_child(hub)
		hubs.append(hub)
		var w := Node3D.new()
		hub.add_child(w)
		if i < 2:
			w.position.z = ln.stub * sd
			take.call("SpindleR" if i else "SpindleL", hub)
		var m: Node3D = src.find_child("WheelF" if i < 2 else "WheelR", true, false).duplicate()
		w.add_child(m)
		wheels.append(w)
	set_kind(kind)
	_driver()
	src.queue_free()
	# Race number on both pods and the rear plate.
	for q in [[Vector3(-0.21, 0.165, 0.667), 0.0, 230], [Vector3(-0.21, 0.165, -0.667), PI, 230], [Vector3(-0.906, 0.155, 0.0), -PI / 2, 250]]:
		var l := Label3D.new()
		l.font = load("res://assets/saira-condensed-latin-900-normal.woff2")
		l.font_size = q[2]
		l.pixel_size = 0.00056
		l.outline_size = 0
		l.modulate = Color(0.86, 0.86, 0.84)
		l.position = q[0]
		l.rotation.y = q[1]
		body.add_child(l)
		plates.append(l)
	set_team(Color(0.094, 0.408, 0.871), Color(0.91, 0.894, 0.118), 51)
	var sh := PlaneMesh.new()
	sh.size = Vector2(2.4 * 256 / 192.0 * 1.0, 2.4)
	var s := MeshInstance3D.new()
	s.mesh = sh
	var sm := StandardMaterial3D.new()
	sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	sm.albedo_texture = load("res://assets/kart_shadow.png")
	sm.albedo_color = Color(1, 1, 1, 0.92)
	sm.render_priority = 1
	s.material_override = sm
	s.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_floor_shadow = s
	s.position = Vector3(0.07, 0.026, 0)
	# Picture is x right, y back; kart is x forward.
	sh.size = Vector2(2.4, 3.2)
	s.rotation.y = -PI / 2
	add_child(s)

func _skin(n: MeshInstance3D, part: int) -> void:
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/driver.gdshader")
	m.set_shader_parameter("part", part)
	m.set_shader_parameter("base", Color("#1d1f24"))
	m.set_shader_parameter("main_c", Color("#1868de"))
	m.set_shader_parameter("light_c", Color("#dcdcd6"))
	m.set_shader_parameter("line_c", Color("#e8e41e"))
	_wear(n, m)

## Team colours reach every material in `suits`.
func _wear(n: MeshInstance3D, m: ShaderMaterial) -> void:
	n.material_override = m
	suits.append(m)
	n.custom_aabb = AABB(Vector3(-1.2, -1, -1.2), Vector3(2.4, 2.4, 2.4))

func _driver() -> void:
	var src: Node = load("res://assets/models/driver_rigged.glb").instantiate()
	var take := func(n: String, to: Node3D) -> Node3D:
		var q: Node3D = src.find_child(n, true, false)
		q.get_parent().remove_child(q)
		q.owner = null
		to.add_child(q)
		return q
	suit = src.find_child("Suit", true, false)
	_wear(suit, load("res://materials/mat_driver_suit.tres").duplicate())
	collar = src.find_child("Collar", true, false)
	hood = src.find_child("Balaclava", true, false)
	var parts := {"GloveL": 1, "GloveR": 1, "Helmet": 2, "Collar": 3, "Boot": 4, "Balaclava": 5}
	for n in parts:
		_skin(src.find_child(n, true, false), parts[n])
		if parts[n] == 1:
			var gm: ShaderMaterial = src.find_child(n, true, false).material_override
			gm.set_shader_parameter("print_t", load("res://assets/glove_print.png"))
			gm.set_shader_parameter("digits", load("res://assets/digits.png"))
			gm.set_shader_parameter("hand", 1.0 if n == "GloveR" else -1.0)
	var sk: Skeleton3D = suit.get_parent()
	var d: Node3D = take.call("Driver", body)
	d.name = "DriverBody"
	hf = JSON.parse_string(FileAccess.get_file_as_string("res://assets/hand_fit.json"))
	for k in 2:
		var s := "R" if k else "L"
		var root: Node3D = take.call("HandRig" + s, body)
		hands.append(root)
		var g: MeshInstance3D = root.find_child("Glove" + s, true, false)
		hand_mesh.append(g)
		var hs: Skeleton3D = g.get_parent()
		hand_sk.append(hs)
		for i in hf.names.size():
			var at := DriverRig._v(hf.at[s][i])
			var pa := int(hf.parents[i])
			var off := at - (DriverRig._v(hf.at[s][pa]) if pa >= 0 else Vector3.ZERO)
			if k == 0:
				off.x = -off.x
			var op := 0.0
			for q in hf.open:
				if hf.names[i].ends_with(q):
					op = deg_to_rad(hf.open[q])
			_hb[k].append([hs.find_bone(hf.names[i] + s), pa, off, op * (1 if k else -1)])
	var att := func(bn: String, what: Node3D) -> void:
		var b := BoneAttachment3D.new()
		b.bone_name = bn
		sk.add_child(b)
		if what.get_parent():
			what.get_parent().remove_child(what)
		what.owner = null
		b.add_child(what)
	var boot: Node3D = src.find_child("Boot", true, false)
	helmet = src.find_child("Helmet", true, false)
	_team_helmet = helmet
	att.call("Head", helmet)
	att.call("FootL", boot.duplicate())
	att.call("FootR", boot.duplicate())
	rig.setup(fit, sk, Quaternion(column.basis))
	# First under the skeleton. The rig turns the bones itself, just before it solves the arms, so the
	# node only works out the movement.
	bio = DriverBiomechanics.new()
	bio.name = "DriverBiomechanics"
	bio.active = false
	bio.kart_forward = Vector3.RIGHT
	bio.seat_offset = Vector3(0, 0.3, fit.hip[0])
	sk.add_child(bio)
	sk.move_child(bio, 0)
	bio.set_physics_process(false)
	var h: int = rig.idx.Head
	eye = rig.at[h] + rig.ab[h] * Vector3(0.115, 0.098, 0)
	src.queue_free()

## Fingers stay closed on the rim and only tighten or relax a little with the load. The palm hangs
## between them and the wrist: each metacarpal points from the moved wrist to its fixed knuckle.
func _fingers(k: int) -> void:
	var hs := hand_sk[k]
	var o: float = maxf(rig.open[k], 0.05 * (1.0 - rig.tension))
	var sd := 1.0 if k else -1.0
	var back := DriverRig._v(hf.back)
	back.x *= sd
	var wq := Quaternion(back.normalized(), -rig.fore[k])
	var inv := wq.inverse()
	var pv := rig.pivot[k]
	var B: Array = _hb[k]
	var root: Vector3 = B[0][2]
	var wrist := pv * root
	hs.set_bone_pose_position(B[0][0], wrist)
	hs.set_bone_pose_rotation(B[0][0], wq)
	for i in range(1, B.size()):
		var b: Array = B[i]
		if b[1] != 0:
			if B[b[1]][1] != 0 and b[3] != 0.0:
				hs.set_bone_pose_rotation(b[0], Quaternion(Vector3.UP, b[3] * o))
			continue
		var c: Array = B[i + 1]                       # the bone after this one starts at the knuckle
		var from: Vector3 = root + b[2]
		var knuckle: Vector3 = from + c[2]
		var now := pv * from
		var q := Quaternion((knuckle - from).normalized(), (knuckle - now).normalized())
		hs.set_bone_pose_position(b[0], inv * (now - wrist))
		hs.set_bone_pose_rotation(b[0], inv * q)
		var qi := q.inverse()
		hs.set_bone_pose_position(c[0], qi * (knuckle - now))
		hs.set_bone_pose_rotation(c[0], qi * Quaternion(Vector3.UP, c[3] * o))
	hand_mesh[k].set_blend_shape_value(0, rig.tension)
	suit.set_blend_shape_value(k, rig.tension)

## One of KartSpecs.all().
func set_kind(i: int) -> void:
	var s := KartSpecs.all()[i]
	electric.visible = s.kind == KartSpecs.ELECTRIC
	stroke.visible = s.kind == KartSpecs.TWO_STROKE
	scale = Vector3.ONE * float(s.get("size", 1.0))
	var level := KartSpecs.class_of(s)
	if _extra:
		_extra.free()
		_extra = null
	if level in ["Pro", "Super"]:
		_extra = KartTrim.make(level, _team)
		body.add_child(_extra)
	_rims(level)

## The handbrake of a drift kart, or none.
func fit_lever(on: bool) -> void:
	if on == (lever != null): return
	if on:
		lever = HandLever.new()
		body.add_child(lever)
	else:
		lever.free()
		lever = null
		rig.reach = 0.0

## Gold rims on the Club kart, dark ones on the two quickest.
func _rims(level: String) -> void:
	var c: Color = {"Club": Color(1.0, 0.80, 0.46), "Pro": Color(0.30, 0.31, 0.34), "Super": Color(0.16, 0.17, 0.19)}.get(level, Color.WHITE)
	var m := mat("metal")
	if c != Color.WHITE:
		m = m.duplicate()
		m.vertex_color_use_as_albedo = false
		m.albedo_color = c
	for w in wheels:
		for n: MeshInstance3D in w.find_children("*", "MeshInstance3D", true, false):
			for i in n.mesh.get_surface_count():
				if n.mesh.surface_get_material(i).resource_name == "metal": n.set_surface_override_material(i, m)

## The helmet in team colours can have one of its own.
func set_team(main: Color, line: Color, number: int, top := main) -> void:
	_team = main
	if _extra: _extra.get_meta("plate").albedo_color = main
	paint.set_shader_parameter("main_c", main)
	paint.set_shader_parameter("line_c", line)
	for m in suits:
		m.set_shader_parameter("main_c", main)
		m.set_shader_parameter("line_c", line)
		m.set_shader_parameter("number", number)
	(_team_helmet as MeshInstance3D).material_override.set_shader_parameter("main_c", top)
	for l in plates:
		l.text = str(number)
		l.modulate = INK if main.get_luminance() > 0.5 else Color(0.86, 0.86, 0.84)

## See-through with a bright edge while the race director has taken the kart out of contact, and for GhostKart.
var _solid_mats := {}
var _floor_shadow: MeshInstance3D

func set_ghost(on: bool) -> void:
	if on == ghost:
		return
	ghost = on
	if _ghost_mat == null:
		_ghost_mat = ShaderMaterial.new()
		_ghost_mat.shader = load("res://shaders/ghost.gdshader")
	var c := tint.srgb_to_linear()
	_ghost_mat.set_shader_parameter("edge", Vector3(c.r, c.g, c.b))
	for m: MeshInstance3D in find_children("*", "MeshInstance3D", true, false):
		if m == _floor_shadow:
			m.visible = not on
		elif on:
			_solid_mats[m] = m.material_override
			m.material_override = _ghost_mat
		elif _solid_mats.has(m):
			m.material_override = _solid_mats[m]
	for l in plates:
		l.visible = not on

## 0 hides a ghost, 1 shows it.
func fade(to: float) -> void:
	if _ghost_mat: _ghost_mat.set_shader_parameter("fade", to)

## Cheap version for karts well away from the camera: body and wheels, driver as last posed.
func pose_far(k: KartPhysicsSolver) -> void:
	if bio.is_physics_processing():
		bio.set_physics_process(false)
	var a := k.alpha
	position = Vector3(lerpf(k.o_px, k.px, a), 0, lerpf(k.o_py, k.py, a))
	rotation.y = -lerp_angle(k.o_yaw, k.yaw, a)
	body.rotation = Vector3(k.roll_f * 0.36 + k.roll_r * 0.64, 0, -k.pitch)
	for i in 4:
		if i < 2:
			hubs[i].rotation.y = -k.angle[i]
		wheels[i].rotation.z = -k.spin[i]
	_linkage(k.wheel_a)
	spin.rotation.z = -k.wheel_a

func set_shadows(on: bool) -> void:
	for m in find_children("*", "MeshInstance3D", true, false):
		if m.material_override == null:
			m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if on else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

## One of HELMETS. Only the chosen one is loaded; the team helmet stays, hidden.
func set_helmet(kind: int) -> void:
	if kind == helmet_kind:
		return
	var was := ghost
	set_ghost(false)
	if helmet != _team_helmet:
		helmet.free()
	helmet_kind = kind
	helmet = _team_helmet
	_team_helmet.visible = false
	if kind > 0:
		helmet = load("res://assets/models/helmets/%s.glb" % HELMETS[kind][1]).instantiate()
		_team_helmet.get_parent().add_child(helmet)
		var shell := ShaderMaterial.new()
		shell.shader = load("res://shaders/helmet.gdshader")
		shell.set_shader_parameter("paint_t", load("res://assets/textures/helmets/%s.png" % HELMETS[kind][1]))
		shell.set_shader_parameter("metal", HELMETS[kind][2])
		if HELMETS[kind].size() > 3:
			shell.set_shader_parameter("band_c", HELMETS[kind][3])
			shell.set_shader_parameter("band", 1.0)
		var parts := StandardMaterial3D.new()
		parts.vertex_color_use_as_albedo = true
		parts.roughness = 0.42
		parts.cull_mode = BaseMaterial3D.CULL_DISABLED
		var visor := StandardMaterial3D.new()
		visor.vertex_color_use_as_albedo = true
		visor.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		visor.roughness = 0.04
		var look := {"Shell": shell, "Parts": parts, "Visor": visor}
		for n: String in look:
			var m: MeshInstance3D = helmet.find_child(n, true, false)
			m.material_override = look[n]
			m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if n == "Visor" else _team_helmet.cast_shadow
	helmet.visible = not _eyes
	set_ghost(was)

func first_person(on: bool) -> void:
	_eyes = on
	helmet.visible = not on
	collar.visible = not on
	hood.visible = not on

## Lets the driver's body follow a kart. One way: nothing goes back.
func follow(kart: Node3D) -> void:
	bio.kart = kart
	rig.bio = bio

func pose(k: KartPhysicsSolver, dt: float, look: float) -> void:
	if bio.kart and not bio.is_physics_processing():
		bio.reset()
		bio.set_physics_process(true)
	var a := k.alpha
	position = Vector3(lerpf(k.o_px, k.px, a), 0, lerpf(k.o_py, k.py, a))
	rotation.y = -lerp_angle(k.o_yaw, k.yaw, a)
	# Floor texture felt through the frame, stronger on kerbs.
	var kerb := 0.0
	for i in 4:
		if k.surface[i] == SurfaceAudioProfile.KERB and k.load[i] > 0.0:
			kerb += 1.0
		elif k.surface[i] == SurfaceAudioProfile.GRASS and k.load[i] > 0.0:
			kerb += 0.8
	_phase += dt * absf(k.u)
	var rough := (0.10 + 0.55 * kerb / 4.0) * clampf(absf(k.u) / 8.0, 0.0, 1.2)
	body.position.y = k.heave + 0.0045 * rough * sin(_phase * 21.0)
	body.rotation = Vector3(k.roll_f * 0.36 + k.roll_r * 0.64 + rough * 0.004 * sin(_phase * 13.0), 0, -k.pitch + rough * 0.003 * sin(_phase * 17.0))
	for i in 4:
		hubs[i].position.y = (RF if i < 2 else RR) + k.gap[i]
		if i < 2:
			hubs[i].rotation.y = -k.angle[i]
		wheels[i].rotation.z = -k.spin[i]
	var wa := lerpf(k.o_wheel, k.wheel_a, a)
	spin.rotation.z = -wa
	_linkage(wa)
	rig.kart_roll = body.rotation.x
	if lever:
		lever.pull(k.lever)
		rig.reach = k.hand_on
		rig.lever = lever.grip()
	rig.update(minf(dt, 0.1), Quaternion(column.basis) * Quaternion(Vector3.BACK, -wa), wa, k.steer_torque, k.throttle, k.brake, k.ay, k.ax, look, rough * sin(_phase * 19.0))
	k.lean_y = rig.lean.x
	k.lean_x = rig.lean.y
	for q in 2:
		var b := rig.ball[q]
		pedals[q].rotation.z = atan2(b.y - pedals[q].position.y, b.x + 0.012 - pedals[q].position.x)

	k.arm_grip = 0.55 if rig.moving >= 0 else 1.0
	for q in 2:
		hands[q].transform = rig.hand_tf[q]
		ik[q].transform = Rim.frame(rig.hold[q], q == 1)
		_fingers(q)

## Tie rods run from the pitman arm to the ends of the steering arms, wherever the solver has put
## them. Each rod keeps its length to about 1 cm in 33 over the whole range, so the fit is by scale.
func _linkage(wa: float) -> void:
	var ln: Dictionary = fit.link
	pitman.basis = pit_base * Basis(Vector3.BACK, -wa)
	var foot := body.transform * pitman.transform
	for i in 2:
		var sd := 1.0 if i else -1.0
		var p := foot * Vector3(sd * 0.009, -ln.len, 0.0)
		var q := hubs[i].transform * Vector3(ln.arm[0], ln.arm[1], -sd * ln.arm[2])
		var d := q - p
		var x := d.normalized()
		var z := x.cross(Vector3.UP).normalized()
		rods[i].transform = Transform3D(Basis(x * (d.length() / ln.rod), z.cross(x), z), p)

func _digits(to: Node3D, at: Vector3, px: int, c: Color) -> Label3D:
	var l := Label3D.new()
	l.font = load("res://assets/saira-condensed-latin-700-normal.woff2")
	l.font_size = px
	l.pixel_size = 0.00036
	l.outline_size = 0
	l.modulate = c
	l.position = at
	to.add_child(l)
	return l

## 0 is the round-top wheel with the wide display, 1 the flat-top one.
func set_wheel(design: int) -> void:
	wheel_a.visible = design == 1
	wheel_b.visible = design == 0

func set_dash(speed: int, lap: String, rpm := 0) -> void:
	dash.text = str(speed)
	dash2.text = lap
	b_speed.text = str(speed)
	b_rpm.text = str(roundi(rpm / 50.0) * 50)
	b_lap.text = lap
