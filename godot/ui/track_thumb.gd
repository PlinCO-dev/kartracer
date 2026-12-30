class_name TrackThumb
extends Control
## A small map of a track.

var line := PackedVector2Array()
var ink := Color("#f0d312")

func show_line(p: PackedVector2Array) -> void:
	line = p
	mouse_filter = MOUSE_FILTER_IGNORE
	queue_redraw()

func _draw() -> void:
	if line.size() < 3: return
	var b := Rect2(line[0], Vector2.ZERO)
	for p in line: b = b.expand(p)
	var s := minf((size.x - 12.0) / b.size.x, (size.y - 12.0) / b.size.y)
	var on := PackedVector2Array()
	for p in line: on.append((p - b.get_center()) * s + size / 2.0)
	draw_polyline(on, ink, 3.5, true)
	var side := (on[1] - on[0]).normalized().orthogonal() * 7.0
	draw_line(on[0] - side, on[0] + side, Color.WHITE, 2.5, true)
