extends Node3D
## Runs a heat: input, rivals, physics, camera, laps, sound and screens.

enum Cam { EYES, CHASE, TOP }
var track: TrackData
var hall: Hall
var world: BarrierWorld
var track_i := -1
var env_node := WorldEnvironment.new()
var baked_env: Environment          # what the karts reflect in the baked hall
var racers: Array[Racer] = []
var me: Racer                       # the player
var solver: KartPhysicsSolver       # and their kart
var view: KartView
var best_of := [0.0, 0.0, 0.0]
var input := KartInputProvider.new()
var audio := KartAudio.new()
var bot := BotDriver.new()
var cam := Camera3D.new()
var sun := DirectionalLight3D.new()
var ui := CanvasLayer.new()
var hud := Hud.new()
var bar: Control
var director := RaceDirector.new()
var flags := FlagControl.new()
var tower := TimingTower.new()
var strip := DashStrip.new()
var banner := MarshalBanner.new()
var marshal := MarshalOverlay.new()
var touch := TouchControls.new()
var menu := GameMenu.new()
var full := FullScreen.new()
var _full_b: Button
var _tilt_b: Button
var _tyres_b: Button
var _dials := VBoxContainer.new()     # the advanced settings beside the track
var mode := Cam.EYES
var playing := false
var started := false
var demo := true
var kart_i := 0
var _cam_yaw := 0.0
var glance := LookAround.new()
var _cam_pos := Vector3.ZERO
var _shake := 0.0
var _clock := 0.0
var _slow := 0.0
var _count := 0.0
var _args := {}
const FEEL := KartSpecs.FEEL
var feel: Dictionary = KartSpecs.TIERS.average.duplicate()
var _feel_l := {}
var barrier_kg: float = BarrierWorld.WEIGHT[3]
var _mending := false              # the course is being put back
var _look_round := 0.0
var _bad := 0
var barrier_push: float = BarrierWorld.PUSH[3]

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var p := a.split("=")
		_args[p[0]] = p[1] if p.size() > 1 else "1"
	menu.remember()
	if _args.has("track"):
		menu.opt.track = clampi(int(_args.track), 0, GameMenu.TRACKS.size() - 1)
	_light()
	add_child(input)
	add_child(audio)
	add_child(flags)
	flags.director = director
	_open(menu.opt.track)
	cam.fov = 78
	cam.near = 0.04
	cam.far = 160
	add_child(cam)
	add_child(ui)
	ui.add_child(hud)
	add_child(director)
	strip.director = director
	tower.director = director
	banner.director = director
	banner.audio = audio
	banner.flags = flags
	marshal.flags = flags
	director.alert.connect(banner.on_alert)
	tower.field = racers
	_wire()
	for c in [strip, marshal, banner, tower]:
		ui.add_child(c)
	touch.input = input
	ui.add_child(touch)
	ui.add_child(menu)
	menu.go.connect(_go)
	input.pause_pressed.connect(func() -> void: _pause() if playing else _go())
	input.camera_pressed.connect(func() -> void: _camera((mode + 1) % 3))
	input.reset_pressed.connect(_rescue)
	input.telemetry_pressed.connect(func() -> void: _tyres(not hud.telemetry))
	menu.tyres.connect(_tyres)
	menu.unlocked.connect(_unlock)
	menu.dial.connect(func(n: String, pct: float) -> void:
		var by: float = pct - feel[n]
		_feel(by if n == "steering" else 0.0, by if n == "grip" else 0.0, by if n == "power" else 0.0))
	menu.changed.connect(_sounds)
	input.marshal_pressed.connect(func() -> void:
		if playing: marshal.toggle())
	input.order_pressed.connect(tower.toggle)
	input.touch_mode.connect(func(_on: bool) -> void: _screens())
	input.feel_step.connect(_feel)
	menu.barrier.connect(_barrier_weight)
	input.barrier_step.connect(func(d: float) -> void: _barrier_weight(barrier_kg + d))
	menu.barrier_push.connect(_barrier_push)
	input.push_step.connect(func(d: float) -> void: _barrier_push(barrier_push + d))
	menu.tier.connect(_tier)
	menu.full_screen.connect(full.toggle)
	menu.tilt.connect(_tilt)
	full.changed.connect(_show_full)
	menu.helmet.connect(func(k: int) -> void: view.set_helmet(k))
	_load_feel()
	var kg := Keep.read("barriers")
	if kg.is_valid_float():
		_barrier_weight(float(kg), false)
	var pct := Keep.read("barrier_push")
	if pct.is_valid_float():
		_barrier_push(float(pct), false)
	_buttons()
	get_window().focus_exited.connect(func() -> void:
		if playing and not demo: _pause())
	_apply()
	_camera(Cam.CHASE)
	_screens()
	if _args.has("cam"):
		_camera(int(_args.cam))
	if _args.has("play"):
		menu.opt.kart = int(_args.get("kart", "0"))      # not what was picked last: these are for tests
		menu.opt.floor = int(_args.get("floor", "0"))
		menu.opt.helmet = clampi(int(_args.get("helmet", "0")), 0, KartView.HELMETS.size() - 1)
		menu.opt.rivals = int(_args.get("rivals", str(menu.opt.rivals)))
		_go()
		_count = 0.0
		if _args.has("cam"):
			_camera(int(_args.cam))
		demo = _args.has("bot")
		hud.telemetry = _args.has("tel")
		# For checking the screens: map, touch, alert.
		if _args.has("map"): marshal.toggle.call_deferred()
		if _args.has("gvec"): view.bio.debug_draw_g_vector = true
		if _args.has("touch"): input.touch_ui = true
		if _args.has("alert"):
			get_tree().create_timer(float(_args.alert)).timeout.connect(func() -> void:
				for n in 3: director.fault(me, racers[1])
				racers[4].body.place(track.x[60], track.y[60], track.heading(60) + 1.5)
				director.ghost(racers[4], "stranded sideways")
				racers[4].ai.pace = 0.0)

