@tool
extends EditorScript
## Builds the props in assets/models/generated/ and puts scenes/indoor_track.tscn together from
## track_layout.glb. Needs the materials of setup_imports_and_materials.gd.
##
## In the editor: File > Run. From a shell:
##   godot --headless --editor --path godot --script res://tools/run_editor_script.gd -- res://tools/build_and_assemble_scene.gd

const LAYOUT := "res://assets/models/track_layout.glb"
const PROPS := "res://assets/models/generated"
const SCENE := "res://scenes/indoor_track.tscn"

# Physics layers as named in project.godot.
const LAYER_PRIMARY_BARRIERS := 1 << 2
const LAYER_SECONDARY_OBSTACLES := 1 << 3

const BARRIER_SIZE := Vector3(2.0, 0.45, 0.55)
const LED_SIZE := Vector3(1.2, 0.08, 0.4)
const LED_ENERGY := 4.0
const TIRES := 4
const TIRE_RADIUS := 0.28
const TIRE_HOLE := 0.15
const TIRE_WIDTH := 0.17

var failed := false


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(PROPS))
	var red := _material("mat_barrier_red")
	var white := _material("mat_barrier_white")
	var barrier := _save(_make_barrier(red), PROPS + "/barrier_straight_2m.tscn")
	_save(_make_tire_stack(_material("mat_kart_tire")), PROPS + "/tire_stack_prop.tscn")
	var fixture := _save(_make_led_fixture(_material("mat_galvanized_steel")), PROPS + "/overhead_led_fixture.tscn")
	if not failed:
		_assemble(barrier, fixture, [red, white])


func _fail(message: String) -> void:
	failed = true
	push_error(message)


func _material(name: String) -> Material:
	var path := "res://materials/%s.tres" % name
	var material := load(path) as Material if ResourceLoader.exists(path) else null
	if material == null:
		_fail("%s is missing, run setup_imports_and_materials.gd first" % path)
	return material


## Saves and frees the tree under `root`, and returns the scene as it reads back from disk.
func _save(root: Node, path: String) -> PackedScene:
	var scene := PackedScene.new()
	var error := scene.pack(root)
	if error == OK:
		error = ResourceSaver.save(scene, path)
	root.free()
	if error != OK:
		_fail("cannot save %s: %s" % [path, error_string(error)])
		return null
	print("  ", path)
	return ResourceLoader.load(path, "PackedScene", ResourceLoader.CACHE_MODE_REPLACE)


func _own(node: Node, parent: Node, root: Node) -> void:
	parent.add_child(node)
	node.owner = root


# --- meshes --------------------------------------------------------------------------------------

## One triangle facing along its normals. Godot's front faces run clockwise.
func _triangle(st: SurfaceTool, points: Array[Vector3], normals: Array[Vector3], uvs: Array[Vector2]) -> void:
	var facing := (points[1] - points[0]).cross(points[2] - points[0])
	if facing.length_squared() < 1e-14:
		return
	var order := [0, 1, 2] if facing.dot(normals[0] + normals[1] + normals[2]) < 0.0 else [0, 2, 1]
	for i: int in order:
		st.set_normal(normals[i])
		st.set_uv(uvs[i])
		st.add_vertex(points[i])


## Grid lines along one side of a box: the bevels, and pieces of at most `piece` between them.
func _cuts(half: float, bevel: float, piece: float) -> PackedFloat32Array:
	var inner := half - bevel
	var count := maxi(1, ceili(2.0 * inner / piece))
	var out := PackedFloat32Array([-half])
	for i in count + 1:
		out.append(lerpf(-inner, inner, float(i) / count))
	out.append(half)
	return out


