class_name AudioManager
extends Node

## Hybrid AudioManager for Lake Strike (Godot 4):
## - Auto-loads BGM & Catch Fanfare from `res://assets/audio/` (with @export overrides & procedural WAV fallbacks).
## - Dual AudioStreamPlayer BGM system with smooth crossfades (0.6s normal, 0.2s into FIGHT).
## - Dedicated Catch Fanfare player with auto BGM ducking & 4.5s max playback + fade-out.
## - PROCESS_MODE_ALWAYS so music stays alive at -6 dB during Pause Menu.

const SAMPLE_RATE := 22050
const SFX_POOL_SIZE := 10

@export_group("BGM Tracks (Auto-loaded from res://assets/audio/)")
@export var bgm_menu: AudioStream
@export var bgm_fishing: AudioStream
@export var bgm_fight: AudioStream
@export var bgm_results: AudioStream
@export var bgm_lake_ambience: AudioStream

@export_group("SFX Slots (Optional .wav / .ogg / .mp3)")
@export var sfx_cast_whoosh: AudioStream
@export var sfx_lure_plop: AudioStream
@export var sfx_big_splash: AudioStream
@export var sfx_reel_click: AudioStream
@export var sfx_tension_drag: AudioStream
@export var sfx_hit_chime: AudioStream
@export var sfx_catch_fanfare: AudioStream
@export var sfx_line_snap: AudioStream

@export_group("Mix Volumes (dB)")
@export_range(-20.0, 12.0, 0.5) var bgm_base_db: float = 3.0
@export_range(-30.0, 6.0, 0.5) var sfx_base_db: float = -9.0
@export_range(-40.0, 0.0, 0.5) var ambience_base_db: float = -22.0
@export_range(-30.0, 6.0, 0.5) var tension_max_offset_db: float = -2.0

var muted: bool = false
var sfx_enabled: bool = true
var sfx_volume: float = 1.0
var music_enabled: bool = true
var music_volume: float = 1.0
var ambience_enabled: bool = true
var ambience_volume: float = 1.0

# Dual BGM players for smooth crossfading
var _bgm_players: Array[AudioStreamPlayer] = []
var _bgm_gains: PackedFloat32Array = PackedFloat32Array([0.0, 0.0])
var _active_bgm_idx: int = 0
var _current_bgm_key: String = ""
var _bgm_crossfade_tween: Tween

# Dedicated Catch Fanfare player with auto-ducking & 4.5s cap
var _fanfare_player: AudioStreamPlayer
var _fanfare_gain: float = 0.0
var _fanfare_duck_gain: float = 1.0
var _fanfare_tween: Tween

# Pause Menu -6 dB duck multiplier
var _pause_duck_gain: float = 1.0

# Ambience, Tension Loop & One-Shot SFX Pool
var _ambience_player: AudioStreamPlayer
var _tension_player: AudioStreamPlayer
var _sfx_pool: Array[AudioStreamPlayer] = []
var _pool_cursor: int = 0
var _reel_click_cooldown: float = 0.0

var _bgm_tracks: Dictionary = {}
var _streams: Dictionary = {}


func _ready() -> void:
	# Keep AudioManager running smoothly during Pause Menu (with -6 dB BGM duck)
	process_mode = Node.PROCESS_MODE_ALWAYS
	_resolve_all_streams()
	_setup_players()


func _load_external_audio(base_name: String, should_loop: bool) -> AudioStream:
	for ext in ["mp3", "ogg", "wav"]:
		var path := "res://assets/audio/%s.%s" % [base_name, ext]
		if ResourceLoader.exists(path):
			var res := ResourceLoader.load(path)
			if res is AudioStream:
				var stream := res as AudioStream
				_configure_stream_loop(stream, should_loop)
				return stream
	return null


func _configure_stream_loop(stream: AudioStream, should_loop: bool) -> void:
	if stream is AudioStreamMP3:
		(stream as AudioStreamMP3).loop = should_loop
	elif stream is AudioStreamOggVorbis:
		(stream as AudioStreamOggVorbis).loop = should_loop
	elif stream is AudioStreamWAV:
		(stream as AudioStreamWAV).loop_mode = AudioStreamWAV.LOOP_FORWARD if should_loop else AudioStreamWAV.LOOP_DISABLED