## Swap the track, its hall and its walls, and put the player on it. The rest of the field follows
## in _field().
func _open(i: int) -> void:
	for q in racers:
		q.free()
	racers.clear()
	if hall:
		world.free()
		hall.free()
	track_i = i
	track = TrackData.load_file("res://assets/%s.json" % GameMenu.TRACKS[i][1])
	hall = Hall.of(track)
	add_child(hall)
	hall.build(track)
	world = BarrierWorld.new()
	add_child(world)
	world.weight = barrier_kg
	world.push = barrier_push
	world.build(track, hall)
	hall.barriers()
	flags.place(track, hall)
	var own := hall.environment()
	env_node.environment = own if own else baked_env
	sun.light_energy = hall.sun_energy()
	me = _racer(0)
	solver = me.body.solver
	view = me.view
	_grid()

## Point everything that follows the player or the track at the current ones.
func _wire() -> void:
	hud.solver = solver
	strip.me = me
	banner.me = me
	marshal.setup(director, track)
	director.watch(racers)

func _light() -> void:
	var env := Environment.new()
	var sky := Sky.new()
	var pm := PanoramaSkyMaterial.new()
	pm.panorama = load("res://assets/hall_env.hdr")
	sky.sky_material = pm
	sky.radiance_size = Sky.RADIANCE_SIZE_128
	env.sky = sky
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("#0c0c10")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 2.4
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.1
	env.tonemap_white = 5.0
	baked_env = env
	add_child(env_node)
	sun.rotation = Vector3(deg_to_rad(-74), deg_to_rad(28), 0)
	sun.light_color = Color(1, 0.985, 0.95)
	sun.shadow_enabled = not DisplayServer.is_touchscreen_available()
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.directional_shadow_max_distance = 9.0
	sun.shadow_blur = 1.6
	sun.shadow_bias = 0.03
	sun.shadow_normal_bias = 0.6
	add_child(sun)