## Box with bevelled, softly shaded edges, and UVs in metres.
func _beveled_box(st: SurfaceTool, size: Vector3, centre: Vector3, bevel: float, piece: float) -> void:
	var half := size * 0.5
	var inner := half - Vector3.ONE * bevel
	for axis in 3:
		var a := (axis + 1) % 3
		var b := (axis + 2) % 3
		var us := _cuts(half[a], bevel, piece)
		var vs := _cuts(half[b], bevel, piece)
		for side: float in [-1.0, 1.0]:
			for i in us.size() - 1:
				for j in vs.size() - 1:
					var points: Array[Vector3] = []
					var normals: Array[Vector3] = []
					var uvs: Array[Vector2] = []
					for corner: Vector2i in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(1, 1), Vector2i(0, 1)]:
						var p := Vector3.ZERO
						p[axis] = side * half[axis]
						p[a] = us[i + corner.x]
						p[b] = vs[j + corner.y]
						var core := p.clamp(-inner, inner)
						var normal := (p - core).normalized()
						points.append(centre + core + normal * bevel)
						normals.append(normal)
						uvs.append(_box_uv(p, axis, side))
					_triangle(st, [points[0], points[1], points[2]], [normals[0], normals[1], normals[2]], [uvs[0], uvs[1], uvs[2]])
					_triangle(st, [points[0], points[2], points[3]], [normals[0], normals[2], normals[3]], [uvs[0], uvs[2], uvs[3]])


## Upright and unmirrored on every side.
func _box_uv(p: Vector3, axis: int, side: float) -> Vector2:
	match axis:
		0: return Vector2(-p.z * side, -p.y)
		1: return Vector2(p.x, p.z * side)
		_: return Vector2(p.x * side, -p.y)


## The corners of the same box, for its collision hull.
func _box_hull(size: Vector3, centre: Vector3, bevel: float) -> ConvexPolygonShape3D:
	var inner := size * 0.5 - Vector3.ONE * bevel
	var points := PackedVector3Array()
	for x: float in [-1.0, 1.0]:
		for y: float in [-1.0, 1.0]:
			for z: float in [-1.0, 1.0]:
				var corner := inner * Vector3(x, y, z)
				points.append(centre + corner + Vector3(x * bevel, 0.0, 0.0))
				points.append(centre + corner + Vector3(0.0, y * bevel, 0.0))
				points.append(centre + corner + Vector3(0.0, 0.0, z * bevel))
	var shape := ConvexPolygonShape3D.new()
	shape.points = points
	return shape


func _start() -> SurfaceTool:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	return st


func _finish(st: SurfaceTool, material: Material, mesh: ArrayMesh = null) -> ArrayMesh:
	st.index()
	st.generate_tangents()
	st.set_material(material)
	return st.commit(mesh)


## The mesh is the root of a prop, so that a scene can recolour an instance with material_override.
func _prop(name: String, mesh: Mesh, shape: Shape3D, shape_at: Vector3, layer: int) -> MeshInstance3D:
	var root := MeshInstance3D.new()
	root.name = name
	root.mesh = mesh
	var body := StaticBody3D.new()
	body.name = "Body"
	body.collision_layer = layer
	body.collision_mask = 0
	_own(body, root, root)
	var collision := CollisionShape3D.new()
	collision.name = "Shape"
	collision.shape = shape
	collision.position = shape_at
	_own(collision, body, root)
	return root


# --- props ---------------------------------------------------------------------------------------

## Stands on the floor, long side along X. Cut fine enough for the shader to dent it.
func _make_barrier(material: Material) -> Node3D:
	var centre := Vector3(0.0, BARRIER_SIZE.y * 0.5, 0.0)
	var st := _start()
	_beveled_box(st, BARRIER_SIZE, centre, 0.03, 0.2)
	return _prop("BarrierStraight2m", _finish(st, material), _box_hull(BARRIER_SIZE, centre, 0.03),
			Vector3.ZERO, LAYER_PRIMARY_BARRIERS)


