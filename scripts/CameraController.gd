class_name CameraController
extends Camera3D

## Dynamic state-driven camera controller for Lake Strike (Godot 4).
## Uses smooth position lerp, Quaternion slerp rotation, water-surface Y clamp,
## and Inspector-exposed @export parameters for every gameplay state.

@export_group("Smoothness & Limits")
@export_range(0.5, 20.0, 0.1) var position_smooth_speed: float = 5.5
@export_range(0.5, 20.0, 0.1) var rotation_smooth_speed: float = 6.5
@export_range(0.5, 15.0, 0.1) var fov_smooth_speed: float = 5.0
@export_range(0.2, 3.0, 0.05) var min_camera_y: float = 0.45
@export_range(-1.9, -0.2, 0.05) var min_underwater_y: float = -1.6
@export_range(35.0, 80.0, 1.0) var base_fov: float = 52.0

@export_group("Idle & Cast Aim")
@export var idle_offset: Vector3 = Vector3(0.0, 3.15, 5.1)
@export var idle_aim_sway_x: float = 1.4

@export_group("Casting & Retrieve Follow")
## Local offset relative to boat->lure axis: X = side, Y = height, Z = behind lure
@export var cast_flight_offset: Vector3 = Vector3(2.0, 2.2, 5.4)
@export var retrieve_offset: Vector3 = Vector3(1.6, 1.85, 4.6)

@export_group("Strike & Fight (Underwater)")
## Local offset relative to boat->lure axis during STRIKE (Y < 0 = underwater)
@export var strike_offset: Vector3 = Vector3(1.4, -0.65, 3.2)
## Local offset relative to boat->fish axis during normal FIGHT (Y < 0 = underwater)
@export var fight_offset: Vector3 = Vector3(1.8, -0.55, 4.6)
@export_range(-1.5, -0.1, 0.05) var fight_max_underwater_y: float = -0.22

@export_group("Fight Sub-State: Fish Jump")
@export_range(1.0, 14.0, 0.2) var jump_zoom_out_distance: float = 7.2
@export_range(-6.0, 6.0, 0.2) var jump_side_offset: float = 2.2
## Maximum height the camera can rise above the water surface when following a jumping fish
@export_range(0.15, 2.5, 0.05) var jump_max_camera_y: float = 0.85
@export_range(0.0, 20.0, 0.5) var jump_fov_bonus: float = 7.0
@export_range(1.0, 20.0, 0.1) var jump_transition_speed: float = 7.5

@export_group("Camera Shake")
@export_range(0.5, 10.0, 0.1) var shake_decay: float = 2.8

var _current_pos: Vector3 = Vector3(0.0, 3.15, 5.1)
var _current_quat: Quaternion = Quaternion.IDENTITY
var _shake_intensity: float = 0.0


func _ready() -> void:
	fov = base_fov
	_current_pos = global_position
	_current_quat = global_transform.basis.get_rotation_quaternion()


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