func _buttons() -> void:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 8)
	for q in [["Tyres", func() -> void: _tyres(not hud.telemetry)], ["Camera", func() -> void: _camera((mode + 1) % 3)], ["Reset", _rescue], ["Map", marshal.toggle], ["Menu", _pause]]:
		var b := menu._btn(q[0])
		b.pressed.connect(q[1])
		menu._paint(b, false)
		b.modulate.a = 0.88
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_child(b)
		if q[0] == "Tyres": _tyres_b = b
	# Pictures only, to keep the row short: tilt steering (touch screens) and full screen.
	_tilt_b = menu.icon(menu._btn(""), "wheel")
	_tilt_b.tooltip_text = "Tilt to steer"
	_tilt_b.pressed.connect(func() -> void:
		menu.opt.tilt = not menu.opt.tilt
		_tilt(menu.opt.tilt)
		menu.refresh())
	_full_b = menu.icon(menu._btn(""), "full")
	_full_b.tooltip_text = "Full screen"
	_full_b.pressed.connect(full.toggle)
	for b: Button in [_tilt_b, _full_b]:
		b.custom_minimum_size.x = 60
		b.modulate.a = 0.88
		menu._paint(b, false)
		h.add_child(b)
	_show_full()
	var v := VBoxContainer.new()
	v.name = "Bar"
	bar = v
	v.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	v.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	v.position = Vector2(-18, 40)
	v.add_theme_constant_override("separation", 8)
	v.add_child(h)
	_dials.add_theme_constant_override("separation", 8)
	v.add_child(_dials)
	for q: String in FEEL:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		row.alignment = BoxContainer.ALIGNMENT_END
		for d: float in [-FEEL[q][2], 0.0, FEEL[q][2]]:
			if d == 0.0:
				var pc := PanelContainer.new()
				pc.add_theme_stylebox_override("panel", menu._style(Color(0.055, 0.06, 0.07, 0.88)))
				var l := menu._label("", 22, Color("#f0d312"), "700")
				l.custom_minimum_size.x = 150
				l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
				l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
				pc.add_child(l)
				row.add_child(pc)
				_feel_l[q] = l
			else:
				var b := menu._btn("+" if d > 0 else "\u2212")
				b.size_flags_horizontal = Control.SIZE_SHRINK_END
				b.custom_minimum_size.x = 56
				menu._paint(b, false)
				b.pressed.connect(func() -> void: _feel(d if q == "steering" else 0.0, d if q == "grip" else 0.0, d if q == "power" else 0.0))
				row.add_child(b)
		_dials.add_child(row)
	var walls := HBoxContainer.new()
	walls.add_theme_constant_override("separation", 8)
	for s: Control in [menu.weight_slider(false), menu.push_slider(false)]:
		s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		walls.add_child(s)
	_dials.add_child(walls)
	ui.add_child(v)
	ui.move_child(v, 2)
	_unlock(false)
	_feel(0, 0, 0)

## The settings used in testing show, and their keys work, once the passcode has been given.
func _unlock(on: bool) -> void:
	input.advanced = on
	_dials.visible = on and menu.opt.dials
	_tyres_b.visible = on
	if OS.has_feature("web"):
		JavaScriptBridge.get_interface("window").KartAdvanced = on      # tilt trouble codes on the page

func _tyres(on: bool) -> void:
	hud.telemetry = on
	menu.opt.tyres = on
	menu.refresh()

func _sounds() -> void:
	audio.on = menu.opt.sound
	audio.engine_on = menu.opt.engine

func _show_full() -> void:
	for b: Button in [menu.full, _full_b]:
		menu.icon(b, "window" if full.on() else "full")

func _tilt(on: bool) -> void:
	if input.tilt != on: input.tilt = on
	menu._paint(_tilt_b, on)

func _tier(n: String) -> void:
	var t: Dictionary = KartSpecs.TIERS[n]
	_feel(t.steering - feel.steering, t.grip - feel.grip, t.power - feel.power)

func _feel(ds: float, dg: float, dp: float) -> void:
	feel.steering += ds
	feel.grip += dg
	feel.power += dp
	for q in FEEL:
		feel[q] = clampf(feel[q], FEEL[q][0], FEEL[q][1])
		_feel_l[q].text = "%s %s%%" % [q.capitalize(), String.num(feel[q], 1).trim_suffix(".0")]
	for q in racers:
		q.body.solver.set_feel(feel.steering, feel.grip)
		q.body.solver.set_power(feel.power)
	menu.show_tier(feel)
	if ds == 0 and dg == 0 and dp == 0:
		return
	if OS.has_feature("web"):
		var w := JavaScriptBridge.get_interface("KartFeel")
		if w:
			w.save(feel.steering, feel.grip, feel.power)
	else:
		Keep.write_all("feel3", feel)

