class_name NativeKartAudio
extends Node
## Desktop and mobile back end: looped noise and tone sources through the engine's native buses.
## Loops, players, buses and filters are made once; each frame only sets numbers on them.

const RATE := 32000
const S := TyreAudioModel.STRIDE

class Voice:
	var p: AudioStreamPlayer
	var g := 0.0
	func to(v: float) -> void:
		# Cut at once, rise over a few frames.
		g = 0.0 if v <= 0.0 else lerpf(g, v, 0.45)
		p.volume_db = -80.0 if g < 0.0001 else linear_to_db(g)

var roll: Array[Voice] = []
var rum: Array[Voice] = []
var cav: Array[Voice] = []
var scr: Array[Voice] = []
var sq: Array[Voice] = []
var ridge: Array[Voice] = []
var grit: Array[Voice] = []
var f_roll: Array[AudioEffectBandPassFilter] = []
var f_scr: Array[AudioEffectHighPassFilter] = []
var rev: AudioEffectReverb
var out_bus := 0
var motor: Voice
var motor2: Voice
var inv: Voice
var bang: Voice
var bang_hi: Voice
var chain: Voice
var wind: Voice
var rubv: Voice
var bed: Voice
var veil: Array[AudioEffectLowPassFilter] = []
var knock: AudioStreamPlayer
var tone: AudioStreamPlayer

func _bus(n: String, to: String) -> int:
	var i := AudioServer.bus_count
	AudioServer.add_bus(i)
	AudioServer.set_bus_name(i, n)
	AudioServer.set_bus_send(i, to)
	return i

func _wav(sec: float, fn: Callable, looped := true) -> AudioStreamWAV:
	var n := int(sec * RATE)
	var f := PackedFloat32Array()
	f.resize(n)
	fn.call(f)
	var mean := 0.0
	for i in n:
		mean += f[i] / n
	for i in n:
		f[i] -= mean
	# Join the ends so that the loop has no click.
	var x := int(RATE * 0.02) if looped else 0
	var b := PackedByteArray()
	b.resize((n - x) * 2)
	for i in n - x:
		var v := f[i]
		if i < x:
			v = v * sin(PI * 0.5 * i / x) + f[n - x + i] * cos(PI * 0.5 * i / x)
		b.encode_s16(i * 2, int(clampf(v, -1.0, 1.0) * 32000))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.data = b
	if looped:
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_end = n - x
	return w

func _voice(s: AudioStream, bus: String) -> Voice:
	var v := Voice.new()
	v.p = AudioStreamPlayer.new()
	v.p.stream = s
	v.p.bus = bus
	v.p.volume_db = -80
	add_child(v.p)
	v.p.play(randf() * 0.8)
	return v

## Exact number of cycles, so tones loop without a join.
func _tone(f: float, parts: Array) -> AudioStreamWAV:
	var n := RATE    # one second, so any whole-number frequency closes
	var b := PackedByteArray()
	b.resize(n * 2)
	for i in n:
		var v := 0.0
		for k in parts.size():
			v += parts[k] * sin(TAU * f * (k + 1) * i / RATE)
		b.encode_s16(i * 2, int(clampf(v, -1.0, 1.0) * 32000))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.data = b
	w.loop_mode = AudioStreamWAV.LOOP_FORWARD
	w.loop_end = n
	return w

## Machine noise with a pitch but no steady tone: the pitch wanders from turn to turn and a band of
## noise sits round it. Clean looped tones are what make an engine drone.
func _rough(f0: float, parts: Array, wander: float, hiss: float) -> AudioStreamWAV:
	return _wav(3.0, func(f: PackedFloat32Array) -> void:
		var ph := 0.0
		var j := 0.0
		var amp := 1.0
		var y1 := 0.0
		var y2 := 0.0
		var r := exp(-PI * f0 * 0.8 / RATE)
		var c := 2.0 * r * cos(TAU * f0 * 1.15 / RATE)
		var g := sqrt(1.0 - r) * 2.0
		for i in f.size():
			j += 0.007 * (randf_range(-1, 1) - j)
			amp += 0.006 * (randf_range(0.0, 2.0) - amp)
			ph += TAU * f0 * (1.0 + j * wander) / RATE
			var v := 0.0
			for k in parts.size():
				v += parts[k] * sin(ph * (k + 1))
			var y := c * y1 - r * r * y2 + randf_range(-1, 1) * (1.0 - r)
			y2 = y1
			y1 = y
			f[i] = v * amp + y * hiss * g / (1.0 - r) * 0.06)

