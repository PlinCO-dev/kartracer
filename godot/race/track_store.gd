class_name TrackStore
## Every track there is, in the order of the menu: the two with halls of their own, the other ones of the
## original game, then those the player built, saved on this device.

const FILES := [["Indoor 350", "indoor350", "Indoor, 350 m"], ["Home Twelve", "home12", "Indoor, 313 m"]]      # name, data file, note
const HOUSE := [
	{"name": "Cadet Bean", "note": "Short and wide, ideal for first laps", "w": 7.5, "f": 0.5, "props": [],
		"pts": [[22, 13, 9], [22, -13, 9], [4, -13, 8], [-2, -4, 8], [-10, -13, 7], [-24, -13, 9], [-24, 13, 9]]},
	{"name": "The Zipper", "note": "Hairpin after hairpin, all about exits", "w": 6.5, "f": 0.5, "props": [],
		"pts": [[38, 24, 6], [38, 12, 6], [-14, 12, 6], [-14, 0, 6], [30, 0, 6], [30, -12, 6], [-14, -12, 6], [-14, -24, 6], [-34, -24, 8], [-26, -6, 14], [-34, 8, 12], [-30, 24, 8]]},
	{"name": "Long Haul", "note": "Big straights for the fast karts", "w": 8.0, "f": 0.35, "props": [],
		"pts": [[58, 28, 12], [58, 4, 9], [30, 4, 9], [30, -10, 9], [58, -14, 9], [56, -32, 10], [8, -32, 14], [-8, -18, 12], [-26, -32, 12], [-58, -32, 14], [-58, 28, 16]]},
	{"name": "Drift Bowl", "note": "Open sweepers made for sliding", "w": 9.5, "f": 0.5, "props": [],
		"pts": [[34, 20, 15], [34, -20, 15], [8, -20, 13], [0, 0, 11], [-10, -20, 13], [-36, -20, 15], [-36, 20, 15]]},
	{"name": "Parkland", "note": "Outdoor asphalt, fast and flowing", "env": "out", "w": 9.0, "f": 0.4, "props": [],
		"pts": [[118, 62, 20], [128, 30, 16], [92, 14, 14], [104, -18, 15], [138, -34, 15], [122, -72, 20], [58, -76, 26], [40, -40, 15], [6, -34, 14], [-2, -72, 18], [-62, -78, 24], [-92, -44, 18], [-60, -18, 13], [-22, -8, 13], [-24, 16, 12], [-66, 14, 14], [-104, 0, 16], [-128, 34, 20], [-104, 62, 20]]},
	{"name": "Millbrook", "note": "Outdoor club circuit, hairpins and a long run", "env": "out", "w": 8.5, "f": 0.45, "props": [],
		"pts": [[84, 44, 15], [84, 12, 13], [50, 6, 12], [48, -20, 12], [84, -26, 13], [80, -54, 14], [18, -54, 16], [8, -22, 13], [-22, -20, 12], [-30, -52, 14], [-80, -52, 17], [-84, -12, 15], [-46, 2, 13], [-50, 18, 9], [-86, 18, 11], [-86, 44, 12]]},
]
const MOST := 24                 # tracks saved
static var _mine: Array = []
static var _read := false
static var _maps := {}
static var _ready_made := {}     # id -> TrackData, the last few

static func mine() -> Array:
	if not _read:
		_read = true
		_mine = []
		var l: Variant = Keep.read_all("tracks").get("tracks")
		for d: Variant in (l if l is Array else []):
			var c := TrackMaker.clean(d)
			if c and TrackMaker.shape(c).problems.is_empty(): _mine.append(c)
	return _mine

static func first_mine() -> int:
	return FILES.size() + HOUSE.size()

static func count() -> int:
	return first_mine() + mine().size()

static func name_of(i: int) -> String:
	return FILES[i][0] if i < FILES.size() else drawing(i).name

static func note_of(i: int) -> String:
	if i < FILES.size(): return FILES[i][2]
	var d := drawing(i)
	return "%d m. %s" % [roundi(TrackMaker.shape(d).length), HOUSE[i - FILES.size()].note if i < first_mine() else "Outdoors, built by you" if d.env == "out" else "Built by you"]

static func id_of(i: int) -> String:
	return FILES[i][1] if i < FILES.size() else TrackMaker.id_of(drawing(i))

## Where the track with this id is in the list, -1 if it is not.
static func find(id: String) -> int:
	for i in count():
		if id_of(i) == id: return i
	return -1

## The middle of the road, to draw a small map of.
static func outline(i: int) -> PackedVector2Array:
	var id := id_of(i)
	if not _maps.has(id):
		var t := open(i) if i < FILES.size() else TrackMaker.shape(drawing(i))
		_maps[id] = line_of(t)
	return _maps[id]

static func line_of(t: TrackData) -> PackedVector2Array:
	var p := PackedVector2Array()
	for q in range(0, t.n, 2): p.append(Vector2(t.x[q], t.y[q]))
	p.append(p[0])
	return p

## What a track was made from, {} for the first two.
static func drawing(i: int) -> Dictionary:
	if i < FILES.size(): return {}
	if i >= first_mine(): return mine()[i - first_mine()]
	return TrackMaker.clean(HOUSE[i - FILES.size()])

static func open(i: int) -> TrackData:
	return TrackData.load_file("res://assets/%s.json" % FILES[i][1]) if i < FILES.size() else make(drawing(i))

## Working out the racing line takes a moment, so the last few are kept.
static func make(d: Dictionary) -> TrackData:
	var id := TrackMaker.id_of(d)
	var t: TrackData = _ready_made.get(id)
	if t == null:
		t = TrackMaker.shape(d)
		TrackMaker.finish(t)
		if _ready_made.size() > 3: _ready_made.erase(_ready_made.keys()[0])
		_ready_made[id] = t
	t.title = d.name
	return t

## Saves a drawing, in place of number `over` if that is one of the player's own. Returns its number, -1 if full.
static func save(d: Dictionary, over := -1) -> int:
	var i := over - first_mine()
	var c := TrackMaker.clean(d.duplicate(true))
	if i >= 0 and i < mine().size():
		_mine[i] = c
	elif mine().size() < MOST:
		_mine.append(c)
		i = _mine.size() - 1
	else:
		return -1
	Keep.write_all("tracks", {"tracks": _mine})
	return first_mine() + i

static func remove(i: int) -> void:
	mine().remove_at(i - first_mine())
	Keep.write_all("tracks", {"tracks": _mine})
