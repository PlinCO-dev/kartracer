class_name SurfaceAudioProfile
extends Resource
## How one floor material sounds under a kart tyre. Add a surface by adding a row to table().

const CONCRETE := 0
const ASPHALT := 1
const KERB := 2
const DUST := 3
const GRASS := 4

@export var title := ""
# Layer 1, rolling texture
@export var roll_gain := 0.1
@export var roll_freq := 900.0      # band centre at 10 m/s
@export var roll_q := 0.7
@export var rumble := 0.1           # share of low end under the texture
# Layer 2, carcass resonance
@export var cavity := 1.0
# Layer 3a, scrub before the peak
@export var scrub_from := 0.08
@export var scrub_gain := 0.2
@export var scrub_freq := 1800.0
# Layer 3b, squeal past the peak
@export var squeal_from := 0.25
@export var squeal_full := 0.45
@export var squeal_gain := 0.2
@export var squeal_freq := 1200.0
@export var squeal_q := 8.0
# Extras
@export var ridge := 0.0            # metres between ridges, 0 for none
@export var crackle := 0.0          # loose grit
@export var echo := 0.3

static func make(d: Dictionary) -> SurfaceAudioProfile:
	var p := SurfaceAudioProfile.new()
	for k in d:
		p.set(k, d[k])
	return p

static func table() -> Array[SurfaceAudioProfile]:
	return [
		make({"title": "Sealed concrete", "roll_gain": 0.016, "roll_freq": 1100.0, "roll_q": 1.0, "rumble": 0.05,
			"scrub_gain": 0.07, "scrub_freq": 2400.0, "squeal_from": 0.15, "squeal_full": 0.30, "squeal_gain": 0.20, "squeal_freq": 1320.0, "squeal_q": 16.0, "echo": 0.42}),
		make({"title": "High-grip asphalt", "roll_gain": 0.020, "roll_freq": 420.0, "roll_q": 0.8, "rumble": 0.075,
			"scrub_gain": 0.085, "scrub_freq": 1250.0, "squeal_from": 0.25, "squeal_full": 0.50, "squeal_gain": 0.13, "squeal_freq": 900.0, "squeal_q": 5.0, "echo": 0.22}),
		make({"title": "Painted kerb", "roll_gain": 0.03, "roll_freq": 700.0, "roll_q": 0.6, "rumble": 0.14,
			"scrub_gain": 0.07, "scrub_freq": 1500.0, "squeal_from": 0.25, "squeal_full": 0.45, "squeal_gain": 0.08, "squeal_freq": 1050.0, "squeal_q": 6.0, "ridge": 0.14, "echo": 0.32}),
		make({"title": "Dusty floor", "roll_gain": 0.02, "roll_freq": 3000.0, "roll_q": 0.5, "rumble": 0.06,
			"scrub_gain": 0.07, "scrub_freq": 3800.0, "squeal_from": 0.35, "squeal_full": 0.70, "squeal_gain": 0.02, "squeal_freq": 1000.0, "squeal_q": 3.0, "crackle": 0.22, "echo": 0.26}),
		make({"title": "Grass", "roll_gain": 0.03, "roll_freq": 520.0, "roll_q": 0.4, "rumble": 0.16,
			"scrub_gain": 0.06, "scrub_freq": 900.0, "squeal_from": 0.9, "squeal_full": 1.6, "squeal_gain": 0.0, "squeal_freq": 800.0, "squeal_q": 3.0, "crackle": 0.10, "echo": 0.2}),
	]
