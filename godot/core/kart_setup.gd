class_name KartSetupResource
extends Resource
## What makes a kart a racing kart or a drift kart: steering geometry, tyres, weight, brakes and drive. Saved as .tres in
## res://setups and open in the Inspector. KartSpecs turns one into the numbers KartPhysicsSolver works with. Changing a
## value while the game runs is felt at once: main.gd listens to `changed`.
##
## Grip is given in g, as the kart feels it on the hall's sealed concrete.

enum Discipline { RACING_GRIP, DRIFT_SLEEVE }
enum PowerMode { MODE_1, MODE_2, MODE_3 }
const RUBBER := 2.45 / 1.78      # the tyre model's friction for each g a rubber tyre gives in a bend
const DIR := "res://setups/%s.tres"
## In the order of the menu.
const FILES := ["BattleAero_Drift_Kart", "Indoor_Rental_Grip", "Pro_Racing_Kart"]

@export var discipline: Discipline = Discipline.RACING_GRIP:
	set(v):
		discipline = v
		emit_changed()
@export var title: String = "":
	set(v):
		title = v
		emit_changed()
@export var note: String = "":
	set(v):
		note = v
		emit_changed()
## The kart in KartSpecs this setup belongs to: its model, size and driver.
@export var kart: String = "volt":
	set(v):
		kart = v
		emit_changed()
@export_group("Steering")
## Average of both front wheels at full lock.
@export_range(15, 60, 0.1) var max_steering_angle_deg: float = 28.6:
	set(v):
		max_steering_angle_deg = v
		emit_changed()
## 1 is true Ackermann. Less keeps the inside wheel from folding under at high lock.
@export_range(0, 1, 0.05) var ackermann: float = 1.0:
	set(v):
		ackermann = v
		emit_changed()
@export_range(0, 30, 0.1) var caster_deg: float = 18.9:
	set(v):
		caster_deg = v
		emit_changed()
@export_range(0, 20, 0.1) var kingpin_deg: float = 10.9:
	set(v):
		kingpin_deg = v
		emit_changed()
## With caster this is what lifts the inside rear wheel.
@export_range(0, 0.2, 0.005) var scrub_radius: float = 0.10:
	set(v):
		scrub_radius = v
		emit_changed()
## Lever of the self-centring torque, metres.
@export_range(0, 0.12, 0.001) var caster_trail: float = 0.044:
	set(v):
		caster_trail = v
		emit_changed()
## How much the wheel turns into a slide by itself and holds the angle asked for. 0 leaves it all to the driver. A racing wheel on the desk never gets any.
@export_range(0, 1, 0.01) var counter_steer_assist_strength: float = 0.0:
	set(v):
		counter_steer_assist_strength = v
		emit_changed()
## How hard the kart pulls into a corner while it slides, m/s2, on top of what the tyres do. The brakes let go of it. 0 is tyres alone.
@export_range(0, 14, 0.1) var line_help: float = 0.0:
	set(v):
		line_help = v
		emit_changed()
## Radius that full lock holds in a slide, metres. Smaller dives deeper into the corner.
@export_range(2.5, 12, 0.1) var corner_radius: float = 4.5:
	set(v):
		corner_radius = v
		emit_changed()
@export_group("Tyres")
@export_range(0.3, 2.2, 0.01) var front_lateral_grip: float = 1.48:
	set(v):
		front_lateral_grip = v
		emit_changed()
@export_range(2, 15, 0.1) var front_slip_peak_deg: float = 7.7:
	set(v):
		front_slip_peak_deg = v
		emit_changed()
## Rubber rear tyres. Not used with sleeves.
@export_range(0.3, 2.2, 0.01) var rear_grip: float = 1.78:
	set(v):
		rear_grip = v
		emit_changed()
@export_range(2, 15, 0.01) var rear_slip_peak_deg: float = 5.16:
	set(v):
		rear_slip_peak_deg = v
		emit_changed()
## Grip comes and goes with temperature.
@export var tyre_heat: bool = true:
	set(v):
		tyre_heat = v
		emit_changed()
## Sliding friction of the HDPE sleeves. The same at any speed and for any length of slide.
@export_range(0.1, 1, 0.01) var rear_sleeve_friction: float = 0.38:
	set(v):
		rear_sleeve_friction = v
		emit_changed()
## What they hold just before they let go, against that.
@export_range(1, 1.6, 0.01) var sleeve_static_ratio: float = 1.12:
	set(v):
		sleeve_static_ratio = v
		emit_changed()
## Degrees of slip where they let go. Less: the tail kicks out sooner.
@export_range(0.5, 12, 0.1) var slip_breakaway_threshold: float = 3.5:
	set(v):
		slip_breakaway_threshold = v
		emit_changed()
@export_group("Weight and frame")
@export_range(0.35, 0.6, 0.005) var front_weight: float = 0.42:
	set(v):
		front_weight = v
		emit_changed()
@export_range(40, 200, 1) var chassis_mass: float = 96.0:
	set(v):
		chassis_mass = v
		emit_changed()
