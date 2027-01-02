class_name LapBook
## The laps worth keeping: the player's best on each track, saved on this device, and the perfect laps that come
## with the game.

const MOST := 12                 # saved laps; the one not beaten for longest goes first
static var _perfect := {}

## What a lap time depends on. feel: the dials.
static func key(track: String, kart: int, floor: int, feel: Dictionary) -> String:
	return "%s %d %d %s %s %s" % [track, kart, floor, feel.steering, feel.grip, feel.power]

static func _saved() -> Array:
	var l: Variant = Keep.read_all("laps").get("laps")
	return l if l is Array else []

## null without one.
static func best(k: String) -> LapTape:
	for d: Variant in _saved():
		if d is Dictionary and d.get("key") == k:
			return LapTape.unpack(d)
	return null

static func keep(k: String, lap: LapTape) -> void:
	var list := _saved().filter(func(d: Variant) -> bool: return d is Dictionary and d.get("key") != k)
	var d := lap.pack()
	d.key = k
	list.append(d)
	Keep.write_all("laps", {"laps": list.slice(-MOST)})

## Driven by tools/perfect_lap.gd with the average setup. For a track somebody built it is the racing line, driven at
## the speeds worked out for the kart, which the track must have been fitted to.
static func perfect(t: TrackData, kart: int, floor: int) -> LapTape:
	var k := "%s %d %d" % [t.id, kart, floor]
	if not _perfect.has(k):
		var all: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/perfect.json"))
		if not all.has(t.id): return TrackLine.tape(t, KartSpecs.all()[kart])
		_perfect[k] = LapTape.unpack(all[t.id][kart][mini(floor, all[t.id][kart].size() - 1)])
	return _perfect[k]

## setup: one of KartSetupResource.FILES.
## Runs with other dials are kept apart.
static func drift_key(track: String, setup: String, laps: int, grip := 100, power := 100, angle := 50) -> String:
	return "%s %s %d" % [track, setup, laps] + ("" if grip == 100 and power == 100 and angle == 50 else " %d %d %d" % [grip, power, angle])

static func drift_best(k: String) -> int:
	var v: Variant = Keep.read_all("drift").get(k)
	return int(v) if v is float or v is int else 0

static func keep_drift(k: String, points: int) -> void:
	var d := Keep.read_all("drift")
	d[k] = points
	Keep.write_all("drift", d)