func _ready() -> void:
	out_bus = _bus("Kart", "Master")
	rev = AudioEffectReverb.new()
	rev.room_size = 0.30
	rev.damping = 0.8
	rev.wet = 0.12
	AudioServer.add_bus_effect(out_bus, rev)
	# A light veil for the driver's own view; opened up for the other cameras.
	for hz: float in [3400.0, 6000.0]:
		var lp := AudioEffectLowPassFilter.new()
		lp.cutoff_hz = hz
		lp.resonance = 0.4
		lp.db = AudioEffectFilter.FILTER_12DB
		AudioServer.add_bus_effect(out_bus, lp)
		veil.append(lp)
	var eq := AudioEffectEQ6.new()      # 32, 100, 320, 1000, 3200, 10000 Hz
	AudioServer.add_bus_effect(out_bus, eq)
	var amp := AudioEffectAmplify.new()
	amp.volume_db = 0.0
	AudioServer.add_bus_effect(out_bus, amp)
	var lim := AudioEffectHardLimiter.new()
	lim.ceiling_db = -1.0
	AudioServer.add_bus_effect(out_bus, lim)
	var white := func(f: PackedFloat32Array) -> void:
		for i in f.size(): f[i] = randf_range(-0.7, 0.7)
	var pink_w := _wav(2.0, func(f: PackedFloat32Array) -> void:
		var a := 0.0
		var b := 0.0
		var c := 0.0
		for i in f.size():
			var w := randf_range(-1, 1)
			a = 0.99765 * a + w * 0.099
			b = 0.963 * b + w * 0.2965
			c = 0.57 * c + w * 1.0527
			f[i] = (a + b + c + w * 0.18) * 0.16)
	var white_w := _wav(1.5, white)
	var rum_w := _wav(2.0, func(f: PackedFloat32Array) -> void:
		var a := 0.0
		var b := 0.0
		for i in f.size():
			a += 0.034 * (randf_range(-1, 1) - a)
			b += 0.034 * (a - b)
			f[i] = b * 5.0)
	# Noise ringing at 210 Hz: the air inside the tyre. Pitch follows load.
	var cav_w := _wav(2.0, func(f: PackedFloat32Array) -> void:
		var y1 := 0.0
		var y2 := 0.0
		var r := 0.982
		var c := 2.0 * r * cos(TAU * 210.0 / RATE)
		for i in f.size():
			var y := c * y1 - r * r * y2 + randf_range(-1, 1) * 0.011
			y2 = y1
			y1 = y
			f[i] = y)
	var sq_w := _wav(1.5, func(f: PackedFloat32Array) -> void:
		var ph := 0.0
		var j := 0.0
		for i in f.size():
			j += 0.006 * (randf_range(-1, 1) - j)
			ph += TAU * 1200.0 * (1.0 + j * 0.5) / RATE
			f[i] = (0.5 * asin(sin(ph)) * 0.64 + 0.22 * sin(ph * 1.011) + 0.1 * sin(ph * 2.02)) * (0.75 + 4.0 * j))
	# Fifty ridges a second at normal pitch.
	var ridge_w := _wav(1.02, func(f: PackedFloat32Array) -> void:
		for i in f.size():
			var t := fmod(float(i) / RATE, 0.02)
			f[i] = exp(-t * 330.0) * (0.75 * sin(TAU * 120.0 * t) + randf_range(-0.5, 0.5)))
	var grit_w := _wav(2.0, func(f: PackedFloat32Array) -> void:
		for n in 1200:
			var p := randi() % (f.size() - 60)
			var a := pow(randf(), 3.0)
			for i in 40: f[p + i] += a * randf_range(-1, 1) * exp(-i / 9.0))
	var pans := [-0.55, 0.55, -0.7, 0.7]
	for i in 4:
		var n := "Wheel%d" % i
		var b := _bus(n, "Kart")
		var pn := AudioEffectPanner.new()
		pn.pan = pans[i]
		AudioServer.add_bus_effect(b, pn)
		b = _bus(n + "Roll", n)
		var bp := AudioEffectBandPassFilter.new()
		AudioServer.add_bus_effect(b, bp)
		f_roll.append(bp)
		b = _bus(n + "Scrub", n)
		var hp := AudioEffectHighPassFilter.new()
		AudioServer.add_bus_effect(b, hp)
		f_scr.append(hp)
		roll.append(_voice(pink_w, n + "Roll"))
		rum.append(_voice(rum_w, n))
		cav.append(_voice(cav_w, n))
		scr.append(_voice(white_w, n + "Scrub"))
		sq.append(_voice(sq_w, n))
		ridge.append(_voice(ridge_w, n))
		grit.append(_voice(grit_w, n))
	motor = _voice(_rough(400.0, [0.60, 0.13, 0.03, 0.075, 0.075], 0.55, 0.12), "Kart")
	motor2 = _voice(_rough(580.0, [0.60, 0.10], 0.55, 0.12), "Kart")
	inv = _voice(_tone(4000.0, [0.4]), "Kart")
	bang = _voice(_rough(100.0, [0.24, 0.21, 0.18, 0.16, 0.12, 0.10, 0.08, 0.06, 0.05, 0.04], 0.45, 0.5), "Kart")
	bang_hi = _voice(_rough(100.0, [0.05, 0.05, 0.08, 0.12, 0.14, 0.14, 0.14, 0.12, 0.10, 0.09, 0.08], 0.45, 0.5), "Kart")
	chain = _voice(white_w, "Kart")
	wind = _voice(rum_w, "Kart")
	rubv = _voice(pink_w, "Kart")
	bed = _voice(pink_w, "Kart")
	knock = AudioStreamPlayer.new()
	knock.bus = "Kart"
	knock.stream = _wav(0.3, func(f: PackedFloat32Array) -> void:
		var a := 0.0
		for i in f.size():
			var t := float(i) / RATE
			a += 0.05 * (randf_range(-1, 1) - a)
			f[i] = (a * 3.2 + 0.5 * sin(TAU * 390.0 * t) * exp(-t * 16.0)) * exp(-t * 22.0), false)
	add_child(knock)
	tone = AudioStreamPlayer.new()
	tone.stream = _wav(0.3, func(f: PackedFloat32Array) -> void:
		for i in f.size(): f[i] = 0.35 * sin(TAU * 440.0 * i / RATE) * exp(-i / float(RATE) * 12.0), false)
	add_child(tone)

