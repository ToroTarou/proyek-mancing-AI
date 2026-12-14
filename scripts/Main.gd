extends Node3D

## Lake Strike — 3D Bass Fishing (Godot 4.7)
## Main game loop & strict Finite State Machine (FSM):
## TITLE -> IDLE_AIM -> CASTING -> CAST_FLIGHT -> RETRIEVE -> STRIKE_WINDOW -> FIGHT -> CATCH_REVEAL

const MAX_AIM_RAD := PI * 0.25 # -45° to +45°
const MIN_CAST_DIST := 8.0
const MAX_CAST_DIST := 32.0
const STRIKE_DURATION := 0.9
const CATCH_DISTANCE := 2.5

@onready var camera: FishingCamera = $Camera3D
@onready var world_env: WorldEnvironment = $WorldEnvironment
@onready var sun_light: DirectionalLight3D = $SunLight
@onready var lake: LakeEnvironment = $LakeEnvironment
@onready var boat_and_rod: BoatAndRod = $BoatAndRod
@onready var lure: Lure = $Lure
@onready var bass: BassFish = $BassFish
@onready var water_effects: WaterEffects = $WaterEffects
@onready var audio: AudioManager = $AudioManager
@onready var ps1_post: PS1PostProcess = $PS1PostProcess
@onready var ui: UIManager = $UIManager

var trophy_storage: TrophyStorage
var settings_storage: SettingsStorage

# FSM state
var state: String = "TITLE"
var elapsed: float = 0.0
var aim_angle: float = 0.0
var cast_power: float = 0.0
var cast_power_dir: float = 1.0
var active_zone: Dictionary = FishingZones.OPEN_WATER_ZONE

# Input state
var is_action_held: bool = false
var action_just_pressed: bool = false
var action_just_released: bool = false
var pointer_aim_norm: float = 0.0
var use_pointer_aim: bool = false

# Retrieve & Strike
var attraction_score: float = 0.0
var bite_threshold: float = 2.6
var pending_fish: Dictionary = {}
var has_pending_fish: bool = false
var strike_timer: float = 0.0
var strike_anchor_y: float = -0.5
var ripple_cooldown: float = 0.0

# Fight
var tension: float = 30.0
var max_tension_timer: float = 0.0
var zero_tension_timer: float = 0.0
var result_pause_timer: float = 0.0
var hitstop_timer: float = 0.0

# Session Timer & Catch Tracking
var selected_duration: float = 60.0
var time_remaining: float = 60.0
var last_beep_second: int = -1
var session_catches: Array[Dictionary] = []
var time_up_delay_timer: float = 0.0
var _results_shown: bool = false

var boat_bow_pos := Vector3(0.0, 0.2, -1.0)


func _ready() -> void:
	randomize()
	camera.setup_environment(world_env, sun_light)
	trophy_storage = TrophyStorage.new()
	settings_storage = SettingsStorage.new()
	_apply_settings()

	ui.setup(trophy_storage, settings_storage, audio)
	ui.duration_selected.connect(_start_new_session)
	ui.play_again_pressed.connect(func(): _start_new_session(selected_duration))
	ui.change_time_pressed.connect(func(): ui.open_time_select())
	ui.keep_catch_pressed.connect(func(): enter_state("IDLE_AIM"))
	ui.lure_selected.connect(_switch_lure)
	ui.return_to_main_menu_pressed.connect(_return_to_main_menu)
	ui.quit_game_pressed.connect(func(): get_tree().quit())
	ui.settings_changed.connect(_apply_settings)

	ui.set_lure_active("popper")
	enter_state("TITLE")


func _start_new_session(duration_sec: float) -> void:
	selected_duration = duration_sec
	time_remaining = duration_sec
	last_beep_second = -1
	session_catches.clear()
	_results_shown = false
	is_action_held = false
	action_just_pressed = false
	action_just_released = false
	hitstop_timer = 0.0
	has_pending_fish = false
	pending_fish = {}
	tension = 0.0
	bass.hide_fish()
	ui.update_timer(time_remaining)
	enter_state("IDLE_AIM")


func _apply_settings() -> void:
	if audio != null:
		audio.apply_settings(settings_storage)
	if ps1_post != null:
		ps1_post.enable_ps1_filter = settings_storage.ps1_filter_enabled


func _return_to_main_menu() -> void:
	get_tree().paused = false
	is_action_held = false
	action_just_pressed = false
	action_just_released = false
	hitstop_timer = 0.0
	has_pending_fish = false
	pending_fish = {}
	tension = 0.0
	bass.hide_fish()
	lure.visible = false
	boat_and_rod.set_tension_bend(0.0)
	lake.set_aim_indicator(false, 0.0, 0.0, 0.0, 0.0)
	lake.update_see_through_cutout(false, Vector3.ZERO)
	enter_state("TITLE")


