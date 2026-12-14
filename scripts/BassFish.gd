class_name BassFish
extends Node3D

## Bass fish entity covering:
## 1. Dark underwater stalking silhouette during RETRIEVE
## 2. Full 3D bass model (GLB or procedural fallback) with universal procedural sway
## 3. Fight AI cycling between PULLING/DIVE, JUMP (parabola + splash), and TIRED
## 4. Catch Reveal turntable showcase

const FISH_SWIM_SHADER := preload("res://shaders/fish_swim.gdshader")

@export_group("Procedural Swim Animation")
@export_range(1.0, 30.0, 0.5) var swim_speed: float = 8.0
@export_range(0.0, 0.3, 0.01) var swim_amplitude: float = 0.08

@export_group("Bass GLB Calibration")
## Rotation offset in degrees to align Tripo AI bass.glb head with +Z swim direction
@export var model_rotation_offset_deg: Vector3 = Vector3(0.0, 0.0, 0.0)
@export_range(0.3, 3.0, 0.05) var model_scale_multiplier: float = 1.15

var model_container: Node3D
var active_mesh: Node3D
var silhouette: Node3D
var _swim_materials: Array[ShaderMaterial] = []

var fish_data: Dictionary = {}
var ai_state: String = "TIRED" # "PULLING" | "JUMP" | "TIRED"
var ai_timer: float = 2.0
var swim_time: float = 0.0

var lateral_dir: float = 1.0
var jump_progress: float = 0.0
var jump_duration: float = 1.05
var jump_height: float = 2.4
var is_airborne: bool = false
var _jump_climbing: bool = false
var _jump_launched: bool = false

var stalk_active: bool = false


func _ready() -> void:
	visible = false
	model_container = Node3D.new()
	model_container.name = "ModelContainer"
	add_child(model_container)
	_create_underwater_silhouette()


func _create_underwater_silhouette() -> void:
	silhouette = Node3D.new()
	silhouette.name = "UnderwaterSilhouette"
	silhouette.visible = false

	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.024, 0.102, 0.133, 0.72)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

	var body := MeshInstance3D.new()
	var body_mesh := SphereMesh.new()
	body_mesh.radius = 0.24
	body_mesh.height = 0.48
	body.mesh = body_mesh
	body.material_override = mat
	body.scale = Vector3(0.55, 0.45, 2.2)
	silhouette.add_child(body)

	var tail := MeshInstance3D.new()
	var tail_mesh := PrismMesh.new()
	tail_mesh.size = Vector3(0.08, 0.34, 0.3)
	tail.mesh = tail_mesh
	tail.material_override = mat
	tail.position = Vector3(0.0, 0.0, -0.58)
	tail.rotation.x = PI * 0.5
	silhouette.add_child(tail)

	# Add silhouette to parent scene once ready
	call_deferred("_attach_silhouette_to_parent")


func _attach_silhouette_to_parent() -> void:
	if get_parent() != null and silhouette.get_parent() == null:
		get_parent().add_child(silhouette)


func start_stalking(lure_pos: Vector3, next_fish_data: Dictionary) -> void:
	fish_data = next_fish_data
	stalk_active = true

	var angle := randf() * TAU
	var dist := 4.5 + randf() * 2.5
	silhouette.global_position = Vector3(
		lure_pos.x + cos(angle) * dist,
		-0.32,
		lure_pos.z + sin(angle) * dist
	)
	var sf: float = float(fish_data.get("scale_factor", 1.0)) * 0.95
	silhouette.scale = Vector3.ONE * sf
	silhouette.visible = true


