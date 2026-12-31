class_name RaceDirector
extends Node
## Race control. Watches every contact and every kart: gives incident points to whoever runs into the
## back of someone, slows a kart that collects three, takes stranded or wrong-way karts out of contact
## until it is safe, and puts out local yellows. Stops the race when the track is blocked, orders karts to pull
## over, and ends the race after its laps. FlagControl shows all this with flags. Rivals and screens listen to it.

signal yellow_flag_zone(from: float, to: float)        # metres round the lap
signal alert(title: String, detail: String, seconds: float, who: Racer)
signal logged(line: String)

const HIT_LEAST := 180.0         # N s
const CLOSING := 3.5             # m/s
const STRIKES := 3
const CUT := 4.0                 # seconds at half torque
const GHOST_LEAST := 3.0
const BLOCKED := 4               # this many karts standing within BLOCK metres stop the race
const BLOCK := 16.0
const RED_LEAST := 4.0
const PATIENCE := 8.0            # seconds until the course is put back although somebody still drives
const SPACE := 5.0               # metres between karts when they line up after a time out
const DAMAGE := 700.0            # N s into a wall that can break something
const DAMAGED := 3               # such hits before a kart has to be looked at
const SERVE := 3.0               # seconds to stand still when ordered off
const ZONE_BEHIND := 18.0
const ZONE_AHEAD := 6.0

class Note:
	var points := 0
	var cut := 0.0               # seconds of speed cut left
	var ghost := 0.0             # seconds spent ghosted, 0 when solid
	var sideways := 0.0
	var pile := 0.0
	var wrong := 0.0
	var stopped := 0.0
	var flagged := false
	var cuts := 0                # speed cuts so far; every second one is a black flag
	var knocks := 0              # hard hits on walls since the last repair
	var order := ""              # "black" or "mechanical": has to pull over
	var told := INF              # progress when it was first shown the flag
	var serving := false
	var stood := 0.0
	var laps := -1

var field: Array[Racer] = []
var notes := {}                  # Racer -> Note
var zones: Array[Vector2] = []   # from, to; may run past the line
var log: Array[String] = []
var clock := 0.0
var laps := 0                    # length of the race, 0 for no end
var strict := true               # damaged karts have to pull over; not when nobody is racing
var no_flags := false            # drifting: nobody waves anything
var finished: Array[Racer] = []
var won := 0.0                   # when the winner crossed the line
var times := {}                  # Racer -> time at the finish
var red := 0.0                   # seconds the race has been stopped, 0 when it is on
var time_out := false            # stopped because the barriers are no longer where they belong
var ready_to_mend := false       # and everybody has stopped
var _pairs := {}                 # rear-end pairs already counted, with the time

func watch(list: Array[Racer]) -> void:
	field = list
	for q in list:
		if not notes.has(q):
			notes[q] = Note.new()
			q.body.kart_collision.connect(_on_hit.bind(q))
			q.body.barrier_impact.connect(_on_wall.bind(q))
	for q in notes.keys():
		if not list.has(q):
			notes.erase(q)

func reset() -> void:
	for q in notes:
		_solid(q)
		notes[q] = Note.new()
		q.body.solver.torque_limit = 1.0
		if q.ai: q.ai.free_to_race()
	finished.clear()
	times.clear()
	won = 0.0
	red = 0.0
	time_out = false
	ready_to_mend = false
	zones.clear()
	log.clear()
	_pairs.clear()
	clock = 0.0

## Before the racers it watches are freed.
func forget() -> void:
	reset()
	notes.clear()

func note(q: Racer) -> Note:
	return notes[q]

func _say(line: String) -> void:
	log.push_front("%d:%04.1f  %s" % [int(clock / 60), fmod(clock, 60.0), line])
	if log.size() > 60: log.pop_back()
	logged.emit(line)

func _racer_of(b: Node3D) -> Racer:
	for q in field:
		if q.body == b: return q
	return null

