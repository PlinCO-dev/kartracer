extends Node3D
## Turntable for looking at the kart and driver: godot --path godot scenes/stand.tscn -- cam=0..7 wheel=60
func _ready() -> void:
	var a := {}
	for s in OS.get_cmdline_user_args():
		var p := s.split("=")
		a[p[0]] = float(p[1]) if p.size() > 1 else 1.0
	var env := Environment.new()
	var sky := Sky.new()
	var pm := PanoramaSkyMaterial.new()
	pm.panorama = load("res://assets/hall_env.hdr")
	sky.sky_material = pm
	env.sky = sky
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("#8d8f92")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 2.4
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(deg_to_rad(-60), deg_to_rad(28), 0)
	sun.light_energy = 1.5
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 9
	add_child(sun)
	var v := KartView.new()
	add_child(v)
	var kind := int(a.get("kart", 0))
	v.build(kind)
	v.set_helmet(int(a.get("helmet", 0)))
	v.first_person(a.has("fp"))
	v.set_wheel(int(a.get("design", 0)))
	v.set_dash(54, "0:54.94", 7650)
	var k := KartPhysicsSolver.new()
	k.setup(KartSpecs.all()[kind])
	k.place(0, 0, 0)
	k.wheel_a = deg_to_rad(a.get("wheel", 0.0))
	k.o_wheel = k.wheel_a
	k.delta = k.wheel_a / k._steer_ratio
	k.spindles()
	if a.has("lat") or a.has("lon") or a.has("wheel") or a.has("slide"):
		v.rig.bio = v.bio
	for i in 90:
		v.bio.feed(a.get("lat", 0.0), a.get("lon", 0.0), a.get("wheel", 0.0) / 100.0, deg_to_rad(a.get("slide", 0.0)), 0.0, 0.0, 0.016)
		v.pose(k, 0.016, a.get("wheel", 0.0) * 0.004)
	var c := Camera3D.new()
	add_child(c)
	var views := [[Vector3(2.1, 1.25, 1.7), Vector3(0.1, 0.4, 0)], [Vector3(-2.1, 1.2, 1.5), Vector3(0, 0.4, 0)], [Vector3(0.1, 0.8, 2.6), Vector3(0.1, 0.42, 0)], [Vector3(2.7, 0.9, 0), Vector3(0, 0.45, 0)], [Vector3(-0.38, 0.86, 0.02), Vector3(0.12, 0.5, 0)], [Vector3(0.42, 0.72, 0.42), Vector3(0.12, 0.52, 0.12)], [Vector3(-0.12, 0.72, 0.42), Vector3(0.12, 0.53, 0.14)], [Vector3(0.05, 0.95, 2.0), Vector3(-0.2, 0.55, 0)], [Vector3(-0.25, 0.6, 0.85), Vector3(-0.28, 0.52, 0.36)], [Vector3(0.62, 1.9, 0.01), Vector3(0.45, 0.1, 0)], [Vector3(0.1, 0.42, 1.0), Vector3(0.52, 0.12, 0.2)], [Vector3(0.70, 0.75, -0.62), Vector3(0.70, 0.1, -0.55)], [Vector3(0.45, 1.05, 0.55), Vector3(-0.15, 0.72, 0.2)], [Vector3(-1.5, 1.15, 0.55), Vector3(-0.4, 0.62, 0)], [Vector3(-0.45, 0.85, 1.3), Vector3(-0.4, 0.68, 0)]]
	var q: Array = views[int(a.get("cam", 0))]
	c.position = q[0]
	c.look_at(q[1])
	c.fov = 60 if int(a.get("cam", 0)) in [4, 5, 6] else 42
	c.near = 0.02