## Moves silhouette toward lure; returns true when bass reaches lure to trigger STRIKE!
func update_stalking(delta: float, lure_pos: Vector3, attraction_speed: float = 1.0) -> bool:
	if not stalk_active:
		return false

	swim_time += delta
	var to_lure := Vector3(
		lure_pos.x - silhouette.global_position.x,
		0.0,
		lure_pos.z - silhouette.global_position.z
	)
	var dist := to_lure.length()
	if dist < 0.65:
		stalk_active = false
		return true

	var dir := to_lure / dist
	var speed := (1.6 + attraction_speed * 1.4) * delta
	silhouette.global_position.x += dir.x * speed
	silhouette.global_position.z += dir.z * speed
	var target_stalk_y := clampf(lure_pos.y, -1.95, -0.22) + sin(swim_time * 5.0) * 0.04
	silhouette.global_position.y = lerpf(silhouette.global_position.y, target_stalk_y, minf(1.0, delta * 4.0))
	silhouette.rotation.y = atan2(dir.x, dir.z) + sin(swim_time * 11.0) * 0.14
	return false


func hide_silhouette() -> void:
	stalk_active = false
	if silhouette != null:
		silhouette.visible = false


func _ensure_mesh_loaded(next_fish_data: Dictionary) -> void:
	for child in model_container.get_children():
		child.queue_free()
	_swim_materials.clear()

	var species: Dictionary = next_fish_data["species"]
	var species_col := Color(species["color"])
	active_mesh = AssetLoader.load_bass(species_col, bool(species["is_trophy"]))
	var sf: float = float(next_fish_data["scale_factor"]) * model_scale_multiplier
	active_mesh.scale = Vector3.ONE * sf
	active_mesh.rotation_degrees = model_rotation_offset_deg
	model_container.add_child(active_mesh)

	# Apply swimming wave vertex shader OVER original GLB albedo_texture (with subtle species tint)
	var is_glb := bool(active_mesh.get_meta("is_glb", false))
	var tint := Color.WHITE.lerp(species_col.lightened(0.25), 0.24) if is_glb else Color.WHITE
	if bool(species["is_trophy"]) and is_glb:
		tint = Color("#fff0b5")
	_apply_swim_shader_recursive(active_mesh, is_glb, tint)


func _apply_swim_shader_recursive(node: Node, is_glb: bool, species_tint: Color) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.mesh != null:
			var orig_tex := AssetLoader.extract_albedo_texture(mi)
			var base_col := species_tint
			var rough := 0.45
			var metal := 0.08

			var orig_mat: Material = mi.material_override
			if orig_mat == null and mi.mesh.get_surface_count() > 0:
				orig_mat = mi.get_surface_override_material(0)
				if orig_mat == null:
					orig_mat = mi.mesh.surface_get_material(0)
			if orig_mat is BaseMaterial3D:
				var bm := orig_mat as BaseMaterial3D
				if bm.shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED:
					return
				rough = bm.roughness
				metal = bm.metallic
				if not is_glb:
					base_col = bm.albedo_color

			var smat := ShaderMaterial.new()
			smat.shader = FISH_SWIM_SHADER
			smat.set_shader_parameter("albedo_color", base_col)
			smat.set_shader_parameter("roughness", rough)
			smat.set_shader_parameter("metallic", metal)
			smat.set_shader_parameter("swim_speed", swim_speed)
			smat.set_shader_parameter("swim_amplitude", swim_amplitude)
			if orig_tex != null:
				smat.set_shader_parameter("albedo_texture", orig_tex)
				smat.set_shader_parameter("use_texture", 1.0)
			else:
				smat.set_shader_parameter("use_texture", 0.0)

			var aabb := mi.mesh.get_aabb()
			smat.set_shader_parameter("mesh_z_min", aabb.position.z)
			smat.set_shader_parameter("mesh_z_max", aabb.position.z + aabb.size.z)

			mi.material_override = smat
			_swim_materials.append(smat)
	for child in node.get_children():
		_apply_swim_shader_recursive(child, is_glb, species_tint)


func _set_swim_intensity(spd: float, amp: float) -> void:
	for smat in _swim_materials:
		smat.set_shader_parameter("swim_speed", spd)
		smat.set_shader_parameter("swim_amplitude", amp)


