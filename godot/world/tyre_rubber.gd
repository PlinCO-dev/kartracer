class_name TyreRubber
extends Node
## The rubber on the floor. It starts clean, and every tyre leaves some behind as it goes: next to none when it
## rolls, a little when it works through a corner, a black streak when it slides. Marks lie on top of each
## other, so the line the karts take darkens lap by lap.
## The floor is a grid of tiles, one layer of a texture each, only where there is track. A tile's working copy
## exists once a tyre has marked it, and only tiles that changed are sent to the graphics card again.

const PX := 0.03                 # metres to a pixel
const SIZE := 256                # pixels along a layer
const EDGE := 4                  # of them on each side repeat the neighbour, so no seam shows
const TILE := (SIZE - 2 * EDGE) * PX
const SEND := 0.1                # s between two updates of a tile
const LOAD := 450.0              # N, an ordinary wheel load
const ROLL := 0.0016             # rubber left in one pass by a tyre that just rolls
const WORK := 0.045              # and at the peak of grip
const SLIDE := 0.42              # and by a full slide
const FAINT := 0.024             # less than this is laid now and then instead of every time
const FULL := 235.0              # as dark as it gets, of 255

var px := PX                     # a long track gets bigger ones, so its layers fit
var tile := TILE
var tiles := {}                  # Vector2i -> its pixels, those with marks
var _layer := {}                 # Vector2i -> its layer, all there is room for
var _tex: Texture2DArray
var _map: ImageTexture
var _at := Vector2()
var _dirty := {}                 # Vector2i -> seconds until it may be sent
var _last := {}                  # solver -> where each wheel was
var _grain := {}                 # solver -> streaks across each tyre
var _rng := RandomNumberGenerator.new()

func setup(t: TrackData) -> void:
	_rng.seed = 11
	_at = t.box.position - Vector2(2, 2)
	var most := Vector2i.ZERO
	var side := t.half + 0.8
	px = PX
	var all_of := t.length * (t.half + 1.0) * 2.0
	while all_of * 1.75 > 250.0 * pow((SIZE - 2 * EDGE) * px, 2.0): px += 0.005
	tile = (SIZE - 2 * EDGE) * px
	for i in t.n:
		for s in 5:
			var o := lerpf(-side, side, s / 4.0)
			var c := Vector2i(((Vector2(t.x[i] - t.ty[i] * o, t.y[i] + t.tx[i] * o) - _at) / tile).floor())
			if not _layer.has(c) and c.x >= 0 and c.y >= 0 and _layer.size() < 255:
				_layer[c] = _layer.size()
				most = most.max(c)
	var blank := _picture(_none())
	var all: Array[Image] = []
	all.resize(_layer.size())
	all.fill(blank)
	_tex = Texture2DArray.new()
	_tex.create_from_images(all)
	var map := Image.create_empty(most.x + 1, most.y + 1, false, Image.FORMAT_R8)
	for c: Vector2i in _layer:
		map.set_pixelv(c, Color8(_layer[c] + 1, 0, 0))
	_map = ImageTexture.create_from_image(map)

func dress(m: ShaderMaterial) -> void:
	m.set_shader_parameter("rubber_tex", _tex)
	m.set_shader_parameter("rubber_map", _map)
	m.set_shader_parameter("rubber_grid", Vector4(_at.x, _at.y, tile, float(EDGE) / SIZE))

func _none() -> PackedByteArray:
	var b := PackedByteArray()
	b.resize(SIZE * SIZE)
	return b

func _picture(b: PackedByteArray) -> Image:
	var i := Image.create_from_data(SIZE, SIZE, false, Image.FORMAT_R8, b)
	i.generate_mipmaps()
	return i

## A clean floor, and nothing kept of the old one.
func clear() -> void:
	var blank := _picture(_none())
	for c: Vector2i in tiles:
		_tex.update_layer(blank, _layer[c])
	tiles.clear()
	_dirty.clear()
	_last.clear()
	_grain.clear()

## How dark the floor is at a place, 0 to 1.
func at(x: float, z: float) -> float:
	var q := (Vector2(x, z) - _at) / tile
	var c := Vector2i(q.floor())
	if not tiles.has(c):
		return 0.0
	var p := Vector2i((q - Vector2(c)) * (SIZE - 2 * EDGE)) + Vector2i(EDGE, EDGE)
	return tiles[c][p.y * SIZE + p.x] / 255.0

## Memory in use at most and now, bytes.
func bytes() -> Vector2i:
	return Vector2i(_layer.size() * SIZE * SIZE * 4 / 3, tiles.size() * SIZE * SIZE)

## The share of the rubber a tyre lays that one pass leaves.
static func left(slip: float, load: float) -> float:
	return minf(load / LOAD, 2.0) * (ROLL + WORK * minf(slip, 1.0) + SLIDE * smoothstep(0.95, 2.4, slip))

