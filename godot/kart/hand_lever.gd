class_name HandLever
extends Node3D
## The handbrake of a drift kart, right of the wheel: an upright lever on a bracket, a master cylinder pushed by the
## lever's short end, a braided line, and a second caliper on the rear disc. Kart space: x forward, y up, z right.

const PIVOT := Vector3(0.245, 0.155, 0.312)
const LONG := 0.325         # pivot to the middle of the grip
const SHORT := 0.0295       # pivot to the pushrod: eleven to one
const REST := -0.10         # radians, leaning forwards
const TRAVEL := 0.42        # 24 degrees from there to the end stop
const DISC := Vector3(-0.46, 0.141, -0.265)

var arm := Node3D.new()
var rod: MeshInstance3D
var _end := Vector3.ZERO    # where the pushrod enters the cylinder

func _init() -> void:
	var black := _mat(Color(0.05, 0.052, 0.058), 0.45, 0.3)
	var alloy := _mat(Color(0.62, 0.64, 0.67), 0.35, 0.85)
	var steel := _mat(Color(0.75, 0.77, 0.80), 0.25, 0.95)
	var rubber := _mat(Color(0.03, 0.03, 0.033), 0.85, 0.0)
	var red := _mat(Color(0.62, 0.03, 0.03), 0.35, 0.4)
	var braid := _mat(Color(0.50, 0.52, 0.55), 0.4, 0.7)
	# Two cheeks clamped to the frame tube carry the pivot and the cylinder.
	for s in [-1.0, 1.0]:
		_box(self, Vector3(0.07, 0.10, 0.004), PIVOT + Vector3(0.018, -0.032, s * 0.014), black)
	_box(self, Vector3(0.07, 0.006, 0.075), PIVOT + Vector3(0.018, -0.080, -0.016), black)
	_tube(self, PIVOT + Vector3(0.018, -0.083, -0.040), PIVOT + Vector3(0.018, -0.060, -0.040), 0.006, steel)
	_tube(self, PIVOT - Vector3(0, 0, 0.022), PIVOT + Vector3(0, 0, 0.022), 0.008, steel)
	# The end stop the lever comes to rest against.
	_tube(self, PIVOT + Vector3(0.022, 0.012, -0.016), PIVOT + Vector3(0.022, 0.012, 0.016), 0.004, steel)
	# Master cylinder in front, with its reservoir.
	_end = PIVOT + Vector3(0.050, -SHORT, 0)
	_box(self, Vector3(0.008, 0.045, 0.040), _end, alloy)
	_tube(self, _end, _end + Vector3(0.075, 0, 0), 0.0135, alloy)
	_tube(self, _end + Vector3(0.075, 0, 0), _end + Vector3(0.088, 0, 0), 0.007, steel)
	_tube(self, _end + Vector3(0.035, 0.010, 0), _end + Vector3(0.035, 0.024, 0), 0.007, alloy)
	_tube(self, _end + Vector3(0.035, 0.022, 0), _end + Vector3(0.035, 0.056, 0), 0.016, _mat(Color(0.80, 0.78, 0.66), 0.4, 0.0))
	_tube(self, _end + Vector3(0.035, 0.056, 0), _end + Vector3(0.035, 0.064, 0), 0.0175, rubber)
	# Lever.
	arm.position = PIVOT
	add_child(arm)
	for z in [-0.0065, 0.0065]:
		_box(arm, Vector3(0.024, 0.255, 0.004), Vector3(0, 0.100, z), red)
	for y in [0.05, 0.11, 0.17]:
		_tube(arm, Vector3(0, y, -0.0095), Vector3(0, y, 0.0095), 0.005, steel)
	_tube(arm, Vector3(0, -SHORT, -0.011), Vector3(0, -SHORT, 0.011), 0.004, steel)
	_tube(arm, Vector3(0, 0.215, 0), Vector3(0, LONG + 0.088, 0), 0.011, alloy)
	_tube(arm, Vector3(0, LONG - 0.062, 0), Vector3(0, LONG + 0.088, 0), Rim.TUBE - 0.0005, rubber)
	for y in [LONG - 0.062, LONG + 0.088]:
		_tube(arm, Vector3(0, y - 0.003, 0), Vector3(0, y + 0.003, 0), 0.020 if y < LONG else 0.0168, red)
	rod = _tube(self, Vector3.ZERO, Vector3(0, 1, 0), 0.004, steel)
	# The line runs down to the frame and back under the seat to a caliper behind the axle.
	var pads := DISC + Vector3(-0.072, 0.050, 0)
	var way := Curve3D.new()
	for p: Vector3 in [_end + Vector3(0.088, 0, 0), _end + Vector3(0.120, -0.015, -0.015), Vector3(0.31, 0.090, 0.225), Vector3(0.05, 0.080, 0.262), Vector3(-0.20, 0.082, 0.285), Vector3(-0.36, 0.092, 0.20), Vector3(-0.50, 0.082, 0.05), Vector3(-0.555, 0.11, -0.12), Vector3(-0.575, 0.21, -0.215), pads + Vector3(-0.022, 0.030, 0)]:
		way.add_point(p)
	for i in range(1, way.point_count - 1):
		var d := (way.get_point_position(i + 1) - way.get_point_position(i - 1)) / 6.0
		way.set_point_in(i, -d)
		way.set_point_out(i, d)
	_hose(way, 0.0042, braid)
	var c := _box(self, Vector3(0.056, 0.078, 0.056), pads, red)
	c.rotation.z = 0.6
	for z in [-0.030, 0.030]:
		_tube(self, pads + Vector3(0, 0, z - 0.003), pads + Vector3(0, 0, z + 0.003), 0.015, steel)
	_box(self, Vector3(0.012, 0.11, 0.05), DISC + Vector3(-0.085, -0.005, 0.038), black)
	pull(0.0)

