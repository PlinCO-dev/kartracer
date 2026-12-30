class_name TrackData
extends RefCounted
## Centreline samples, barrier corridor, racing line and grip map for one track.

var id := ""
var title := ""
var n := 0
var ds := 0.5
var length := 0.0
var half := 3.5
var wall := 3.5           # barrier face, metres from the centreline
var x := PackedFloat64Array()
var y := PackedFloat64Array()
var tx := PackedFloat64Array()
var ty := PackedFloat64Array()
var line_o := PackedFloat64Array()   # racing line, metres right of centre
var line_v := PackedFloat64Array()   # and its speed
var line_k := PackedFloat64Array()
var line_t := 0.0
var turns: Array = []
var box := Rect2()

var g_w := 0
var g_h := 0
var g_x := 0.0
var g_y := 0.0
var g_cell := 0.25
var g := PackedFloat32Array()
var surf := PackedByteArray()        # surface ID per cell, see SurfaceAudioProfile
var base_surface := 0                # what the clean floor is made of
var kerb: Array = []
var props: Array = []                # [what, x, y]: "tyre" stacks and "slick" patches on a track somebody built
var made := false                   # built from a drawing, see TrackMaker
var out := false                    # outdoors: asphalt with grass on both sides, and the barriers behind that
var run: Array = []                 # width of the grass left and right at every sample, outdoors only
var problems: Array = []            # why it cannot be driven: [{type, text}]
var own_t := 0.0
var own_v := PackedFloat64Array()    # line_v as it came in the file, for the two hire karts
var floor_grip := 1.0                # sealed concrete 1.0, asphalt more

static func load_file(path: String) -> TrackData:
	var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	var t := TrackData.new()
	t.id = d.id
	t.title = d.name
	t.n = int(d.n)
	t.ds = d.ds
	t.length = d.length
	t.half = d.half
	t.wall = d.wall
	t.x = PackedFloat64Array(d.x)
	t.y = PackedFloat64Array(d.y)
	t.tx = PackedFloat64Array(d.tx)
	t.ty = PackedFloat64Array(d.ty)
	t.line_o = PackedFloat64Array(d.line_o)
	t.line_v = PackedFloat64Array(d.line_v)
	t.line_k = PackedFloat64Array(d.line_k)
	t.own_v = t.line_v.duplicate()
	t.line_t = d.line_t
	t.own_t = t.line_t
	t.turns = d.turns
	t.box = Rect2(d.box[0], d.box[1], d.box[2] - d.box[0], d.box[3] - d.box[1])
	var gm: Dictionary = d.grip
	t.g_w = int(gm.w)
	t.g_h = int(gm.h)
	t.g_x = gm.x
	t.g_y = gm.y
	t.g_cell = gm.cell
	var raw := Marshalls.base64_to_raw(gm.data)
	t.surf = Marshalls.base64_to_raw(gm.surface)
	t.kerb = d.kerb
	t.g.resize(raw.size())
	for i in raw.size():
		t.g[i] = raw[i] / 200.0
	return t

## Grip under a point: rubbered-in line high, dusty edges low.
func grip_at(px: float, py: float) -> float:
	var i := int((px - g_x) / g_cell)
	var j := int((py - g_y) / g_cell)
	if i < 0 or j < 0 or i >= g_w or j >= g_h:
		return 0.7
	return g[j * g_w + i] * floor_grip

## From the middle of the road to the face of the barrier. side: negative left, positive right.
func edge(i: int, side: float) -> float:
	return wall + run[1 if side > 0.0 else 0][i] if out else wall

func set_floor(kind: int) -> void:
	base_surface = SurfaceAudioProfile.ASPHALT if kind == 1 else SurfaceAudioProfile.CONCRETE
	floor_grip = 1.07 if kind == 1 else 1.0

## Surface ID under a point: 0 sealed concrete, 1 asphalt, 2 painted kerb, 3 dust, 4 grass.
func surface_at(px: float, py: float) -> int:
	var i := int((px - g_x) / g_cell)
	var j := int((py - g_y) / g_cell)
	if i < 0 or j < 0 or i >= g_w or j >= g_h:
		return 3
	var s := surf[j * g_w + i]
	return base_surface if s == 0 else s

func nearest(px: float, py: float) -> int:
	var best := 0
	var bd := 1e18
	for i in n:
		var d := (x[i] - px) * (x[i] - px) + (y[i] - py) * (y[i] - py)
		if d < bd:
			bd = d
			best = i
	return best

## Walk from a known sample to the nearest one. Karts never jump lanes this way.
func follow(px: float, py: float, i: int) -> int:
	var d := (x[i] - px) * (x[i] - px) + (y[i] - py) * (y[i] - py)
	for _q in 24:
		var a := i + 1 if i + 1 < n else 0
		var da := (x[a] - px) * (x[a] - px) + (y[a] - py) * (y[a] - py)
		if da < d:
			i = a
			d = da
			continue
		a = i - 1 if i > 0 else n - 1
		da = (x[a] - px) * (x[a] - px) + (y[a] - py) * (y[a] - py)
		if da < d:
			i = a
			d = da
			continue
		break
	return i

func offset(px: float, py: float, i: int) -> float:
	return (py - y[i]) * tx[i] - (px - x[i]) * ty[i]

## Metres round the lap.
func distance(px: float, py: float, i: int) -> float:
	return i * ds + (px - x[i]) * tx[i] + (py - y[i]) * ty[i]

func heading(i: int) -> float:
	return atan2(ty[i], tx[i])

func line_x(i: int) -> float:
	return x[i] - ty[i] * line_o[i]

func line_y(i: int) -> float:
	return y[i] + tx[i] * line_o[i]
