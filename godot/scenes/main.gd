extends Node3D
## Runs a session: input, rivals, physics, camera, laps, sound and screens. A race, one rival, a time attack, a drift
## run or a lesson with the lap coach; GameMenu has the list.

enum Cam { EYES, CHASE, TOP, MAP }
const RUN_UP := 30.0                 # metres before the line where the modes without a race start
const KEPT := 12                     # laps of a session kept for the review
const DUEL_PACE := 0.985             # of the one rival, before the level
const GOLD := 8.0                    # drift points for each metre
const PERFECT := Color("#35d873")
const OWN := Color("#ffffff")
var track: TrackData
var hall: Hall
var world: BarrierWorld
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
var builder := TrackBuilder.new()
var trial := {}                     # the drawing being tried out, {} otherwise
var full := FullScreen.new()
var _full_b: Button
var _tilt_b: Button
var _tyres_b: Button
var _drift_bar := HBoxContainer.new()  # grip, power and turning angle of the drift kart
var _dials := VBoxContainer.new()     # the advanced settings beside the track
var mode := Cam.EYES
var playing := false
var started := false
var demo := true
var kart_i := 0
var game := GameMenu.RACE           # what is being played
var chosen := {}                    # the options it was started with
var panel := ModePanel.new()
var coach := LapCoach.new()
var ghost := GhostKart.new()
var drift := DriftScore.new()
## The setup on the player's kart in drift mode. Open it in the remote Inspector and every change is felt at once.
@export var setup: KartSetupResource:
	set(s):
		if setup and setup.changed.is_connected(_refit): setup.changed.disconnect(_refit)
		setup = s
		if s: s.changed.connect(_refit)
		_refit()
var setup_i := 0
var drift_bot := DriftBot.new()
var tape := LapTape.new()           # the lap under way
var laps_done: Array[LapTape] = []
var lap_numbers: Array[int] = []
var _tape_key := ""                 # what LapBook files this lap under
var _helped := false                # driving help was on during it
var _knock := 0.0
var _over := false                  # the player is done; the others race on behind the results
var _after := 0.0
var _rows := 0.0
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
var _posing := false               # the kart stands still for its picture while the driver is being dressed
var _bad := 0
var barrier_push: float = BarrierWorld.PUSH[3]

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var p := a.split("=")
		_args[p[0]] = p[1] if p.size() > 1 else "1"
	menu.remember()
	if _args.has("track"):
		menu.opt.track = clampi(int(_args.track), 0, TrackStore.count() - 1)
	_light()
	add_child(input)
	menu.pad.input = input
	add_child(audio)
	add_child(flags)
	flags.director = director
	_open(TrackStore.open(menu.opt.track))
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
	add_child(ghost)
	ghost.build(kart_i)
	ghost.visible = false
	for c in [panel, strip, marshal, banner, tower]:
		ui.add_child(c)
	touch.input = input
	ui.add_child(touch)
	ui.add_child(menu)
	builder.menu = menu
	ui.add_child(builder)
	builder.visible = false
	menu.build.connect(_build)
	builder.closed.connect(func() -> void: _built(""))
	builder.drive.connect(_try)
	builder.saved.connect(func(i: int) -> void:
		menu.opt.track = i
		menu.refresh())
	menu.go.connect(_go)
	menu.carry_on.connect(_carry_on)
	menu.again.connect(_again)
	menu.opened.connect(_page)
	menu.picked.connect(func() -> void: menu.show_record(_record()))
	input.pause_pressed.connect(func() -> void:
		if playing: _pause()
		elif menu.page == "paused": _carry_on()
		elif menu.page == "setup": _go())
	input.camera_pressed.connect(func() -> void:
		if not _posing: _camera((mode + 1) % Cam.size()))
	input.reset_pressed.connect(_rescue)
	input.telemetry_pressed.connect(func() -> void: _tyres(not hud.telemetry))
	menu.tyres.connect(_tyres)
	menu.unlocked.connect(_unlock)
	menu.dial.connect(func(n: String, pct: float) -> void:
		var by: float = pct - feel[n]
		_feel(by if n == "steering" else 0.0, by if n == "grip" else 0.0, by if n == "power" else 0.0))
	menu.drift_dial.connect(_drift_dials)
	menu.changed.connect(_sounds)
	input.marshal_pressed.connect(func() -> void:
		if playing: marshal.toggle())
	input.order_pressed.connect(tower.toggle)
	input.power_pressed.connect(_next_power)
	input.setup_pressed.connect(_next_setup)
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
	menu.dressed.connect(_dress)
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
		menu.opt.mode = clampi(int(_args.get("mode", "0")), 0, GameMenu.MODES.size() - 1)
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
func _open(t: TrackData) -> void:
	for q in racers:
		q.free()
	racers.clear()
	if hall:
		world.free()
		hall.free()
	track = t
	TrackLine.fit(track, kart_i)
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
	cam.far = hall.far()
	audio.open_air = track.out
	me = _racer(0)
	me.dress(menu.me)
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
	for q in [["Tyres", func() -> void: _tyres(not hud.telemetry)], ["Camera", func() -> void: _camera((mode + 1) % Cam.size())], ["Reset", _rescue], ["Map", marshal.toggle], ["Menu", _pause]]:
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
	_drift_bar.add_theme_constant_override("separation", 8)
	for s: Control in menu.drift_sliders(false):
		s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_drift_bar.add_child(s)
	_drift_bar.hide()
	v.add_child(_drift_bar)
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
	menu.visible = not playing and not builder.visible
	menu.can_build(not trial.is_empty())
	hud.visible = playing
	hud.touch = input.touch_ui
	strip.visible = playing
	strip.top = input.touch_ui
	banner.visible = playing
	var race := game <= GameMenu.DUEL
	tower.visible = playing and race
	panel.visible = playing and not race
	panel.small = input.touch_ui
	tower.small = input.touch_ui
	if not playing: marshal.visible = false
	touch.visible = playing and input.touch_ui
	_tilt_b.visible = input.touch_ui
	ui.get_node("Bar").visible = playing
	menu.running = started and not _over
	menu.set_touch(input.touch_ui)