## 0 at rest, 1 against the far stop.
func pull(x: float) -> void:
	arm.rotation.z = REST + x * TRAVEL
	var a := arm.transform * Vector3(0, -SHORT, 0)
	rod.transform = _along(a, _end)

## Where a hand holds it, as Rim.frame has it: x to the right, y up the grip, z to the driver.
func grip() -> Transform3D:
	var up := arm.basis.y
	return Transform3D(Basis(Vector3.BACK, up, Vector3.BACK.cross(up)), arm.transform * Vector3(0, LONG, 0))

static func _mat(c: Color, rough: float, metal: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	m.metallic = metal
	return m

# Materials on the surface, not as overrides: a ghost puts its own over them.
static func _add(to: Node3D, m: Mesh, mat: Material) -> MeshInstance3D:
	var i := MeshInstance3D.new()
	i.mesh = m
	m.surface_set_material(0, mat)
	to.add_child(i)
	return i

static func _box(to: Node3D, size: Vector3, at: Vector3, mat: Material) -> MeshInstance3D:
	var b := BoxMesh.new()
	b.size = size
	var i := _add(to, b, mat)
	i.position = at
	return i

static func _tube(to: Node3D, a: Vector3, b: Vector3, r: float, mat: Material) -> MeshInstance3D:
	var c := CylinderMesh.new()
	c.top_radius = r
	c.bottom_radius = r
	c.height = 1.0
	c.radial_segments = 14
	c.rings = 0
	var i := _add(to, c, mat)
	i.transform = _along(a, b)
	return i

## A one metre tube stretched from a to b.
static func _along(a: Vector3, b: Vector3) -> Transform3D:
	var y := (b - a)
	var n := y.normalized()
	var x := n.cross(Vector3.BACK if absf(n.z) < 0.9 else Vector3.RIGHT).normalized()
	return Transform3D(Basis(x, y, x.cross(n)), (a + b) / 2)

func _hose(way: Curve3D, r: float, mat: Material) -> void:
	var s := SurfaceTool.new()
	s.begin(Mesh.PRIMITIVE_TRIANGLES)
	var pts := way.tessellate_even_length(5, 0.02)
	var side := Vector3.RIGHT
	for i in pts.size():
		var d := (pts[mini(i + 1, pts.size() - 1)] - pts[maxi(i - 1, 0)]).normalized()
		side = (side - d * side.dot(d)).normalized()
		for q in 7:
			var n := side.rotated(d, TAU * q / 7)
			s.set_normal(n)
			s.add_vertex(pts[i] + n * r)
		if i == 0: continue
		for q in 7:
			var a := (i - 1) * 7 + q
			var b := (i - 1) * 7 + (q + 1) % 7
			for v in [a, a + 7, b, b, a + 7, b + 7]: s.add_index(v)
	_add(self, s.commit(), mat)