## kg for each 2 m of barrier. Heavy ones hardly move and dent more; light ones are shoved aside.
func _barrier_weight(kg: float, save := true) -> void:
	barrier_kg = clampf(kg, BarrierWorld.WEIGHT[0], BarrierWorld.WEIGHT[1])
	world.set_weight(barrier_kg)
	menu.show_weight(barrier_kg)
	if save:
		Keep.write("barriers", str(barrier_kg))

## How strongly a hit moves the row and how far it can go, in per cent. The kart feels the same.
func _barrier_push(pct: float, save := true) -> void:
	barrier_push = clampf(pct, BarrierWorld.PUSH[0], BarrierWorld.PUSH[1])
	world.set_push(barrier_push)
	menu.show_push(barrier_push)
	if save:
		Keep.write("barrier_push", str(barrier_push))

func _load_feel() -> void:
	var got := {}
	if OS.has_feature("web"):
		var w := JavaScriptBridge.get_interface("KartFeel")
		var p := str(w.load()).split(",") if w else PackedStringArray()
		var names := FEEL.keys()
		for i in mini(p.size(), names.size()):
			got[names[i]] = p[i]
	else:
		got = Keep.read_all("feel3")
	for q in FEEL:
		if got.has(q) and str(got[q]).is_valid_float():
			feel[q] = clampf(float(got[q]), FEEL[q][0], FEEL[q][1])

func _screens() -> void:
	menu.visible = not playing
	hud.visible = playing
	hud.touch = input.touch_ui
	strip.visible = playing
	strip.top = input.touch_ui
	banner.visible = playing
	tower.visible = playing
	tower.small = input.touch_ui
	if not playing: marshal.visible = false
	touch.visible = playing and input.touch_ui
	_tilt_b.visible = input.touch_ui
	ui.get_node("Bar").visible = playing
	menu.set_mode(started, input.touch_ui, director.finished.has(me))

func _apply() -> void:
	input.help = menu.opt.help
	_tilt(menu.opt.tilt)
	_sounds()
	hall.line_mesh.visible = menu.opt.line
	view.set_wheel(menu.opt.wheel)
	view.set_helmet(menu.opt.helmet)
	hall.set_floor(menu.opt.floor == 1)

func _go() -> void:
	var moved: bool = menu.opt.track != track_i
	if moved:
		director.forget()
		_open(menu.opt.track)
		_wire()
	_apply()
	director.laps = GameMenu.LAPS[menu.opt.laps]
	if moved or not started or director.finished.has(me) or menu.opt.kart != kart_i or rivals() != racers.size() - 1:
		kart_i = menu.opt.kart
		_field()
		demo = false
		_reset()
		_camera(Cam.EYES if not started else mode)
		started = true
	playing = true
	_screens()

func _pause() -> void:
	playing = false
	_screens()

func rivals() -> int:
	return [0, 3, 5, 9][menu.opt.rivals]

func _racer(n: int) -> Racer:
	var q := Racer.new()
	add_child(q)
	q.setup(n, track, kart_i)
	var snd := KartCollisionAudio.new()
	snd.slot = n
	snd.ear = cam
	q.body.add_child(snd)
	q.body.barrier_impact.connect(snd.on_barrier_impact)
	q.body.kart_collision.connect(snd.on_kart_collision)
	q.set_meta("sound", snd)
	racers.append(q)
	return q

## Everyone on the same kind of kart, with the same grip and power as the player.
func _field() -> void:
	while racers.size() > rivals() + 1:
		var q: Racer = racers.pop_back()
		q.queue_free()
	while racers.size() < rivals() + 1:
		_racer(racers.size())
	for q in racers:
		q.body.setup(KartSpecs.all()[kart_i], track)
		q.view.set_kind(kart_i)
		if q.ai:
			q.ai.field = racers
	director.watch(racers)
	_feel(0, 0, 0)

func _grid() -> void:
	# The player starts at the back of the front half: someone to chase and someone behind.
	var slot := racers.size() / 2
	var n := 0
	for q in racers:
		if q == me:
			continue
		if n == slot: n += 1
		q.grid(n)
		n += 1
	me.grid(slot)