func spawn_for_strike(next_fish_data: Dictionary, lure_pos: Vector3) -> void:
	fish_data = next_fish_data
	hide_silhouette()
	_ensure_mesh_loaded(next_fish_data)

	# Keep exact 3D lure depth (never teleport to water surface!)
	global_position = lure_pos
	rotation = Vector3(0.18, randf() * TAU, 0.0)
	model_container.rotation = Vector3.ZERO
	visible = true


func update_strike(delta: float, lure_pos: Vector3) -> void:
	swim_time += delta
	global_position = Vector3(
		lure_pos.x + sin(swim_time * 18.0) * 0.06,
		lure_pos.y + sin(swim_time * 24.0) * 0.05,
		lure_pos.z + cos(swim_time * 18.0) * 0.06
	)
	model_container.rotation.y = sin(swim_time * 22.0) * 0.25
	var tail_pivot := active_mesh.get_node_or_null("TailPivot") if active_mesh != null else null
	if tail_pivot is Node3D:
		(tail_pivot as Node3D).rotation.y = sin(swim_time * 26.0) * 0.5


func spawn_for_fight(next_fish_data: Dictionary, start_pos: Vector3) -> void:
	fish_data = next_fish_data
	hide_silhouette()

	# Start fight at the EXACT 3D position/depth where the bass struck (no surface teleport!)
	global_position = start_pos
	rotation = Vector3.ZERO
	visible = true

	lateral_dir = -1.0 if randf() < 0.5 else 1.0
	is_airborne = false
	_jump_climbing = false
	_jump_launched = false
	ai_state = "PULLING"
	ai_timer = 1.8 + randf() * 0.9

	if active_mesh == null or model_container.get_child_count() == 0:
		_ensure_mesh_loaded(next_fish_data)


func _pick_next_ai_state() -> void:
	var species: Dictionary = fish_data["species"]
	lateral_dir = -1.0 if randf() < 0.5 else 1.0

	if ai_state == "PULLING" or ai_state == "JUMP":
		ai_state = "TIRED"
		ai_timer = 2.0 + randf() * 1.0
		is_airborne = false
		_jump_climbing = false
		_jump_launched = false
		return

	if randf() < float(species["jump_chance"]):
		ai_state = "JUMP"
		jump_progress = 0.0
		jump_duration = 1.0 + randf() * 0.25
		jump_height = 1.9 + randf() * 0.9
		# Smoothly climb from current depth to the water surface before launching into air
		_jump_climbing = global_position.y < -0.22
		_jump_launched = not _jump_climbing
		is_airborne = _jump_launched
		ai_timer = jump_duration + (0.75 if _jump_climbing else 0.0)
	else:
		ai_state = "PULLING"
		ai_timer = 1.6 + randf() * 1.4


