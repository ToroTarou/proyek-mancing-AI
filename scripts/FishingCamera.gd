class_name FishingCamera
extends Camera3D

## Fisherman's Bait 2-inspired dynamic state camera & automatic underwater atmosphere
## for Lake Strike (Godot 4).
## - Above water: IDLE_AIM, CASTING, CAST_FLIGHT, FIGHT, FIGHT-JUMP, CATCH_REVEAL
## - Underwater: RETRIEVE (side-back rule-of-thirds lure cam) & STRIKE_WINDOW (dramatic zoom-in)
## - Automatically switches WorldEnvironment fog/tint, SunLight intensity, and GPUParticles3D
##   when camera.global_position.y crosses `water_level_y`.

@export_group("Water Level & Safety Margins")
@export var water_level_y: float = 0.0
@export_range(0.3, 3.0, 0.05) var min_above_water_margin: float = 0.8
@export_range(0.8, 3.5, 0.05) var fight_min_height_above_water: float = 1.2
@export_range(0.5, 1.5, 0.05) var underwater_min_depth_margin: float = 0.8
@export_range(-2.1, -0.9, 0.05) var lakebed_min_y: float = -1.75

@export_group("Smoothness & FOV")
@export_range(0.5, 20.0, 0.1) var position_smooth_speed: float = 5.5
@export_range(0.5, 20.0, 0.1) var rotation_smooth_speed: float = 6.8
@export_range(0.5, 15.0, 0.1) var fov_smooth_speed: float = 6.0
@export_range(35.0, 80.0, 1.0) var base_fov: float = 52.0

@export_group("State Offsets (Above Water)")
@export var idle_offset: Vector3 = Vector3(0.0, 3.15, 5.1)
@export var idle_aim_sway_x: float = 1.4
## Local offset relative to boat->lure axis during CAST_FLIGHT: X = side, Y = height, Z = behind
@export var cast_flight_offset: Vector3 = Vector3(2.0, 2.3, 5.6)

@export_group("Underwater Lure, Strike & Fight Cam")
## Side-back underwater offset during RETRIEVE (Y < water_level_y - 0.8)
@export var retrieve_underwater_offset: Vector3 = Vector3(2.15, -1.05, 3.1)
## Lateral & forward look offset so lure sits in rule-of-thirds with wide view for approaching bass
@export var retrieve_thirds_look_offset: Vector3 = Vector3(-0.65, 0.08, 1.35)
## Closer dramatic underwater offset during STRIKE_WINDOW (never near Y = 0)
@export var strike_underwater_offset: Vector3 = Vector3(1.45, -0.98, 2.05)
@export_range(-20.0, 0.0, 0.5) var strike_fov_zoom: float = -10.0
## Underwater offset during normal FIGHT (PULLING / TIRED) while fish is underwater
@export var fight_underwater_offset: Vector3 = Vector3(1.9, -0.95, 4.4)

@export_group("Fight Sub-State: Fish Jump")
@export_range(2.0, 14.0, 0.2) var jump_zoom_out_distance: float = 7.8
@export_range(-6.0, 6.0, 0.2) var jump_side_offset: float = 2.4
@export_range(0.5, 2.0, 0.05) var jump_height_above_water: float = 0.8
@export_range(15.0, 65.0, 1.0) var jump_pitch_degrees: float = 45.0
@export_range(0.0, 20.0, 0.5) var jump_fov_bonus: float = 7.5
@export_range(1.0, 20.0, 0.1) var jump_transition_speed: float = 7.5

@export_group("Underwater Atmosphere")
@export var underwater_color: Color = Color("#135366")
@export_range(0.5, 8.0, 0.2) var fog_depth_begin: float = 2.0
@export_range(6.0, 36.0, 0.5) var fog_depth_end: float = 14.0
@export var underwater_ambient_color: Color = Color("#3ca4b8")
@export_range(0.1, 1.5, 0.05) var underwater_sun_energy: float = 0.55
@export_range(1.0, 20.0, 0.5) var atmosphere_blend_speed: float = 10.0

@export_group("Camera Shake")
@export_range(0.5, 10.0, 0.1) var shake_decay: float = 3.2

