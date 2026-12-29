class_name DriverBiomechanics
extends SkeletonModifier3D
## How a driver's body answers the forces in a kart: leans out of the bend, pitches under braking, is
## pressed into the seat under power, trembles over kerbs and slides, and keeps looking where the kart
## is going with the helmet nearly level.
##
## Only for show. It reads the kart's motion and turns bones; nothing is ever written to the kart, and
## it creates no bodies, shapes or joints.
##
## Place it directly under the driver's Skeleton3D, above both SkeletonIK3D nodes. Skeleton modifiers
## run in child order, so the shoulders have moved before the arms reach for the wheel. A rig that
## solves its own arms can set `active` to false and read the results below instead.
##
## All results are in the kart's frame: roll to the right, pitch forward and yaw to the right are
## positive, in radians. Shifts are (right, up, forward) in metres.

@export_group("Hook-up")
## The kart. Left empty, the nearest physics body above this node is used.
@export var kart: Node3D
## Which way the kart points in its own space. Godot's habit is -Z.
@export var kart_forward := Vector3.FORWARD
## The driver's seat from the kart's origin: (right, up, forward), metres.
@export var seat_offset := Vector3(0.0, 0.4, -0.25)
## Bone names. Left empty, the usual Mixamo, Blender and Godot humanoid names are tried.
@export var spine_bone := ""
@export var chest_bone := ""
@export var neck_bone := ""
@export var head_bone := ""

@export_group("Torso")
@export_range(0.0, 30.0, 0.5, "degrees") var max_lateral_lean_deg := 16.0
@export_range(0.0, 25.0, 0.5, "degrees") var max_brake_pitch_deg := 12.0
@export_range(0.0, 15.0, 0.5, "degrees") var max_throttle_pitch_deg := 6.0
@export_range(0.0, 20.0, 0.5) var lean_deg_per_g := 9.0
@export_range(0.0, 25.0, 0.5) var pitch_deg_per_g := 13.0
## Lean that comes with the steering wheel itself, before the force builds.
@export_range(0.0, 10.0, 0.5, "degrees") var turn_in_lean_deg := 4.0
@export_range(1.0, 10.0, 0.1, "suffix:Hz") var g_force_spring_hz := 4.5
@export_range(0.2, 1.5, 0.05) var g_force_damping := 0.85

@export_group("Head")
@export_range(0.0, 40.0, 0.5, "degrees") var head_look_ahead_deg := 22.0
@export_range(0.0, 70.0, 1.0, "degrees") var max_head_yaw_deg := 40.0
## Share of the torso's roll the neck takes back out. 1 keeps the helmet level.
@export_range(0.0, 1.0, 0.05) var horizon_level_factor := 0.65
@export_range(1.0, 15.0, 0.1, "suffix:Hz") var head_spring_hz := 6.5
@export_range(0.2, 1.5, 0.05) var head_damping := 0.75

@export_group("Neck")
## The neck carries the helmet along the force: out of the bend, forward under braking, back under power.
@export_range(0.0, 20.0, 0.5) var neck_side_deg_per_g := 9.0
@export_range(0.0, 25.0, 0.5) var neck_brake_deg_per_g := 14.0
@export_range(0.0, 40.0, 0.5) var neck_power_deg_per_g := 26.0
@export_range(0.0, 25.0, 0.5, "degrees") var max_neck_side_deg := 16.0
@export_range(0.0, 25.0, 0.5, "degrees") var max_neck_forward_deg := 15.0
@export_range(0.0, 20.0, 0.5, "degrees") var max_neck_back_deg := 13.0
## Slower and looser than the torso, so the helmet arrives late, swings a little past and settles.
@export_range(1.0, 10.0, 0.1, "suffix:Hz") var neck_spring_hz := 2.8
@export_range(0.2, 1.5, 0.05) var neck_damping := 0.45

@export_group("Vibration")
## 1 is the full 1.5 mm and 0.8 degrees.
@export_range(0.0, 1.0, 0.05) var curb_vibration_intensity := 1.0