func write(a: PackedFloat32Array) -> void:
	for i in 4:
		var o := i * S
		roll[i].to(a[o] * 2.8)
		f_roll[i].cutoff_hz = maxf(60.0, a[o + 1])
		f_roll[i].resonance = clampf(a[o + 2] * 0.5, 0.1, 1.0)
		rum[i].to(a[o + 3] * 0.65)
		cav[i].to(a[o + 4] * 0.42)
		cav[i].p.pitch_scale = clampf(a[o + 5] / 210.0, 0.5, 2.0)
		scr[i].to(a[o + 6] * 2.4)
		f_scr[i].cutoff_hz = maxf(200.0, a[o + 7])
		sq[i].to(a[o + 8] * 0.4)
		sq[i].p.pitch_scale = clampf(a[o + 9] / 1200.0, 0.3, 2.0)
		ridge[i].to(a[o + 11])
		ridge[i].p.pitch_scale = clampf(a[o + 12] / 50.0, 0.05, 4.0)
		grit[i].to(a[o + 13])
	var ld := a[KartAudio.LOAD]
	var v := a[KartAudio.SPEED]
	var th := a[KartAudio.THROTTLE]
	var n := minf(1.0, v / 24.0)
	if a[KartAudio.KIND] < 0.5:
		var f1 := maxf(60.0, a[KartAudio.PITCH])
		motor.p.pitch_scale = f1 / 400.0
		motor2.p.pitch_scale = f1 / 400.0
		inv.p.pitch_scale = f1 * 3.6 / 4000.0
		var g := minf(1.0, v / 1.2) * (0.05 + 0.2 * absf(ld))
		motor.to(g)
		motor2.to(g * (0.10 + 0.85 * absf(ld) * exp(-v / 7.0)))
		inv.to(minf(1.0, v / 2.0) * absf(ld) * 0.02)
		bang.to(0.0)
		bang_hi.to(0.0)
	else:
		var hz := maxf(20.0, a[KartAudio.PITCH] / 60.0)
		var pipe := clampf((a[KartAudio.PITCH] - 6800.0) / 2600.0, 0.0, 1.0)
		var wob := 1.0 + randf_range(-0.03, 0.03) * (1.0 - minf(1.0, hz / 120.0))
		bang.p.pitch_scale = hz / 100.0 * wob
		bang_hi.p.pitch_scale = hz / 100.0 * wob
		bang.to(0.055 + 0.07 * th)
		bang_hi.to((0.015 + 0.10 * pipe) * (0.3 + 0.7 * th))
		motor.to(0.0)
		motor2.to(0.0)
		inv.to(0.0)
	chain.to(0.01 * n)
	wind.to(0.06 * n * n)
	rubv.to(a[KartAudio.RUB])
	bed.to(1.3 * sqrt(a[0] + a[S] + a[S * 2] + a[S * 3]))
	var hd := a[KartAudio.HEAD] > 0.5
	veil[0].cutoff_hz = 3400.0 if hd else 20000.0
	veil[1].cutoff_hz = 6000.0 if hd else 20000.0
	rev.wet = a[KartAudio.ECHO] * 0.25
	AudioServer.set_bus_volume_db(out_bus, linear_to_db(maxf(0.0001, a[KartAudio.MASTER])))
	if a[KartAudio.HIT] > 0.0 and (not knock.playing or knock.get_playback_position() > 0.09):
		knock.volume_db = linear_to_db(clampf(0.25 + a[KartAudio.HIT] / 7.0, 0.0, 1.4))
		knock.play()

func beep(high: bool) -> void:
	tone.pitch_scale = 2.0 if high else 1.0
	tone.play()