func _apply() -> void:
	strip.mph = menu.opt.units == 1
	input.help = menu.opt.help
	_tilt(menu.opt.tilt)
	_sounds()
	hall.line_mesh.visible = menu.opt.line or game == GameMenu.COACH
	view.set_wheel(menu.opt.wheel)
	view.set_helmet(menu.opt.helmet)
	hall.set_floor(menu.opt.floor == 1)

## Open the track builder.
func _build(from: int) -> void:
	builder.open(from)
	_screens()

## And leave it.
func _built(page: String) -> void:
	builder.visible = false
	menu.refresh()
	_screens()
	menu.turn_to(page)

## Alone on a drawing that may never have been saved.
func _try(d: Dictionary) -> void:
	builder.visible = false
	trial = d
	chosen = menu.opt.duplicate()
	chosen.mode = GameMenu.ATTACK
	_start(TrackMaker.id_of(d), func() -> TrackData: return TrackStore.make(d))

## The player's kart with the setup as it is now, without stopping it.
func _refit() -> void:
	if not setup or not started or game != GameMenu.DRIFT or me == null: return
	me.body.swap(KartSpecs.tuned(setup))
	input.drift = solver.sleeves
	_drift_bar.visible = solver.sleeves

## Grip, power and turning angle of the drift kart, from the sliders. Points made with other dials do not count for these.
func _drift_dials() -> void:
	solver.set_drift(menu.opt.drift_power, menu.opt.drift_grip)
	if setup and setup.drifts() and setup.max_steering_angle_deg != menu.opt.drift_angle: setup.max_steering_angle_deg = menu.opt.drift_angle
	if playing and game == GameMenu.DRIFT and not _over: drift.clear()
	menu.show_record(_record())

func _drift_key(id: String, which: int, laps: int) -> String:
	if which != 0: return LapBook.drift_key(id, KartSetupResource.FILES[which], laps)
	return LapBook.drift_key(id, KartSetupResource.FILES[which], laps, menu.opt.drift_grip, menu.opt.drift_power, menu.opt.drift_angle)

func _next_power() -> void:
	if not playing or not solver.sleeves: return
	menu.opt.power = (menu.opt.power + 1) % 3
	menu.refresh()
	setup.power_mode = menu.opt.power
	panel.say("Mode %d" % (menu.opt.power + 1), true)