func _make_tire_stack(material: Material) -> Node3D:
	# Half-widths of a tyre lying flat, from the bead over the sidewall and tread to the other bead.
	var middle := (TIRE_RADIUS + TIRE_HOLE) * 0.5
	var reach := (TIRE_RADIUS - TIRE_HOLE) * 0.5
	var outline: Array[Vector2] = []  # radius, height
	const SIDES := 16
	for i in SIDES:
		var angle := TAU * i / SIDES
		var c := cos(angle)
		var s := sin(angle)
		# A squared-off ring: flat tread and sidewalls with round shoulders.
		outline.append(Vector2(middle + reach * signf(c) * pow(absf(c), 0.5), TIRE_WIDTH * 0.5 * signf(s) * pow(absf(s), 0.5)))
	var normals: Array[Vector2] = []
	var run := PackedFloat32Array([0.0])
	for i in SIDES:
		var along := outline[(i + 1) % SIDES] - outline[(i + SIDES - 1) % SIDES]
		normals.append(Vector2(along.y, -along.x).normalized())
		run.append(run[i] + outline[i].distance_to(outline[(i + 1) % SIDES]))

	const TURNS := 32
	var st := _start()
	for tire in TIRES:
		var y := TIRE_WIDTH * (tire + 0.5)
		for t in TURNS:
			for i in SIDES:
				var points: Array[Vector3] = []
				var facing: Array[Vector3] = []
				var uvs: Array[Vector2] = []
				for corner: Vector2i in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(1, 1), Vector2i(0, 1)]:
					var angle := TAU * (t + corner.x) / TURNS + tire * 0.7
					var k := (i + corner.y) % SIDES
					var spoke := Vector3(cos(angle), 0.0, sin(angle))
					points.append(spoke * outline[k].x + Vector3.UP * (y + outline[k].y))
					facing.append(spoke * normals[k].x + Vector3.UP * normals[k].y)
					uvs.append(Vector2(TAU * TIRE_RADIUS * (t + corner.x) / TURNS, run[i + corner.y]))
				_triangle(st, [points[0], points[1], points[2]], [facing[0], facing[1], facing[2]], [uvs[0], uvs[1], uvs[2]])
				_triangle(st, [points[0], points[2], points[3]], [facing[0], facing[2], facing[3]], [uvs[0], uvs[2], uvs[3]])
	var shape := CylinderShape3D.new()
	shape.radius = TIRE_RADIUS
	shape.height = TIRE_WIDTH * TIRES
	return _prop("TireStack", _finish(st, material), shape, Vector3(0.0, shape.height * 0.5, 0.0), LAYER_SECONDARY_OBSTACLES)


## Hangs from its origin, long side along X.
func _make_led_fixture(housing: Material) -> Node3D:
	var centre := Vector3(0.0, -LED_SIZE.y * 0.5, 0.0)
	var st := _start()
	_beveled_box(st, LED_SIZE, centre, 0.012, 2.0)
	var mesh := _finish(st, housing)

	var glow := StandardMaterial3D.new()
	glow.resource_name = "led_panel"
	glow.albedo_color = Color(0.9, 0.9, 0.9)
	glow.emission_enabled = true
	glow.emission = Color(1.0, 0.98, 0.95)
	glow.emission_energy_multiplier = LED_ENERGY
	st = _start()
	var h := Vector2(LED_SIZE.x * 0.5 - 0.04, LED_SIZE.z * 0.5 - 0.04)
	var y := -LED_SIZE.y - 0.002
	var points: Array[Vector3] = [Vector3(-h.x, y, -h.y), Vector3(h.x, y, -h.y), Vector3(h.x, y, h.y), Vector3(-h.x, y, h.y)]
	var down: Array[Vector3] = [Vector3.DOWN, Vector3.DOWN, Vector3.DOWN]
	_triangle(st, [points[0], points[1], points[2]], down, [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1)])
	_triangle(st, [points[0], points[2], points[3]], down, [Vector2(0, 0), Vector2(1, 1), Vector2(0, 1)])
	mesh = _finish(st, glow, mesh)
	return _prop("OverheadLedFixture", mesh, _box_hull(LED_SIZE, centre, 0.012), Vector3.ZERO, LAYER_SECONDARY_OBSTACLES)


