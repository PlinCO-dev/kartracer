class_name KartAudio
extends Node
## Owns the sound of one kart. The model decides what each wheel sounds like; the back end makes it.
## Web builds use a Web Audio graph (graph.js). Everywhere else the engine's own mixer does the work.

const W := TyreAudioModel.STRIDE * 4
var open_air := false            # no walls and roof to throw the sound back
enum { KIND = W, PITCH, LOAD, SPEED, THROTTLE, MASTER, ECHO, HEAD, ENGINE, EFFECTS }
const SIZE := 72      # rounded up to blocks of eight
## Balance follows a recording made in a real indoor electric kart: a wash of road noise as strong as the
## motor, and tyres that hiss round 2.8 kHz in the corners more than they sing. The motor itself is a soft
## hum an octave below the recorded whine, because the real one is tiring to listen to for a whole race.
const HISS := 2800.0          # centre of the scrub noise, Hz
const SING := 0.62            # squeal pitch

var model := TyreAudioModel.new()
var data := PackedFloat32Array()
var on := true              # tyres, knocks, wind and signals
var engine_on := true       # every motor, the rivals' too
var in_helmet := true       # driver's own view: slightly muffled. Every other camera hears it open.
var web: JavaScriptObject
var native: NativeKartAudio

func _ready() -> void:
	data.resize(SIZE)
	if OS.has_feature("web"):
		web = JavaScriptBridge.get_interface("KartAudio")   # graph.js, loaded by the page
	else:
		native = NativeKartAudio.new()
		add_child(native)

func update(k: KartPhysicsSolver, active: bool) -> void:
	model.update(k)
	for i in W:
		data[i] = model.out[i]
	tune(data)
	data[HEAD] = 1.0 if in_helmet else 0.0
	data[KIND] = k._kind
	data[PITCH] = motor_hz(absf(k.axle_w) * 0.14) if k._kind == KartSpecs.ELECTRIC else k.rpm()
	var full := k.full_torque()       # what it could give at these revs, so a capped motor still sounds hard at work
	data[LOAD] = clampf(k.drive_torque / full, -1.0, 1.0)
	data[SPEED] = k.speed()
	data[THROTTLE] = k.throttle
	data[MASTER] = 1.0 if active else 0.0
	data[ENGINE] = 1.0 if engine_on else 0.0
	data[EFFECTS] = 1.0 if on else 0.0
	data[ECHO] = model.echo * (0.15 if open_air else 1.0)
	if web:
		# Plain numbers in fixed blocks: no strings, arrays or objects are made on the way over.
		for o in range(0, SIZE, 8):
			web.put(o, data[o], data[o + 1], data[o + 2], data[o + 3], data[o + 4], data[o + 5], data[o + 6], data[o + 7])
		web.flush()
	elif native:
		native.write(data)

## Motor tone for an axle speed in m/s.
static func motor_hz(v: float) -> float:
	return 160.0 + 295.0 * (1.0 - exp(-v / 9.5))

static func tune(d: PackedFloat32Array) -> void:
	for o in range(0, W, TyreAudioModel.STRIDE):
		d[o + TyreAudioModel.SCRUB_F] = HISS * clampf(d[o + TyreAudioModel.SCRUB_F] / 2300.0, 0.85, 1.2)
		d[o + TyreAudioModel.SQUEAL_F] *= SING

## Motors of the nearest rivals, as heard from the camera.
func rivals(list: Array, me: Racer, ear: Node3D, active: bool) -> void:
	var near: Array = []
	for q: Racer in list:
		if q != me:
			near.append([ear.global_position.distance_to(q.body.global_position), q])
	near.sort_custom(func(a, b) -> bool: return a[0] < b[0])
	for i in 3:
		var hz := 160.0
		var load := 0.0
		var loud := 0.0
		var pan := 0.0
		if i < near.size() and engine_on and active:
			var k: KartPhysicsSolver = near[i][1].body.solver
			var v := absf(k.axle_w) * 0.14
			hz = motor_hz(v) if k._kind == KartSpecs.ELECTRIC else k.rpm() / 24.0
			load = clampf(k.drive_torque / k.full_torque(), 0.0, 1.0)
			loud = clampf(v / 2.0, 0.0, 1.0) / (1.0 + pow(near[i][0] / 4.0, 2.0))
			var d: Vector3 = near[i][1].body.global_position - ear.global_position
			pan = clampf(d.normalized().dot(ear.global_basis.x), -1.0, 1.0) * 0.8
		if web:
			web.rival(i, hz, load, loud, pan)
		elif native:
			native.rival(i, hz, load, loud)

## Race control wants attention: two notes, 880 then 660 Hz.
func chime() -> void:
	if not on:
		return
	if web:
		web.chime()
	elif native:
		native.chime()

func beep(high: bool) -> void:
	if not on:
		return
	if web:
		web.beep(880.0 if high else 440.0, 0.5 if high else 0.16)
	elif native:
		native.beep(high)