## Points made with one kart do not count for another.
func _next_setup() -> void:
	if not playing or game != GameMenu.DRIFT or _over: return
	setup_i = (setup_i + 1) % KartSetupResource.FILES.size()
	menu.opt.setup = setup_i
	menu.refresh()
	_pick_setup()
	kart_i = KartSpecs.index(setup.kart)
	view.set_kind(kart_i)
	drift.clear()
	panel.say(setup.title, true)

func _pick_setup() -> void:
	var s := KartSetupResource.open(KartSetupResource.FILES[setup_i])
	if s.drifts():
		s.power_mode = menu.opt.power
		s.max_steering_angle_deg = menu.opt.drift_angle
	setup = s

## Start what has been picked in the menu.
func _go() -> void:
	trial = {}
	chosen = menu.opt.duplicate()
	_start(TrackStore.id_of(chosen.track), func() -> TrackData: return TrackStore.open(chosen.track))

func _start(id: String, get_track: Callable) -> void:
	game = chosen.mode
	if id != track.id:
		director.forget()
		_open(get_track.call())
		_wire()
	kart_i = chosen.kart
	if game == GameMenu.DRIFT:
		setup_i = chosen.setup
		_pick_setup()
		kart_i = KartSpecs.index(setup.kart)
	TrackLine.fit(track, kart_i)
	_apply()
	_field()
	coach.setup(track, LapBook.perfect(track, kart_i, chosen.floor))
	var own := game == GameMenu.COACH
	hall.draw_line_of(coach.ideal.n if own else track.line_o, coach.ideal.v if own else track.line_v)
	var first := not started
	started = true
	_again()
	_camera(Cam.EYES if first else mode)

## The same once more.
func _again() -> void:
	_reset()
	playing = true
	_screens()

func _carry_on() -> void:
	if not started or _over:
		return
	_apply()
	playing = true
	_screens()

func _pause() -> void:
	playing = false
	menu.can_review(not laps_done.is_empty())
	_screens()
	menu.turn_to("paused")

func _page(name: String) -> void:
	var look := name in GameMenu.DRIVER_PAGES
	if look != _posing:
		_posing = look
		if look:
			_camera(mode)
			view.first_person(false)
			hall.roof.visible = true
			cam.projection = Camera3D.PROJECTION_PERSPECTIVE
			cam.near = 0.04
		else:
			_camera(mode)
	if name == "setup":
		menu.show_record(_record())
	elif name == "review" and laps_done:
		var usual: Dictionary = KartSpecs.TIERS.average
		var same := usual.keys().all(func(q: String) -> bool: return absf(usual[q] - feel[q]) < 0.01)
		menu.review.open(coach, laps_done, lap_numbers, menu.opt.units, "" if same else "The perfect lap was driven with the average setup, and yours differs from it")

## The best here so far, for the page where a mode is set up.
func _record() -> String:
	var o := menu.opt
	var id := TrackStore.id_of(o.track)
	if o.mode == GameMenu.DRIFT:
		var laps: int = GameMenu.RUNS[o.runs]
		var most := LapBook.drift_best(_drift_key(id, o.setup, laps))
		# Always a line, or the whole menu would change size while a slider is moved.
		return "Your best: %s points" % ModePanel.points(most) if most else "No points yet with these settings"
	var best := LapBook.best(LapBook.key(id, o.kart, o.floor, feel))
	return "Your best lap: %s" % Hud.time_text(best.time) if best else ""

func rivals() -> int:
	return [0, 3, 5, 9][menu.opt.rivals]

## Who is on the track, by their place in Racer.FIELD. One against one it is somebody else each time.
func _cast() -> Array:
	match game:
		GameMenu.RACE: return range(rivals() + 1)
		GameMenu.DUEL: return [0, randi_range(1, Racer.FIELD.size() - 1)]
	return [0]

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
	var who := _cast()
	for i in range(racers.size() - 1, 0, -1):
		if not racers[i].id in who:
			racers.pop_at(i).queue_free()
	for n: int in who:
		if not racers.any(func(q: Racer) -> bool: return q.id == n):
			_racer(n)
	racers.sort_custom(func(a: Racer, b: Racer) -> bool: return a.id < b.id)
	for q in racers:
		q.body.setup(KartSpecs.tuned(setup) if game == GameMenu.DRIFT else KartSpecs.all()[kart_i], track)
		q.view.set_kind(kart_i)
		if q.ai:
			q.ai.field = racers
			q.ai.know(q.title)
			if game == GameMenu.DUEL: q.ai.pace = DUEL_PACE
			q.ai.pace *= GameMenu.LEVELS[menu.opt.level][1]
	_dress()
	director.watch(racers)
	_feel(0, 0, 0)

