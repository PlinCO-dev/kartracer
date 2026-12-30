class_name Marshal
extends Node3D
## A marshal on a stand, facing the traffic (x forward, y up, z to the right): the model, the flag, the board with
## a kart's number and the rack. How they stand, look and move is in marshal_character_controller.gd.

const WRIST := Vector3(0.032, -0.058, 0.058)     # from the middle of the grip, right hand
const CUFF := Vector3(0.4428, -0.5921, 0.6733)     # which way the cuff points in the model, right hand
const LIFT := 0.26               # height of the stand
## Turns a second, for each flag at full urgency.
const RATE := {1: 0.80, 2: 1.05, 3: 0.95, 4: 0.90, 5: 0.7, 6: 0.7, 7: 0.85, 8: 0.75}
static var _look: ShaderMaterial
static var _names := PackedStringArray()

var number := 0
var flag := SignalFlag.new()
var body: MarshalCharacterController
var sk: Skeleton3D
var gloves: Array[MeshInstance3D] = []
var board := Node3D.new()
var _num := Label3D.new()
var _back := Label3D.new()
var _due := 0.0
var _seen := VisibleOnScreenNotifier3D.new()

## A marshal with the settings of scenes/marshal.tscn.
static func make() -> Marshal:
	return load("res://scenes/marshal.tscn").instantiate()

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
	body = get_node_or_null("Body")
	if body == null:
		body = MarshalCharacterController.new()
		add_child(body)
	body.wrist_offset = WRIST
	body.turn_hands = false
	body.stick_length = SignalFlag.STICK
	if body.random_seed == 0:
		body.random_seed = hash("marshal %d" % n)
	body.setup(sk)
	body.flag_taken.connect(flag.set_kind)
	add_child(flag)
	flag.set_kind(body.held)
	_seen.aabb = AABB(Vector3(-1.6, -0.3, -1.6), Vector3(3.2, 3.2, 3.2))
	add_child(_seen)
	_stand(hall)
	_board()
	step(0.016)
	flag.furl()                  # the stick has only now come to the hand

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

## kind: 0 lowers the flag. who: kart number for the board.
func signal_flag(kind: int, wave := true, urgency := 1.0, who := 0) -> void:
	body.show_flag(kind, wave, urgency)
	body.rate = RATE.get(kind, 0.8)
	body.board = who > 0 and kind in [5, 6]
	if body.board:
		_num.text = str(who)

func on_screen() -> bool:
	return _seen.is_on_screen()

## Called for every drawn frame. ear: the camera. Worked out less often the less there is to see of it.
func show_frame(dt: float, ear: Vector3) -> void:
	_due += dt
	var far := ear.distance_to(global_position)
	var seen := on_screen() and far < 90.0
	var busy := body.state != MarshalCharacterController.State.IDLE_WAITING
	if _due < (1.0 / 120 if far < 12.0 else 1.0 / 60 if busy and far < 40.0 else 1.0 / 30 if busy or far < 28.0 else 1.0 / 20) and seen or _due <= 0.0:
		return
	if seen:
		step(_due, far < 28.0)
	else:
		body.think(_due)
	_due = 0.0

## Called for every step. fine: near enough for the cloth to be worked out in full.
func step(dt: float, fine := true) -> void:
	body.advance(dt)
	for k in 2:
		gloves[k].transform = body.grip[k]
		var gm: ShaderMaterial = gloves[k].material_override
		var sd := 1.0 if k else -1.0
		var bq := Quaternion(Vector3(CUFF.x * sd, CUFF.y, CUFF.z).normalized(), body.cuff[k])
		gm.set_shader_parameter("wrist", Vector3(WRIST.x * sd, WRIST.y, WRIST.z))
		gm.set_shader_parameter("bend", Vector4(bq.x, bq.y, bq.z, bq.w))
	board.visible = body.board and body.state == MarshalCharacterController.State.FLAGGING
	board.position = body.grip[0].origin + Vector3(0.03, 0.17, 0.0)
	_back.transform = body.bone("thorax") * Transform3D(Basis(Vector3.UP, -PI / 2), Vector3(-0.135, 0.235, 0))
	var g := global_transform
	var s := body.stick
	flag.stick = g * Transform3D(Basis(Quaternion(Vector3.UP, s.basis.y)), s.origin - s.basis.y * body.slide)
	flag.tip_velocity = body.tip_velocity
	flag.tip_spin = body.tip_spin
	flag.body_at = g.origin
	flag.advance(dt, fine)
