class_name BarrierWear
extends RefCounted
## The marks on one barrier: a small picture of its face with rubber in red and scraping in green. How much
## a rub adds depends on how hard the kart leaned on the wall for each metre it slid. Bodywork leaves thin
## lines at bumper height and scratches when it digs in, a rear tyre a broad black band. Marks only ever
## build up; the whole thing is thrown away when the barrier is cleaned.

const W := 192
const H := 48
const LONG := 2.6                # metres it covers, as WEAR_SIZE in shaders/wear.gdshaderinc
const TALL := 0.48
const SOFT := 0.07               # metres over which a mark fades out at its ends
const RUB := 420.0               # N s on each metre that cover it with rubber
const CUT := 1100.0              # and that scrape it all over

var texture: ImageTexture
var dirty := false
var _px := PackedByteArray()
var _wait := 0.0

func _init() -> void:
	_px.resize(W * H * 2)

## How strongly a part of the kart touches each row. tyre: a rear wheel, else bodywork.
static func rows(tyre: bool, seed_: int) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(H)
	var r := RandomNumberGenerator.new()
	r.seed = seed_
	var bands := []
	if tyre:
		bands = [[0.135 + r.randf_range(-0.012, 0.012), 0.062, 1.0]]
	else:
		for q in r.randi_range(2, 4):
			bands.append([r.randf_range(0.09, 0.24), r.randf_range(0.006, 0.018), r.randf_range(0.35, 1.0)])
	for q in H:
		var y := (q + 0.5) / H * TALL
		var a := 0.0
		for b in bands:
			a = maxf(a, b[2] * exp(-pow((y - b[0]) / b[1], 2.0)))
		out[q] = a
	return out

## From a to b, metres along the barrier. push: N s in all, slide: m/s.
func rub(a: float, b: float, push: float, slide: float, prof: PackedFloat32Array, tyre: bool) -> void:
	var lo := minf(a, b)
	var hi := maxf(a, b)
	var each := push / (hi - lo + SOFT * 1.8)
	# A square hit smudges, but it takes sliding to lay down a smear or cut the plastic.
	var black := (1.0 - exp(-each / RUB)) * (0.45 + 0.55 * clampf(slide / 2.0, 0.0, 1.0)) * (1.0 if tyre else 0.75)
	var cut := 0.0 if tyre else (1.0 - exp(-maxf(0.0, each - 40.0) / CUT)) * clampf(slide / 1.5, 0.15, 1.0)
	if black < 0.004:
		return
	var x0 := clampi(int(((lo - SOFT * 2.0) / LONG + 0.5) * W), 0, W - 1)
	var x1 := clampi(int(((hi + SOFT * 2.0) / LONG + 0.5) * W), 0, W - 1)
	# Fades out at both ends, where the bodywork bends away from the wall.
	var ends := PackedFloat32Array()
	for x in range(x0, x1 + 1):
		var z := ((x + 0.5) / W - 0.5) * LONG
		var off := maxf(0.0, maxf(lo - z, z - hi)) / SOFT
		ends.append(exp(-off * off))
	for y in H:
		var p := prof[y]
		if p < 0.03:
			continue
		for x in range(x0, x1 + 1):
			var i := (y * W + x) * 2
			var end := ends[x - x0]
			# Half a step of noise, or many light rubs would round away to nothing.
			_px[i] = mini(255, _px[i] + int((255 - _px[i]) * black * p * end + randf()))
			if cut > 0.0:
				_px[i + 1] = mini(255, _px[i + 1] + int((255 - _px[i + 1]) * cut * p * end + randf()))
	dirty = true

## Sends it to the graphics card, a few times a second at most. True when texture is new.
func show(dt: float) -> bool:
	_wait -= dt
	if not dirty or _wait > 0.0:
		return false
	dirty = false
	_wait = 0.06
	var im := Image.create_from_data(W, H, false, Image.FORMAT_RG8, _px)
	im.generate_mipmaps()
	if texture:
		texture.update(im)
		return false
	texture = ImageTexture.create_from_image(im)
	return true

## 0 to 1 at a spot: rubber, scraping.
func at(z: float, y: float) -> Vector2:
	var i := (clampi(int(y / TALL * H), 0, H - 1) * W + clampi(int((z / LONG + 0.5) * W), 0, W - 1)) * 2
	return Vector2(_px[i], _px[i + 1]) / 255.0

func total() -> int:
	var s := 0
	for v in _px: s += v
	return s

static func bytes() -> int:
	return W * H * 2 + W * H * 2 * 4 / 3
