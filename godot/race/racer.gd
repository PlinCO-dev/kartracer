class_name Racer
extends Node3D
## One entry in the heat: physics body, model, driver and timing.

const FIELD := [
	["You", 51, Color(0.094, 0.408, 0.871), Color(0.91, 0.894, 0.118)],
	["Rook", 7, Color("#c8202a"), Color("#f2f2ee")],
	["Juno", 22, Color("#f08a12"), Color("#1a1b1e")],
	["Pike", 18, Color("#1f9d55"), Color("#f0d312")],
	["Vale", 34, Color("#7a3fc4"), Color("#35d0c8")],
	["Moss", 63, Color("#e9e9e4"), Color("#d2343c")],
	["Wren", 9, Color("#12a5b8"), Color("#f08a12")],
	["Dane", 45, Color("#d4327a"), Color("#f2f2ee")],
	["Ivy", 72, Color("#6f8f1c"), Color("#f2f2ee")],
	["Cole", 88, Color("#4a4d55"), Color("#f0560f")],
]
var id := 0
var title := ""
var number := 0
var color := Color.WHITE
var track: TrackData
var body := KartContactSolver.new()
var view := KartView.new()
var ai: AiDriver                         # null for the player
# Timing.
var laps := -1                           # -1 until the line is first crossed
var lap := 0.0
var last := 0.0
var best := 0.0
var sector := 0
var splits := [0.0, 0.0, 0.0]            # this lap
var best_splits := [0.0, 0.0, 0.0]
var marks := [0, 0, 0]                   # 0 none, 1 no improvement, 2 personal best, 3 best of all
var trace := PackedFloat32Array()        # time at each sample this lap
var best_trace := PackedFloat32Array()
var versus := PackedFloat32Array()       # the lap the difference is shown against, if not the best one
var versus_time := 0.0
var valid := true
var _prev := 0
var _far := 0
var _far_frame := 0

func setup(n: int, t: TrackData, kind: int) -> void:
	id = n
	track = t
	title = FIELD[n][0]
	add_child(body)
	body.setup(KartSpecs.all()[kind], t)
	add_child(view)
	view.build(kind)
	view.follow(body)
	dress(DriverCard.new())
	trace.resize(t.n)
	if n > 0:
		ai = AiDriver.new()
		ai.me = self
		ai.know(title)
		ai.recovery = AiWallRecovery.new()
		ai.recovery.setup(body)
		view.first_person(false)

## Name, number and colours. A rival who would share the player's number or colour takes the one left free.
func dress(card: DriverCard) -> void:
	var f: Array = FIELD[id]
	if id == 0:
		title = card.called()
		number = card.number
		color = card.color("body")
		view.set_team(color, card.color("line"), number, card.color("helmet"))
		return
	var free: Array = FIELD[0]
	number = free[1] if f[1] == card.number else f[1]
	var same: bool = f[2].is_equal_approx(card.color("body"))
	color = free[2] if same else f[2]
	view.set_team(color, free[3] if same else f[3], number)

## Metres round the lap from the line.
func at() -> float:
	return body.solver.track_i * track.ds

## Race distance in samples, for the running order.
func progress() -> float:
	var k := body.solver
	return laps * track.n + track.distance(k.px, k.py, k.track_i) / track.ds

func grid(slot: int) -> void:
	var i := track.n - 10 - slot * 5
	var o := 1.35 * (1.0 if slot % 2 else -1.0)
	put(i, o)
	if ai:
		ai.line_up(o)
	laps = -1
	lap = 0.0
	last = 0.0
	best = 0.0
	_far = 0
	valid = false
	marks = [0, 0, 0]
	best_splits = [0.0, 0.0, 0.0]
	best_trace = PackedFloat32Array()
	versus = PackedFloat32Array()
	versus_time = 0.0

func put(i: int, o: float) -> void:
	i = posmod(i, track.n)
	body.place(track.x[i] - track.ty[i] * o, track.y[i] + track.tx[i] * o, track.heading(i))
	_prev = i

## Back on the racing line, standing still. This lap won't count.
func rescue() -> void:
	var i := body.solver.track_i
	put(i, track.line_o[i])
	valid = false

## Back on the racing line, standing still, by metres back from here. Over the line is a lap less, for it comes
## again. This lap won't count.
func respot(by: float) -> void:
	var i := body.solver.track_i + roundi(by / track.ds)
	if i < 0: laps -= 1
	i = posmod(i, track.n)
	put(i, track.line_o[i])
	_far = -track.n
	valid = false

## best_of: best sectors of the whole field, updated in place. True when a lap is completed.
func tick(dt: float, best_of: Array) -> bool:
	var i := body.solver.track_i
	var d := i - _prev
	if d < -track.n / 2: d += track.n
	if d > track.n / 2: d -= track.n
	lap += dt
	var done := false
	if d > 0:
		for q in d:
			trace[(_prev + 1 + q) % track.n] = lap
	_far += d
	var s := mini(i * 3 / track.n, 2)
	if _prev > track.n * 0.8 and i < track.n * 0.2:
		laps += 1
		if laps > 0 and valid and _far >= track.n * 0.95:
			_split(2, best_of)
			last = lap
			if best == 0.0 or lap < best:
				best = lap
				best_trace = trace.duplicate()
			done = true
		lap = 0.0
		_far = 0
		valid = true
		sector = 0
		splits = [0.0, 0.0, 0.0]
	elif _prev < track.n * 0.2 and i > track.n * 0.8:
		laps -= 1                          # backwards over the line
		_far = -track.n
	elif s == sector + 1:
		_split(sector, best_of)
		sector = s
	_prev = i
	return done

func _split(s: int, best_of: Array) -> void:
	var before := 0.0
	for q in s: before += splits[q]
	var t := lap - before
	splits[s] = t
	if not valid:
		return
	marks[s] = 1
	if best_splits[s] == 0.0 or t < best_splits[s]:
		best_splits[s] = t
		marks[s] = 2
	if best_of[s] == 0.0 or t < best_of[s]:
		best_of[s] = t
		marks[s] = 3

## Seconds up or down on the best lap, or on `versus`, at this point on the track. INF without one.
func delta() -> float:
	var ref := best_trace if versus.is_empty() else versus
	if ref.is_empty() or not valid or laps < 0:
		return INF
	return lap - ref[body.solver.track_i]

func pose(dt: float, cam_at: Vector3, look: float) -> void:
	var k := body.solver
	k.alpha = Engine.get_physics_interpolation_fraction()
	if ai:
		var d := Vector2(cam_at.x - k.px, cam_at.z - k.py).length()
		_far_frame += 1
		if d > 13.0 or (d > 6.0 and (_far_frame + id) % 2):
			view.pose_far(k)
			return
	view.pose(k, dt, look)