@export_group("Debug")
## Red: sideways. Blue: along the kart. Yellow: both. 0.3 m for each g, from the chest.
@export var debug_draw_g_vector := false

const GRAVITY := 9.81
const RAW_LIMIT := 3.0                      # g let through to the spring; crashes and resets are cut here
const SPINE_SHARE := 0.45                   # of the torso's movement, the rest happens at the chest
const NECK_SHARE := 0.4
const SHAKE_SHIFT := 0.0015                 # metres
const SHAKE_ROLL := 0.013962634             # 0.8 degrees
const HEAD_FOLLOW := 0.35                   # of the neck's swing the helmet tilts with; the eyes take out the rest
const NOD_PER_G := 0.12217305               # 7 degrees
const NOD_BACK := -0.05235988               # 3 degrees: stops short of the headrest
const NOD_FORWARD := 0.15707963             # 9 degrees
const NOD_SHIFT := 0.014                    # metres the head travels at 1 g
const SPINE_NAMES: PackedStringArray = ["spine", "spine001", "spine01", "lumbar", "spinelower"]
const CHEST_NAMES: PackedStringArray = ["spine2", "upperchest", "chest", "thorax", "spine003", "spine03", "spine02", "spine1"]
const NECK_NAMES: PackedStringArray = ["neck", "neck1", "neck01", "spine005"]
const HEAD_NAMES: PackedStringArray = ["head", "spine006"]

# Smoothed forces.
var lateral_g := 0.0                        # positive when the kart is pushed to its right
var longitudinal_g := 0.0                   # positive under braking
# Results.
var torso_roll := 0.0
var torso_pitch := 0.0
var chest_shift := Vector3.ZERO
var chest_shake_roll := 0.0
var neck_roll := 0.0                        # on top of the torso
var neck_pitch := 0.0
var head_yaw := 0.0
var head_roll := 0.0                        # against the torso
var head_pitch := 0.0                       # on top of the torso
var head_shift := Vector3.ZERO

var _lat_v := 0.0
var _lon_v := 0.0
var _yaw_v := 0.0
var _nod := 0.0                             # g as the neck feels it
var _nod_v := 0.0
var _neck := Vector2.ZERO                   # g the neck has given way to: sideways, braking
var _neck_v := Vector2.ZERO
var _shake := 0.0
var _curb := 0.0
var _clock := 0.0
var _last_velocity := Vector3.ZERO
var _last_basis := Basis.IDENTITY
var _primed := false
var _bones := PackedInt32Array([-1, -1, -1, -1])
var _arrow: MeshInstance3D

func _ready() -> void:
	if kart == null:
		kart = _find_kart()
	_find_bones()

func _find_kart() -> Node3D:
	var n := get_parent()
	while n:
		if n is PhysicsBody3D:
			return n
		n = n.get_parent()
	return null

func _find_bones() -> void:
	var s := get_skeleton()
	if s == null:
		return
	_bones[0] = _bone(s, spine_bone, SPINE_NAMES)
	_bones[1] = _bone(s, chest_bone, CHEST_NAMES)
	_bones[2] = _bone(s, neck_bone, NECK_NAMES)
	_bones[3] = _bone(s, head_bone, HEAD_NAMES)
	if active and _bones.has(-1):
		push_warning("DriverBiomechanics: spine, chest, neck, head found as %s. Name the missing ones in the Inspector." % [_bones])

static func _bone(s: Skeleton3D, given: String, usual: PackedStringArray) -> int:
	if given != "":
		return s.find_bone(given)
	for want in usual:
		for i in s.get_bone_count():
			var n := s.get_bone_name(i).to_lower().replace("mixamorig", "").replace("def-", "").replace(":", "").replace("_", "").replace(".", "").replace(" ", "")
			if n == want:
				return i
	return -1

## Forget the past, for a kart that has been put somewhere else.
func reset() -> void:
	_primed = false
	lateral_g = 0.0
	longitudinal_g = 0.0
	_lat_v = 0.0
	_lon_v = 0.0
	_yaw_v = 0.0
	_nod = 0.0
	_nod_v = 0.0
	_neck = Vector2.ZERO
	_neck_v = Vector2.ZERO
	_shake = 0.0
	_curb = 0.0
	head_yaw = 0.0
	feed(0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0)