func _dress() -> void:
	for q in racers: q.dress(menu.me)
	tower.queue_redraw()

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
	if game == GameMenu.DRIFT:
		world.put_back(solver.track_i)
		return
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
	_over = false
	bot.pace = 0.93
	var race := game <= GameMenu.DUEL
	director.strict = race
	flags.off = game == GameMenu.DRIFT
	director.yellows = not flags.off
	world.stands(not flags.off)
	director.laps = GameMenu.LAPS[chosen.laps] if race else GameMenu.RUNS[chosen.runs] if game == GameMenu.DRIFT else 0
	input.drift = solver.sleeves
	hud.drifting = flags.off
	solver.set_drift(menu.opt.drift_power, menu.opt.drift_grip)
	_drift_bar.visible = solver.sleeves
	solver.handbrake = 0.0
	laps_done.clear()
	lap_numbers.clear()
	tape = LapTape.new()
	_tape_key = ""
	_knock = 0.0
	drift.clear()
	panel.clear()
	ghost.tape = null
	if not race: _alone()
	_cam_yaw = solver.yaw

## Without a race: a rolling start from a little before the line, and a ghost to chase.
func _alone() -> void:
	_count = 0.0
	var i := track.n - int(RUN_UP / track.ds)
	me.put(i, track.line_o[i])
	panel.title = GameMenu.MODES[game][0]
	panel.drift = drift if game == GameMenu.DRIFT else null
	if game == GameMenu.DRIFT:
		panel.title = ""
		panel.gold = roundi(track.length * director.laps * GOLD)
		return
	var best := LapBook.best(_key())
	if best:
		me.best = best.time
		me.best_trace = best.by_place(track).t
		panel.best = best.time
	if game == GameMenu.COACH or chosen.ghost == 2:
		_chase(coach.tape, PERFECT)
		me.versus = coach.ideal.t
		me.versus_time = coach.tape.time
	elif chosen.ghost == 1 and best:
		_chase(best, OWN)

func _chase(lap: LapTape, c: Color) -> void:
	ghost.build(kart_i)
	ghost.tint(c)
	ghost.tape = lap

func _key() -> String:
	return LapBook.key(track.id, kart_i, menu.opt.floor, feel)

## Sixty times a second: the player's own lap, drift points and what the coach says.
func _mine(dt: float) -> void:
	var touched := _knock > 0.6
	_knock = 0.0
	var before := me.laps
	var had := me.best
	var done := me.tick(dt, best_of)
	if me.laps != before:
		if done:
			tape.time = me.last
			_lap_done(tape, had)
		elif me.laps > before and me.laps > 0:
			panel.laps.append(-1.0)
		tape = LapTape.new()
		_tape_key = _key()
		_helped = false
	if menu.opt.assist > 0: _helped = true
	if me.laps >= 0 and not _over:
		tape.add(solver, me.lap, touched)
		if game == GameMenu.DRIFT:
			var got := drift.tick(solver, dt, touched)
			if got < 0.0: panel.say("Barrier! Slide lost" if touched else "Slide lost", false)
			elif got > 40.0: panel.say("+" + ModePanel.points(got), true)
	panel.cue = coach.cue(solver) if game == GameMenu.COACH and me.laps >= 0 else LapCoach.NOTHING

