class_name KartCollisionAudio
extends AudioStreamPlayer3D
## Knocks and scrapes for one kart, made from its contact signals. A knock is two falling sines, low
## for a wall, higher for another kart, duller for tyres. A scrape is noise through a band that climbs
## with sliding speed, chattering as the plastic ribs go by. On desktop the samples are computed here;
## in a browser the same recipe runs on Web Audio nodes (graph.js), which costs the game nothing.

var playback: AudioStreamGeneratorPlayback
var sample_rate := 44100.0
var web: JavaScriptObject
var slot := 0                        # which of the ten karts, for the browser's scrape voices
var ear: Node3D                      # the camera
var on := true

var impact_env := 0.0
var impact_amp := 0.0
var pitch_mult := 1.0
var phase_low := 0.0
var phase_mid := 0.0
var target_scrape_speed := 0.0
var smooth_scrape_speed := 0.0
var bp_low := 0.0
var bp_band := 0.0
var chatter_phase := 0.0

func _ready() -> void:
	bus = "Effects" if AudioServer.get_bus_index("Effects") >= 0 else "Master"
	unit_size = 5.0
	max_distance = 45.0
	if OS.has_feature("web"):
		web = JavaScriptBridge.get_interface("KartAudio")
		return
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = sample_rate
	gen.buffer_length = 0.05
	stream = gen

func on_barrier_impact(normal_impulse: float, slide_speed: float, material_type: String, _pos: Vector3, _norm: Vector3) -> void:
	pitch_mult = 1.0 if material_type == "hdpe" else 0.65
	_trigger_impulse(normal_impulse, 45.0, 550.0)
	target_scrape_speed = maxf(target_scrape_speed, slide_speed)

func on_kart_collision(normal_impulse: float, slide_speed: float, _local_pos: Vector3, _other: Node3D) -> void:
	pitch_mult = 1.35
	_trigger_impulse(normal_impulse, 35.0, 450.0)
	target_scrape_speed = maxf(target_scrape_speed, slide_speed * 0.85)

func _trigger_impulse(impulse: float, min_imp: float, scale_imp: float) -> void:
	if impulse > min_imp:
		var new_amp := clampf((impulse - min_imp) / scale_imp, 0.05, 1.0)
		if new_amp > impact_amp * impact_env:
			impact_amp = new_amp
			impact_env = 1.0
			if web and on:
				var p := _place()
				web.knock(new_amp * p.x, pitch_mult, p.y)

## Loudness and left-right position of this kart from where the camera is.
func _place() -> Vector2:
	if ear == null or not is_inside_tree():
		return Vector2(1, 0)
	var d := global_position - ear.global_position
	return Vector2(1.0 / (1.0 + pow(d.length() / 5.0, 2.0)), clampf(d.normalized().dot(ear.global_basis.x), -1.0, 1.0) * clampf(d.length() / 3.0, 0.0, 0.8))

func _process(delta: float) -> void:
	smooth_scrape_speed = lerpf(smooth_scrape_speed, target_scrape_speed, clampf(delta * 25.0, 0.0, 1.0))
	target_scrape_speed = maxf(0.0, target_scrape_speed - delta * 18.0)
	if smooth_scrape_speed < 0.05 and target_scrape_speed == 0.0:
		smooth_scrape_speed = 0.0
	if web:
		impact_env *= exp(-delta / 0.045)
		var p := _place()
		web.scrape(slot, smooth_scrape_speed if on else 0.0, pitch_mult, p.x, p.y)
		return
	# Nothing to say: let the stream rest instead of pushing silence.
	var busy := on and (impact_env > 0.001 or smooth_scrape_speed > 0.25)
	if busy and not playing:
		play()
		playback = get_stream_playback()
	elif not busy and playing:
		stop()
		playback = null
	if not playback:
		return
	for i in playback.get_frames_available():
		var s := sample()
		playback.push_frame(Vector2(s, s))

## One sample of the recipe.
func sample() -> float:
	var out_sample := 0.0
	if impact_env > 0.001:
		var f_low := lerpf(52.0, 135.0, impact_env) * pitch_mult
		var f_mid := lerpf(160.0, 290.0, impact_env) * pitch_mult
		phase_low = fmod(phase_low + f_low / sample_rate, 1.0)
		phase_mid = fmod(phase_mid + f_mid / sample_rate, 1.0)
		out_sample += (sin(phase_low * TAU) * 0.75 + sin(phase_mid * TAU) * 0.25) * impact_env * impact_amp * 0.85
		impact_env *= exp(-1.0 / (0.045 * sample_rate))
	if smooth_scrape_speed > 0.25:
		var norm_spd := clampf(smooth_scrape_speed / 14.0, 0.0, 1.0)
		var center_hz := lerpf(620.0, 1850.0, norm_spd) * pitch_mult
		var f_coeff := 2.0 * sin(PI * center_hz / sample_rate)
		bp_low += f_coeff * bp_band
		var high := randf_range(-1.0, 1.0) - bp_low - 0.22 * bp_band
		bp_band += f_coeff * high
		chatter_phase = fmod(chatter_phase + lerpf(32.0, 58.0, norm_spd) / sample_rate, 1.0)
		out_sample += bp_band * norm_spd * (0.75 + 0.25 * sin(chatter_phase * TAU)) * 0.45
	return clampf(out_sample, -1.0, 1.0)
