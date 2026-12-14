class_name Lure
extends Node3D

## Fishing lure with parabolic cast physics, floating Topwater Popper vs
## shallow-diving Crankbait behavior, and twitch/reel retrieve motion.

@export_group("Underwater Depth Physics")
@export_range(0.2, 3.0, 0.05) var sink_speed: float = 0.95
@export_range(0.4, 4.0, 0.05) var rise_speed: float = 1.65
@export_range(1.0, 12.0, 0.2) var vertical_inertia: float = 5.5
@export var lakebed_y: float = -2.2
@export var water_level_y: float = 0.0

@export_group("Lure GLB Calibration")
@export var model_rotation_offset_deg: Vector3 = Vector3(0.0, 0.0, 0.0)
@export_range(0.3, 3.0, 0.05) var model_scale_multiplier: float = 1.0
@export var crankbait_tint: Color = Color("#ffe066")
@export var crankbait_scale_mult: Vector3 = Vector3(1.12, 0.92, 0.92)

var lure_type: String = "popper"
var model_node: Node3D

var in_flight: bool = false
var in_water: bool = false

var flight_start := Vector3.ZERO
var flight_end := Vector3.ZERO
var flight_elapsed: float = 0.0
var flight_duration: float = 0.85
var flight_peak_y: float = 4.5

var twitch_boost: float = 0.0
var bob_phase: float = 0.0
var vertical_velocity: float = 0.0


func _ready() -> void:
	set_lure_type("popper")


func set_lure_type(next_type: String) -> void:
	lure_type = next_type
	if model_node != null:
		model_node.queue_free()
	model_node = AssetLoader.load_lure(lure_type, crankbait_tint)
	model_node.rotation_degrees = model_rotation_offset_deg
	var base_scale := Vector3.ONE * model_scale_multiplier
	if lure_type == "crankbait":
		base_scale *= crankbait_scale_mult
	model_node.scale = base_scale
	add_child(model_node)


func attach_to_rod_tip(tip_world: Vector3) -> void:
	in_flight = false
	in_water = false
	vertical_velocity = 0.0
	visible = true
	global_position = Vector3(tip_world.x, tip_world.y - 0.35, tip_world.z)
	rotation = Vector3.ZERO


func cast(start_pos: Vector3, target_pos: Vector3) -> void:
	in_flight = true
	in_water = false
	vertical_velocity = 0.0
	visible = true
	flight_start = start_pos
	flight_end = Vector3(target_pos.x, 0.06, target_pos.z)

	var dist := start_pos.distance_to(target_pos)
	flight_duration = clampf(dist * 0.036, 0.55, 1.15)
	flight_peak_y = clampf(dist * 0.22, 2.6, 6.8)
	flight_elapsed = 0.0


func trigger_twitch() -> void:
	twitch_boost = 1.0


## Returns true on the frame the lure lands in the water.
func update_flight(delta: float) -> bool:
	if not in_flight:
		return false

	flight_elapsed += delta
	var t := minf(1.0, flight_elapsed / flight_duration)
	var pos := flight_start.lerp(flight_end, t)
	pos.y += 4.0 * t * (1.0 - t) * flight_peak_y
	global_position = pos
	rotation.x = (0.5 - t) * 1.4

	if t >= 1.0:
		in_flight = false
		in_water = true
		global_position = flight_end
		rotation = Vector3.ZERO
		return true
	return false


## Moves lure toward boat during RETRIEVE with smooth sink/rise depth physics & pitch tilt;
## returns current horizontal distance to boat.
func update_retrieve(delta: float, is_reeling: bool, boat_target: Vector3, _wave_height: float) -> float:
	bob_phase += delta * (9.5 if is_reeling else 4.0)
	if twitch_boost > 0.0:
		twitch_boost = maxf(0.0, twitch_boost - delta * 2.8)

	# Smooth vertical sink (idle) vs rise (reeling) with water-drag inertia
	var target_vy := (rise_speed + twitch_boost * 0.65) if is_reeling else (-sink_speed + twitch_boost * 1.1)
	vertical_velocity = lerpf(vertical_velocity, target_vy, minf(1.0, delta * vertical_inertia))

	var min_y := lakebed_y + 0.15
	var max_y := water_level_y - 0.15
	var next_y := global_position.y + vertical_velocity * delta
	if next_y <= min_y:
		next_y = min_y
		if vertical_velocity < 0.0:
			vertical_velocity = 0.0
	elif next_y >= max_y:
		next_y = max_y
		if vertical_velocity > 0.0:
			vertical_velocity = 0.0
	global_position.y = next_y

	var to_boat := Vector3(boat_target.x - global_position.x, 0.0, boat_target.z - global_position.z)
	var dist := to_boat.length()

	if dist > 0.01:
		var dir := to_boat / dist
		var base_speed := 3.4 if is_reeling else 0.0
		var move := (base_speed + twitch_boost * 2.6) * delta
		global_position.x += dir.x * move
		global_position.z += dir.z * move

		var angle := atan2(dir.x, dir.z)
		var wobble_amp := 0.36 if is_reeling else (0.28 * twitch_boost + 0.04)
		rotation.y = angle + sin(bob_phase * 1.45) * wobble_amp
		rotation.z = cos(bob_phase * 1.45) * (0.24 if is_reeling else 0.05)

		# Pitch nose down slightly when sinking, tilt nose up when rising (+ subtle rhythmic nod)
		var depth_pitch := clampf(-vertical_velocity * 0.22, -0.38, 0.32)
		var nod := sin(bob_phase * 2.9) * (0.10 if is_reeling else 0.03)
		rotation.x = lerpf(rotation.x, depth_pitch + nod, minf(1.0, delta * 10.0))

	return dist