func _physics_process(delta: float) -> void:
	if kart == null or delta <= 0.0:
		return
	var b := kart.global_basis.orthonormalized()
	var forward := (b * kart_forward).normalized()
	var up := b.y
	var right := forward.cross(up).normalized()
	var velocity := _linear_velocity()
	var turning := _angular_velocity(b, delta)
	# What the driver feels is the movement of the seat, not of the kart's centre.
	var seat := velocity + turning.cross(right * seat_offset.x + up * seat_offset.y + forward * seat_offset.z)
	var pull := (seat - _last_velocity) / delta if _primed else Vector3.ZERO
	_last_velocity = seat
	_last_basis = b
	_primed = true
	var ahead := velocity.dot(forward)
	var across := velocity.dot(right)
	var tyres := _telemetry(ahead, across)
	# Direction of travel, fading out near standstill and in reverse where it means nothing.
	var slide := atan2(across, maxf(ahead, 0.5)) * smoothstep(1.0, 4.0, ahead)
	feed(pull.dot(right) / GRAVITY, -pull.dot(forward) / GRAVITY, tyres.x, slide, tyres.y, tyres.z, delta)

func _linear_velocity() -> Vector3:
	if kart is RigidBody3D:
		return (kart as RigidBody3D).linear_velocity
	if kart is CharacterBody3D:
		return (kart as CharacterBody3D).velocity
	return Vector3.ZERO

func _angular_velocity(b: Basis, delta: float) -> Vector3:
	if kart is RigidBody3D:
		return (kart as RigidBody3D).angular_velocity
	if not _primed:
		return Vector3.ZERO
	var q := (b * _last_basis.inverse()).get_rotation_quaternion()
	return q.get_axis() * wrapf(q.get_angle(), -PI, PI) / delta if q.get_angle() > 1e-6 else Vector3.ZERO

## Steering -1 left to 1 right, sideways tyre slip 0 to 1, share of wheels on a kerb 0 to 1. A kart
## can answer for itself with `driver_telemetry() -> Vector3`; a VehicleBody3D is read directly, with
## kerbs in the group "curb".
func _telemetry(ahead: float, across: float) -> Vector3:
	if kart.has_method(&"driver_telemetry"):
		return kart.call(&"driver_telemetry")
	var slip := clampf(absf(across) / maxf(absf(ahead), 3.0) * 3.0, 0.0, 1.0)
	if not kart is VehicleBody3D:
		return Vector3(0.0, slip, 0.0)
	var lock := deg_to_rad(30.0)
	var wheels := 0
	var on_curb := 0
	for c in kart.get_children():
		var w := c as VehicleWheel3D
		if w == null:
			continue
		wheels += 1
		var under := w.get_contact_body() if w.is_in_contact() else null
		if under and under.is_in_group(&"curb"):
			on_curb += 1
	return Vector3(clampf(-(kart as VehicleBody3D).steering / lock, -1.0, 1.0), slip, float(on_curb) / maxi(wheels, 1))