func _on_hit(impulse: float, _slide: float, local: Vector3, other: Node3D, q: Racer) -> void:
	if impulse < HIT_LEAST or q.body.ghost:
		return
	var o := _racer_of(other)
	if o == null:
		return
	# q's front bumper into o's rear, going clearly faster.
	var world := q.body.global_transform * Vector3(-local.z, local.y, local.x)
	var there := o.body.global_transform.affine_inverse() * world
	var closing := (q.body.before() - o.body.before()).dot(q.body.global_basis.x)
	if local.z >= -0.5 or -there.x <= 0.5 or closing <= CLOSING:
		return
	var key := "%d>%d" % [q.id, o.id]
	if clock - float(_pairs.get(key, -9.0)) < 1.5:
		return
	_pairs[key] = clock
	fault(q, o)

func fault(q: Racer, o: Racer) -> void:
	var n: Note = notes[q]
	if n.cut > 0.0:
		return
	n.points += 1
	_say("%s hit %s from behind (%d/%d)" % [q.title, o.title, n.points, STRIKES])
	if n.points >= STRIKES:
		n.points = 0
		n.cut = CUT
		q.body.solver.torque_limit = 0.5
		_say("%s: speed cut, %d s at half power" % [q.title, int(CUT)])
		alert.emit("Speed cut", "Three hits from behind. Half power", CUT, q)
		n.cuts += 1
		if n.cuts % 2 == 0:
			give_order(q, "black")
	else:
		alert.emit("Contact warning %d of %d" % [n.points, STRIKES], "You hit %s from behind" % o.title, 0.0, q)

func _on_wall(impulse: float, _slide: float, _what: String, _at: Vector3, _n: Vector3, q: Racer) -> void:
	if impulse < DAMAGE or red > 0.0 or not strict:
		return
	var n: Note = notes[q]
	n.knocks += 1
	if n.knocks >= DAMAGED:
		n.knocks = 0
		give_order(q, "mechanical")

## Black or mechanical flag: pull over, stand still for a moment, carry on. There are no pits here.
func give_order(q: Racer, what: String) -> void:
	var n: Note = notes[q]
	if n.order != "" or finished.has(q):
		return
	n.order = what
	n.told = INF
	n.stood = 0.0
	n.serving = false
	_say("%s flag for %s: %s" % [what.capitalize(), q.title, "too many hits from behind" if what == "black" else "damage"])

## It has been shown its flag.
func told(q: Racer) -> void:
	var n: Note = notes[q]
	if n.order == "" or n.told < INF:
		return
	n.told = q.progress()
	if q.ai: q.ai.pull_over = true
	alert.emit("Black flag" if n.order == "black" else "Mechanical flag", "Pull over and stop for %d seconds" % int(SERVE), 0.0, q)

func _serve(q: Racer, n: Note, dt: float) -> void:
	var k := q.body.solver
	if n.order == "" or n.told == INF:
		return
	if not n.serving:
		if k.speed() < 1.5:
			n.serving = true
			ghost(q, "")
		elif q.progress() - n.told > q.track.n and k.torque_limit == 1.0:
			k.torque_limit = 0.5
			_say("%s ignored the flag: half power until it stops" % q.title)
		return
	n.stood = n.stood + dt if k.speed() < 0.8 else 0.0
	if k.speed() > 4.0:
		n.serving = false                # drove off too soon: has to stop again
		return
	if n.stood >= SERVE:
		_say("%s may carry on" % q.title)
		n.order = ""
		n.serving = false
		n.told = INF
		if n.cut <= 0.0: k.torque_limit = 1.0
		if q.ai: q.ai.pull_over = false
		alert.emit("Carry on", "You are free to go", 0.0, q)

## True while the leader is on the last lap.
func last_lap() -> bool:
	return laps > 1 and finished.is_empty() and field.any(func(q: Racer) -> bool: return q.laps == laps - 1)

## The first to do all the laps wins. After that everyone is done the next time they reach the line.
func _line(q: Racer, n: Note) -> void:
	var over := q.laps > n.laps
	n.laps = maxi(n.laps, q.laps)
	if laps <= 0 or not over or finished.has(q) or q.laps < laps and (finished.is_empty() or q.laps < 1):
		return
	if finished.is_empty():
		won = clock
	finished.append(q)
	times[q] = clock
	if q.ai:
		q.ai.cool_down = true
		q.ai.pull_over = false
		q.ai.let_by = null
	n.order = ""
	_say("%s %s %s" % [q.title, "finish" if q.title == "You" else "finishes", place_text(finished.size())])
	if field.size() > 1:
		alert.emit("Race over", "You finished %s of %d" % [place_text(finished.size()), field.size()], 0.0, q)
	else:
		alert.emit("Finished", "%d lap%s done" % [laps, "" if laps == 1 else "s"], 0.0, q)

