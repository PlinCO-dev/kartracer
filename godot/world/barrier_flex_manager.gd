class_name BarrierFlexManager
extends Node
## Feeds barrier_flex.gdshader. Keeps the last four dents, deepens the nearest one while a kart leans
## on it, and lets them all ease out. The engine has no array-valued global shader parameters, so the
## arrays go straight to the barrier materials.

const SLOTS := 4
const LEAST := 60.0              # N s
var materials: Array[ShaderMaterial] = []
var single: Array[ShaderMaterial] = []   # hdpe_plastic.gdshader shows one dent: the deepest
var points: Array[Vector4] = [Vector4(), Vector4(), Vector4(), Vector4()]
var normals: Array[Vector4] = [Vector4(), Vector4(), Vector4(), Vector4()]
var _next := 0
var _live := true

func clear() -> void:
	points.fill(Vector4())
	normals.fill(Vector4())
	_live = true

func on_barrier_impact(normal_impulse: float, _slide: float, material_type: String, at: Vector3, into: Vector3) -> void:
	if normal_impulse <= LEAST or material_type != "hdpe":
		return
	var w := clampf(normal_impulse / 3500.0, 0.02, 0.15)
	var slot := -1
	for i in SLOTS:
		if points[i].w > 0.004 and Vector2(points[i].x - at.x, points[i].z - at.z).length() < 0.9:
			slot = i
	if slot < 0:
		slot = _next
		_next = (_next + 1) % SLOTS
		points[slot].w = 0.0
	points[slot] = Vector4(at.x, at.y, at.z, maxf(points[slot].w, w))
	normals[slot] = Vector4(into.x, 0, into.z, 0)
	_live = true

func _process(dt: float) -> void:
	if not _live:
		return
	_live = false
	for i in SLOTS:
		points[i].w = move_toward(points[i].w, 0.0, dt * 0.45)
		_live = _live or points[i].w > 0.0
	for m in materials:
		m.set_shader_parameter("impact_points", points)
		m.set_shader_parameter("impact_normals", normals)
	if single.is_empty():
		return
	var deep := 0
	for i in SLOTS:
		if points[i].w > points[deep].w:
			deep = i
	for m in single:
		m.set_shader_parameter("impact_point", Vector3(points[deep].x, points[deep].y, points[deep].z))
		m.set_shader_parameter("impact_normal", Vector3(normals[deep].x, 0.0, normals[deep].z))
		m.set_shader_parameter("impact_magnitude", points[deep].w)