## One step from plain numbers. lat and lon in g before smoothing, slide in radians to the right.
func feed(lat: float, lon: float, steer: float, slide: float, slip: float, curb: float, delta: float) -> void:
	delta = minf(delta, 0.1)
	lat = clampf(lat, -RAW_LIMIT, RAW_LIMIT)
	lon = clampf(lon, -RAW_LIMIT, RAW_LIMIT)
	steer = clampf(steer, -1.0, 1.0)
	curb = clampf(curb, 0.0, 1.0)
	var look := deg_to_rad(max_head_yaw_deg)
	var gaze := clampf(slide + steer * deg_to_rad(head_look_ahead_deg), -look, look)
	# Climbing onto a kerb gives the head one push; the neck does the rest.
	_nod_v += maxf(0.0, curb - _curb) * 11.0
	_curb = curb
	# Small equal steps keep the springs identical at any tick rate.
	var n := ceili(delta * 240.0)
	var h := delta / maxi(n, 1)
	var wg := TAU * g_force_spring_hz
	var wh := TAU * head_spring_hz
	var wn := TAU * neck_spring_hz
	var wy := TAU * 2.2
	for i in n:
		_lat_v += (wg * wg * (lat - lateral_g) - 2.0 * g_force_damping * wg * _lat_v) * h
		lateral_g += _lat_v * h
		_lon_v += (wg * wg * (lon - longitudinal_g) - 2.0 * g_force_damping * wg * _lon_v) * h
		longitudinal_g += _lon_v * h
		_nod_v += (wh * wh * (longitudinal_g - _nod) - 2.0 * head_damping * wh * _nod_v) * h
		_nod += _nod_v * h
		_neck_v += (wn * wn * (Vector2(lateral_g, longitudinal_g) - _neck) - 2.0 * neck_damping * wn * _neck_v) * h
		_neck += _neck_v * h
		_yaw_v += (wy * wy * (gaze - head_yaw) - 2.0 * wy * _yaw_v) * h
		head_yaw += _yaw_v * h
	head_yaw = clampf(head_yaw, -look, look)

	# Out of the bend: to the left when the kart is pushed right.
	var lean := deg_to_rad(max_lateral_lean_deg)
	torso_roll = clampf(-lateral_g * deg_to_rad(lean_deg_per_g) - steer * deg_to_rad(turn_in_lean_deg), -lean, lean)
	torso_pitch = clampf(longitudinal_g * deg_to_rad(pitch_deg_per_g), -deg_to_rad(max_throttle_pitch_deg), deg_to_rad(max_brake_pitch_deg))
	head_roll = -horizon_level_factor * torso_roll
	head_pitch = clampf(_nod * NOD_PER_G, NOD_BACK, NOD_FORWARD)
	var side := deg_to_rad(max_neck_side_deg)
	neck_roll = _soft(-_neck.x * deg_to_rad(neck_side_deg_per_g), side)
	neck_pitch = _soft(_neck.y * deg_to_rad(neck_brake_deg_per_g), deg_to_rad(max_neck_forward_deg)) if _neck.y > 0.0 else _soft(_neck.y * deg_to_rad(neck_power_deg_per_g), deg_to_rad(max_neck_back_deg))
	var give := head_pitch / NOD_PER_G
	head_shift = Vector3(0.0, -absf(give) * NOD_SHIFT * 0.4, give * NOD_SHIFT)

	# Three tones inside 25 to 40 Hz that never line up, so it doesn't sound or look like a buzzer.
	_clock = fmod(_clock + delta, 1000.0)
	_shake = lerpf(_shake, clampf(maxf(slip * 0.6, curb), 0.0, 1.0), 1.0 - exp(-delta * 25.0))
	var amount := _shake * curb_vibration_intensity
	var a := sin(_clock * TAU * 26.3)
	var b := sin(_clock * TAU * 31.7 + 1.3)
	var c := sin(_clock * TAU * 38.9 + 2.1)
	chest_shift = Vector3(0.6 * a + 0.4 * c, 0.6 * b + 0.4 * a, 0.0) * 0.7 * SHAKE_SHIFT * amount
	chest_shake_roll = (0.6 * c + 0.4 * b) * SHAKE_ROLL * amount

## Eases into its limit, as a neck does: no dead stop at the end.
static func _soft(x: float, limit: float) -> float:
	return limit * tanh(x / limit) if limit > 0.0 else 0.0