func _unhandled_input(event: InputEvent) -> void:
	if ui.is_modal_open():
		return

	if event is InputEventKey:
		var k := event as InputEventKey
		if k.keycode == KEY_SPACE and not k.echo:
			if k.pressed:
				if not is_action_held:
					is_action_held = true
					action_just_pressed = true
			else:
				if is_action_held:
					is_action_held = false
					action_just_released = true
		elif k.pressed and not k.echo:
			if k.keycode == KEY_F11 or (k.keycode == KEY_ENTER and k.alt_pressed):
				_toggle_fullscreen()
			elif k.keycode == KEY_M:
				audio.toggle_mute()
			elif k.keycode == KEY_1:
				_switch_lure("popper")
			elif k.keycode == KEY_2:
				_switch_lure("crankbait")
			elif k.keycode in [KEY_A, KEY_D, KEY_LEFT, KEY_RIGHT]:
				use_pointer_aim = false
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_update_pointer_aim(mb.position.x)
				if not is_action_held:
					is_action_held = true
					action_just_pressed = true
			else:
				if is_action_held:
					is_action_held = false
					action_just_released = true
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		_update_pointer_aim(mm.position.x)
	elif event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		_update_pointer_aim(st.position.x)
		if st.pressed:
			if not is_action_held:
				is_action_held = true
				action_just_pressed = true
		else:
			if is_action_held:
				is_action_held = false
				action_just_released = true
	elif event is InputEventScreenDrag:
		var sd := event as InputEventScreenDrag
		_update_pointer_aim(sd.position.x)


func _update_pointer_aim(screen_x: float) -> void:
	var vp_w := maxf(1.0, get_viewport().get_visible_rect().size.x)
	pointer_aim_norm = clampf((screen_x / vp_w) * 2.0 - 1.0, -1.0, 1.0)
	use_pointer_aim = true


func _toggle_fullscreen() -> void:
	var mode := DisplayServer.window_get_mode()
	if mode == DisplayServer.WINDOW_MODE_FULLSCREEN or mode == DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	else:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)


func _switch_lure(lure_type: String) -> void:
	if state != "IDLE_AIM":
		return
	lure.set_lure_type(lure_type)
	ui.set_lure_active(lure_type)


func add_camera_shake(amount: float) -> void:
	camera.add_shake(amount)