@export_range(0.05, 0.3, 0.005) var chassis_cg_height: float = 0.14:
	set(v):
		chassis_cg_height = v
		emit_changed()
## N m per radian between the front and rear frame.
@export_range(3000, 60000, 100) var frame_stiffness: float = 9800.0:
	set(v):
		frame_stiffness = v
		emit_changed()
@export_group("Brakes")
## Whole pedal, N m, front and rear together.
@export_range(0, 900, 5) var brake_torque: float = 430.0:
	set(v):
		brake_torque = v
		emit_changed()
## Share of the pedal that goes to front discs. More: braking on the throttle tightens the nose and leaves the rear spinning.
@export_range(0, 1, 0.01) var left_foot_brake_front_bias: float = 0.0:
	set(v):
		left_foot_brake_front_bias = v
		emit_changed()
## On the rear axle alone. 0: this kart has none.
@export_range(0, 900, 5) var handbrake_torque: float = 0.0:
	set(v):
		handbrake_torque = v
		emit_changed()
@export_group("Drive")
## At the motor, N m.
@export_range(1, 80, 0.1) var peak_motor_torque: float = 16.0:
	set(v):
		peak_motor_torque = v
		emit_changed()
## W
@export_range(500, 40000, 10) var motor_power: float = 2790.0:
	set(v):
		motor_power = v
		emit_changed()
@export_range(2000, 14000, 50) var motor_rpm: float = 8000.0:
	set(v):
		motor_rpm = v
		emit_changed()
@export_range(2, 14, 0.01) var gear_ratio: float = 4.6:
	set(v):
		gear_ratio = v
		emit_changed()
## Motor braking with the throttle closed, N m.
@export_range(0, 20, 0.1) var regen: float = 5.0:
	set(v):
		regen = v
		emit_changed()
## Limiter of the drift kart.
@export var power_mode: PowerMode = PowerMode.MODE_3:
	set(v):
		power_mode = v
		emit_changed()
## Pedal to motor, both 0 to 1. Empty: straight.
@export var throttle_response_curve: Curve = null:
	set(v):
		throttle_response_curve = v
		emit_changed()
## Share of the peak torque in modes 1 to 3.
@export var mode_torque: PackedFloat32Array = PackedFloat32Array([1, 1, 1]):
	set(v):
		mode_torque = v
		emit_changed()
## Share of the top revs.
@export var mode_revs: PackedFloat32Array = PackedFloat32Array([1, 1, 1]):
	set(v):
		mode_revs = v
		emit_changed()
## How fast the motor follows the pedal, full strokes a second. 0: at once.
@export var mode_ramp: PackedFloat32Array = PackedFloat32Array([0, 0, 0]):
	set(v):
		mode_ramp = v
		emit_changed()

static func open(name: String) -> KartSetupResource:
	return load(DIR % name)

func drifts() -> bool:
	return discipline == Discipline.DRIFT_SLEEVE

## A copy of a kart's numbers with this setup on it.
func fit(base: Dictionary) -> Dictionary:
	var s := base.duplicate()
	var shift: float = (front_weight - base.front_share) * base.wheelbase + base.get("shift", 0.0)     # the centre of mass moves ahead in the bodywork
	s.merge({
		"sleeves": drifts(), "steer_max": deg_to_rad(max_steering_angle_deg), "ackermann": ackermann,
		"caster": deg_to_rad(caster_deg), "kpi": deg_to_rad(kingpin_deg), "scrub": scrub_radius, "trail": caster_trail, "assist": counter_steer_assist_strength, "line_help": line_help, "radius": corner_radius,
		"mu": rear_grip * RUBBER, "front_grip": front_lateral_grip / rear_grip, "alpha_p_f": deg_to_rad(front_slip_peak_deg), "alpha_p": deg_to_rad(rear_slip_peak_deg), "heat": tyre_heat,
		"sleeve_mu": rear_sleeve_friction, "sleeve_hold": sleeve_static_ratio, "sleeve_slip": deg_to_rad(slip_breakaway_threshold),
		"front_share": front_weight, "shift": shift, "outline": base.outline.map(func(p: Array) -> Array: return [p[0] - shift, p[1]]), "mass_kart": chassis_mass, "cg_kart": chassis_cg_height, "frame_k": frame_stiffness,
		"brake_max": brake_torque, "brake_front": left_foot_brake_front_bias, "hand_max": handbrake_torque,
		"motor_torque": peak_motor_torque, "motor_power": motor_power, "motor_rpm": motor_rpm, "ratio": gear_ratio, "regen": regen,
	}, true)
	if drifts():
		var m := int(power_mode)
		s.merge({"motor_torque": peak_motor_torque * mode_torque[m], "motor_power": motor_power * mode_torque[m], "revs": mode_revs[m], "ramp": mode_ramp[m], "power_mode": m + 1, "pedal": pedal()}, true)
	return s

## The throttle curve at 33 even steps.
func pedal() -> PackedFloat64Array:
	var out := PackedFloat64Array()
	for i in 33:
		var x := i / 32.0
		out.append(clampf(throttle_response_curve.sample_baked(x), 0.0, 1.0) if throttle_response_curve else x)
	return out
