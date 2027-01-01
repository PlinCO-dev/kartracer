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

## Everything a race can be driven with. The Volt and the Surge get their numbers from a setup in res://setups.
static func all() -> Array[Dictionary]:
	var l := _bare()
	for f: String in ["Indoor_Rental_Grip", "Pro_Racing_Kart"]:
		var s := KartSetupResource.open(f)
		l[index(s.kart)] = tuned(s)
	return l

static func _bare() -> Array[Dictionary]:
	return [electric(), two_stroke(),
		_class("cadet", "Spark", "Cadet", "Gentle motor, sticks to the floor", 0.86, 78.0, 23.0, 2200.0, 420.0, 7.2, 1.0),
		_class("junior", "Arc", "Junior", "Quick enough to need a brake pedal", 0.93, 96.0, 36.0, 4500.0, 640.0, 11.2, 1.0),
		_class("club", "Fifty-One", "Club", "Sprint chassis, gold rims, chain drive", 1.0, 135.0, 76.0, 9000.0, 1050.0, 15.6, 1.0),
		_class("pro", "Surge", "Pro", "Cooled packs, sharp nose", 1.0, 128.0, 76.0, 15000.0, 1450.0, 20.1, 1.06),
		_class("super", "Tesla Coil", "Super", "Bare chassis, big wing, sixty flat out", 1.0, 122.0, 76.0, 26000.0, 2100.0, 26.8, 1.14)]

## The speed class of a kart, "Hire" for the first two.
static func class_of(s: Dictionary) -> String:
	return s.get("class", "Hire")

## Top speed with nothing in the way, m/s.
static func top(s: Dictionary) -> float:
	return s.get("vmax", 16.5)

## The five electric karts of the original game, in classes from children to experts. power, force and vmax are what
## the kart has at the average setup: W and N at the rear axle, and m/s where the governor stops it. size scales the
## kart and the driver with it, so the small classes have small drivers.
static func _class(id: String, name: String, level: String, note: String, size: float, kart: float, driver: float, power: float, force: float, vmax: float, grip: float) -> Dictionary:
	var s := _chassis()
	var m := (kart + driver) / 156.0
	for q: String in ["wheelbase", "track_f", "track_r", "cg_kart", "cg_driver", "torso_h", "scrub", "r_f", "r_r"]: s[q] *= size
	for q: String in ["izz", "ixx_f", "ixx_r", "iyy", "frame_k", "frame_c"]: s[q] *= m * size * size
	for q: String in ["tyre_k", "tyre_c"]: s[q] *= m
	s.brake_max *= m * size * grip
	s.axle_i *= size * size
	s.cda *= size * size
	s.mu *= grip
	s.outline = BUMPERS.map(func(p: Array) -> Array: return [p[0] * size, p[1] * size])
	var dial: float = TIERS.average.power / 100.0
	var rpm := 8000.0
	var ratio: float = rpm * TAU / 60.0 * s.r_r / (vmax * 1.025)
	s.merge({
		"id": id, "name": name, "class": level, "kind": ELECTRIC, "note": note, "size": size, "vmax": vmax, "power": power, "force": force,
		"mass_kart": kart, "mass_driver": driver, "mass_torso": driver * 0.51,
		"motor_torque": force * s.r_r / ratio / 0.95 / pow(dial, 0.4), "torque_max": force * s.r_r / ratio * 2.0,
		"motor_power": power / dial / 0.95, "motor_rpm": rpm, "motor_j": 0.0042, "ratio": ratio, "regen": 1.1 * s.r_r * (kart + driver) / 170.0 * 32.0 / ratio, "eff": 0.95,
	}, true)
	return _weigh(s)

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

## One of KartSetupResource.FILES, on the kart it belongs to. setup may be changed by hand first.
static func tuned(setup: KartSetupResource) -> Dictionary:
	return _weigh(setup.fit(_bare()[index(setup.kart)]))

static func index(id: String) -> int:
	return maxi(0, _bare().find_custom(func(s: Dictionary) -> bool: return s.id == id))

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
