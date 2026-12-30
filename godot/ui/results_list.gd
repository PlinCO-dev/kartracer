class_name ResultsList
extends Control
## Who finished where, on the page after a race. Karts still on the track are in it too, with what they have so far.

const ROW := 34.0
var rows: Array = []              # {place, number, color, name, time, best, mine}

func _init() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE

func fill(list: Array) -> void:
	rows = list
	visible = not rows.is_empty()
	custom_minimum_size = Vector2(560, ROW * (rows.size() + 1))
	queue_redraw()

func _draw() -> void:
	var w := size.x
	RaceStyle.txt(self, RaceStyle.f5, "Race time", Vector2(w - 130, 24), 17, RaceStyle.DIM, 2)
	RaceStyle.txt(self, RaceStyle.f5, "Best lap", Vector2(w - 12, 24), 17, RaceStyle.DIM, 2)
	for i in rows.size():
		var q: Dictionary = rows[i]
		var y := ROW * (i + 1)
		RaceStyle.box(self, Rect2(0, y + 1, w, ROW - 2), Color(0.16, 0.30, 0.55, 0.9) if q.mine else Color(1, 1, 1, 0.06), 5)
		RaceStyle.txt(self, RaceStyle.f9, str(q.place), Vector2(22, y + 25), 23, RaceStyle.INK, 1)
		RaceStyle.box(self, Rect2(44, y + 6, 38, ROW - 12), q.color, 4)
		RaceStyle.txt(self, RaceStyle.f7, str(q.number), Vector2(63, y + 24), 19, Color("#0b1220") if q.color.get_luminance() > 0.55 else Color.WHITE, 1)
		RaceStyle.txt(self, RaceStyle.f7, q.name, Vector2(96, y + 25), 22)
		RaceStyle.txt(self, RaceStyle.f7, q.time, Vector2(w - 130, y + 25), 21, RaceStyle.INK, 2)
		RaceStyle.txt(self, RaceStyle.f5, q.best, Vector2(w - 12, y + 25), 20, RaceStyle.DIM, 2)