func _resolve_bgm(export_stream: AudioStream, file_base: String) -> AudioStream:
	if export_stream != null:
		_configure_stream_loop(export_stream, true)
		return export_stream
	return _load_external_audio(file_base, true)


func _resolve_all_streams() -> void:
	# BGM tracks (loop = true)
	_bgm_tracks["menu"] = _resolve_bgm(bgm_menu, "bgm_menu")
	_bgm_tracks["fishing"] = _resolve_bgm(bgm_fishing, "bgm_fishing")
	_bgm_tracks["fight"] = _resolve_bgm(bgm_fight, "bgm_fight")
	_bgm_tracks["results"] = _resolve_bgm(bgm_results, "bgm_results")

	# Catch Fanfare (loop = false; external MP3 preferred, procedural WAV fallback)
	var ext_fanfare := sfx_catch_fanfare if sfx_catch_fanfare != null else _load_external_audio("sfx_catch_fanfare", false)
	if ext_fanfare != null:
		_configure_stream_loop(ext_fanfare, false)
		_streams["catch_fanfare"] = ext_fanfare
	else:
		_streams["catch_fanfare"] = _gen_catch_fanfare_wav()

	# Ambience & SFX with procedural WAV fallbacks
	_streams["ambience"] = bgm_lake_ambience if bgm_lake_ambience != null else _gen_ambience_wav()
	_streams["cast_whoosh"] = sfx_cast_whoosh if sfx_cast_whoosh != null else _gen_whoosh_wav()
	_streams["lure_plop"] = sfx_lure_plop if sfx_lure_plop != null else _gen_lure_plop_wav()
	_streams["big_splash"] = sfx_big_splash if sfx_big_splash != null else _gen_big_splash_wav()
	_streams["reel_click"] = sfx_reel_click if sfx_reel_click != null else _gen_reel_click_wav()
	_streams["tension_drag"] = sfx_tension_drag if sfx_tension_drag != null else _gen_tension_drag_wav()
	_streams["hit_chime"] = sfx_hit_chime if sfx_hit_chime != null else _gen_hit_chime_wav()
	_streams["line_snap"] = sfx_line_snap if sfx_line_snap != null else _gen_line_snap_wav()
	_streams["ui_click"] = _gen_ui_click_wav()
	_streams["timer_beep"] = _gen_timer_beep_wav()
	_streams["times_up"] = _gen_times_up_buzzer_wav()
	_streams["warning_beep"] = _gen_warning_beep_wav()


func _setup_players() -> void:
	# 1. Dual BGM players
	for i in range(2):
		var bgm_p := AudioStreamPlayer.new()
		bgm_p.name = "BGMPlayer_%d" % i
		bgm_p.volume_db = -80.0
		add_child(bgm_p)
		_bgm_players.append(bgm_p)

	# 2. Dedicated Catch Fanfare player
	_fanfare_player = AudioStreamPlayer.new()
	_fanfare_player.name = "CatchFanfarePlayer"
	_fanfare_player.volume_db = -80.0
	add_child(_fanfare_player)

	# 3. Looping lake ambience player
	_ambience_player = AudioStreamPlayer.new()
	_ambience_player.name = "AmbiencePlayer"
	_ambience_player.stream = _streams["ambience"]
	_ambience_player.volume_db = ambience_base_db
	add_child(_ambience_player)
	_ambience_player.play()

	# 4. Looping tension drag warning player
	_tension_player = AudioStreamPlayer.new()
	_tension_player.name = "TensionDragPlayer"
	_tension_player.stream = _streams["tension_drag"]
	_tension_player.volume_db = -80.0
	add_child(_tension_player)
	_tension_player.play()

	# 5. One-shot SFX pool
	for i in range(SFX_POOL_SIZE):
		var p := AudioStreamPlayer.new()
		p.name = "SFXPlayer_%d" % i
		p.volume_db = sfx_base_db
		add_child(p)
		_sfx_pool.append(p)


func _process(delta: float) -> void:
	# Smooth -6 dB BGM ducking (linear 0.501) while Pause Menu is active
	var target_pause_duck := 0.501 if get_tree().paused else 1.0
	_pause_duck_gain = lerpf(_pause_duck_gain, target_pause_duck, minf(1.0, delta * 10.0))

	_apply_live_bgm_volumes()


