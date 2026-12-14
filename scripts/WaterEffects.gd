class_name WaterEffects
extends Node3D

## Upgraded Water VFX Manager:
## - Object-pooled smooth shader-driven concentric water ripples (PlaneMesh + water_ripple.gdshader)
## - Object-pooled GPUParticles3D splashes with gravity (0, -14, 0), shrink-out scale curve,
##   and distinct Small Splash (lure) vs Big Splash (strike / jump / landing) intensities.

const RIPPLE_SHADER := preload("res://shaders/water_ripple.gdshader")

var ripples: Array[Dictionary] = []
var small_splash_pool: Array[GPUParticles3D] = []
var big_splash_pool: Array[GPUParticles3D] = []
var _small_idx: int = 0
var _big_idx: int = 0


func _ready() -> void:
	_init_ripple_pool(28)
	_init_splash_pools()


func _init_ripple_pool(count: int) -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2(1.0, 1.0)

	for i in range(count):
		var mat := ShaderMaterial.new()
		mat.shader = RIPPLE_SHADER
		mat.set_shader_parameter("progress", 0.0)
		mat.set_shader_parameter("ripple_color", Color(0.93, 0.98, 1.0, 0.85))
		mat.set_shader_parameter("ring_width", 0.038)

		var mesh_inst := MeshInstance3D.new()
		mesh_inst.mesh = plane
		mesh_inst.material_override = mat
		mesh_inst.visible = false
		add_child(mesh_inst)

		ripples.append({
			"node": mesh_inst,
			"mat": mat,
			"active": false,
			"age": 0.0,
			"duration": 1.15,
			"max_scale": 4.2,
		})


func _create_splash_emitter(is_big: bool) -> GPUParticles3D:
	var gpu := GPUParticles3D.new()
	gpu.one_shot = true
	gpu.explosiveness = 0.88
	gpu.emitting = false
	gpu.amount = 48 if is_big else 18
	gpu.lifetime = 0.78 if is_big else 0.55

	var pmat := ParticleProcessMaterial.new()
	pmat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pmat.emission_sphere_radius = 0.35 if is_big else 0.14
	pmat.direction = Vector3(0.0, 1.0, 0.0)
	pmat.spread = 42.0 if is_big else 36.0
	pmat.initial_velocity_min = 5.2 if is_big else 2.8
	pmat.initial_velocity_max = 9.5 if is_big else 5.0
	pmat.gravity = Vector3(0.0, -14.0, 0.0)
	pmat.scale_min = 0.75 if is_big else 0.45
	pmat.scale_max = 1.45 if is_big else 0.85

	# Shrink droplets smoothly to 0 before disappearing
	var curve := Curve.new()
	curve.add_point(Vector2(0.0, 0.9))
	curve.add_point(Vector2(0.35, 1.0))
	curve.add_point(Vector2(1.0, 0.0))
	var curve_tex := CurveTexture.new()
	curve_tex.curve = curve
	pmat.scale_curve = curve_tex

	# White -> light-blue water droplet tint
	var grad := Gradient.new()
	grad.set_color(0, Color(0.96, 0.99, 1.0, 0.95))
	grad.set_color(1, Color(0.62, 0.88, 0.98, 0.0))
	var grad_tex := GradientTexture1D.new()
	grad_tex.gradient = grad
	pmat.color_ramp = grad_tex

	gpu.process_material = pmat

	var drop_mesh := SphereMesh.new()
	drop_mesh.radius = 0.075 if is_big else 0.055
	drop_mesh.height = 0.15 if is_big else 0.11
	drop_mesh.radial_segments = 6
	drop_mesh.rings = 4

	var drop_mat := StandardMaterial3D.new()
	drop_mat.vertex_color_use_as_albedo = true
	drop_mat.albedo_color = Color(0.92, 0.98, 1.0, 0.92)
	drop_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	drop_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	drop_mesh.material = drop_mat

	gpu.draw_pass_1 = drop_mesh
	add_child(gpu)
	return gpu


func _init_splash_pools() -> void:
	for i in range(6):
		small_splash_pool.append(_create_splash_emitter(false))
	for i in range(6):
		big_splash_pool.append(_create_splash_emitter(true))


func spawn_ripple(x: float, z: float, max_scale: float = 4.2, duration: float = 1.15) -> void:
	for r in ripples:
		if not r["active"]:
			r["active"] = true
			r["age"] = 0.0
			r["duration"] = duration
			r["max_scale"] = max_scale
			var node: MeshInstance3D = r["node"]
			node.global_position = Vector3(x, 0.09, z)
			node.scale = Vector3(max_scale, 1.0, max_scale)
			node.visible = true
			var mat: ShaderMaterial = r["mat"]
			mat.set_shader_parameter("progress", 0.0)
			return


## Spawns Small Splash (intensity <= 1.1, e.g. lure landing) or
## Big Splash (intensity > 1.1, e.g. fish strike, jump, or reentry).
func spawn_splash(x: float, z: float, intensity: float = 1.0) -> void:
	var is_big := intensity > 1.1
	spawn_ripple(x, z, (5.8 if is_big else 3.6) * clampf(intensity, 0.8, 1.5), 1.35 if is_big else 1.0)

	var emitter: GPUParticles3D
	if is_big:
		emitter = big_splash_pool[_big_idx]
		_big_idx = (_big_idx + 1) % big_splash_pool.size()
	else:
		emitter = small_splash_pool[_small_idx]
		_small_idx = (_small_idx + 1) % small_splash_pool.size()

	emitter.global_position = Vector3(x, 0.1, z)
	emitter.restart()
	emitter.emitting = true


func _process(delta: float) -> void:
	for r in ripples:
		if not r["active"]:
			continue
		r["age"] += delta
		var t: float = float(r["age"]) / float(r["duration"])
		var node: MeshInstance3D = r["node"]
		if t >= 1.0:
			r["active"] = false
			node.visible = false
			continue
		var mat: ShaderMaterial = r["mat"]
		mat.set_shader_parameter("progress", clampf(t, 0.0, 1.0))
