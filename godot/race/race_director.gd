class_name RaceDirector
extends Node
## Race control. Watches every contact and every kart: gives incident points to whoever runs into the
## back of someone, slows a kart that collects three, takes stranded or wrong-way karts out of contact
## until it is safe, and puts out local yellows. Rivals and screens listen to it.

signal yellow_flag_zone(from: float, to: float)        # metres round the lap
signal alert(title: String, detail: String, seconds: float, who: Racer)
signal logged(line: String)

const HIT_LEAST := 180.0         # N s
const CLOSING := 3.5             # m/s
const STRIKES := 3
const CUT := 4.0                 # seconds at half torque
const GHOST_LEAST := 3.0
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

var field: Array[Racer] = []
var notes := {}                  # Racer -> Note
var zones: Array[Vector2] = []   # from, to; may run past the line
var log: Array[String] = []
var clock := 0.0
var _pairs := {}                 # rear-end pairs already counted, with the time

func watch(list: Array[Racer]) -> void:
	field = list
	for q in list:
		if not notes.has(q):
			notes[q] = Note.new()
			q.body.kart_collision.connect(_on_hit.bind(q))
	for q in notes.keys():
		if not list.has(q):
			notes.erase(q)

func reset() -> void:
	for q in notes:
		_solid(q)
		notes[q] = Note.new()
		q.body.solver.torque_limit = 1.0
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
	else:
		alert.emit("Contact warning %d of %d" % [n.points, STRIKES], "You hit %s from behind" % o.title, 0.0, q)

func tick(dt: float) -> void:
	clock += dt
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
		elif n.sideways > 2.0:
			ghost(q, "stranded sideways")
		elif n.pile > 1.5:
			ghost(q, "in a pile-up")
		elif n.wrong > 1.2:
			ghost(q, "going the wrong way")
		# A kart standing on the track gets a yellow behind it.
		n.stopped = n.stopped + dt if sp < 1.0 else 0.0
		if n.stopped > 1.0:
			zones.append(Vector2(q.at() - ZONE_BEHIND, q.at() + ZONE_AHEAD))
			if not n.flagged:
				n.flagged = true
				_say("Yellow for %s, turn %d" % [q.title, _turn(q)])
				yellow_flag_zone.emit(zones[-1].x, zones[-1].y)
		else:
			n.flagged = false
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
	var best := 1
	var bd := 1 << 30
	for t in q.track.turns:
		var d := absi(posmod(int(t.mid) - q.body.solver.track_i + q.track.n / 2, q.track.n) - q.track.n / 2)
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