static func place_text(p: int) -> String:
	return "%d%s" % [p, "th" if p % 100 in [11, 12, 13] else {1: "st", 2: "nd", 3: "rd"}.get(p % 10, "th")]

## The track is blocked: everybody stops, whoever stands in the way is taken out of contact, and off again.
func _red(dt: float) -> void:
	red += dt
	var still := field.all(func(q: Racer) -> bool: return q.body.solver.speed() < 0.8)
	if time_out:
		# Nobody goes on until the course is back: whoever runs the race sees to that and calls resume().
		ready_to_mend = red > RED_LEAST and still or red > PATIENCE
		return
	if red > RED_LEAST and still or red > 14.0:
		red = 0.0
		for q in field:
			var n: Note = notes[q]
			n.stopped = 0.0
			n.sideways = 0.0
			n.pile = 0.0
			ghost(q, "")
			if q.ai: q.ai.stop_now = false
		_say("Green: the race is on again")

func stop_race(why: String) -> void:
	if red > 0.0:
		return
	red = 0.001
	zones.clear()
	_say("Red flag: " + why)

## The barriers have been shoved onto the track, or too far out of place. at: a sample of the lap.
func call_time_out(at: int) -> void:
	if time_out:
		return
	red = 0.0
	stop_race("time out, barriers out of place at turn %d" % turn_at(at))
	time_out = true
	ready_to_mend = false
	alert.emit("Time out", "Barriers out of place at turn %d. Stop safely" % turn_at(at), 0.0, field[0])

## The course is as new. Everybody goes back on the racing line about where they were, in the same order, with
## room between them, and starts again from standing.
func line_up() -> void:
	var list := field.duplicate()
	list.sort_custom(func(a: Racer, b: Racer) -> bool: return a.at() > b.at())
	# From the one with the most room in front.
	var lap := list[0].track.length as float
	var first := 0
	var most := -1.0
	for i in list.size():
		var g := lap if list.size() == 1 else wrapf(list[i - 1].at() - list[i].at(), 0.0, lap)
		if g > most:
			most = g
			first = i
	var last := INF
	for i in list.size():
		var q: Racer = list[(first + i) % list.size()]
		var at := q.at()
		if last < INF:
			at = last - maxf(wrapf(last - at, 0.0, lap), SPACE)
		last = at
		_solid(q)
		var by := wrapf(q.at() - at, 0.0, lap)
		q.respot(-by if by < lap - 1.0 else 0.0)
		var n: Note = notes[q]
		n.stopped = 0.0
		n.sideways = 0.0
		n.pile = 0.0
		n.wrong = 0.0
		if q.ai: q.ai.stop_now = false

func resume() -> void:
	red = 0.0
	time_out = false
	ready_to_mend = false
	_say("Green: the course is back, the race is on again")