## had: the best lap before this one, 0 without.
func _lap_done(t: LapTape, had: float) -> void:
	if game == GameMenu.DRIFT:
		return
	laps_done.append(t)
	lap_numbers.append(me.laps)
	if laps_done.size() > KEPT:
		# The oldest goes, unless it is the best.
		var out := 0 if laps_done[0].time > me.best else 1
		laps_done.remove_at(out)
		lap_numbers.remove_at(out)
	panel.laps.append(t.time)
	panel.best = me.best
	var better := had == 0.0 or t.time < had
	if better and not _helped and _tape_key == _key():
		var old := LapBook.best(_tape_key)
		if old == null or t.time < old.time: LapBook.keep(_tape_key, t)
	if game == GameMenu.ATTACK:
		if better and chosen.ghost == 1: _chase(t, OWN)
		var by := "First lap" if had == 0.0 else "New best, %.2f s faster" % (had - t.time) if better else "%.2f s off your best" % (t.time - had)
		banner.tell(Hud.time_text(t.time), by + (". Not saved, driving help is on" if _helped and better else ""), 3.0)
	elif game == GameMenu.COACH:
		var a := coach.analyse(t)
		banner.tell("%s, score %d" % [Hud.time_text(t.time), a.score], LapCoach.advice(a, menu.opt.units == 1), 6.0)

## Driving help: brakes in time for the bends and, with more of it, steers along the line too.
func _assist() -> void:
	if menu.opt.assist == 0 or game == GameMenu.DRIFT or solver.u < 2.0:
		return
	var full: bool = menu.opt.assist == 2
	var v: float = track.line_v[(solver.track_i + int(solver.u * 0.14 / track.ds)) % track.n]
	var over := solver.u - v * (0.93 if full else 0.99)
	if over > 0.25:
		solver.throttle = 0.0
		solver.brake = maxf(solver.brake, minf(0.42, over * 0.5))
	if full:
		bot.drive(solver, track)
		var w := 0.72 - 0.4 * absf(input.steer)
		solver.steer = clampf(input.steer * (1.12 - w) + bot.steer * w, -1.0, 1.0)

## The player has finished: a moment later the results, while the others race on.
func _finish(dt: float) -> void:
	if not _over:
		if director.finished.has(me):
			_over = true
			_after = 2.5
			bot.pace = 0.7
			if game == GameMenu.DRIFT: drift.finish()
		return
	if playing:
		_after -= dt
		if _after > 0.0: return
		playing = false
		menu.can_review(not laps_done.is_empty())
		_show_results()
		_screens()
		menu.turn_to("results")
	elif menu.page == "results" and game <= GameMenu.DUEL:
		_rows -= dt
		if _rows < 0.0: _show_results()

func _show_results() -> void:
	_rows = 0.5
	if game == GameMenu.DRIFT:
		var k := _drift_key(track.id, setup_i, director.laps)
		var old := LapBook.drift_best(k)
		var now := roundi(drift.total)
		if now > old: LapBook.keep_drift(k, now)
		var w := "%s points. Best slide %s. " % [ModePanel.points(now), ModePanel.points(drift.best)]
		w += "Gold! " if now >= panel.gold else "Gold is at %s. " % ModePanel.points(panel.gold)
		menu.show_results("New best" if now > old else "Run over", w + ("" if now > old else "Your best is %s." % ModePanel.points(old)), [])
		return
	var by := tower.by_best
	tower.by_best = false
	var l := tower.order()
	tower.by_best = by
	var rows := []
	for i in l.size():
		var q := l[i]
		var t := "Lap %d" % (q.laps + 1)
		if director.finished.has(q):
			t = Hud.time_text(director.times[q]) if i == 0 else "+%.1f" % (director.times[q] - director.times[l[0]])
		rows.append({"place": i + 1, "number": q.number, "color": q.color, "name": q.title, "time": t, "best": Hud.time_text(q.best), "mine": q == me})
	var p := director.finished.find(me) + 1
	menu.show_results("You won" if p == 1 and l.size() > 1 else "Race over", "" if l.size() == 1 else "You finished %s of %d" % [RaceDirector.place_text(p), l.size()], rows)

## Back on the racing line where you are, standing still, facing the right way. This lap won't count.
func _rescue() -> void:
	if _count > 0.0 or not started or not playing:
		return
	if game == GameMenu.DRIFT: world.put_back()
	me.rescue()
	director.ghost(me, "put back on track")
	_cam_yaw = solver.yaw