var _current_pos: Vector3 = Vector3(0.0, 3.15, 5.1)
var _current_quat: Quaternion = Quaternion.IDENTITY
var _shake_intensity: float = 0.0

# Environment references & cached above-water defaults
var _world_env: WorldEnvironment
var _sun_light: DirectionalLight3D
var _above_fog_color: Color = Color(0.76, 0.88, 0.96, 1.0)
var _above_fog_density: float = 0.012
var _above_fog_aerial: float = 0.65
var _above_fog_sky_affect: float = 0.35
var _above_fog_begin: float = 28.0
var _above_fog_end: float = 135.0
var _above_ambient_color: Color = Color(0.95, 0.96, 1.0, 1.0)
var _above_sun_energy: float = 2.0

var _underwater_blend: float = 0.0
var _is_underwater: bool = false
var _underwater_particles: GPUParticles3D


func _ready() -> void:
	fov = base_fov
	_current_pos = global_position
	_current_quat = global_transform.basis.get_rotation_quaternion()
	_create_underwater_particles()


func setup_environment(world_env: WorldEnvironment, sun_light: DirectionalLight3D) -> void:
	_world_env = world_env
	_sun_light = sun_light
	if _world_env != null and _world_env.environment != null:
		var env := _world_env.environment
		_above_fog_color = env.fog_light_color
		_above_fog_density = env.fog_density
		_above_fog_aerial = env.fog_aerial_perspective
		_above_fog_sky_affect = env.fog_sky_affect
		_above_fog_begin = env.fog_depth_begin
		_above_fog_end = env.fog_depth_end
		_above_ambient_color = env.ambient_light_color
	if _sun_light != null:
		_above_sun_energy = _sun_light.light_energy


func _create_underwater_particles() -> void:
	_underwater_particles = GPUParticles3D.new()
	_underwater_particles.name = "UnderwaterParticles"
	_underwater_particles.amount = 64
	_underwater_particles.lifetime = 3.2
	_underwater_particles.preprocess = 1.5
	_underwater_particles.emitting = false
	_underwater_particles.visible = false

	var pmat := ParticleProcessMaterial.new()
	pmat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pmat.emission_box_extents = Vector3(4.2, 2.2, 4.2)
	pmat.direction = Vector3(0.15, 1.0, 0.0)
	pmat.spread = 35.0
	pmat.initial_velocity_min = 0.08
	pmat.initial_velocity_max = 0.28
	pmat.gravity = Vector3(0.0, 0.06, 0.0)
	pmat.scale_min = 0.5
	pmat.scale_max = 1.35
	_underwater_particles.process_material = pmat

	var bubble_mesh := SphereMesh.new()
	bubble_mesh.radius = 0.025
	bubble_mesh.height = 0.05
	bubble_mesh.radial_segments = 6
	bubble_mesh.rings = 4

	var bubble_mat := StandardMaterial3D.new()
	bubble_mat.albedo_color = Color(0.78, 0.96, 1.0, 0.55)
	bubble_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	bubble_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bubble_mesh.material = bubble_mat

	_underwater_particles.draw_pass_1 = bubble_mesh
	_underwater_particles.position = Vector3(0.0, 0.0, -2.5)
	add_child(_underwater_particles)


func add_shake(amount: float) -> void:
	_shake_intensity = minf(0.65, maxf(_shake_intensity, amount))


func _compute_horizontal_frame(boat_pos: Vector3, target_pos: Vector3) -> Dictionary:
	var flat_dir := Vector3(target_pos.x - boat_pos.x, 0.0, target_pos.z - boat_pos.z)
	if flat_dir.length_squared() < 0.001:
		flat_dir = Vector3(0.0, 0.0, -1.0)
	else:
		flat_dir = flat_dir.normalized()
	var side_dir := Vector3(-flat_dir.z, 0.0, flat_dir.x)
	return {"forward": flat_dir, "side": side_dir}


func _basis_looking_at(from_pos: Vector3, target_pos: Vector3) -> Basis:
	if from_pos.distance_squared_to(target_pos) < 0.0001:
		return Basis.IDENTITY
	var dir := (target_pos - from_pos).normalized()
	if absf(dir.dot(Vector3.UP)) > 0.995:
		return Transform3D(Basis.IDENTITY, from_pos).looking_at(target_pos, Vector3.FORWARD).basis
	return Transform3D(Basis.IDENTITY, from_pos).looking_at(target_pos, Vector3.UP).basis


