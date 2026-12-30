class_name KartSpecs
## Karts and their numbers. SI units throughout. Force from torque curves, never from a speed table.

const ELECTRIC := 0
const TWO_STROKE := 1

## Power is set for the venue: on either kart a perfect lap of Home Twelve takes 21.5 s on sealed concrete
## (test/pace.gd). Pull off the line stays strong; it is power that is capped, as on
## hire karts. For more speed raise motor_power, or max_power on the two-stroke.

## Crank torque of an open 125 cc water-cooled two-stroke, N·m at 1000 rpm steps from 0 to 15000.
const TORQUE_125: PackedFloat32Array = [0.0, 6.0, 8.5, 9.5, 10.5, 11.8, 13.4, 15.6, 17.8, 19.4, 20.4, 20.0, 18.2, 15.0, 10.5, 5.0]

## Half the outline of the bodywork seen from above, nose first: metres ahead of the centre of mass, and
## out to the side. Traced from the model with test/hulls.gd, which fails when a kart and its outline
## part. A kart with other bodywork gets an "outline" of its own.
const BUMPERS := [[1.131, 0.13], [1.089, 0.27], [1.007, 0.426], [0.918, 0.534], [0.772, 0.665], [-0.347, 0.693], [-0.573, 0.693], [-0.818, 0.665], [-0.856, 0.546], [-0.903, 0.15]]

## Set-ups by level of driver, as dial percentages. Average is what a new player starts with.
const TIERS := {
	"average": {"steering": 42.5, "grip": 52.5, "power": 130.0},
}

## The dials that change how a kart drives: least, most and step, in per cent.
const FEEL := {"steering": [0.0, 100.0, 2.5], "grip": [0.0, 100.0, 2.5], "power": [50.0, 500.0, 10.0]}

static func all() -> Array[Dictionary]:
	return [electric(), two_stroke()]

static func _chassis() -> Dictionary:
	return {
		"mass_kart": 82.0, "mass_driver": 74.0, "mass_torso": 38.0,
		"wheelbase": 1.05, "front_share": 0.42, "track_f": 1.06, "track_r": 1.18,
		"cg_kart": 0.14, "cg_driver": 0.31, "torso_h": 0.42,
		"izz": 21.0, "ixx_f": 4.2, "ixx_r": 7.6, "iyy": 17.0,
		"tyre_k": 92000.0, "tyre_c": 1150.0,      # vertical stiffness and damping of a 1 bar slick
		"frame_k": 9800.0, "frame_c": 46.0,       # torsion between front and rear frame, N·m/rad
		"caster": 0.33, "scrub": 0.10, "kpi": 0.19,
		"steer_max": 0.4994,
		"r_f": 0.131, "r_r": 0.140,
		"mu": 2.45, "axle_bind": 0.35, "front_grip": 0.83, "alpha_p_f": 0.135, "load_sens": 0.04, "alpha_p": 0.09, "kappa_p": 0.085,
		"axle_i": 0.135, "brake_max": 430.0, "cda": 0.72, "roll_res": 0.017,
		"outline": BUMPERS,
	}

## Centre of mass from the parts: a low chassis carrying a reclined driver.
static func _weigh(s: Dictionary) -> Dictionary:
	s["cg_h"] = (s.mass_kart * s.cg_kart + s.mass_driver * s.cg_driver) / (s.mass_kart + s.mass_driver)
	return s

static func electric() -> Dictionary:
	var s := _chassis()
	s.merge({
		"id": "volt", "name": "Volt", "kind": ELECTRIC, "note": "2.8 kW electric, instant torque",
		"mass_kart": 96.0,
		"motor_torque": 16.0, "motor_power": 2790.0, "motor_rpm": 8000.0, "motor_j": 0.0042,
		"ratio": 4.6, "regen": 5.0, "eff": 0.95,
	}, true)
	return _weigh(s)

static func two_stroke() -> Dictionary:
	var s := _chassis()
	s.merge({
		"id": "stroker", "name": "Stroker 125", "kind": TWO_STROKE, "note": "Restricted 125 cc two-stroke with a centrifugal clutch",
		"mass_kart": 88.0,
		"engine_j": 0.0031, "idle": 2600.0, "limit": 14200.0, "clutch_on": 4200.0, "clutch_max": 34.0,
		"max_power": 2740.0, "drag0": 1.1, "drag1": 0.0026, "ratio": 8.1, "eff": 0.94,
	}, true)
	return _weigh(s)
