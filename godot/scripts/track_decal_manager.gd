class_name TrackDecalManager
extends Node3D
## Skid marks from a fixed pool of Decal nodes, used in a ring: a new mark takes the oldest slot.
## A mark fades with age, and also as the ring comes round to it, so it is gone before it is reused.
##
## The Compatibility and Mobile renderers draw at most eight decals on one mesh surface, and the
## track floor is one surface. There the same ring draws flat marks just above the floor instead.
##
##   marks.spawn_skidmark(wheel_position, wheel_velocity, slip)   # intensity 0 to 1

const POOL_DESKTOP := 250
const POOL_MOBILE_WEB := 80

@export_range(0.05, 1.0) var mark_width := 0.13
@export_range(0.05, 2.0) var mark_length := 0.4
## Seconds until a mark starts to fade, and how long that takes.
@export_range(0.0, 600.0) var hold_time := 40.0
@export_range(0.1, 60.0) var fade_time := 6.0
## Part of the pool that is always fading out ahead of reuse.
@export_range(0.05, 1.0) var fade_ahead := 0.25
@export var rubber_color := Color(0.02, 0.02, 0.022)
## Visual layers that take marks. Leave out the karts' layer to keep the marks off them.
@export_flags_3d_render var surface_layers := 0xFFFFF

## Set before the node enters the tree to choose otherwise.
var use_decals := RenderingServer.get_current_rendering_method() == "forward_plus"

const LIFT := 0.004  # metres between the floor and a flat mark

var _pool: Array[Decal] = []       # with use_decals
var _flat: MultiMesh               # without
var _alpha := PackedFloat32Array()
var _strength := PackedFloat32Array()  # 0 for a free slot
var _age := PackedFloat32Array()
var _next := 0


static func pool_size() -> int:
	return POOL_MOBILE_WEB if OS.has_feature("mobile") or OS.has_feature("web") else POOL_DESKTOP


func _ready() -> void:
	var texture := _make_texture()
	var count := pool_size()
	_strength.resize(count)
	_age.resize(count)
	_alpha.resize(count)
	if use_decals:
		_make_decals(texture, count)
	else:
		_make_flat_marks(texture, count)
	set_process(false)


func _make_decals(texture: Texture2D, count: int) -> void:
	for i in count:
		var decal := Decal.new()
		decal.name = "Skid%03d" % i
		decal.texture_albedo = texture
		decal.size = Vector3(mark_width, 0.12, mark_length)
		decal.normal_fade = 0.5  # floors, not walls
		decal.cull_mask = surface_layers
		decal.visible = false
		add_child(decal)
		_pool.append(decal)


func _make_flat_marks(texture: Texture2D, count: int) -> void:
	var material := StandardMaterial3D.new()
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_texture = texture
	material.vertex_color_use_as_albedo = true  # the colour of each instance
	material.roughness = 0.9
	var quad := PlaneMesh.new()
	quad.size = Vector2(mark_width, mark_length)
	quad.material = material
	_flat = MultiMesh.new()
	_flat.transform_format = MultiMesh.TRANSFORM_3D
	_flat.use_colors = true
	_flat.mesh = quad
	_flat.instance_count = count
	_flat.custom_aabb = AABB(Vector3.ONE * -1000.0, Vector3.ONE * 2000.0)  # never culled as a whole
	for i in count:
		_flat.set_instance_color(i, Color(rubber_color, 0.0))
	var node := MultiMeshInstance3D.new()
	node.name = "FlatMarks"
	node.multimesh = _flat
	node.top_level = true  # marks are placed in world space
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)
	node.global_transform = Transform3D.IDENTITY


func spawn_skidmark(world_pos: Vector3, forward_dir: Vector3, intensity: float) -> void:
	if _strength.is_empty() or not intensity > 0.0 or not world_pos.is_finite():
		return
	var forward := Vector3(forward_dir.x, 0.0, forward_dir.z)
	forward = forward.normalized() if forward.is_finite() and forward.length_squared() > 1e-8 else Vector3.FORWARD
	var at := Transform3D(Basis(forward.cross(Vector3.UP), Vector3.UP, -forward), world_pos)
	if use_decals:
		_pool[_next].global_transform = at
	else:
		_flat.set_instance_transform(_next, at.translated(Vector3.UP * LIFT))
	_strength[_next] = minf(intensity, 1.0)
	_age[_next] = 0.0
	_show(_next, _strength[_next])
	_next = (_next + 1) % _strength.size()
	set_process(true)  # fades the others


func clear() -> void:
	_strength.fill(0.0)
	_update(0.0)


func _process(delta: float) -> void:
	_update(delta)


func _update(delta: float) -> void:
	var count := _strength.size()
	var fading := maxf(1.0, count * fade_ahead)
	var active := false
	for i in count:
		if _strength[i] <= 0.0:
			_show(i, 0.0)
			continue
		_age[i] += delta
		var by_age := 1.0 - smoothstep(hold_time, hold_time + fade_time, _age[i])
		var until_reuse := posmod(i - _next, count)  # 0: the next mark goes here
		var alpha := _strength[i] * by_age * smoothstep(0.0, fading, float(until_reuse))
		if by_age <= 0.0:
			_strength[i] = 0.0
		_show(i, alpha if alpha > 0.002 else 0.0)
		active = true
	set_process(active)


func _show(i: int, alpha: float) -> void:
	if _alpha[i] == alpha:
		return
	_alpha[i] = alpha
	if use_decals:
		_pool[i].visible = alpha > 0.0
		_pool[i].modulate = Color(rubber_color, alpha)
	else:
		_flat.set_instance_color(i, Color(rubber_color, alpha))


## White streaks with soft edges; modulate gives them their colour.
func _make_texture() -> ImageTexture:
	const WIDTH := 32
	const LENGTH := 64
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var streaks := PackedFloat32Array()
	for x in WIDTH:
		streaks.append(rng.randf_range(0.65, 1.0))
	var image := Image.create_empty(WIDTH, LENGTH, false, Image.FORMAT_RGBA8)
	for y in LENGTH:
		for x in WIDTH:
			var side := minf(x + 0.5, WIDTH - x - 0.5) / WIDTH
			var end := minf(y + 0.5, LENGTH - y - 0.5) / LENGTH
			var alpha := smoothstep(0.0, 0.16, side) * smoothstep(0.0, 0.22, end) * streaks[x]
			image.set_pixel(x, y, Color(1.0, 1.0, 1.0, alpha * 0.85))
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)