## Updates camera position (lerp), rotation (Quaternion slerp), FOV, clamps,
## and automatic underwater atmosphere.
func update_camera(dt: float, state: String, ctx: Dictionary) -> void:
	var boat_pos: Vector3 = ctx.get("boat_pos", Vector3(0.0, 0.0, 1.5))
	var lure_pos: Vector3 = ctx.get("lure_pos", Vector3(0.0, 0.1, -12.0))
	var fish_pos: Vector3 = ctx.get("fish_pos", lure_pos)
	var has_stalker: bool = bool(ctx.get("has_stalker", false))
	var stalk_pos: Vector3 = ctx.get("stalk_pos", lure_pos)
	var aim_angle: float = float(ctx.get("aim_angle", 0.0))
	var elapsed: float = float(ctx.get("elapsed", 0.0))
	var fish_ai_state: String = String(ctx.get("fish_ai_state", "TIRED"))

	var desired_pos := _current_pos
	var desired_look := Vector3(0.0, 0.35, -15.0)
	var desired_fov := base_fov
	var pos_speed := position_smooth_speed
	var rot_speed := rotation_smooth_speed
	var use_jump_pitch := false

	# Vertical clamp mode for this state: "above", "underwater", or "fight_above"
	var clamp_mode := "above"

	match state:
		"TITLE":
			var orbit := elapsed * 0.22
			desired_pos = Vector3(sin(orbit) * 9.5, 4.2, boat_pos.z + cos(orbit) * 9.5)
			desired_look = Vector3(0.0, 0.7, -2.5)
			pos_speed = 3.0
			rot_speed = 3.5

		"IDLE_AIM", "CASTING", "RESULT_PAUSE":
			desired_pos = Vector3(
				idle_offset.x - sin(aim_angle) * idle_aim_sway_x,
				idle_offset.y,
				idle_offset.z
			)
			desired_look = Vector3(sin(aim_angle) * 14.0, 0.35, -15.0)

		"CAST_FLIGHT":
			# Follow lure arc through the air, staying safely above water
			var frame := _compute_horizontal_frame(boat_pos, lure_pos)
			var fwd: Vector3 = frame["forward"]
			var side: Vector3 = frame["side"]
			desired_pos = lure_pos - fwd * cast_flight_offset.z + side * cast_flight_offset.x + Vector3(0.0, cast_flight_offset.y, 0.0)
			desired_look = lure_pos
			pos_speed = position_smooth_speed * 1.3
			rot_speed = rotation_smooth_speed * 1.5

		"RETRIEVE":
			# Fisherman's Bait 2 Underwater Lure Camera following lure's sinking/rising depth
			clamp_mode = "underwater"
			var frame := _compute_horizontal_frame(boat_pos, lure_pos)
			var fwd: Vector3 = frame["forward"]
			var side: Vector3 = frame["side"]

			var target_y := clampf(
				lure_pos.y - 0.15,
				lakebed_min_y,
				water_level_y - underwater_min_depth_margin
			)
			desired_pos = Vector3(
				lure_pos.x - fwd.x * retrieve_underwater_offset.z + side.x * retrieve_underwater_offset.x,
				target_y,
				lure_pos.z - fwd.z * retrieve_underwater_offset.z + side.z * retrieve_underwater_offset.x
			)

			# Frame lure cleanly in foreground third with wide open view ahead for stalking bass
			var thirds_look := lure_pos \
				+ fwd * retrieve_thirds_look_offset.z \
				+ side * retrieve_thirds_look_offset.x \
				+ Vector3(0.0, retrieve_thirds_look_offset.y, 0.0)
			if has_stalker:
				desired_look = thirds_look.lerp(stalk_pos, 0.22)
			else:
				desired_look = thirds_look

			pos_speed = position_smooth_speed * 1.1
			rot_speed = rotation_smooth_speed * 1.25

		"STRIKE_WINDOW":
			# Stay cleanly underwater (never at Y ≈ 0) with dramatic zoom-in on fish mouth & lure
			clamp_mode = "underwater"
			var frame := _compute_horizontal_frame(boat_pos, lure_pos)
			var fwd: Vector3 = frame["forward"]
			var side: Vector3 = frame["side"]

			var target_y := minf(water_level_y - underwater_min_depth_margin, strike_underwater_offset.y)
			desired_pos = Vector3(
				lure_pos.x - fwd.x * strike_underwater_offset.z + side.x * strike_underwater_offset.x,
				target_y,
				lure_pos.z - fwd.z * strike_underwater_offset.z + side.z * strike_underwater_offset.x
			)
			desired_look = lure_pos.lerp(fish_pos, 0.5)
			desired_fov = base_fov + strike_fov_zoom
			pos_speed = position_smooth_speed * 1.6
			rot_speed = rotation_smooth_speed * 1.8

		"FIGHT":
			var frame := _compute_horizontal_frame(boat_pos, fish_pos)
			var fwd: Vector3 = frame["forward"]
			var side: Vector3 = frame["side"]

			if fish_ai_state == "JUMP":
				# Rise smoothly OUT of the water to follow the leaping bass in mid-air
				clamp_mode = "above"
				desired_pos = Vector3(
					fish_pos.x - fwd.x * jump_zoom_out_distance + side.x * jump_side_offset,
					water_level_y + maxf(min_above_water_margin, jump_height_above_water),
					fish_pos.z - fwd.z * jump_zoom_out_distance + side.z * jump_side_offset
				)
				desired_look = fish_pos + Vector3(0.0, 0.2, 0.0)
				desired_fov = base_fov + jump_fov_bonus
				pos_speed = jump_transition_speed
				rot_speed = jump_transition_speed * 1.2
			else:
				# Stay underwater tracking the hooked bass while it swims below the surface
				clamp_mode = "underwater"
				var target_y := minf(water_level_y - underwater_min_depth_margin, fight_underwater_offset.y)
				desired_pos = Vector3(
					fish_pos.x - fwd.x * fight_underwater_offset.z + side.x * fight_underwater_offset.x,
					target_y,
					fish_pos.z - fwd.z * fight_underwater_offset.z + side.z * fight_underwater_offset.x
				)
				desired_look = fish_pos

		"CATCH_REVEAL":
			desired_pos = Vector3(0.0, 2.7, 4.6)
			desired_look = Vector3(0.0, 1.5, -4.0)
			pos_speed = 4.2
			rot_speed = 4.5

	# Clamp desired Y according to state safety rules
	desired_pos.y = _clamp_y_for_mode(desired_pos.y, clamp_mode)

	# Smooth position interpolation (allows smooth glide across water surface between states)
	var pos_alpha := 1.0 - exp(-pos_speed * dt)
	_current_pos = _current_pos.lerp(desired_pos, pos_alpha)
	_current_pos.y = maxf(_current_pos.y, lakebed_min_y)

	# Guard against hovering right on the water surface (Y ≈ water_level_y)
	if state == "STRIKE_WINDOW" and _current_pos.y < water_level_y:
		_current_pos.y = minf(_current_pos.y, water_level_y - underwater_min_depth_margin)
	elif clamp_mode == "fight_above" and _current_pos.y >= water_level_y + fight_min_height_above_water:
		_current_pos.y = maxf(_current_pos.y, water_level_y + fight_min_height_above_water)
	elif clamp_mode == "above" and _current_pos.y >= water_level_y + min_above_water_margin:
		_current_pos.y = maxf(_current_pos.y, water_level_y + min_above_water_margin)

	# Compute target orientation
	var target_basis: Basis
	if use_jump_pitch:
		var to_fish_xz := Vector2(fish_pos.x - _current_pos.x, fish_pos.z - _current_pos.z)
		var yaw := atan2(-to_fish_xz.x, -to_fish_xz.y) if to_fish_xz.length_squared() > 0.0001 else 0.0
		var pitch := deg_to_rad(jump_pitch_degrees)
		target_basis = Basis.from_euler(Vector3(pitch, yaw, 0.0), EULER_ORDER_YXZ)
	else:
		target_basis = _basis_looking_at(_current_pos, desired_look)

	# Smooth Quaternion slerp
	var target_quat := target_basis.get_rotation_quaternion().normalized()
	var rot_alpha := 1.0 - exp(-rot_speed * dt)
	_current_quat = _current_quat.slerp(target_quat, rot_alpha).normalized()

	# Smooth FOV transition
	var fov_alpha := 1.0 - exp(-fov_smooth_speed * dt)
	fov = lerpf(fov, desired_fov, fov_alpha)

	# Apply micro camera shake while keeping underwater/above-water safety margins intact
	var final_pos := _current_pos
	if _shake_intensity > 0.001:
		final_pos += Vector3(
			(randf() - 0.5) * 2.0 * _shake_intensity,
			(randf() - 0.5) * 2.0 * _shake_intensity,
			(randf() - 0.5) * _shake_intensity
		)
		_shake_intensity = maxf(0.0, _shake_intensity - shake_decay * dt)

	final_pos.y = maxf(final_pos.y, lakebed_min_y)
	if clamp_mode == "underwater" and _current_pos.y < water_level_y:
		final_pos.y = minf(final_pos.y, water_level_y - 0.45)
	elif clamp_mode == "fight_above" and _current_pos.y >= water_level_y + fight_min_height_above_water:
		final_pos.y = maxf(final_pos.y, water_level_y + fight_min_height_above_water)
	elif clamp_mode == "above" and _current_pos.y >= water_level_y + min_above_water_margin:
		final_pos.y = maxf(final_pos.y, water_level_y + min_above_water_margin)

	global_transform = Transform3D(Basis(_current_quat), final_pos)

	# Automatically update underwater environment & particles based on actual camera Y
	_update_underwater_atmosphere(dt)


