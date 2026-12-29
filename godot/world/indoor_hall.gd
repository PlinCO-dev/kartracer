class_name IndoorHall
extends Hall
## The hall round scenes/indoor_track.tscn. The scene brings the floor, curbs, barriers and fixtures;
## this adds the slab round it, the walls and roof, skid marks.
## The walls karts hit are BarrierWorld's: long bodies without seams, which the scene's row of separate
## blocks could not give.

const SCENE := "res://scenes/indoor_track.tscn"
const MARGIN := 8.5             # metres from the track to the walls
const SLIDE := 1.15             # combined slip where rubber starts to come off, 1 is the peak of grip
const SLIDE_FULL := 2.4

var marks := TrackDecalManager.new()
var _env: Environment
var _white: ImageTexture
var _barriers := []
var _plain := {}                # barrier -> [its material, its place], while it has been knocked about
var _last := {}                 # solver -> where each wheel left its last mark

func build(t: TrackData) -> void:
	track = t
	var b := t.box.grow(MARGIN)
	_rect = Vector4(b.position.x, b.position.y, b.size.x, b.size.y)
	info = {"rect": [_rect.x, _rect.y, _rect.z, _rect.w], "h": 8.0, "led_h": 6.4, "grid": [12, 8], "led": [0.6, 0.2],
			"fixtures": false, "blocks": [], "tyres": [], "columns": [], "big": []}
	add_child(roof)
	_scene()
	_slab()
	_shell()
	_start()
	_racing_line()
	add_child(marks)

func _scene() -> void:
	var s: Node3D = (load(SCENE) as PackedScene).instantiate()
	for body in s.find_children("*", "StaticBody3D", true, false):
		body.free()
	# The game has its own sun, which throws the karts' shadows.
	s.get_node("CeilingLight").free()
	var world := s.get_node("Environment") as WorldEnvironment
	_env = world.environment.duplicate()
	_env.ambient_light_energy = 0.62         # the sun adds to it
	world.free()
	add_child(s)
	for m in s.find_children("*", "MeshInstance3D", true, false):
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	s.get_node("Lights").reparent(roof)      # out of the way of the top-down camera
	floor_mat = (s.get_node("TrackLayout/TrackFloor") as MeshInstance3D).material_override
	_barriers = s.get_node("Barriers").get_children()

## Bare concrete out to the walls, a little below the track. Black vertex colour: no rubber.
func _slab() -> void:
	var s := SurfaceTool.new()
	s.begin(Mesh.PRIMITIVE_TRIANGLES)
	s.set_color(Color.BLACK)
	s.set_normal(Vector3.UP)
	var x0 := _rect.x
	var z0 := _rect.y
	var x1 := x0 + _rect.z
	var z1 := z0 + _rect.w
	for v in [Vector2(x0, z0), Vector2(x1, z0), Vector2(x1, z1), Vector2(x0, z0), Vector2(x1, z1), Vector2(x0, z1)]:
		s.add_vertex(Vector3(v.x, -0.012, v.y))
	var m: ShaderMaterial = floor_mat.duplicate()
	m.set_shader_parameter("tint", Color(0.46, 0.45, 0.44))
	m.set_shader_parameter("rough_clean", 0.6)
	_mesh(s.commit(), m)

func environment() -> Environment:
	return _env

func sun_energy() -> float:
	return 0.6

## No baked light here: the baked-light shaders get an even one.
func _share(m: ShaderMaterial) -> ShaderMaterial:
	if _white == null:
		var i := Image.create_empty(1, 1, false, Image.FORMAT_RGB8)
		i.fill(Color(0.68, 0.68, 0.67))
		_white = ImageTexture.create_from_image(i)
	m.set_shader_parameter("hall_light", _white)
	m.set_shader_parameter("hall_rect", _rect)
	m.set_shader_parameter("led_grid", Vector2(info.grid[0], info.grid[1]))
	m.set_shader_parameter("led_half", Vector2(info.led[0], info.led[1]))
	m.set_shader_parameter("led_h", info.led_h)
	return m

func barriers() -> void:
	pass                        # in the scene already

func blocks() -> Array:
	return _barriers.map(func(m: MeshInstance3D) -> Array: return [m.global_position, 2.0, m])

func loosen(b: Variant) -> MeshInstance3D:
	_plain[b] = [b.material_override, b.global_transform]
	b.material_override = b.material_override.duplicate()
	return b

func mend(b: Variant, m: MeshInstance3D) -> void:
	m.material_override = _plain[b][0]
	m.reparent(self)
	m.global_transform = _plain[b][1]
	_plain.erase(b)

func tyres_by(_at: Vector3, _reach: float) -> PackedInt32Array:
	return PackedInt32Array()

func set_floor(asphalt: bool) -> void:
	# Asphalt is the same slab, darker and matt.
	floor_mat.set_shader_parameter("tint", Color(0.42, 0.42, 0.44) if asphalt else Color(0.74, 0.73, 0.71))
	floor_mat.set_shader_parameter("rough_clean", 0.7 if asphalt else 0.26)
	track.set_floor(1 if asphalt else 0)

func reset() -> void:
	marks.clear()
	_last.clear()

func skid(k: KartPhysicsSolver) -> void:
	if not _last.has(k):
		_last[k] = [Vector2.INF, Vector2.INF, Vector2.INF, Vector2.INF]
	var ch := cos(k.yaw)
	var sh := sin(k.yaw)
	for i in 4:
		var at := Vector2(k.px + ch * k._x[i] - sh * k._y[i], k.py + sh * k._x[i] + ch * k._y[i])
		var before: Vector2 = _last[k][i]
		var way := at - before
		if before == Vector2.INF or way.length() > 3.0:
			_last[k][i] = at
			continue
		if way.length() < marks.mark_length * 0.7:
			continue
		_last[k][i] = at
		# Off the ground, on a painted curb or rolling cleanly there is nothing to leave.
		if k.load[i] < 60.0 or k.surface[i] == SurfaceAudioProfile.KERB or k.slip[i] < SLIDE:
			continue
		var mid := (at + before) * 0.5
		marks.spawn_skidmark(Vector3(mid.x, 0.0, mid.y), Vector3(way.x, 0.0, way.y), 0.25 + 0.75 * smoothstep(SLIDE, SLIDE_FULL, k.slip[i]))