func enter_state(next_state: String) -> void:
	state = next_state
	ui.set_state(next_state)

	match next_state:
		"TITLE":
			audio.stop_catch_fanfare()
			audio.play_bgm("menu", 0.6)
			bass.hide_fish()
			lake.set_aim_indicator(false, 0.0, 0.0, 0.0, 0.0)
		"IDLE_AIM":
			audio.stop_catch_fanfare()
			audio.play_bgm("fishing", 0.6)
			bass.hide_fish()
			lure.visible = true
			tension = 0.0
			cast_power = 0.0
			cast_power_dir = 1.0
			boat_and_rod.set_tension_bend(0.0)
		"CASTING":
			cast_power = 0.08
			cast_power_dir = 1.0
		"CAST_FLIGHT":
			lake.set_aim_indicator(false, 0.0, 0.0, 0.0, 0.0)
			var dist := lerpf(MIN_CAST_DIST, MAX_CAST_DIST, cast_power)
			var target_x := sin(aim_angle) * dist
			var target_z := -1.0 - cos(aim_angle) * dist
			var tip_pos := boat_and_rod.get_rod_tip_world_position()
			lure.cast(tip_pos, Vector3(target_x, 0.06, target_z))
			boat_and_rod.trigger_cast_whip()
			audio.play_cast_whoosh()
		"RETRIEVE":
			active_zone = FishingZones.get_zone_at(lure.global_position.x, lure.global_position.z)
			ui.update_zone(active_zone)
			attraction_score = 0.0
			var lure_bonus := 0.78 if String(active_zone["preferred_lure"]) == lure.lure_type else 1.0
			bite_threshold = (2.1 + randf() * 1.9) * lure_bonus / float(active_zone["bite_rate_mult"])
			has_pending_fish = false
			pending_fish = {}
			ripple_cooldown = 0.3
		"STRIKE_WINDOW":
			strike_timer = STRIKE_DURATION
			strike_anchor_y = lure.global_position.y
			hitstop_timer = 0.065 # Micro hit-stop visual punch on HIT!!
			bass.spawn_for_strike(pending_fish, lure.global_position)
			boat_and_rod.trigger_rod_vibrate(1.0, 0.5)
			water_effects.spawn_splash(lure.global_position.x, lure.global_position.z, 1.4)
			audio.play_splash(1.3)
			audio.play_strike_alert()
			add_camera_shake(0.22)
		"FIGHT":
			lure.visible = false
			tension = 36.0
			max_tension_timer = 0.0
			zero_tension_timer = 0.0
			bass.spawn_for_fight(pending_fish, lure.global_position)
			boat_and_rod.trigger_hookset_snap()
			water_effects.spawn_splash(lure.global_position.x, lure.global_position.z, 1.55)
			audio.play_splash(1.4)
			audio.play_bgm("fight", 0.2)
			add_camera_shake(0.24)
		"CATCH_REVEAL":
			boat_and_rod.set_tension_bend(0.0)
			audio.play_catch_fanfare()
			var rec := trophy_storage.record_catch(pending_fish)
			session_catches.append({
				"species_name": pending_fish["species"]["name"],
				"species_color": pending_fish["species"]["color"],
				"is_trophy": pending_fish["species"]["is_trophy"],
				"scale_factor": pending_fish["scale_factor"],
				"weight_kg": pending_fish["weight_kg"],
				"length_cm": pending_fish["length_cm"],
				"is_new_record": rec["is_new_record"],
			})
			ui.show_catch_reveal(pending_fish, rec)
			bass.position_for_reveal(camera, true)
		"RESULT_PAUSE":
			bass.hide_fish()
			lure.visible = false
			boat_and_rod.set_tension_bend(0.0)
			result_pause_timer = 1.65
			audio.play_fail_cue()
		"TIME_UP":
			# Cleanly halt all fishing activity and bring camera back above water
			is_action_held = false
			action_just_pressed = false
			action_just_released = false
			hitstop_timer = 0.0
			has_pending_fish = false
			pending_fish = {}
			tension = 0.0
			bass.hide_fish()
			lure.visible = false
			boat_and_rod.set_cast_windup(0.0)
			boat_and_rod.set_tension_bend(0.0)
			lake.set_aim_indicator(false, 0.0, 0.0, 0.0, 0.0)
			lake.update_see_through_cutout(false, Vector3.ZERO)
			audio.stop_catch_fanfare()
			audio.play_times_up_buzzer()
			audio.play_bgm("results", 0.6)
			time_up_delay_timer = 1.2
			_results_shown = false


func _trigger_failure(title: String, subtitle: String) -> void:
	ui.show_toast(title, subtitle)
	enter_state("RESULT_PAUSE")


func _update_aim_controls(delta: float) -> void:
	var key_axis := 0.0
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		key_axis -= 1.0
		use_pointer_aim = false
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		key_axis += 1.0
		use_pointer_aim = false

	if key_axis != 0.0:
		aim_angle = clampf(aim_angle + key_axis * delta * 1.5, -MAX_AIM_RAD, MAX_AIM_RAD)
	elif use_pointer_aim:
		var target_angle := pointer_aim_norm * MAX_AIM_RAD
		aim_angle = lerpf(aim_angle, target_angle, minf(1.0, delta * 10.0))

	var preview_dist := lerpf(MIN_CAST_DIST, MAX_CAST_DIST, cast_power) if state == "CASTING" else 18.0
	var target_x := sin(aim_angle) * preview_dist
	var target_z := -1.0 - cos(aim_angle) * preview_dist

	lake.set_aim_indicator(true, 0.0, -2.0, target_x, target_z)
	active_zone = FishingZones.get_zone_at(target_x, target_z)
	ui.update_zone(active_zone)
	boat_and_rod.set_aim_angle(aim_angle)