## A crash can fold the barriers across the track. Then the race is stopped, the course put back in front of
## everybody, and they start again from about where they were.
func _safe(dt: float) -> void:
	if director.time_out:
		if director.ready_to_mend:
			_mending = true
			director.line_up()
			_cam_yaw = solver.yaw
			world.mend()
		return
	_look_round += dt
	if _look_round < 0.25: return
	_look_round = 0.0
	var at := world.unsafe()
	_bad = _bad + 1 if at >= 0 else 0
	if _bad > 1:
		_bad = 0
		director.call_time_out(at)

func _reset() -> void:
	_mending = false
	_bad = 0
	_grid()
	world.reset()
	hall.reset()
	director.reset()
	flags.reset()
	banner.clear()
	best_of = [0.0, 0.0, 0.0]
	_count = 3.0
	demo = false
	_cam_yaw = solver.yaw

## Back on the racing line where you are, standing still, facing the right way. This lap won't count.
func _rescue() -> void:
	if _count > 0.0 or not started:
		return
	me.rescue()
	director.ghost(me, "put back on track")
	_cam_yaw = solver.yaw

func _camera(m: int) -> void:
	mode = m as Cam
	audio.in_helmet = mode == Cam.EYES
	view.first_person(mode == Cam.EYES)
	hall.roof.visible = mode != Cam.TOP
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL if mode == Cam.TOP else Camera3D.PROJECTION_PERSPECTIVE
	cam.near = 0.5 if mode == Cam.TOP else 0.04
	cam.size = 24.0

func _look() -> float:
	var j := (track.follow(solver.px, solver.py, solver.track_i) + int((3.0 + absf(solver.u) * 0.55) / track.ds)) % track.n
	var a := atan2(track.line_y(j) - solver.py, track.line_x(j) - solver.px) - solver.yaw
	return clampf(wrapf(a, -PI, PI), -0.9, 0.9)

## Rivals think sixty times a second, on the physics clock, so a slow screen does not slow their wits.
func _physics_process(_dt: float) -> void:
	if Engine.get_physics_frames() % 4:
		return
	var h := 4.0 / KartPhysicsSolver.HZ
	var go := _count <= 0.0 and not _mending
	if demo or not started:
		bot.drive(solver, track)
		solver.steer = bot.steer
		solver.throttle = bot.throttle
		solver.brake = bot.brake
	for q in racers:
		q.body.hold = not go and started and not demo
		if q.ai and go:
			q.ai.think(h)
			q.body.solver.steer = q.ai.steer
			q.body.solver.throttle = q.ai.throttle
			q.body.solver.brake = q.ai.brake
		if go or demo:
			q.tick(h, best_of)
			hall.skid(q.body.solver)
	if started and not (demo and not playing):
		if go:
			director.tick(h)
			_safe(h)
		elif _mending and world.mended(h):
			# Everything is back in its place: count down and off again.
			_mending = false
			director.resume()
			_count = 3.0
		flags.tick(h, go)