func _apply_live_bgm_volumes() -> void:
	# BGM tracks exclusively follow MUSIC controls; lake ambience exclusively follows AMBIENCE controls
	var music_master := music_volume if (music_enabled and music_volume > 0.001) else 0.0
	var amb_master := ambience_volume if (ambience_enabled and ambience_volume > 0.001) else 0.0
	var combined_duck := _pause_duck_gain * _fanfare_duck_gain

	for i in range(_bgm_players.size()):
		var p := _bgm_players[i]
		var g := _bgm_gains[i] * music_master * combined_duck
		if g <= 0.0005:
			p.volume_db = -80.0
		else:
			p.volume_db = linear_to_db(g) + bgm_base_db

	if _ambience_player != null:
		var amb_g := amb_master * _pause_duck_gain
		_ambience_player.volume_db = -80.0 if amb_g <= 0.0005 else (linear_to_db(amb_g) + ambience_base_db)

	if _fanfare_player != null:
		var sfx_master := sfx_volume if (sfx_enabled and sfx_volume > 0.001) else 0.0
		var fg := _fanfare_gain * sfx_master
		# Fanfare plays balanced slightly louder than standard SFX so the victory jingle pops cleanly
		_fanfare_player.volume_db = -80.0 if fg <= 0.0005 else (linear_to_db(fg) + sfx_base_db + 6.0)


func _get_free_sfx_player() -> AudioStreamPlayer:
	for p in _sfx_pool:
		if not p.playing:
			return p
	var chosen := _sfx_pool[_pool_cursor]
	_pool_cursor = (_pool_cursor + 1) % _sfx_pool.size()
	return chosen


func _play_oneshot(key: String, pitch_min: float = 1.0, pitch_max: float = 1.0, vol_offset_db: float = 0.0) -> void:
	if not sfx_enabled or sfx_volume <= 0.001:
		return
	var stream: AudioStream = _streams.get(key, null)
	if stream == null:
		return
	var p := _get_free_sfx_player()
	p.stream = stream
	p.pitch_scale = randf_range(pitch_min, pitch_max)
	p.volume_db = linear_to_db(sfx_volume) + sfx_base_db + vol_offset_db
	p.play()


# --- Public BGM & Settings API ---

func play_bgm(track_key: String, fade_duration: float = 0.6) -> void:
	var stream: AudioStream = _bgm_tracks.get(track_key, null)
	if stream == null:
		return
	if track_key == _current_bgm_key and _bgm_players[_active_bgm_idx].playing:
		return

	_current_bgm_key = track_key
	var old_idx := _active_bgm_idx
	var new_idx := 1 - _active_bgm_idx
	_active_bgm_idx = new_idx

	var new_player := _bgm_players[new_idx]
	var old_player := _bgm_players[old_idx]
	new_player.stream = stream
	_bgm_gains[new_idx] = 0.0
	new_player.play()

	if _bgm_crossfade_tween != null and _bgm_crossfade_tween.is_valid():
		_bgm_crossfade_tween.kill()

	var start_old := _bgm_gains[old_idx]
	_bgm_crossfade_tween = create_tween()
	_bgm_crossfade_tween.tween_method(func(t: float):
		_bgm_gains[new_idx] = t
		_bgm_gains[old_idx] = start_old * (1.0 - t)
	, 0.0, 1.0, maxf(0.05, fade_duration))
	_bgm_crossfade_tween.tween_callback(func():
		_bgm_gains[old_idx] = 0.0
		if old_player.playing:
			old_player.stop()
	)


func apply_settings(settings: SettingsStorage) -> void:
	sfx_enabled = settings.sfx_enabled
	sfx_volume = settings.sfx_volume
	music_enabled = settings.music_enabled
	music_volume = settings.music_volume
	ambience_enabled = settings.ambience_enabled
	ambience_volume = settings.ambience_volume
	_apply_live_bgm_volumes()


func toggle_mute() -> bool:
	muted = not muted
	var master_idx := AudioServer.get_bus_index("Master")
	if master_idx >= 0:
		AudioServer.set_bus_mute(master_idx, muted)
	return muted


# --- Public Gameplay SFX API ---

func play_ui_click() -> void:
	_play_oneshot("ui_click", 0.98, 1.04, -2.0)


func play_timer_beep() -> void:
	_play_oneshot("timer_beep", 1.0, 1.0, 0.5)


func play_times_up_buzzer() -> void:
	_play_oneshot("times_up", 1.0, 1.0, 2.0)