# --- scene ---------------------------------------------------------------------------------------

func _assemble(barrier: PackedScene, fixture: PackedScene, colours: Array[Material]) -> void:
	var layout := load(LAYOUT) as PackedScene if ResourceLoader.exists(LAYOUT) else null
	if layout == null:
		return _fail("%s is not imported, run generate_blender_track.py and godot --import first" % LAYOUT)
	var root := Node3D.new()
	root.name = "IndoorTrack"
	var track := layout.instantiate(PackedScene.GEN_EDIT_STATE_INSTANCE) as Node3D
	track.name = "TrackLayout"
	_own(track, root, root)
	root.set_editable_instance(track, true)  # so that the materials below are saved

	# The importer turns the -col suffix into a collision body and drops it from the name.
	_dress(track, "TrackFloor", _material("mat_track_concrete"))
	_dress(track, "TrackCurbs", _material("mat_curb_painted"))

	# Both borders have an even number of anchors, so the colours alternate across the join too.
	var barriers := _place(track, root, "BarrierAnchor_", barrier, "Barriers", "Barrier_")
	for i in barriers.size():
		(barriers[i] as MeshInstance3D).material_override = colours[i % 2]
	var lights := _place(track, root, "LightAnchor_", fixture, "Lights", "Led_")
	_add_environment(root)
	if failed:
		return root.free()
	print("%d barriers, %d light fixtures" % [barriers.size(), lights.size()])
	_save(root, SCENE)


func _dress(track: Node, name: String, material: Material) -> void:
	var found := track.find_children(name + "*", "MeshInstance3D", true, false)
	if found.size() != 1:
		return _fail("expected one %s mesh in the layout, found %d" % [name, found.size()])
	(found[0] as MeshInstance3D).material_override = material


func _place(track: Node3D, root: Node, anchors: String, prop: PackedScene, group: String, prefix: String) -> Array[Node3D]:
	var parent := Node3D.new()
	parent.name = group
	_own(parent, root, root)
	var out: Array[Node3D] = []
	for anchor in track.find_children(anchors + "*", "Node3D", true, false):
		var at := Transform3D.IDENTITY
		var node := anchor as Node3D
		while node != null and node != root:
			at = node.transform * at
			node = node.get_parent() as Node3D
		var instance := prop.instantiate(PackedScene.GEN_EDIT_STATE_INSTANCE) as Node3D
		instance.name = prefix + str(anchor.name).trim_prefix(anchors)
		instance.transform = at.orthonormalized()
		_own(instance, parent, root)
		out.append(instance)
	if out.is_empty():
		_fail("no %s nodes in the layout" % anchors)
	return out


## Emissive panels do not light anything in the Compatibility renderer, and it allows eight lamps an
## object. So a plain bright ceiling gives ambient light and reflections, and one lamp from above
## stands in for the rows of fixtures.
func _add_environment(root: Node) -> void:
	var ceiling := ProceduralSkyMaterial.new()
	ceiling.sky_top_color = Color(0.62, 0.63, 0.65)
	ceiling.sky_horizon_color = Color(0.36, 0.37, 0.39)
	ceiling.ground_horizon_color = Color(0.30, 0.30, 0.30)
	ceiling.ground_bottom_color = Color(0.22, 0.22, 0.21)
	ceiling.sun_angle_max = 0.0
	var environment := Environment.new()
	environment.sky = Sky.new()
	environment.sky.sky_material = ceiling
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color(0.03, 0.032, 0.036)
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	environment.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var node := WorldEnvironment.new()
	node.name = "Environment"
	node.environment = environment
	_own(node, root, root)

	var lamp := DirectionalLight3D.new()
	lamp.name = "CeilingLight"
	lamp.rotation_degrees = Vector3(-72.0, 35.0, 0.0)
	lamp.light_color = Color(1.0, 0.98, 0.95)
	lamp.light_energy = 0.8
	lamp.light_specular = 0.3
	_own(lamp, root, root)