func _process(dt: float) -> void:
	_clock += dt
	var run := playing or not started
	PhysicsServer3D.set_active(run)
	set_physics_process(run)
	if run:
		if not demo and started:
			input.update(dt, solver)
			solver.steer = input.steer
			solver.throttle = input.throttle
			solver.brake = input.brake
		if _count > 0.0 and started and not demo:
			var b := ceili(_count)
			_count -= dt
			if ceili(_count) != b:
				audio.beep(_count <= 0.0)
			hud.note = str(ceili(_count)) if _count > 0.0 else ""
			solver.brake = 1.0
			solver.throttle = 0.0 if solver._kind == KartSpecs.ELECTRIC else input.throttle * 0.2
		else:
			hud.note = "Time out" if director.time_out else ""
	for q in racers:
		q.pose(dt, cam.position, _look() if q == me else 0.0)
	flags.show_frame(dt if run else 0.0, cam.position)
	audio.update(solver, playing)
	audio.rivals(racers, me, cam, playing)
	for q in racers:
		q.get_meta("sound").on = audio.on and playing
	_shake = maxf(_shake * exp(-dt * 7.0), clampf(solver.hit / 6.0, 0.0, 1.0))
	solver.hit = 0.0
	hud.demo = demo and playing
	tower.position = Vector2(14, banner.height() + 10)
	hud.under = tower.position.y + tower.size.y
	marshal.left = tower.position.x + tower.size.x
	marshal.right = bar.position.x
	strip.left = marshal.left
	strip.right = marshal.right
	banner.under = strip.bottom
	banner.centre = (strip.left + strip.right) / 2 if strip.top else 0.0
	# From the seat your own kart stays solid; the badge says it is a ghost.
	view.set_ghost(me.body.ghost and mode != Cam.EYES)
	view.set_dash(int(round(solver.speed() * 3.6)), Hud.time_text(me.lap), int(solver.rpm()))
	_move_camera(dt)
	if menu.visible: menu.tilt_trouble(input.tilt_trouble())
	if _args.has("probe") and OS.has_feature("web"):
		JavaScriptBridge.get_interface("window").set("kartJson", JSON.stringify({"v": solver.u, "steer": solver.steer, "wheel": rad_to_deg(solver.wheel_a), "thr": solver.throttle, "brk": solver.brake, "load": Array(solver.load), "slip": Array(solver.slip_raw), "src": input.source, "touch": input.touch_ui, "playing": playing, "steering": solver.steering_pct, "grip": solver.grip_pct, "power": solver.power_pct, "count": _count, "fps": Engine.get_frames_per_second(), "cpu": Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0, "phys": Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0, "karts": racers.size(), "order": tower.order().map(func(q): return q.title), "log": director.log, "best": me.best, "at": racers.map(func(q): return snappedf(q.progress(), 0.1)), "rpm": solver.rpm(), "regrips": view.rig.regrips}))

func _move_camera(dt: float) -> void:
	glance.step(input.look if playing and not demo else Vector2.ZERO, dt)
	var p := view.position
	var yaw := -view.rotation.y
	var f := Vector3(cos(yaw), 0, sin(yaw))
	var r := Vector3(-sin(yaw), 0, cos(yaw))
	if mode != Cam.CHASE:
		cam.h_offset = 0.0
	match mode:
		Cam.EYES:
			# The head rides on the driver's neck springs and turns towards the apex.
			var rig := view.rig
			cam.position = view.body.to_global(Vector3(view.eye.x + rig.sway.y * 0.3, view.eye.y, rig.sway.x * 0.5))
			var y := yaw + (rig.view_yaw * 0.42 if not glance.rear else 0.0) + glance.turn()
			var d := Vector3(cos(y), -0.20 + rig.view_pitch * 0.25, sin(y))
			if glance.rear:
				# Over the shoulder: up and back a little, clear of the seat.
				cam.position += Vector3(0, 0.06, 0) - f * 0.12
				d.y = -0.14
			cam.look_at(cam.position + d, Vector3.UP.rotated(f, rig.view_roll * 0.22 + view.body.rotation.x))
			cam.fov = lerpf(cam.fov, 76.0 + 9.0 * clampf(solver.speed() / 24.0, 0, 1), minf(1.0, dt * 4.0))
		Cam.CHASE:
			var side := 0.0
			if not started:
				side = 0.55 + 0.35 * sin(_clock * 0.22)
			_cam_yaw = lerp_angle(_cam_yaw, yaw, 1.0 - exp(-dt * 6.0))
			var cy := _cam_yaw + side + glance.turn()
			var back := Vector3(cos(cy), 0, sin(cy))
			cam.position = p - back * 2.75 + Vector3(0, 1.32, 0)
			cam.look_at(p + f * (0.6 * cos(glance.turn())) + Vector3(0, 0.42, 0))
			cam.fov = 62.0
			if not started and get_viewport().get_visible_rect().size.x >= 900:
				cam.h_offset = -0.75
			else:
				cam.h_offset = 0.0
		Cam.TOP:
			_cam_pos = _cam_pos.lerp(p + f * solver.u * 0.35, 1.0 - exp(-dt * 5.0))
			cam.position = _cam_pos + Vector3(0, 30, 0)
			cam.rotation = Vector3(-PI / 2, 0, 0)
	if _shake > 0.01:
		cam.position += Vector3(sin(_clock * 83.0), sin(_clock * 97.0 + 1.0), sin(_clock * 71.0)) * 0.03 * _shake