## Turns the bones about the kart's axes, whatever way the bones' own axes point. Godot puts the pose
## back after all modifiers have run, so this always starts from the animated pose and never adds up.
func _process_modification() -> void:
	var s := get_skeleton()
	if s == null or kart == null:
		return
	var to_skel := (s.global_basis.inverse() * kart.global_basis).orthonormalized()
	var forward := (to_skel * kart_forward).normalized()
	var up := to_skel.y
	var right := forward.cross(up).normalized()
	var shake := right * chest_shift.x + up * chest_shift.y + forward * chest_shift.z
	var nod := right * head_shift.x + up * head_shift.y + forward * head_shift.z
	var chest_share := 1.0 - SPINE_SHARE if _bones[0] >= 0 else 1.0
	var head_share := 1.0 - NECK_SHARE if _bones[2] >= 0 else 1.0
	_turn(s, _bones[0], _rotation(forward, right, up, torso_roll * SPINE_SHARE, torso_pitch * SPINE_SHARE, 0.0), Vector3.ZERO)
	_turn(s, _bones[1], _rotation(forward, right, up, torso_roll * chest_share + chest_shake_roll, torso_pitch * chest_share, 0.0), shake)
	_turn(s, _bones[2], _rotation(forward, right, up, head_roll * NECK_SHARE + neck_roll, head_pitch * NECK_SHARE + neck_pitch, head_yaw * NECK_SHARE), Vector3.ZERO)
	_turn(s, _bones[3], _rotation(forward, right, up, head_roll * head_share - neck_roll * (1.0 - HEAD_FOLLOW), head_pitch * head_share - neck_pitch * (1.0 - HEAD_FOLLOW), head_yaw * head_share), nod)

static func _rotation(forward: Vector3, right: Vector3, up: Vector3, roll: float, pitch: float, yaw: float) -> Quaternion:
	return Quaternion(forward, roll) * Quaternion(right, -pitch) * Quaternion(up, -yaw)

static func _turn(s: Skeleton3D, bone: int, turn: Quaternion, shift: Vector3) -> void:
	if bone < 0:
		return
	var p := s.get_bone_parent(bone)
	var over := s.get_bone_global_pose(p).basis if p >= 0 else Basis.IDENTITY
	var q := over.get_rotation_quaternion()
	s.set_bone_pose_rotation(bone, (q.inverse() * turn * q * s.get_bone_pose_rotation(bone)).normalized())
	if shift != Vector3.ZERO:
		s.set_bone_pose_position(bone, s.get_bone_pose_position(bone) + over.inverse() * shift)

func _process(_delta: float) -> void:
	if not debug_draw_g_vector:
		if _arrow:
			_arrow.visible = false
		return
	var s := get_skeleton()
	if s == null or kart == null or _bones[1] < 0:
		return
	if _arrow == null:
		_arrow = MeshInstance3D.new()
		_arrow.mesh = ImmediateMesh.new()
		_arrow.top_level = true
		_arrow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.vertex_color_use_as_albedo = true
		m.no_depth_test = true
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		_arrow.material_override = m
		add_child(_arrow)
	_arrow.visible = true
	_arrow.global_transform = Transform3D(Basis.IDENTITY, s.global_transform * s.get_bone_global_pose(_bones[1]).origin)
	var forward := (kart.global_basis * kart_forward).normalized()
	var up := kart.global_basis.y.normalized()
	var side := forward.cross(up).normalized() * lateral_g * 0.3
	var along := -forward * longitudinal_g * 0.3
	var im := _arrow.mesh as ImmediateMesh
	im.clear_surfaces()
	im.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	_draw_arrow(im, side, up, Color.RED)
	_draw_arrow(im, along, up, Color.DODGER_BLUE)
	_draw_arrow(im, side + along, up, Color.YELLOW)
	im.surface_end()

static func _draw_arrow(im: ImmediateMesh, to: Vector3, up: Vector3, color: Color) -> void:
	if to.length() < 0.004:
		to = up * 0.004
	var wide := to.cross(up).normalized() if absf(to.normalized().dot(up)) < 0.99 else Vector3.RIGHT
	var tip := to.normalized() * minf(0.05, to.length())
	var neck := to - tip
	# Two crossed blades, so it reads from any side.
	for across: Vector3 in [wide, to.cross(wide).normalized()]:
		var thin := across * 0.009
		var broad := across * 0.028
		var points: Array[Vector3] = [thin, -thin, neck + thin, neck + thin, -thin, neck - thin, neck + broad, neck - broad, to]
		for p in points:
			im.surface_set_color(color)
			im.surface_add_vertex(p)