func _camera(m: int) -> void:
	mode = m as Cam
	audio.in_helmet = mode == Cam.EYES
	view.first_person(mode == Cam.EYES)
	var high := mode in [Cam.TOP, Cam.MAP]
	hall.roof.visible = not high
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL if high else Camera3D.PROJECTION_PERSPECTIVE
	cam.near = 0.5 if high else 0.04
	cam.size = 24.0

func _look() -> float:
	# A drifter looks where the kart is going, whatever the nose and the wheel do.
	if solver.sleeves: return atan2(solver.v, maxf(solver.u, 0.5)) * smoothstep(1.0, 4.0, solver.u)
	var j := (track.follow(solver.px, solver.py, solver.track_i) + int((3.0 + absf(solver.u) * 0.55) / track.ds)) % track.n
	var a := atan2(track.line_y(j) - solver.py, track.line_x(j) - solver.px) - solver.yaw
	return clampf(wrapf(a, -PI, PI), -0.9, 0.9)

## Rivals think sixty times a second, on the physics clock, so a slow screen does not slow their wits.
func _physics_process(_dt: float) -> void:
	if Engine.get_physics_frames() % 4:
		return
	var h := 4.0 / KartPhysicsSolver.HZ
	var go := _count <= 0.0 and not _mending
	_knock = maxf(_knock, solver.hit)
	if demo or not started or _over and not playing:
		var b: RefCounted = drift_bot if solver.sleeves else bot
		b.drive(solver, track)
		solver.steer = b.steer
		solver.throttle = b.throttle
		solver.brake = b.brake
		solver.handbrake = 0.0
	for q in racers:
		q.body.hold = not go and started and not demo
		if q.ai and go:
			q.ai.think(h)
			q.body.solver.steer = q.ai.steer
			q.body.solver.throttle = q.ai.throttle
			q.body.solver.brake = q.ai.brake
		if go or demo:
			if q == me and started and not demo: _mine(h)
			else: q.tick(h, best_of)
			hall.skid(q.body.solver)
	if started and not (demo and not playing):
		if go:
			director.tick(h)
			_safe(h)
			_finish(h)
		elif _mending and world.mended(h):
			# Everything is back in its place: count down and off again.
			_mending = false
			director.resume()
			_count = 3.0
		flags.tick(h, go)

func _process(dt: float) -> void:
	_clock += dt
	var run := (playing or not started or _over) and not _posing
	PhysicsServer3D.set_active(run)
	set_physics_process(run)
	if run:
		if not demo and started and playing:
			input.update(dt, solver)
			solver.steer = input.steer
			solver.throttle = input.throttle
			solver.brake = input.brake
			solver.handbrake = input.handbrake
			_assist()
		if _count > 0.0 and started and not demo:
			var b := ceili(_count)
			_count -= dt
			if ceili(_count) != b:
				if playing: audio.beep(_count <= 0.0)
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
	_knock = maxf(_knock, solver.hit)
	solver.hit = 0.0
	hud.demo = demo and playing
	hud.wrong = started and not demo and director.note(me).wrong > 0.8 and solver.u > 1.0
	ghost.show_at(me.lap if started and me.laps >= 0 else -1.0, dt if run else 0.0, cam.position)
	tower.position = Vector2(14, banner.height() + 10)
	hud.under = tower.position.y + tower.size.y
	panel.at = tower.position
	if panel.visible: hud.under = panel.bottom
	marshal.left = tower.position.x + (panel.wide() if panel.visible else tower.size.x)
	marshal.right = bar.position.x
	strip.left = marshal.left
	strip.right = marshal.right
	banner.centre = (strip.left + strip.right) / 2 if strip.top else 0.0
	panel.centre = banner.centre
	panel.under = strip.bottom
	banner.under = maxf(strip.bottom, panel.low if panel.visible else 0.0)
	# From the seat your own kart stays solid; the badge says it is a ghost.
	view.set_ghost(me.body.ghost and mode != Cam.EYES)
	view.set_dash(int(round(solver.speed() * (2.237 if menu.opt.units == 1 else 3.6))), Hud.time_text(me.lap), int(solver.rpm()))
	_move_camera(dt)
	hud.dots = racers.map(func(q: Racer) -> Array: return [cam.unproject_position(q.view.position), q.color, str(q.number), q == me]) if mode == Cam.MAP and playing else []
	if menu.visible: menu.tilt_trouble(input.tilt_trouble())
	if _args.has("probe") and OS.has_feature("web"):
		JavaScriptBridge.get_interface("window").set("kartJson", JSON.stringify({"v": solver.u, "steer": solver.steer, "wheel": rad_to_deg(solver.wheel_a), "thr": solver.throttle, "brk": solver.brake, "load": Array(solver.load), "slip": Array(solver.slip_raw), "src": input.source, "touch": input.touch_ui, "playing": playing, "steering": solver.steering_pct, "grip": solver.grip_pct, "power": solver.power_pct, "count": _count, "fps": Engine.get_frames_per_second(), "cpu": Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0, "phys": Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0, "karts": racers.size(), "order": tower.order().map(func(q): return q.title), "log": director.log, "best": me.best, "at": racers.map(func(q): return snappedf(q.progress(), 0.1)), "rpm": solver.rpm(), "regrips": view.rig.regrips}))