func _process(delta: float) -> void:
	var dt := minf(0.05, delta)
	if hitstop_timer > 0.0:
		hitstop_timer -= dt
		_update_camera(dt)
		return
	elapsed += dt

	var modal_open := ui.is_modal_open()
	var line_target: Variant = null
	var is_reeling_audio := false

	# Active session countdown: runs ONLY while actively fishing in water (pauses on boat IDLE_AIM, CATCH_REVEAL, PAUSE)
	if state in ["CASTING", "CAST_FLIGHT", "RETRIEVE", "STRIKE_WINDOW", "FIGHT"]:
		time_remaining = maxf(0.0, time_remaining - dt)
		ui.update_timer(time_remaining)
		if time_remaining <= 5.0 and time_remaining > 0.0:
			var sec_int := ceili(time_remaining)
			if sec_int != last_beep_second:
				last_beep_second = sec_int
				audio.play_timer_beep()
		if time_remaining <= 0.0:
			enter_state("TIME_UP")
			_update_camera(dt)
			_end_frame_input()
			return

	match state:
		"TITLE":
			boat_and_rod.update_boat_and_rod(dt, null, 0.0)
			_update_camera(dt)
			_end_frame_input()
			return

		"IDLE_AIM":
			if not modal_open:
				_update_aim_controls(dt)
				if action_just_pressed:
					enter_state("CASTING")
			lure.attach_to_rod_tip(boat_and_rod.get_rod_tip_world_position())
			line_target = lure.global_position

		"CASTING":
			cast_power += cast_power_dir * dt * 1.35
			if cast_power >= 1.0:
				cast_power = 1.0
				cast_power_dir = -1.0
			elif cast_power <= 0.08:
				cast_power = 0.08
				cast_power_dir = 1.0

			ui.update_power_meter(cast_power)
			boat_and_rod.set_cast_windup(cast_power)
			boat_and_rod.set_tension_bend(cast_power * 0.32)

			var preview_dist := lerpf(MIN_CAST_DIST, MAX_CAST_DIST, cast_power)
			var target_x := sin(aim_angle) * preview_dist
			var target_z := -1.0 - cos(aim_angle) * preview_dist
			lake.set_aim_indicator(true, 0.0, -2.0, target_x, target_z)

			lure.attach_to_rod_tip(boat_and_rod.get_rod_tip_world_position())
			line_target = lure.global_position

			if action_just_released or not is_action_held:
				enter_state("CAST_FLIGHT")

		"CAST_FLIGHT":
			var landed := lure.update_flight(dt)
			line_target = lure.global_position
			if landed:
				water_effects.spawn_splash(lure.global_position.x, lure.global_position.z, 0.95)
				audio.play_splash(0.9)
				enter_state("RETRIEVE")

		"RETRIEVE":
			var reeling := (not modal_open) and is_action_held
			is_reeling_audio = reeling

			if not modal_open and action_just_pressed:
				lure.trigger_twitch()
				water_effects.spawn_ripple(lure.global_position.x, lure.global_position.z, 3.2, 0.9)
				attraction_score += 0.55

			var wave_y := lake.get_wave_height_at(lure.global_position.x, lure.global_position.z)
			var dist := lure.update_retrieve(dt, reeling, boat_bow_pos, wave_y)
			ui.update_retrieve_distance(dist)
			line_target = lure.global_position

			var lure_angle := atan2(lure.global_position.x, -(lure.global_position.z + 1.0))
			boat_and_rod.set_aim_angle(clampf(lure_angle, -MAX_AIM_RAD * 1.2, MAX_AIM_RAD * 1.2))
			boat_and_rod.set_tension_bend(0.14 if reeling else 0.04)

			ripple_cooldown -= dt
			if reeling and ripple_cooldown <= 0.0:
				water_effects.spawn_ripple(lure.global_position.x, lure.global_position.z, 2.4, 0.85)
				ripple_cooldown = 0.42

			attraction_score += dt * (0.85 if reeling else 0.22)

			if not has_pending_fish and attraction_score >= bite_threshold and dist > 4.5:
				active_zone = FishingZones.get_zone_at(lure.global_position.x, lure.global_position.z)
				pending_fish = FishingZones.roll_fish_for_zone(active_zone, lure.lure_type)
				has_pending_fish = true
				bass.start_stalking(lure.global_position, pending_fish)

			if has_pending_fish:
				var struck := bass.update_stalking(dt, lure.global_position, 1.25 if reeling else 0.85)
				if struck:
					enter_state("STRIKE_WINDOW")

			if dist < 2.2:
				bass.hide_silhouette()
				enter_state("IDLE_AIM")

		"STRIKE_WINDOW":
			strike_timer -= dt
			ui.update_strike_timer(strike_timer / STRIKE_DURATION)
			line_target = lure.global_position
			# Vibrate lure right at the depth where the bass struck (no surface teleport!)
			lure.global_position.y = clampf(strike_anchor_y + sin(elapsed * 40.0) * 0.06, -2.05, -0.15)
			bass.update_strike(dt, lure.global_position)
			boat_and_rod.set_tension_bend(0.45)

			if not modal_open and action_just_pressed:
				enter_state("FIGHT")
			elif strike_timer <= 0.0:
				_trigger_failure("MISSED STRIKE!", "Ikan bass melepas umpan. Tekan lebih cepat!")

		"FIGHT":
			var reeling := (not modal_open) and is_action_held
			is_reeling_audio = reeling

			var res := bass.update_fight(dt, reeling, boat_bow_pos)
			var ai := bass.ai_state
			var strength: float = float(pending_fish["species"]["pull_strength"])

			if res["jumped_now"]:
				water_effects.spawn_splash(bass.global_position.x, bass.global_position.z, 1.75)
				audio.play_splash(1.65)
				add_camera_shake(0.34)
			if res["landed_splash"]:
				water_effects.spawn_splash(bass.global_position.x, bass.global_position.z, 1.5)
				audio.play_splash(1.4)

			if reeling:
				if ai == "JUMP":
					tension += 88.0 * strength * dt
				elif ai == "PULLING":
					tension += 52.0 * strength * dt
				else:
					tension += 14.0 * dt
			else:
				var drop := 30.0 if ai == "PULLING" else 45.0
				tension -= drop * dt

			tension = clampf(tension, 0.0, 100.0)

			if tension >= 99.5:
				max_tension_timer += dt
				if max_tension_timer > 0.4:
					_trigger_failure("LINE SNAPPED!", "Senar putus! Lepas tombol saat ikan menarik atau melompat.")
					_end_frame_input()
					return
			else:
				max_tension_timer = maxf(0.0, max_tension_timer - dt * 2.0)

			if tension <= 0.5:
				zero_tension_timer += dt
				if zero_tension_timer > 2.5:
					_trigger_failure("BASS ESCAPED!", "Senar terlalu kendur dan ikan berhasil lepas.")
					_end_frame_input()
					return
			else:
				zero_tension_timer = maxf(0.0, zero_tension_timer - dt * 2.0)

			ripple_cooldown -= dt
			if not bass.is_airborne and ripple_cooldown <= 0.0:
				water_effects.spawn_ripple(bass.global_position.x, bass.global_position.z, 3.6, 0.9)
				ripple_cooldown = 0.25 if ai == "PULLING" else 0.48

			var fish_angle := atan2(bass.global_position.x, -(bass.global_position.z + 1.0))
			boat_and_rod.set_aim_angle(clampf(fish_angle, -MAX_AIM_RAD * 1.35, MAX_AIM_RAD * 1.35))
			boat_and_rod.set_tension_bend(tension / 100.0)
			line_target = bass.global_position

			var dist_to_boat: float = float(res["distance_to_boat"])
			ui.update_fight_hud(tension, ai, dist_to_boat)

			if dist_to_boat < CATCH_DISTANCE:
				enter_state("CATCH_REVEAL")

		"CATCH_REVEAL":
			bass.position_for_reveal(camera, false)
			bass.update_reveal(dt)
			if not modal_open and action_just_pressed:
				enter_state("IDLE_AIM")

		"RESULT_PAUSE":
			result_pause_timer -= dt
			if result_pause_timer <= 0.0:
				enter_state("IDLE_AIM")

		"TIME_UP":
			if not _results_shown:
				time_up_delay_timer -= dt
				if time_up_delay_timer <= 0.0:
					_results_shown = true
					ui.show_session_results(selected_duration, session_catches)

	boat_and_rod.update_boat_and_rod(dt, line_target, tension)
	audio.update_continuous(dt, is_reeling_audio, tension if state == "FIGHT" else 0.0)
	_update_see_through_cutout()
	_update_camera(dt)
	_end_frame_input()


func _update_see_through_cutout() -> void:
	# Strictly enable cutout ONLY while camera is underwater
	var is_underwater := camera.global_position.y < camera.water_level_y
	if not is_underwater:
		lake.update_see_through_cutout(false, Vector3.ZERO)
		return

	if state == "RETRIEVE":
		lake.update_see_through_cutout(true, lure.global_position)
	elif state == "STRIKE_WINDOW" or state == "FIGHT":
		lake.update_see_through_cutout(true, bass.global_position)
	else:
		lake.update_see_through_cutout(false, Vector3.ZERO)


func _update_camera(dt: float) -> void:
	var cam_state := "IDLE_AIM" if state == "TIME_UP" else state
	camera.update_camera(dt, cam_state, {
		"elapsed": elapsed,
		"aim_angle": aim_angle,
		"boat_pos": Vector3(0.0, 0.0, 1.5),
		"lure_pos": lure.global_position,
		"fish_pos": bass.global_position,
		"has_stalker": bass.stalk_active,
		"stalk_pos": bass.silhouette.global_position if bass.silhouette != null else lure.global_position,
		"fish_ai_state": bass.ai_state,
	})


func _end_frame_input() -> void:
	action_just_pressed = false
	action_just_released = false
