class_name DriverCard
## Who the player is on the track: name, number and colours. Kept between visits.

const BODY := [["Blue", Color(0.094, 0.408, 0.871)], ["Red", Color("#c8202a")], ["Orange", Color("#f08a12")], ["Yellow", Color("#e3b505")],
		["Green", Color("#1f9d55")], ["Teal", Color("#12a5b8")], ["Purple", Color("#7a3fc4")], ["Pink", Color("#d4327a")], ["White", Color("#e9e9e4")], ["Charcoal", Color("#4a4d55")]]
const LINE := [["Yellow", Color(0.91, 0.894, 0.118)], ["White", Color("#f2f2ee")], ["Black", Color("#1a1b1e")], ["Red", Color("#d2343c")], ["Orange", Color("#f0560f")],
		["Green", Color("#1f9d55")], ["Turquoise", Color("#35d0c8")], ["Blue", Color("#1f5fd1")], ["Purple", Color("#7b35c9")], ["Pink", Color("#e0508d")]]
## The first one takes the colour of the kart.
const HELMET := [["Like the kart", Color.TRANSPARENT], ["Blue", Color("#1f49b8")], ["Yellow", Color("#f0d312")], ["White", Color("#e9e7e0")], ["Red", Color("#c2202c")],
		["Black", Color("#15161a")], ["Green", Color("#13935a")], ["Orange", Color("#ef7d14")], ["Purple", Color("#7b35c9")]]
const COLOURS := {"body": BODY, "line": LINE, "helmet": HELMET}
const LONGEST := 14
const NUMBER := 51
var name := ""                 # "" goes by "You"
var number := NUMBER
var pick := {"body": 0, "line": 0, "helmet": 0}

func called() -> String:
	return name if name else "You"

func color(part: String) -> Color:
	if part == "helmet" and pick.helmet == 0: return color("body")
	return COLOURS[part][pick[part]][1]

## Only what the game's type can write, without a space at either end or two in a row.
static func tidy(what: String) -> String:
	var s := ""
	for c in what:
		if takes(c) and not (c == " " and (s == "" or s.ends_with(" "))): s += c
	return s.left(LONGEST).strip_edges()

static func takes(c: String) -> bool:
	return c.length() == 1 and c.unicode_at(0) >= 32 and RaceStyle.f7.has_char(c.unicode_at(0))

func read() -> void:
	var d := Keep.read_all("driver")
	name = tidy(str(d.get("name", "")))
	number = clampi(int(d.get("number", NUMBER)), 1, 99)
	for q: String in pick:
		pick[q] = clampi(int(d.get(q, 0)), 0, COLOURS[q].size() - 1)

func write() -> void:
	Keep.write_all("driver", {"name": name, "number": number, "body": pick.body, "line": pick.line, "helmet": pick.helmet})
