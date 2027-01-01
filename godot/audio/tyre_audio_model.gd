class_name TyreAudioModel
extends RefCounted
## Turns each wheel's physics into sound parameters. No wheel is ever driven by road speed alone:
## inputs are combined slip, vertical load, wheel speed and surface. A tyre with no load is silent.
## Writes into one preallocated array that both audio back ends read.

enum { ROLL, ROLL_F, ROLL_Q, RUMBLE, CAV, CAV_F, SCRUB, SCRUB_F, SQUEAL, SQUEAL_F, SQUEAL_Q, RIDGE, RIDGE_F, CRACKLE, STRIDE }

## Slip is scaled so that 0.25 is the point of most grip on any tyre: below it the tyre scrubs,
## above it the tyre has let go and squeals.
const PEAK := 0.25

var out := PackedFloat32Array()
var echo := 0.4
var _roll := PackedFloat64Array()
var _p: Array[SurfaceAudioProfile] = SurfaceAudioProfile.table()

func _init() -> void:
	out.resize(STRIDE * 4)

func update(k: KartPhysicsSolver) -> void:
	var e := 0.0
	for i in 4:
		var p := _p[k.surface[i]]
		wheel(i, k.slip[i] * PEAK, k.load[i], k.wheel_w[i], absf(k.u) + absf(k.v), k._rf if i < 2 else k._rr, k.temp[i], p)
		e += p.echo * 0.25
		# Plastic sleeves scrape along, they do not sing.
		if k.sleeves and i > 1:
			out[i * STRIDE + SQUEAL] *= 0.22
			out[i * STRIDE + SCRUB] *= 1.5
	echo = e

## slip: |(slip ratio, slip angle)|. n: vertical load, N. w: wheel speed, rad/s. ground: speed over the floor.
func wheel(i: int, slip: float, n: float, w: float, ground: float, radius: float, temp: float, p: SurfaceAudioProfile) -> void:
	var o := i * STRIDE
	if n <= 0.0:
		# Off the floor: cut contact sound in this very frame.
		out[o + ROLL] = 0.0
		out[o + RUMBLE] = 0.0
		out[o + CAV] = 0.0
		out[o + SCRUB] = 0.0
		out[o + SQUEAL] = 0.0
		out[o + RIDGE] = 0.0
		out[o + CRACKLE] = 0.0
		return
	var ln := clampf(n / 420.0, 0.0, 2.6)
	var press := sqrt(ln)
	var surf := absf(w) * radius                      # tread speed
	var turn := clampf(surf / 14.0, 0.0, 1.8)
	var slide := clampf(ground * slip / 1.6, 0.0, 1.0) * clampf(n / 180.0, 0.0, 1.0)  # rubbing speed, so nothing sounds at rest
	out[o + ROLL] = p.roll_gain * pow(turn, 1.2) * (0.45 + 0.55 * press)
	out[o + ROLL_F] = clampf(p.roll_freq * (0.6 + 0.4 * surf / 10.0), 120.0, 7000.0)
	out[o + ROLL_Q] = p.roll_q
	out[o + RUMBLE] = p.rumble * turn * press * 0.35
	# Air column in the carcass: louder and a little higher as the tyre is squashed.
	out[o + CAV] = p.cavity * 0.07 * ln * clampf(turn * 1.4 + slide * 0.4, 0.0, 1.3)
	out[o + CAV_F] = clampf(180.0 + 26.0 * ln, 180.0, 240.0)
	# Before the peak: micro-tearing. Fades under the squeal rather than stopping.
	var sc := smoothstep(p.scrub_from, 0.25, slip) * (1.0 - 0.45 * smoothstep(p.squeal_from, p.squeal_full, slip))
	out[o + SCRUB] = p.scrub_gain * sc * slide * press
	out[o + SCRUB_F] = p.scrub_freq * (0.8 + 0.25 * turn)
	# At and past the peak: tonal stick-slip. Hot rubber sings lower, load pulls it down too.
	var sq := smoothstep(p.squeal_from, p.squeal_full, slip)
	out[o + SQUEAL] = p.squeal_gain * sq * slide * press
	out[o + SQUEAL_F] = clampf(p.squeal_freq * (1.12 - 0.0022 * (temp - 40.0)) * (1.1 - 0.08 * ln) * (1.0 + 0.10 * minf(slip, 1.0)) * (1.0 + 0.012 * (i - 1.5)), 800.0, 1600.0)
	out[o + SQUEAL_Q] = p.squeal_q
	# Ridges pass at wheel speed over spacing.
	out[o + RIDGE] = 0.0 if p.ridge <= 0.0 else 0.28 * press * clampf(surf / 4.0, 0.0, 1.0)
	out[o + RIDGE_F] = 0.0 if p.ridge <= 0.0 else surf / p.ridge
	out[o + CRACKLE] = p.crackle * press * clampf(turn * 0.8 + slide * 0.9, 0.0, 1.5)