func update_fight(delta: float, is_reeling: bool, boat_target: Vector3) -> Dictionary:
	swim_time += delta
	var jumped_now := false
	var landed_splash := false

	var prev_state := ai_state
	ai_timer -= delta
	if ai_timer <= 0.0:
		_pick_next_ai_state()
		if ai_state == "JUMP" and prev_state != "JUMP" and _jump_launched:
			jumped_now = true

	var to_boat := Vector3(boat_target.x - global_position.x, 0.0, boat_target.z - global_position.z)
	var dist := maxf(0.01, to_boat.length())
	to_boat /= dist
	var lateral := Vector3(-to_boat.z, 0.0, to_boat.x)
	var strength: float = float(fish_data["species"]["pull_strength"])

	var radial_speed := 0.0
	var lateral_speed := 0.0

	if ai_state == "PULLING":
		radial_speed = (-0.55 if is_reeling else -2.25) * strength
		lateral_speed = lateral_dir * 3.1 * strength
		# Smoothly dive deeper toward the lakebed (no instant Y snap)
		global_position.y = move_toward(global_position.y, -1.55, 1.35 * delta)
		is_airborne = false
	elif ai_state == "JUMP":
		if _jump_climbing:
			# Smoothly swim upward to surface before bursting out of the water
			global_position.y = move_toward(global_position.y, -0.15, 3.8 * delta)
			radial_speed = 0.4
			lateral_speed = lateral_dir * 1.2
			if global_position.y >= -0.18:
				_jump_climbing = false
				_jump_launched = true
				is_airborne = true
				jump_progress = 0.0
				ai_timer = jump_duration
				jumped_now = true
		else:
			jump_progress = minf(1.0, jump_progress + delta / jump_duration)
			var parabola := 4.0 * jump_progress * (1.0 - jump_progress)
			global_position.y = -0.15 + parabola * jump_height
			radial_speed = 0.6 if is_reeling else -0.6
			lateral_speed = lateral_dir * 1.5
			if jump_progress >= 1.0 and is_airborne:
				is_airborne = false
				landed_splash = true
	else:
		radial_speed = (4.4 / sqrt(strength)) if is_reeling else -0.35
		lateral_speed = lateral_dir * 0.7
		# Smoothly drift toward mid-depth while tired
		global_position.y = move_toward(global_position.y, -0.75, 0.95 * delta)
		is_airborne = false

	var move_x := to_boat.x * radial_speed + lateral.x * lateral_speed
	var move_z := to_boat.z * radial_speed + lateral.z * lateral_speed
	global_position.x = clampf(global_position.x + move_x * delta, -26.0, 26.0)
	global_position.z = clampf(global_position.z + move_z * delta, -38.0, -1.2)

	if Vector2(move_x, move_z).length() > 0.05:
		rotation.y = atan2(move_x, move_z)

	# Universal procedural swim sway + dynamic vertex shader intensity
	if ai_state == "JUMP":
		_set_swim_intensity(swim_speed * 2.8, swim_amplitude * 2.1)
		model_container.rotation.z = sin(jump_progress * PI * 3.0) * 0.85
		model_container.rotation.x = (0.5 - jump_progress) * 1.25
		model_container.rotation.y = sin(swim_time * 22.0) * 0.28
	elif ai_state == "PULLING":
		_set_swim_intensity(swim_speed * 2.4, swim_amplitude * 1.85)
		model_container.rotation.y = sin(swim_time * 16.0) * 0.24
		model_container.rotation.z *= 0.9
		model_container.rotation.x *= 0.9
	else:
		_set_swim_intensity(swim_speed * 0.85, swim_amplitude * 0.7)
		model_container.rotation.y = sin(swim_time * 7.0) * 0.10
		model_container.rotation.z *= 0.9
		model_container.rotation.x *= 0.9

	var tail_pivot := active_mesh.get_node_or_null("TailPivot") if active_mesh != null else null
	if tail_pivot is Node3D:
		var tail_freq := 9.0 if ai_state == "TIRED" else 22.0
		(tail_pivot as Node3D).rotation.y = sin(swim_time * tail_freq) * 0.45

	var new_dist := Vector2(boat_target.x - global_position.x, boat_target.z - global_position.z).length()
	return {
		"jumped_now": jumped_now,
		"landed_splash": landed_splash,
		"distance_to_boat": new_dist,
	}


func position_for_reveal(camera: Camera3D, reset_rotation: bool = true) -> void:
	visible = true
	var forward := -camera.global_transform.basis.z
	var right := camera.global_transform.basis.x
	var up := camera.global_transform.basis.y

	global_position = camera.global_position + forward * 2.5 - right * 0.45 - up * 0.05
	if reset_rotation:
		model_container.rotation = Vector3.ZERO
		rotation = Vector3(0.08, PI * 0.35, 0.0)


func update_reveal(delta: float) -> void:
	swim_time += delta
	rotation.y += delta * 0.75
	model_container.rotation.y = sin(swim_time * 4.0) * 0.08
	var tail_pivot := active_mesh.get_node_or_null("TailPivot") if active_mesh != null else null
	if tail_pivot is Node3D:
		(tail_pivot as Node3D).rotation.y = sin(swim_time * 6.0) * 0.22


func hide_fish() -> void:
	visible = false
	hide_silhouette()