func play_warning_beep() -> void:
	_play_oneshot("warning_beep", 1.0, 1.04, 1.0)


func play_cast_whoosh() -> void:
	_play_oneshot("cast_whoosh", 0.96, 1.06, 0.0)


func play_lure_plop() -> void:
	_play_oneshot("lure_plop", 0.94, 1.08, 0.0)


func play_big_splash() -> void:
	_play_oneshot("big_splash", 0.90, 1.10, 1.5)


func play_splash(intensity: float = 1.0) -> void:
	if intensity > 1.1:
		play_big_splash()
	else:
		play_lure_plop()


func play_reel_click() -> void:
	_play_oneshot("reel_click", 0.92, 1.10, -4.0)


func play_hit_chime() -> void:
	_play_oneshot("hit_chime", 1.0, 1.0, 1.0)


func play_strike_alert() -> void:
	play_hit_chime()


## Plays Catch Fanfare for at most 4.5s + 0.5s smooth fade-out while ducking BGM.
func play_catch_fanfare() -> void:
	if not sfx_enabled or sfx_volume <= 0.001:
		return
	var stream: AudioStream = _streams.get("catch_fanfare", null)
	if stream == null:
		return

	if _fanfare_tween != null and _fanfare_tween.is_valid():
		_fanfare_tween.kill()

	_fanfare_player.stream = stream
	_fanfare_gain = 1.0
	_fanfare_player.play()

	_fanfare_tween = create_tween()
	# Duck BGM down to ~22% while fanfare plays
	_fanfare_tween.tween_property(self, "_fanfare_duck_gain", 0.22, 0.18)
	# Hold fanfare for max 4.2s, then smooth 0.55s fade-out + restore BGM
	_fanfare_tween.tween_interval(4.2)
	_fanfare_tween.tween_property(self, "_fanfare_gain", 0.0, 0.55)
	_fanfare_tween.parallel().tween_property(self, "_fanfare_duck_gain", 1.0, 0.55)
	_fanfare_tween.tween_callback(func():
		if _fanfare_player.playing:
			_fanfare_player.stop()
	)


## Immediately fades out Catch Fanfare and restores BGM if player clicks NEXT CAST early.
func stop_catch_fanfare() -> void:
	if _fanfare_tween != null and _fanfare_tween.is_valid():
		_fanfare_tween.kill()
	if not _fanfare_player.playing and _fanfare_duck_gain >= 0.99:
		return

	_fanfare_tween = create_tween().set_parallel(true)
	_fanfare_tween.tween_property(self, "_fanfare_gain", 0.0, 0.22)
	_fanfare_tween.tween_property(self, "_fanfare_duck_gain", 1.0, 0.28)
	_fanfare_tween.chain().tween_callback(func():
		if _fanfare_player.playing:
			_fanfare_player.stop()
	)


func play_line_snap() -> void:
	_play_oneshot("line_snap", 0.95, 1.05, 1.0)


func play_fail_cue() -> void:
	play_line_snap()


func update_continuous(delta: float, is_reeling: bool, tension: float) -> void:
	if is_reeling:
		_reel_click_cooldown -= delta
		if _reel_click_cooldown <= 0.0:
			play_reel_click()
			_reel_click_cooldown = 0.085
	else:
		_reel_click_cooldown = 0.0

	if _tension_player != null:
		if not _tension_player.playing:
			_tension_player.play()
		if sfx_enabled and sfx_volume > 0.001 and tension > 75.0:
			var over := clampf((tension - 75.0) / 25.0, 0.0, 1.0)
			var target_db := lerpf(-24.0, tension_max_offset_db, over) + linear_to_db(sfx_volume) + sfx_base_db
			var target_pitch := lerpf(0.95, 1.35, over)
			_tension_player.volume_db = lerpf(_tension_player.volume_db, target_db, minf(1.0, delta * 10.0))
			_tension_player.pitch_scale = lerpf(_tension_player.pitch_scale, target_pitch, minf(1.0, delta * 10.0))
		else:
			_tension_player.volume_db = lerpf(_tension_player.volume_db, -80.0, minf(1.0, delta * 12.0))


# --- Procedural AudioStreamWAV Fallbacks ---

