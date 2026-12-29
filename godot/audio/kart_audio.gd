class_name KartAudio
extends Node
## Owns the sound of one kart. The model decides what each wheel sounds like; the back end makes it.
## Web builds use a Web Audio graph (graph.js). Everywhere else the engine's own mixer does the work.

const W := TyreAudioModel.STRIDE * 4
enum { KIND = W, PITCH, LOAD, SPEED, THROTTLE, MASTER, ECHO, HIT, RUB, RUB_V, HEAD }
const SIZE := 72      # rounded up to blocks of eight
## Balance and pitch follow a recording made in a real indoor electric kart: a motor tone from 330 Hz
## at walking pace to about 870 flat out, a wash of road noise as strong as the tone, and tyres that hiss
## round 2.8 kHz in the corners more than they sing.
const HISS := 2800.0          # centre of the scrub noise, Hz
const SING := 0.62            # squeal pitch

var model := TyreAudioModel.new()
var data := PackedFloat32Array()
var on := true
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
	data[MASTER] = 1.0 if on and active else 0.0
	data[ECHO] = model.echo
	data[HIT] = k.hit if k.hit > 0.35 else 0.0
	data[RUB] = clampf(k.rub / 8.0, 0.0, 0.7)
	data[RUB_V] = k.rub
	if web:
		# Plain numbers in fixed blocks: no strings, arrays or objects are made on the way over.
		for o in range(0, SIZE, 8):
			web.put(o, data[o], data[o + 1], data[o + 2], data[o + 3], data[o + 4], data[o + 5], data[o + 6], data[o + 7])
		web.flush()
	elif native:
		native.write(data)

## Motor tone for an axle speed in m/s.
static func motor_hz(v: float) -> float:
	return 320.0 + 590.0 * (1.0 - exp(-v / 9.5))

static func tune(d: PackedFloat32Array) -> void:
	for o in range(0, W, TyreAudioModel.STRIDE):
		d[o + TyreAudioModel.SCRUB_F] = HISS * clampf(d[o + TyreAudioModel.SCRUB_F] / 2300.0, 0.85, 1.2)
		d[o + TyreAudioModel.SQUEAL_F] *= SING

func beep(high: bool) -> void:
	if not on:
		return
	if web:
		web.beep(880.0 if high else 440.0, 0.5 if high else 0.16)
	elif native:
		native.beep(high)