func _clamp_y_for_mode(y: float, clamp_mode: String) -> float:
	if clamp_mode == "underwater":
		return clampf(y, lakebed_min_y, water_level_y - underwater_min_depth_margin)
	elif clamp_mode == "fight_above":
		return maxf(y, water_level_y + fight_min_height_above_water)
	return maxf(y, water_level_y + min_above_water_margin)


func _update_underwater_atmosphere(dt: float) -> void:
	_is_underwater = global_position.y < water_level_y
	var target_blend := 1.0 if _is_underwater else 0.0
	var blend_alpha := 1.0 - exp(-atmosphere_blend_speed * dt)
	_underwater_blend = lerpf(_underwater_blend, target_blend, blend_alpha)

	# Foolproof: hide above-water Layer 2 (hills & pine trees) whenever camera is underwater
	set_cull_mask_value(2, not _is_underwater)

	if _underwater_particles != null:
		_underwater_particles.emitting = _is_underwater
		_underwater_particles.visible = _underwater_blend > 0.05

	if _world_env != null and _world_env.environment != null:
		var env := _world_env.environment
		env.fog_enabled = true
		env.fog_mode = Environment.FOG_MODE_DEPTH
		if _is_underwater:
			env.background_mode = Environment.BG_COLOR
			env.background_color = underwater_color
			env.fog_light_color = underwater_color
			env.fog_depth_begin = fog_depth_begin
			env.fog_depth_end = fog_depth_end
			env.fog_aerial_perspective = 0.0
			env.fog_sky_affect = 1.0
		else:
			env.background_mode = Environment.BG_SKY
			env.fog_light_color = _above_fog_color.lerp(underwater_color, _underwater_blend)
			env.fog_aerial_perspective = lerpf(_above_fog_aerial, 0.0, _underwater_blend)
			env.fog_sky_affect = lerpf(_above_fog_sky_affect, 1.0, _underwater_blend)
			env.fog_depth_begin = lerpf(_above_fog_begin, fog_depth_begin, _underwater_blend)
			env.fog_depth_end = lerpf(_above_fog_end, fog_depth_end, _underwater_blend)

		env.ambient_light_color = _above_ambient_color.lerp(underwater_ambient_color, _underwater_blend)

	if _sun_light != null:
		_sun_light.light_energy = lerpf(_above_sun_energy, underwater_sun_energy, _underwater_blend)