func _build_wav_from_floats(samples: PackedFloat32Array, loop: bool = false) -> AudioStreamWAV:
	var count := samples.size()
	var data := PackedByteArray()
	data.resize(count * 2)
	for i in range(count):
		var v := clampi(roundi(samples[i] * 32767.0), -32768, 32767)
		data[i * 2] = v & 0xFF
		data[i * 2 + 1] = (v >> 8) & 0xFF

	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = SAMPLE_RATE
	wav.stereo = false
	wav.data = data
	if loop:
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_begin = 0
		wav.loop_end = count
	return wav


func _gen_ambience_wav() -> AudioStreamWAV:
	var n := SAMPLE_RATE * 3
	var buf := PackedFloat32Array()
	buf.resize(n)
	var brown := 0.0
	for i in range(n):
		var w := randf_range(-1.0, 1.0)
		brown = (brown + 0.024 * w) / 1.024
		buf[i] = clampf(brown * 0.65, -0.8, 0.8)
	var seam := 2048
	for i in range(seam):
		var t := float(i) / float(seam)
		buf[n - seam + i] = lerpf(buf[n - seam + i], buf[i], t)
	return _build_wav_from_floats(buf, true)


func _gen_whoosh_wav() -> AudioStreamWAV:
	var n := int(SAMPLE_RATE * 0.38)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var lp := 0.0
	for i in range(n):
		var ratio := float(i) / float(n)
		var env := sin(ratio * PI)
		var alpha := 0.10 + env * 0.48
		lp = lerpf(lp, randf_range(-1.0, 1.0), alpha)
		buf[i] = lp * env * 0.55
	return _build_wav_from_floats(buf, false)


func _gen_lure_plop_wav() -> AudioStreamWAV:
	var n := int(SAMPLE_RATE * 0.22)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var ph := 0.0
	var lp := 0.0
	for i in range(n):
		var ratio := float(i) / float(n)
		var freq := lerpf(360.0, 105.0, minf(1.0, ratio * 2.2))
		ph += freq / float(SAMPLE_RATE)
		lp = lerpf(lp, randf_range(-1.0, 1.0), 0.25)
		var env := pow(1.0 - ratio, 2.0)
		buf[i] = (sin(ph * TAU) * 0.65 + lp * 0.35) * env * 0.6
	return _build_wav_from_floats(buf, false)


func _gen_big_splash_wav() -> AudioStreamWAV:
	var n := int(SAMPLE_RATE * 0.46)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var ph := 0.0
	var lp := 0.0
	for i in range(n):
		var ratio := float(i) / float(n)
		var freq := lerpf(240.0, 62.0, minf(1.0, ratio * 1.8))
		ph += freq / float(SAMPLE_RATE)
		lp = lerpf(lp, randf_range(-1.0, 1.0), 0.32 * (1.0 - ratio * 0.6))
		var env := pow(1.0 - ratio, 1.65)
		buf[i] = (sin(ph * TAU) * 0.45 + lp * 0.85) * env * 0.72
	return _build_wav_from_floats(buf, false)


func _gen_reel_click_wav() -> AudioStreamWAV:
	var n := int(SAMPLE_RATE * 0.028)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var ph := 0.0
	for i in range(n):
		var ratio := float(i) / float(n)
		ph += 1120.0 / float(SAMPLE_RATE)
		var sq := 1.0 if sin(ph * TAU) >= 0.0 else -1.0
		var env := pow(1.0 - ratio, 2.5)
		buf[i] = sq * env * 0.28
	return _build_wav_from_floats(buf, false)


func _gen_tension_drag_wav() -> AudioStreamWAV:
	var n := int(SAMPLE_RATE * 0.5)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var ph1 := 0.0
	var ph2 := 0.0
	for i in range(n):
		ph1 = fmod(ph1 + 680.0 / float(SAMPLE_RATE), 1.0)
		ph2 = fmod(ph2 + 18.0 / float(SAMPLE_RATE), 1.0)
		var tri := 4.0 * absf(ph1 - 0.5) - 1.0
		var mod := 0.65 + 0.35 * sin(ph2 * TAU)
		buf[i] = tri * mod * 0.38
	return _build_wav_from_floats(buf, true)