func tick(dt: float) -> void:
	if not time_out: clock += dt
	if red > 0.0:
		_red(dt)
		for q in field: _line(q, notes[q])
		return
	var old := zones.size()
	zones.clear()
	for q in field:
		var n: Note = notes[q]
		var k := q.body.solver
		var t := q.track
		var sp := k.speed()
		if n.cut > 0.0:
			n.cut -= dt
			if n.cut <= 0.0:
				n.cut = 0.0
				k.torque_limit = 1.0
				_say("%s: full power again" % q.title)
		_line(q, n)
		_serve(q, n, dt)
		if n.serving:
			continue
		var facing := cos(k.yaw - t.heading(k.track_i))
		n.sideways = n.sideways + dt if absf(facing) < 0.5 and sp < 1.0 else 0.0
		n.wrong = n.wrong + dt if facing < -0.35 else 0.0
		var near := 0
		for o in field:
			if not o.body.ghost and o.body.solver.speed() < 2.0 and Vector2(o.body.solver.px - k.px, o.body.solver.py - k.py).length() < 3.0:
				near += 1
		n.pile = n.pile + dt if sp < 2.0 and near >= 3 else 0.0
		if q.body.ghost:
			n.ghost += dt
			if n.ghost > GHOST_LEAST and sp > 4.0 and facing > 0.0 and _clear(q):
				_solid(q)
				_say("%s back in the race" % q.title)
		elif field.size() == 1:
			pass                             # nobody there to get in the way of
		elif n.sideways > 2.0:
			ghost(q, "stranded sideways")
		elif n.pile > 1.5:
			ghost(q, "in a pile-up")
		elif n.wrong > 1.2:
			ghost(q, "going the wrong way")
		# A kart standing on the track gets a yellow behind it.
		n.stopped = n.stopped + dt if sp < 1.0 else 0.0
		if n.stopped > 1.0 and not no_flags:
			zones.append(Vector2(q.at() - ZONE_BEHIND, q.at() + ZONE_AHEAD))
			if not n.flagged:
				n.flagged = true
				_say("Yellow for %s, turn %d" % [q.title, _turn(q)])
				yellow_flag_zone.emit(zones[-1].x, zones[-1].y)
		else:
			n.flagged = false
	var halted := field.filter(func(q: Racer) -> bool: return notes[q].stopped > 1.0 and not q.body.ghost)
	for q: Racer in halted:
		if halted.filter(func(o: Racer) -> bool: return absf(wrapf(o.at() - q.at(), -q.track.length / 2.0, q.track.length / 2.0)) < BLOCK / 2.0).size() >= BLOCKED:
			stop_race("track blocked at turn %d" % _turn(q))
			break
	for q in field:
		if q.ai:
			q.ai.yellow = in_yellow(q)
	if old > 0 and zones.is_empty():
		_say("Track clear")

## True for a kart inside any zone but its own.
func in_yellow(q: Racer) -> bool:
	var l := q.track.n * q.track.ds
	for z in zones:
		var d := wrapf(q.at() - z.x, 0.0, l)
		if d < z.y - z.x and note(q).stopped <= 1.0:
			return true
	return false

func _turn(q: Racer) -> int:
	return turn_at(q.body.solver.track_i)

func turn_at(i: int) -> int:
	var tr := field[0].track
	var best := 1
	var bd := 1 << 30
	for t in tr.turns:
		var d := absi(posmod(int(t.mid) - i + tr.n / 2, tr.n) - tr.n / 2)
		if d < bd:
			bd = d
			best = int(t.n)
	return best

## Out of contact with other karts; walls and floor still count. The kart's own layer goes too, or
## others would go on hitting it.
func ghost(q: Racer, why: String) -> void:
	if q.body.ghost:
		notes[q].ghost = 0.0
		return
	q.body.ghost = true
	q.body.collision_mask &= ~KartContactSolver.LAYER_KART
	q.body.collision_layer = 0
	q.view.set_ghost(true)
	notes[q].ghost = 0.0
	if why != "":
		_say("%s ghosted: %s" % [q.title, why])

func _solid(q: Racer) -> void:
	if not q.body.ghost:
		return
	q.body.ghost = false
	q.body.collision_mask |= KartContactSolver.LAYER_KART
	q.body.collision_layer = KartContactSolver.LAYER_KART
	q.view.set_ghost(false)
	notes[q].ghost = 0.0

func _clear(q: Racer) -> bool:
	var p := PhysicsShapeQueryParameters3D.new()
	for c in q.body.get_children():
		if c is CollisionShape3D: p.shape = c.shape
	p.transform = q.body.global_transform
	p.margin = 0.15
	p.collision_mask = KartContactSolver.LAYER_KART
	p.exclude = [q.body.get_rid()]
	if not q.body.get_world_3d().direct_space_state.intersect_shape(p, 1).is_empty():
		return false
	# Another ghost in the same place has no layer to be found on.
	for o in field:
		if o != q and o.body.ghost and o.body.global_position.distance_to(q.body.global_position) < 2.2:
			return false
	return true