## From ahead and a little above, on the side where the track has more room, with the menu beside or below it.
func _pose_camera(p: Vector3, f: Vector3, r: Vector3) -> void:
	var v := get_viewport().get_visible_rect().size
	var room := -1.0 if track.offset(solver.px, solver.py, solver.track_i) > 0.0 else 1.0
	var a := 0.62 + 0.22 * sin(_clock * 0.35)
	var tall := v.y > v.x
	cam.position = p + (f * cos(a) + r * sin(a) * room) * (4.3 if tall else 4.0) + Vector3(0, 1.9 if tall else 1.35, 0)
	cam.look_at(p + Vector3(0, 0.45, 0))
	cam.h_offset = 0.0
	if tall: cam.rotate_object_local(Vector3.RIGHT, -0.27)
	else: cam.rotate_object_local(Vector3.UP, 0.35)
	cam.fov = 62.0 if tall else 42.0

func _move_camera(dt: float) -> void:
	glance.step(input.look if playing and not demo else Vector2.ZERO, dt)
	var p := view.position
	var yaw := -view.rotation.y
	var f := Vector3(cos(yaw), 0, sin(yaw))
	var r := Vector3(-sin(yaw), 0, cos(yaw))
	if _posing:
		_pose_camera(p, f, r)
		return
	if mode != Cam.CHASE:
		cam.h_offset = 0.0
	match mode:
		Cam.EYES:
			# The head rides on the driver's neck springs and turns towards the apex.
			var rig := view.rig
			cam.position = view.body.to_global(Vector3(view.eye.x + rig.sway.y * 0.3, view.eye.y, rig.sway.x * 0.5))
			var y := yaw + (rig.view_yaw * (0.8 if solver.sleeves else 0.42) if not glance.rear else 0.0) + glance.turn()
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
			# Behind the way a drift kart goes more than behind its nose, so a slide shows.
			var to := yaw + clampf(atan2(solver.v, maxf(solver.u, 0.5)), -1.2, 1.2) * 0.55 * smoothstep(1.5, 4.0, solver.speed()) if solver.sleeves else yaw
			_cam_yaw = lerp_angle(_cam_yaw, to, 1.0 - exp(-dt * 6.0))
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
		Cam.MAP:
			# All of the track, turned so that its long side lies along that of the screen.
			var b := track.box.grow(1.5)
			var v := get_viewport().get_visible_rect().size
			var side := (v.x > v.y) != (b.size.x > b.size.y)
			var wide := b.size.y if side else b.size.x
			var tall := b.size.x if side else b.size.y
			# Room for the buttons above and the speed below, or the other way round for thumbs.
			cam.size = maxf(tall / 0.80, wide * v.y / v.x)
			var down := Vector2(1, 0) if side else Vector2(0, 1)
			var mid := b.get_center() + down * cam.size * (-0.03 if strip.top else 0.025)
			cam.position = Vector3(mid.x, 30, mid.y)
			cam.rotation = Vector3(-PI / 2, PI / 2 if side else 0.0, 0)
	if _shake > 0.01:
		cam.position += Vector3(sin(_clock * 83.0), sin(_clock * 97.0 + 1.0), sin(_clock * 71.0)) * 0.03 * _shake
