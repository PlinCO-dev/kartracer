class_name KartAudio
extends Node
## Owns the sound of one kart. The model decides what each wheel sounds like; the back end makes it.
## Web builds use a Web Audio graph (graph.js). Everywhere else the engine's own mixer does the work.

const W := TyreAudioModel.STRIDE * 4
enum { KIND = W, PITCH, LOAD, SPEED, THROTTLE, MASTER, ECHO, HIT, RUB, RUB_V }
const SIZE := 72      # rounded up to blocks of eight

var model := TyreAudioModel.new()
var data := PackedFloat32Array()
var on := true
var web: JavaScriptObject
var native: NativeKartAudio

func _ready() -> void:
	data.resize(SIZE)
	if OS.has_feature("web"):
		JavaScriptBridge.eval(FileAccess.get_file_as_string("res://audio/graph.js"), true)
		web = JavaScriptBridge.get_interface("KartAudio")
	else:
		native = NativeKartAudio.new()
		add_child(native)

func update(k: KartPhysicsSolver, active: bool) -> void:
	model.update(k)
	for i in W:
		data[i] = model.out[i]
	data[KIND] = k._kind
	data[PITCH] = absf(k.axle_w) * 0.14 * 28.5 if k._kind == KartSpecs.ELECTRIC else k.rpm()
	var full: float = k._tq if k._kind == KartSpecs.ELECTRIC else 20.0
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

func beep(high: bool) -> void:
	if not on:
		return
	if web:
		web.beep(880.0 if high else 440.0, 0.5 if high else 0.16)
	elif native:
		native.beep(high)
