class_name BoatAndRod
extends Node3D

## Fishing boat with gentle water bobbing, dynamically bending fishing rod,
## and 3D fishing line connecting the exact rod tip to the lure or hooked bass.

const ROD_SEGMENTS := 12
const LINE_SEGMENTS := 16

@export_group("Boat GLB Calibration")
## Rotation offset in degrees to orient Tripo AI boat.glb bow toward -Z (lake center)
@export var boat_rotation_offset_deg: Vector3 = Vector3(0.0, 0.0, 0.0)
@export_range(0.4, 2.5, 0.05) var boat_scale_multiplier: float = 1.0
@export_range(-1.0, 1.0, 0.02) var boat_height_offset: float = -0.15
@export var rod_pivot_offset: Vector3 = Vector3(0.32, 1.15, -0.45)

var boat_root: Node3D
var boat_model: Node3D
var rod_pivot: Node3D
var rod_segments: Array[MeshInstance3D] = []
var tip_marker: MeshInstance3D

var line_instance: MeshInstance3D
var line_mesh: ImmediateMesh

var rod_tip_local := Vector3(0.0, 1.62, -2.85)
var current_bend: float = 0.0
var target_bend: float = 0.0
var cast_whip: float = 0.0
var aim_angle: float = 0.0
var time: float = 0.0

# Tween-driven rod feel (wind-up, whip overshoot, hookset snap, micro vibration)
var _rod_pitch_anim: float = 0.0
var _windup_pitch: float = 0.0
var _rod_tween: Tween
var _vibrate_timer: float = 0.0
var _vibrate_intensity: float = 0.0


func _ready() -> void:
	boat_root = Node3D.new()
	boat_root.name = "BoatRoot"
	boat_root.position = Vector3(0.0, 0.0, 1.5)
	add_child(boat_root)

	boat_model = AssetLoader.load_boat()
	boat_model.rotation_degrees = boat_rotation_offset_deg
	boat_model.scale = Vector3.ONE * boat_scale_multiplier
	if bool(boat_model.get_meta("is_glb", false)):
		boat_model.position.y += boat_height_offset
	boat_root.add_child(boat_model)

	rod_pivot = Node3D.new()
	rod_pivot.name = "RodPivot"
	rod_pivot.position = rod_pivot_offset
	boat_root.add_child(rod_pivot)

	var handle := AssetLoader.load_rod_handle()
	rod_pivot.add_child(handle)

	_create_rod_segments()
	_create_fishing_line()


func _create_rod_segments() -> void:
	var rod_mat := StandardMaterial3D.new()
	rod_mat.albedo_color = Color("#2a333c")
	rod_mat.roughness = 0.35
	rod_mat.metallic = 0.4

	for i in range(ROD_SEGMENTS):
		var t: float = float(i) / float(ROD_SEGMENTS)
		var seg := MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.bottom_radius = lerpf(0.026, 0.009, t)
		cyl.top_radius = lerpf(0.026, 0.009, t + 1.0 / float(ROD_SEGMENTS))
		cyl.height = 1.0
		cyl.radial_segments = 6
		seg.mesh = cyl
		seg.material_override = rod_mat
		rod_pivot.add_child(seg)
		rod_segments.append(seg)

	tip_marker = MeshInstance3D.new()
	var tip_mesh := SphereMesh.new()
	tip_mesh.radius = 0.035
	tip_mesh.height = 0.07
	var tip_mat := StandardMaterial3D.new()
	tip_mat.albedo_color = Color("#ff8a5c")
	tip_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	tip_marker.mesh = tip_mesh
	tip_marker.material_override = tip_mat
	rod_pivot.add_child(tip_marker)


func _create_fishing_line() -> void:
	line_mesh = ImmediateMesh.new()
	var line_mat := StandardMaterial3D.new()
	line_mat.albedo_color = Color(0.92, 0.97, 1.0, 0.78)
	line_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	line_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

	line_instance = MeshInstance3D.new()
	line_instance.name = "FishingLine"
	line_instance.mesh = line_mesh
	line_instance.material_override = line_mat
	add_child(line_instance)


func set_aim_angle(radians: float) -> void:
	aim_angle = radians


func set_tension_bend(normalized: float) -> void:
	target_bend = clampf(normalized, 0.0, 1.15)


func set_cast_windup(power01: float) -> void:
	# Pull rod back smoothly as cast power builds
	_windup_pitch = clampf(power01, 0.0, 1.0) * 0.68


