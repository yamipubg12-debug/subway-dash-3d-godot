class_name AudioEngine
extends Node

const SAMPLE_RATE: int = 22050

const BASS_NOTES: Array[float] = [
	82.41, 0.0, 82.41, 98.0, 110.0, 0.0, 98.0, 0.0,
	73.42, 0.0, 73.42, 82.41, 98.0, 0.0, 110.0, 123.47,
	82.41, 0.0, 82.41, 98.0, 110.0, 0.0, 123.47, 0.0,
	146.83, 0.0, 123.47, 0.0, 110.0, 98.0, 82.41, 0.0,
]

const LEAD_NOTES: Array[float] = [
	329.63, 0.0, 392.0, 0.0, 440.0, 0.0, 392.0, 329.63,
	293.66, 0.0, 329.63, 0.0, 392.0, 0.0, 0.0, 0.0,
	329.63, 0.0, 392.0, 440.0, 493.88, 0.0, 440.0, 392.0,
	587.33, 0.0, 493.88, 0.0, 440.0, 0.0, 392.0, 0.0,
]

var muted: bool = false
var music_playing: bool = false
var tempo: float = 132.0

var _music_player: AudioStreamPlayer = null
var _music_gen: AudioStreamGenerator = null
var _music_pb: AudioStreamGeneratorPlayback = null
var _sfx_players: Array[AudioStreamPlayer] = []
var _sfx_cursor: int = 0
var _sfx_cache: Dictionary = {}

var _step_index: int = 0
var _step_sample_pos: int = 0
var _phase_bass: float = 0.0
var _phase_lead: float = 0.0
var _phase_kick: float = 0.0
var _coin_streak: int = 0
var _last_coin_msec: int = 0

func _ready() -> void:
	_setup_players()
	_pregenerate_sfx()

func _setup_players() -> void:
	_music_gen = AudioStreamGenerator.new()
	_music_gen.mix_rate = float(SAMPLE_RATE)
	_music_gen.buffer_length = 0.16

	_music_player = AudioStreamPlayer.new()
	_music_player.name = "ProceduralMusicPlayer"
	_music_player.stream = _music_gen
	_music_player.volume_db = -10.0
	add_child(_music_player)

	for i in range(8):
		var sp := AudioStreamPlayer.new()
		sp.name = "SfxVoice_%d" % i
		sp.volume_db = -4.0
		add_child(sp)
		_sfx_players.append(sp)

func set_muted(is_muted: bool) -> void:
	muted = is_muted
	if muted and _music_player != null and _music_player.playing:
		_music_player.stop()
		_music_pb = null
	elif not muted and music_playing:
		_start_music_stream()

func set_tempo_from_speed(speed: float) -> void:
	tempo = minf(164.0, 128.0 + maxf(0.0, speed - 24.0) * 0.9)

func start_music() -> void:
	music_playing = true
	_step_index = 0
	_step_sample_pos = 0
	if not muted:
		_start_music_stream()

func _start_music_stream() -> void:
	if _music_player == null:
		return
	if not _music_player.playing:
		_music_player.play()
	_music_pb = _music_player.get_stream_playback() as AudioStreamGeneratorPlayback

func stop_music() -> void:
	music_playing = false
	if _music_player != null and _music_player.playing:
		_music_player.stop()
	_music_pb = null

