extends SceneTree
## godot --headless --path godot --fixed-fps 20 -s test/rivals.gd
## Rivals hold their grid lane to turn 1, differ from each other, and cope with a player who is parked
## or slow. Then the right stick: pan, snap to the sides, rear view.
var fails := 0
var field: Array[Racer] = []
var knocks := [0]
var touch := {}

## A beginner who keeps to the grid lane, then eases onto the line, without a look at anyone.
class Beginner extends BotDriver:
	var lane := 0.0
	var join := 0.0
	func _off(t: TrackData, i: int) -> float:
		return lerpf(lane, t.line_o[i], join)

func ok(c: bool, n: String, i := "") -> void:
	print(("  ok   " if c else "  FAIL ") + n + ("   " + i if i else ""))
	if not c: fails += 1

func _init() -> void:
	go()

func run(seconds: float, player: Callable, each := Callable()) -> void:
	for f in int(seconds * 240):
		await physics_frame
		if f % 4: continue
		for q in field:
			if q.ai:
				q.ai.think(1.0 / 60)
				q.body.solver.steer = q.ai.steer
				q.body.solver.throttle = q.ai.throttle
				q.body.solver.brake = q.ai.brake
			q.tick(1.0 / 60, [0.0, 0.0, 0.0])
		player.call(field[0].body.solver)
		if each.is_valid(): each.call()

func go() -> void:
	await process_frame
	for file: String in ["indoor350", "home12"]:
		var tr := TrackData.load_file("res://assets/%s.json" % file)
		var hall := Hall.of(tr)
		root.add_child(hall)
		hall.build(tr)
		var world := BarrierWorld.new()
		root.add_child(world)
		world.build(tr, hall)
		field = []
		var dir := RaceDirector.new()
		root.add_child(dir)
		for n in 10:
			var q := Racer.new()
			root.add_child(q)
			q.setup(n, tr, 0)
			q.body.solver.set_feel(42.5, 52.5)
			q.body.solver.set_power(130.0)
			q.body.kart_collision.connect(func(i: float, _s: float, _p: Vector3, o: Node3D) -> void:
				# Both karts report a touch, on every frame it lasts: that is one knock.
				var key := mini(q.body.get_instance_id(), o.get_instance_id()) ^ maxi(q.body.get_instance_id(), o.get_instance_id())
				var now := Engine.get_physics_frames()
				# The beginner drives into people without a look; that one is not on the rivals.
				var other := field.filter(func(r): return r.body == o)
				if other and (q.ai == null and other[0].at() > q.at() or other[0].ai == null and q.at() > other[0].at()):
					return
				if i > 40.0:
					if now - int(touch.get(key, -999)) > 240: knocks[0] += 1
					touch[key] = now)
			field.append(q)
		# The player starts mid-grid, as in the game, at a beginner's pace.
		for q in field:
			if q.ai: q.ai.field = field
			q.grid([5, 0, 1, 2, 3, 4, 6, 7, 8, 9][q.id])
		await physics_frame
		await physics_frame
		var lane := {}
		for q in field: lane[q.id] = q.body.solver.track_n
		dir.watch(field)
		var worst := [0.0]
		var bot := Beginner.new()
		bot.pace = 0.75
		bot.lane = lane[0]
		var slow := func(k: KartPhysicsSolver) -> void:
			if k.track_i > k.track.turns[0].a and k.track_i < k.track.n / 2:
				bot.join = minf(1.0, bot.join + 0.6 / 60)
			bot.drive(k, k.track)
			k.steer = bot.steer
			k.throttle = bot.throttle
			k.brake = bot.brake
		knocks[0] = 0
		var before := func() -> void:
			for q in field:
				if q.ai and q.ai.starting:
					worst[0] = maxf(worst[0], absf(q.body.solver.track_n - lane[q.id]))
		await run(7.0, slow, before)
		ok(worst[0] < 0.45, tr.title + ": every rival keeps its grid lane to turn 1", "%.2f m off at most" % worst[0])
		ok(field.filter(func(q): return q.ai and q.ai.starting).size() < 9, "and starts to merge there")
		await run(30.0, slow)
		ok(knocks[0] <= 3, "few knocks around a slow player", "%d in 37 s" % knocks[0])
		# The player stops on the racing line.
		knocks[0] = 0
		await run(12.0, func(k: KartPhysicsSolver) -> void:
			k.throttle = 0.0
			k.brake = 0.3, func() -> void: dir.tick(1.0 / 60))
		ok(knocks[0] <= 3, "and around a parked one", "%d in 12 s" % knocks[0])
		var seen := {}
		for q in field:
			if q.ai: seen[[q.ai.pace, q.ai.skill, q.ai.nerve]] = true
		ok(seen.size() == 9, "nine different drivers")
		dir.queue_free()
		for q in field: q.queue_free()
		hall.queue_free()
		world.queue_free()
		await process_frame

	var l := LookAround.new()
	var hold := func(v: Vector2) -> float:
		for i in 60: l.step(v, 1.0 / 60)
		return rad_to_deg(l.turn())
	ok(hold.call(Vector2(0.1, 0.1)) == 0.0, "a resting stick does not move the view")
	var pan: float = hold.call(Vector2(0.45, 0))
	ok(pan > 10 and pan < 30, "a light push pans", "%.0f degrees" % pan)
	ok(absf(hold.call(Vector2(1, 0)) - 78) < 1 and absf(hold.call(Vector2(-1, 0)) + 78) < 1, "a firm one snaps left or right")
	ok(absf(hold.call(Vector2(0.2, 0.95)) - 180) < 0.1, "down is the rear view")
	l.step(Vector2.ZERO, 1.0 / 60)
	ok(l.turn() == 0.0, "and letting go comes straight back")
	print("%d failed" % fails)
	quit(1 if fails else 0)