func _gen_hit_chime_wav() -> AudioStreamWAV:
	var n := int(SAMPLE_RATE * 0.36)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var ph1 := 0.0
	var ph2 := 0.0
	var split := int(SAMPLE_RATE * 0.08)
	for i in range(n):
		var s := 0.0
		var t1 := float(i) / float(n)
		ph1 += 784.0 / float(SAMPLE_RATE)
		s += sin(ph1 * TAU) * pow(1.0 - t1, 1.8) * 0.45
		if i >= split:
			var t2 := float(i - split) / float(n - split)
			ph2 += 1174.66 / float(SAMPLE_RATE)
			s += sin(ph2 * TAU) * pow(1.0 - t2, 1.6) * 0.52
		buf[i] = clampf(s, -0.9, 0.9)
	return _build_wav_from_floats(buf, false)


func _gen_catch_fanfare_wav() -> AudioStreamWAV:
	var notes := [523.25, 659.25, 783.99, 1046.5]
	var step_n := int(SAMPLE_RATE * 0.11)
	var total_n := int(SAMPLE_RATE * 0.78)
	var buf := PackedFloat32Array()
	buf.resize(total_n)
	for idx in range(notes.size()):
		var start := idx * step_n
		var dur := total_n - start
		var freq: float = notes[idx]
		var ph := 0.0
		for j in range(dur):
			var r := float(j) / float(dur)
			ph += freq / float(SAMPLE_RATE)
			var tri := 4.0 * absf(fmod(ph, 1.0) - 0.5) - 1.0
			var env := pow(1.0 - r, 1.7)
			buf[start + j] = clampf(buf[start + j] + tri * env * 0.32, -0.9, 0.9)
	return _build_wav_from_floats(buf, false)


func _gen_line_snap_wav() -> AudioStreamWAV:
	var n := int(SAMPLE_RATE * 0.34)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var ph := 0.0
	for i in range(n):
		var r := float(i) / float(n)
		var freq := lerpf(540.0, 95.0, pow(r, 0.65))
		ph += freq / float(SAMPLE_RATE)
		var snap := randf_range(-1.0, 1.0) * (1.0 - minf(1.0, r * 10.0)) * 0.65
		var env := pow(1.0 - r, 1.6)
		buf[i] = clampf((sin(ph * TAU) * 0.55 + snap) * env * 0.7, -0.9, 0.9)
	return _build_wav_from_floats(buf, false)


func _gen_ui_click_wav() -> AudioStreamWAV:
	var n := int(SAMPLE_RATE * 0.055)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var ph := 0.0
	for i in range(n):
		var r := float(i) / float(n)
		var freq := lerpf(920.0, 1380.0, minf(1.0, r * 2.5))
		ph += freq / float(SAMPLE_RATE)
		var env := pow(1.0 - r, 2.2)
		buf[i] = sin(ph * TAU) * env * 0.38
	return _build_wav_from_floats(buf, false)


func _gen_timer_beep_wav() -> AudioStreamWAV:
	var n := int(SAMPLE_RATE * 0.09)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var ph := 0.0
	for i in range(n):
		var r := float(i) / float(n)
		ph += 1046.5 / float(SAMPLE_RATE)
		var env := pow(1.0 - r, 1.6)
		buf[i] = sin(ph * TAU) * env * 0.45
	return _build_wav_from_floats(buf, false)


func _gen_times_up_buzzer_wav() -> AudioStreamWAV:
	var n := int(SAMPLE_RATE * 0.68)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var ph1 := 0.0
	var ph2 := 0.0
	for i in range(n):
		var r := float(i) / float(n)
		var f1 := 440.0 if r < 0.35 else 330.0
		var f2 := 660.0 if r < 0.35 else 495.0
		ph1 += f1 / float(SAMPLE_RATE)
		ph2 += f2 / float(SAMPLE_RATE)
		var s1 := 1.0 if sin(ph1 * TAU) >= 0.0 else -1.0
		var s2 := sin(ph2 * TAU)
		var env := 1.0 if r < 0.75 else (1.0 - (r - 0.75) / 0.25)
		buf[i] = clampf((s1 * 0.28 + s2 * 0.35) * env, -0.85, 0.85)
	return _build_wav_from_floats(buf, false)


func _gen_warning_beep_wav() -> AudioStreamWAV:
	var n := int(SAMPLE_RATE * 0.14)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var ph := 0.0
	for i in range(n):
		var r := float(i) / float(n)
		var freq := 880.0 if r < 0.48 else 1174.66
		ph += freq / float(SAMPLE_RATE)
		var env := pow(1.0 - r, 1.35)
		buf[i] = sin(ph * TAU) * env * 0.42
	return _build_wav_from_floats(buf, false)