func _process(_delta: float) -> void:
	if muted or not music_playing or _music_pb == null:
		return
	var frames_avail: int = _music_pb.get_frames_available()
	if frames_avail <= 0:
		return
	var step_samples: int = maxi(1, int((60.0 / tempo / 4.0) * float(SAMPLE_RATE)))
	var to_fill: int = mini(frames_avail, 1024)
	for _i in range(to_fill):
		var local_t: float = float(_step_sample_pos) / float(SAMPLE_RATE)
		var step_dur: float = float(step_samples) / float(SAMPLE_RATE)
		var env: float = exp(-local_t / maxf(0.02, step_dur * 0.55))
		var sample: float = 0.0

		# Kick on every 4th 16th note
		if _step_index % 4 == 0 and local_t < 0.12:
			var k_freq: float = lerpf(145.0, 38.0, clampf(local_t / 0.11, 0.0, 1.0))
			_phase_kick = fposmod(_phase_kick + k_freq / float(SAMPLE_RATE), 1.0)
			sample += sin(_phase_kick * TAU) * exp(-local_t * 28.0) * 0.44

		# Snare on 4, 12, 20, 28
		if _step_index % 8 == 4 and local_t < 0.08:
			var sn_env: float = exp(-local_t * 42.0)
			sample += (sin(local_t * 175.0 * TAU) * 0.5 + randf_range(-0.5, 0.5)) * sn_env * 0.24

		# Crisp hi-hat on odd 16ths
		if _step_index % 2 == 1 and local_t < 0.028:
			sample += randf_range(-1.0, 1.0) * exp(-local_t * 110.0) * 0.07

		# Funky bassline
		var bass_f: float = BASS_NOTES[_step_index]
		if bass_f > 0.0:
			_phase_bass = fposmod(_phase_bass + bass_f / float(SAMPLE_RATE), 1.0)
			var saw: float = 2.0 * _phase_bass - 1.0
			sample += saw * env * 0.20

		# Bright arcade triangle lead
		var lead_f: float = LEAD_NOTES[_step_index]
		if lead_f > 0.0:
			_phase_lead = fposmod(_phase_lead + lead_f / float(SAMPLE_RATE), 1.0)
			var tri: float = 1.0 - 4.0 * absf(_phase_lead - 0.5)
			sample += tri * env * 0.14

		sample = clampf(sample, -0.85, 0.85)
		_music_pb.push_frame(Vector2(sample, sample))

		_step_sample_pos += 1
		if _step_sample_pos >= step_samples:
			_step_sample_pos = 0
			_step_index = (_step_index + 1) % 32
			_phase_kick = 0.0

func _pregenerate_sfx() -> void:
	_sfx_cache["lane"] = _make_sweep_wav(220.0, 460.0, 0.08, "triangle", 0.35)
	_sfx_cache["jump"] = _make_sweep_wav(260.0, 620.0, 0.16, "sine", 0.45)
	_sfx_cache["super_jump"] = _make_sweep_wav(320.0, 980.0, 0.24, "triangle", 0.5)
	_sfx_cache["roll"] = _make_sweep_wav(340.0, 110.0, 0.14, "saw", 0.35)
	_sfx_cache["coin"] = _make_coin_wav(1.0)
	_sfx_cache["powerup"] = _make_arp_wav([523.25, 659.25, 783.99, 1046.5], 0.065, 0.45)
	_sfx_cache["board_on"] = _make_arp_wav([392.0, 587.33, 783.99], 0.075, 0.5)
	_sfx_cache["board_break"] = _make_noise_sweep_wav(420.0, 95.0, 0.28, 0.55)
	_sfx_cache["voxel_smash"] = _make_noise_sweep_wav(520.0, 120.0, 0.24, 0.62)
	_sfx_cache["stumble"] = _make_sweep_wav(180.0, 82.0, 0.22, "saw", 0.52)
	_sfx_cache["crash"] = _make_noise_sweep_wav(260.0, 42.0, 0.42, 0.68)
	_sfx_cache["whistle"] = _make_sweep_wav(1750.0, 2150.0, 0.22, "sine", 0.36)
	_sfx_cache["countdown"] = _make_sweep_wav(660.0, 660.0, 0.12, "triangle", 0.42)
	_sfx_cache["go"] = _make_sweep_wav(880.0, 1320.0, 0.22, "triangle", 0.48)
	_sfx_cache["click"] = _make_sweep_wav(740.0, 980.0, 0.05, "sine", 0.3)

func _build_wav(samples: PackedFloat32Array) -> AudioStreamWAV:
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = SAMPLE_RATE
	wav.stereo = false
	var bytes := PackedByteArray()
	bytes.resize(samples.size() * 2)
	for i in range(samples.size()):
		var v: int = clampi(int(samples[i] * 32767.0), -32768, 32767)
		bytes[i * 2] = v & 0xFF
		bytes[i * 2 + 1] = (v >> 8) & 0xFF
	wav.data = bytes
	return wav