## Called for each kart sixty times a second.
func lay(k: KartPhysicsSolver) -> void:
	if not _last.has(k):
		_last[k] = [Vector2.INF, Vector2.INF, Vector2.INF, Vector2.INF]
		_grain[k] = [PackedFloat32Array(), PackedFloat32Array(), PackedFloat32Array(), PackedFloat32Array()]
	var ch := cos(k.yaw)
	var sh := sin(k.yaw)
	for i in 4:
		var now := Vector2(k.px + ch * k._x[i] - sh * k._y[i], k.py + sh * k._x[i] + ch * k._y[i])
		var from: Vector2 = _last[k][i]
		var way := now.distance_to(from) if from != Vector2.INF else INF
		if way < 0.12:
			continue
		_last[k][i] = now
		# Off the ground or on a painted curb there is nothing to leave, and a kart that was put somewhere did not slide there.
		if way > 3.0 or k.load[i] < 40.0 or k.surface[i] in [SurfaceAudioProfile.KERB, SurfaceAudioProfile.GRASS]:
			continue
		var much := left(k.slip[i], k.load[i])
		if much < FAINT:
			if _rng.randf() > much / FAINT:
				continue
			much = FAINT
		var g: PackedFloat32Array = _grain[k][i]
		if g.is_empty() or _rng.randf() < 0.06:
			g = PackedFloat32Array()
			for j in 9:
				# The shoulders of the tread press hardest.
				g.append(_rng.randf_range(0.45, 1.0) * (1.0 if j in [1, 2, 6, 7] else 0.7))
			_grain[k][i] = g
		streak(from, now, 0.065 if i < 2 else 0.09, minf(much, 0.9), g)

## One tyre's path from a to b.
func streak(a: Vector2, b: Vector2, half: float, much: float, grain: PackedFloat32Array) -> void:
	var lo := ((a.min(b) - _at) / tile - Vector2.ONE * ((half + px * (EDGE + 1)) / tile)).floor()
	var hi := ((a.max(b) - _at) / tile + Vector2.ONE * ((half + px * (EDGE + 1)) / tile)).floor()
	for ty in range(int(lo.y), int(hi.y) + 1):
		for tx in range(int(lo.x), int(hi.x) + 1):
			var c := Vector2i(tx, ty)
			if _layer.has(c):
				_streak_in(c, a, b, half, much, grain)

func _streak_in(c: Vector2i, a: Vector2, b: Vector2, half: float, much: float, grain: PackedFloat32Array) -> void:
	var o := _at + Vector2(c) * tile
	var p := (a - o) / px + Vector2(EDGE, EDGE)
	var q := (b - o) / px + Vector2(EDGE, EDGE)
	# Along the longer axis, so that one stretch joins the next without a gap or an overlap.
	var flat := absf(q.x - p.x) >= absf(q.y - p.y)
	if not flat:
		p = Vector2(p.y, p.x)
		q = Vector2(q.y, q.x)
	if p.x > q.x:
		var r := p
		p = q
		q = r
	var u0 := maxi(0, ceili(p.x))
	var u1 := mini(SIZE, ceili(q.x))
	if u0 >= u1:
		return
	var slope := (q.y - p.y) / (q.x - p.x)
	var wide := half / px * sqrt(1.0 + slope * slope)
	var dots := PackedByteArray()
	var step_u := 1 if flat else SIZE
	var step_v := SIZE if flat else 1
	for u in range(u0, u1):
		var mid := p.y + (u - p.x) * slope
		var v0 := maxi(0, ceili(mid - wide - 0.5))
		var v1 := mini(SIZE - 1, floori(mid + wide + 0.5))
		if v0 > v1:
			continue
		if dots.is_empty():
			dots = tiles[c] if tiles.has(c) else _none()
			tiles.erase(c)       # ours alone while it is written, or the engine would copy it
		for v in range(v0, v1 + 1):
			var e := v - mid
			var cover := minf(1.0, wide + 0.5 - absf(e))
			var i := u * step_u + v * step_v
			var had := dots[i]
			dots[i] = mini(255, had + int(much * cover * grain[clampi(int((e / wide + 1.0) * 4.5), 0, 8)] * maxf(0.0, FULL - had) + randf()* 0.999))
	if not dots.is_empty():
		tiles[c] = dots
		if not _dirty.has(c):
			_dirty[c] = SEND

func _process(dt: float) -> void:
	var sent := 0
	for c: Vector2i in _dirty.keys():
		_dirty[c] -= dt
		if _dirty[c] <= 0.0 and sent < 3:
			_tex.update_layer(_picture(tiles[c]), _layer[c])
			_dirty.erase(c)
			sent += 1