func trigger_cast_whip() -> void:
	cast_whip = 1.0
	var start_pitch := _windup_pitch
	_windup_pitch = 0.0
	_rod_pitch_anim = start_pitch
	if _rod_tween != null and _rod_tween.is_valid():
		_rod_tween.kill()
	# Fast forward whip with overshoot + follow-through rebound
	_rod_tween = create_tween()
	_rod_tween.tween_property(self, "_rod_pitch_anim", -0.52, 0.11).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	_rod_tween.tween_property(self, "_rod_pitch_anim", 0.08, 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_rod_tween.tween_property(self, "_rod_pitch_anim", 0.0, 0.20).set_trans(Tween.TRANS_SINE)


func trigger_hookset_snap() -> void:
	_windup_pitch = 0.0
	if _rod_tween != null and _rod_tween.is_valid():
		_rod_tween.kill()
	# Sharp upward hookset yank in 0.15s
	_rod_tween = create_tween()
	_rod_tween.tween_property(self, "_rod_pitch_anim", 0.78, 0.15).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	_rod_tween.tween_property(self, "_rod_pitch_anim", 0.14, 0.28).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func trigger_rod_vibrate(intensity: float = 1.0, duration: float = 0.45) -> void:
	_vibrate_intensity = maxf(_vibrate_intensity, intensity)
	_vibrate_timer = maxf(_vibrate_timer, duration)


func get_rod_tip_world_position() -> Vector3:
	return rod_pivot.to_global(rod_tip_local)


func _eval_cubic_bezier(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, t: float) -> Vector3:
	var u := 1.0 - t
	return (u * u * u) * p0 + (3.0 * u * u * t) * p1 + (3.0 * u * t * t) * p2 + (t * t * t) * p3


func update_boat_and_rod(delta: float, line_target_world: Variant, line_tension: float) -> void:
	time += delta

	# Gentle boat water bobbing
	boat_root.position.y = sin(time * 1.5) * 0.06
	boat_root.rotation.z = sin(time * 1.15) * 0.025
	boat_root.rotation.x = cos(time * 0.95) * 0.018

	# Smooth rod yaw toward aim/fish + pitch wind-up/whip/hookset + micro strike vibration
	var yaw_alpha: float = 1.0 - exp(-8.0 * delta)
	rod_pivot.rotation.y = lerpf(rod_pivot.rotation.y, -aim_angle, yaw_alpha)

	var vib_x := 0.0
	var vib_z := 0.0
	if _vibrate_timer > 0.0:
		_vibrate_timer = maxf(0.0, _vibrate_timer - delta)
		var env := clampf(_vibrate_timer * 3.0, 0.0, 1.0) * _vibrate_intensity
		vib_x = sin(time * 72.0) * 0.06 * env
		vib_z = cos(time * 64.0) * 0.05 * env
		if _vibrate_timer <= 0.0:
			_vibrate_intensity = 0.0

	var target_pitch := _windup_pitch + _rod_pitch_anim + vib_x
	rod_pivot.rotation.x = lerpf(rod_pivot.rotation.x, target_pitch, minf(1.0, delta * 24.0))
	rod_pivot.rotation.z = vib_z

	if cast_whip > 0.0:
		cast_whip = maxf(0.0, cast_whip - delta * 3.8)

	var bend_alpha: float = 1.0 - exp(-10.0 * delta)
	current_bend = lerpf(current_bend, target_bend, bend_alpha)

	var b := current_bend
	var whip := sin(cast_whip * PI) * 0.45

	var p0 := Vector3.ZERO
	var p1 := Vector3(0.0, 0.55 - b * 0.08, -0.95)
	var p2 := Vector3(0.0, 1.12 - b * 0.42 - whip * 0.25, -1.95 + b * 0.08)
	var p3 := Vector3(0.0, 1.62 - b * 1.18 - whip * 0.55, -2.85 + b * 0.32)
	rod_tip_local = p3

	# Update each rod segment cylinder along the curve
	var prev_pt := p0
	for i in range(ROD_SEGMENTS):
		var t_next: float = float(i + 1) / float(ROD_SEGMENTS)
		var next_pt := _eval_cubic_bezier(p0, p1, p2, p3, t_next)
		var diff := next_pt - prev_pt
		var seg_len := maxf(0.001, diff.length())
		var seg := rod_segments[i]
		seg.position = (prev_pt + next_pt) * 0.5

		var up_dir := diff / seg_len
		var ref_right := Vector3.RIGHT
		if absf(up_dir.dot(ref_right)) > 0.95:
			ref_right = Vector3.FORWARD
		var forward_dir := ref_right.cross(up_dir).normalized()
		var right_dir := up_dir.cross(forward_dir).normalized()
		seg.basis = Basis(right_dir, up_dir, forward_dir)
		seg.scale = Vector3(1.0, seg_len, 1.0)

		prev_pt = next_pt

	tip_marker.position = rod_tip_local

	# Update 3D fishing line from rod tip to lure/fish
	if line_target_world is Vector3:
		line_instance.visible = true
		var tip_world := get_rod_tip_world_position()
		var target_w: Vector3 = line_target_world
		var dist := tip_world.distance_to(target_w)
		var slack_factor: float = maxf(0.0, 1.0 - line_tension / 45.0)
		var max_sag: float = minf(1.6, dist * 0.075) * slack_factor

		line_mesh.clear_surfaces()
		line_mesh.surface_begin(Mesh.PRIMITIVE_LINE_STRIP)
		for i in range(LINE_SEGMENTS + 1):
			var t: float = float(i) / float(LINE_SEGMENTS)
			var pt := tip_world.lerp(target_w, t)
			var sag := sin(t * PI) * max_sag
			# Follow exact 3D lure/fish Y (including deep underwater) while never clipping below lakebed
			pt.y = maxf(-2.16, pt.y - sag)
			line_mesh.surface_add_vertex(pt)
		line_mesh.surface_end()
	else:
		line_instance.visible = false