func _make_sweep_wav(f0: float, f1: float, dur: float, wave: String, gain: float) -> AudioStreamWAV:
	var n: int = maxi(1, int(dur * float(SAMPLE_RATE)))
	var buf := PackedFloat32Array()
	buf.resize(n)
	var ph: float = 0.0
	for i in range(n):
		var t: float = float(i) / float(n)
		var freq: float = lerpf(f0, f1, t)
		ph = fposmod(ph + freq / float(SAMPLE_RATE), 1.0)
		var s: float = 0.0
		if wave == "triangle":
			s = 1.0 - 4.0 * absf(ph - 0.5)
		elif wave == "saw":
			s = 2.0 * ph - 1.0
		else:
			s = sin(ph * TAU)
		var env: float = (1.0 - t) * minf(1.0, t * 22.0)
		buf[i] = s * env * gain
	return _build_wav(buf)

func _make_coin_wav(pitch_mul: float) -> AudioStreamWAV:
	return _make_arp_wav([987.77 * pitch_mul, 1318.51 * pitch_mul], 0.055, 0.42)

func _make_arp_wav(notes: Array, note_dur: float, gain: float) -> AudioStreamWAV:
	var per_note: int = maxi(1, int(note_dur * float(SAMPLE_RATE)))
	var total: int = per_note * notes.size()
	var buf := PackedFloat32Array()
	buf.resize(total)
	var ph: float = 0.0
	for ni in range(notes.size()):
		var freq: float = float(notes[ni])
		for i in range(per_note):
			var t: float = float(i) / float(per_note)
			ph = fposmod(ph + freq / float(SAMPLE_RATE), 1.0)
			var s: float = sin(ph * TAU) * 0.7 + (1.0 - 4.0 * absf(ph - 0.5)) * 0.3
			buf[ni * per_note + i] = s * (1.0 - t * 0.65) * gain
	return _build_wav(buf)

func _make_noise_sweep_wav(f0: float, f1: float, dur: float, gain: float) -> AudioStreamWAV:
	var n: int = maxi(1, int(dur * float(SAMPLE_RATE)))
	var buf := PackedFloat32Array()
	buf.resize(n)
	var ph: float = 0.0
	for i in range(n):
		var t: float = float(i) / float(n)
		var freq: float = lerpf(f0, f1, t)
		ph = fposmod(ph + freq / float(SAMPLE_RATE), 1.0)
		var tone: float = sin(ph * TAU) * 0.55
		var noise: float = randf_range(-0.55, 0.55)
		buf[i] = (tone + noise) * pow(1.0 - t, 1.4) * gain
	return _build_wav(buf)

func _play_key(key: String, pitch: float = 1.0) -> void:
	if muted or not _sfx_cache.has(key) or _sfx_players.is_empty():
		return
	var p: AudioStreamPlayer = _sfx_players[_sfx_cursor]
	_sfx_cursor = (_sfx_cursor + 1) % _sfx_players.size()
	p.stream = _sfx_cache[key]
	p.pitch_scale = pitch
	p.play()

func play_coin() -> void:
	var now: int = Time.get_ticks_msec()
	if now - _last_coin_msec < 450:
		_coin_streak = mini(10, _coin_streak + 1)
	else:
		_coin_streak = 0
	_last_coin_msec = now
	_play_key("coin", 1.0 + float(_coin_streak) * 0.045)

func play_lane_switch() -> void: _play_key("lane")
func play_jump(super_jump: bool) -> void: _play_key("super_jump" if super_jump else "jump")
func play_roll() -> void: _play_key("roll")
func play_powerup() -> void: _play_key("powerup")
func play_hoverboard_activate() -> void: _play_key("board_on")
func play_hoverboard_break() -> void: _play_key("board_break")
func play_voxel_smash() -> void: _play_key("voxel_smash", randf_range(0.92, 1.12))
func play_stumble() -> void: _play_key("stumble")
func play_crash() -> void: _play_key("crash")
func play_whistle() -> void: _play_key("whistle")
func play_click() -> void: _play_key("click")
func play_countdown(digit: int) -> void: _play_key("go" if digit <= 0 else "countdown", 1.0 if digit <= 0 else (0.9 + float(3 - digit) * 0.1))