## Updates camera position (lerp), rotation (Quaternion slerp), FOV, and water clamp.
## `ctx` keys: elapsed, aim_angle, boat_pos, lure_pos, fish_pos, fish_ai_state
func update_camera(dt: float, state: String, ctx: Dictionary) -> void:
	var boat_pos: Vector3 = ctx.get("boat_pos", Vector3(0.0, 0.0, 1.5))
	var lure_pos: Vector3 = ctx.get("lure_pos", Vector3(0.0, 0.1, -12.0))
	var fish_pos: Vector3 = ctx.get("fish_pos", lure_pos)
	var aim_angle: float = float(ctx.get("aim_angle", 0.0))
	var elapsed: float = float(ctx.get("elapsed", 0.0))
	var fish_ai_state: String = String(ctx.get("fish_ai_state", "TIRED"))

	var desired_pos := _current_pos
	var desired_look := Vector3(0.0, 0.35, -15.0)
	var desired_fov := base_fov
	var pos_speed := position_smooth_speed
	var rot_speed := rotation_smooth_speed
	var allow_underwater := false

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
			# Follow the lure through the air with the lure dead-center on screen
			var frame := _compute_horizontal_frame(boat_pos, lure_pos)
			var fwd: Vector3 = frame["forward"]
			var side: Vector3 = frame["side"]
			desired_pos = lure_pos - fwd * cast_flight_offset.z + side * cast_flight_offset.x + Vector3(0.0, cast_flight_offset.y, 0.0)
			desired_look = lure_pos
			pos_speed = position_smooth_speed * 1.35
			rot_speed = rotation_smooth_speed * 1.65

		"RETRIEVE":
			# Keep the lure/hook locked right in the center of the screen
			var frame := _compute_horizontal_frame(boat_pos, lure_pos)
			var fwd: Vector3 = frame["forward"]
			var side: Vector3 = frame["side"]
			desired_pos = lure_pos - fwd * retrieve_offset.z + side * retrieve_offset.x + Vector3(0.0, retrieve_offset.y, 0.0)
			desired_look = lure_pos
			rot_speed = rotation_smooth_speed * 1.5

		"STRIKE_WINDOW":
			# Dip camera underwater focused directly on the lure/hook being bitten
			allow_underwater = true
			var frame := _compute_horizontal_frame(boat_pos, lure_pos)
			var fwd: Vector3 = frame["forward"]
			var side: Vector3 = frame["side"]
			desired_pos = Vector3(
				lure_pos.x - fwd.x * strike_offset.z + side.x * strike_offset.x,
				strike_offset.y,
				lure_pos.z - fwd.z * strike_offset.z + side.z * strike_offset.x
			)
			desired_look = lure_pos
			pos_speed = position_smooth_speed * 1.6
			rot_speed = rotation_smooth_speed * 1.75

		"FIGHT":
			allow_underwater = true
			var frame := _compute_horizontal_frame(boat_pos, fish_pos)
			var fwd: Vector3 = frame["forward"]
			var side: Vector3 = frame["side"]

			if fish_ai_state == "JUMP":
				# Rise upward with the jumping fish, clamped to jump_max_camera_y above the water
				var jump_y := clampf(fish_pos.y * 0.65 + 0.15, min_underwater_y, jump_max_camera_y)
				desired_pos = Vector3(
					fish_pos.x - fwd.x * jump_zoom_out_distance + side.x * jump_side_offset,
					jump_y,
					fish_pos.z - fwd.z * jump_zoom_out_distance + side.z * jump_side_offset
				)
				desired_look = fish_pos + Vector3(0.0, 0.15, 0.0)
				desired_fov = base_fov + jump_fov_bonus
				pos_speed = jump_transition_speed
				rot_speed = jump_transition_speed * 1.25
			else:
				# Underwater fight tracking following the fish below the surface
				var fight_y := clampf(fish_pos.y + fight_offset.y, min_underwater_y, fight_max_underwater_y)
				desired_pos = Vector3(
					fish_pos.x - fwd.x * fight_offset.z + side.x * fight_offset.x,
					fight_y,
					fish_pos.z - fwd.z * fight_offset.z + side.z * fight_offset.x
				)
				desired_look = fish_pos

		"CATCH_REVEAL":
			desired_pos = Vector3(0.0, 2.7, 4.6)
			desired_look = Vector3(0.0, 1.5, -4.0)
			pos_speed = 4.2
			rot_speed = 4.5

	# Enforce height limits (underwater floor during STRIKE/FIGHT, water surface otherwise)
	var active_min_y := min_underwater_y if allow_underwater else min_camera_y
	var has_max_y := (state == "FIGHT" and fish_ai_state == "JUMP")
	desired_pos.y = maxf(desired_pos.y, active_min_y)
	if has_max_y:
		desired_pos.y = minf(desired_pos.y, jump_max_camera_y)

	# Smooth position interpolation
	var pos_alpha := 1.0 - exp(-pos_speed * dt)
	_current_pos = _current_pos.lerp(desired_pos, pos_alpha)
	_current_pos.y = maxf(_current_pos.y, active_min_y)
	if has_max_y:
		_current_pos.y = minf(_current_pos.y, jump_max_camera_y)

	# Smooth Quaternion slerp directly toward the target (fish/lure)
	var target_basis := _basis_looking_at(_current_pos, desired_look)
	var target_quat := target_basis.get_rotation_quaternion().normalized()
	var rot_alpha := 1.0 - exp(-rot_speed * dt)
	_current_quat = _current_quat.slerp(target_quat, rot_alpha).normalized()

	# Smooth FOV transition
	var fov_alpha := 1.0 - exp(-fov_smooth_speed * dt)
	fov = lerpf(fov, desired_fov, fov_alpha)

	# Apply camera shake and clamp final Y
	var final_pos := _current_pos
	if _shake_intensity > 0.001:
		final_pos += Vector3(
			(randf() - 0.5) * 2.0 * _shake_intensity,
			(randf() - 0.5) * 2.0 * _shake_intensity,
			(randf() - 0.5) * _shake_intensity
		)
		_shake_intensity = maxf(0.0, _shake_intensity - shake_decay * dt)

	final_pos.y = maxf(final_pos.y, active_min_y)
	if has_max_y:
		final_pos.y = minf(final_pos.y, jump_max_camera_y)
	global_transform = Transform3D(Basis(_current_quat), final_pos)
