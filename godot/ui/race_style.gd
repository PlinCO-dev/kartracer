class_name RaceStyle
## Colours, type and small drawing helpers shared by the race control screens.

const BG := Color(0.059, 0.090, 0.165, 0.80)      # #0F172A
const LINE := Color(1, 1, 1, 0.10)
const INK := Color("#f1f5f9")
const DIM := Color(0.80, 0.85, 0.92, 0.72)
const AMBER := Color("#fbbf24")
const GREEN := Color("#34d399")
const PURPLE := Color("#c084fc")
const CYAN := Color("#22d3ee")
const RED := Color("#f87171")
const MARK := [Color(1, 1, 1, 0.16), Color("#facc15"), GREEN, PURPLE]   # none, slower, own best, best of all
static var f5: Font = load("res://assets/saira-condensed-latin-600-normal.woff2")
static var f7: Font = load("res://assets/saira-condensed-latin-700-normal.woff2")
static var f9: Font = load("res://assets/saira-condensed-latin-900-normal.woff2")

static func scale_of(c: Control) -> float:
	return clampf(c.get_viewport_rect().size.y / 720.0, 0.72, 1.5)

static func txt(c: CanvasItem, f: Font, s: String, at: Vector2, fs: int, col := INK, al := 0) -> void:
	var w := f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	at.x -= w * [0.0, 0.5, 1.0][al]
	c.draw_string(f, at, s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)

## What of `s` fits in this width.
static func fit(f: Font, s: String, fs: int, w: float) -> String:
	if f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x <= w: return s
	while s and f.get_string_size(s + "\u2026", HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > w: s = s.left(-1)
	return s.strip_edges() + "\u2026"

static func box(c: CanvasItem, r: Rect2, col: Color, rad := 6.0) -> void:
	var s := StyleBoxFlat.new()
	s.bg_color = col
	s.set_corner_radius_all(int(rad))
	c.draw_style_box(s, r)

## Small lettered tag; returns its width.
static func tag(c: CanvasItem, s: String, at: Vector2, fs: int, col: Color) -> float:
	var w := f7.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x + fs * 0.7
	box(c, Rect2(at.x, at.y, w, fs * 1.35), col, fs * 0.25)
	txt(c, f7, s, Vector2(at.x + fs * 0.35, at.y + fs * 1.04), fs, Color("#0b1220"))
	return w
