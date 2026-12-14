class_name LakeEnvironment
extends Node3D

## Stylized Low-Poly Golden Hour Lake Environment:
## - Animated sine-wave reflective water shader
## - 3 visual hotspots: Lily Pads (left), Sunken Log (center-right), Deep Drop-off (far)
## - Distant shoreline hills & low-poly pine tree silhouettes
## - Aim guide line & target ring on the water surface

const WATER_SHADER := preload("res://shaders/water_wave.gdshader")
const TREE_WIND_SHADER := preload("res://shaders/tree_wind_sway.gdshader")
const UNDERWATER_PLANT_SHADER := preload("res://shaders/underwater_plant_sway.gdshader")
const UNDERWATER_SOLID_CUTOUT_SHADER := preload("res://shaders/underwater_solid_cutout.gdshader")

@export_group("Live Environment Shaders")
@export var water_material: ShaderMaterial
@export var pine_foliage_material: ShaderMaterial
@export var pine_trunk_material: ShaderMaterial

@export_group("See-Through Cutout Mask")
@export_range(0.04, 0.40, 0.01) var cutout_radius: float = 0.16
@export_range(0.02, 0.25, 0.01) var cutout_softness: float = 0.08
@export_range(0.0, 0.60, 0.02) var cutout_min_alpha: float = 0.15

@export_group("Pine Tree GLB Calibration")
@export var pine_rotation_offset_deg: Vector3 = Vector3(0.0, 0.0, 0.0)
@export_range(0.4, 2.5, 0.05) var pine_scale_multiplier: float = 1.0

var time: float = 0.0
var lily_pads: Array[Dictionary] = []
var _cutout_materials: Array[ShaderMaterial] = []

var aim_group: Node3D
var aim_line_mesh: ImmediateMesh
var aim_reticle_root: Node3D


func _ready() -> void:
	_create_water()
	_create_deep_dropoff()
	_create_lily_pads()
	_create_sunken_log()
	_create_shoreline_and_pines()
	_create_aim_indicator()


func _create_seamless_foam_noise() -> NoiseTexture2D:
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = 0.045
	noise.fractal_octaves = 3
	noise.fractal_lacunarity = 2.0
	noise.fractal_gain = 0.5

	var tex := NoiseTexture2D.new()
	tex.width = 256
	tex.height = 256
	tex.seamless = true
	tex.noise = noise
	return tex


func _create_water() -> void:
	var water_mesh := PlaneMesh.new()
	water_mesh.size = Vector2(220.0, 220.0)
	water_mesh.subdivide_width = 96
	water_mesh.subdivide_depth = 96

	if water_material == null:
		water_material = ShaderMaterial.new()
		water_material.shader = WATER_SHADER
		water_material.set_shader_parameter("foam_noise", _create_seamless_foam_noise())
		water_material.set_shader_parameter("shallow_color", Color(0.290, 0.776, 0.824, 0.68))
		water_material.set_shader_parameter("deep_color", Color(0.165, 0.498, 0.639, 0.96))
		water_material.set_shader_parameter("depth_fade_distance", 3.0)
		water_material.set_shader_parameter("foam_color", Color("#f4fafc"))
		water_material.set_shader_parameter("foam_distance", 0.85)
		water_material.set_shader_parameter("foam_cutoff", 0.72)
		water_material.set_shader_parameter("foam_speed", 0.35)
		water_material.set_shader_parameter("noise_scale", 0.14)
		water_material.set_shader_parameter("wave_speed", 1.15)
		water_material.set_shader_parameter("wave_height", 0.08)
		water_material.set_shader_parameter("wave_frequency", 0.24)
		water_material.set_shader_parameter("roughness", 0.42)
		water_material.set_shader_parameter("specular", 0.22)

	var water := MeshInstance3D.new()
	water.name = "WaterSurface"
	water.mesh = water_mesh
	water.material_override = water_material
	add_child(water)

	# Dark lakebed below the water so depth_texture produces clean shallow/deep gradients
	var bed := MeshInstance3D.new()
	bed.name = "LakeBed"
	var bed_mesh := PlaneMesh.new()
	bed_mesh.size = Vector2(220.0, 220.0)
	var bed_mat := StandardMaterial3D.new()
	bed_mat.albedo_color = Color("#133b4a")
	bed_mat.roughness = 0.95
	bed.mesh = bed_mesh
	bed.material_override = bed_mat
	bed.position.y = -2.2
	add_child(bed)

	_create_stylized_rocks()
	_create_lakebed_details()


func _make_cutout_occluder_mat(color: Color, use_vcolor: bool = false, rough: float = 0.90) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = UNDERWATER_SOLID_CUTOUT_SHADER
	mat.set_shader_parameter("albedo_color", color)
	mat.set_shader_parameter("use_vertex_color", 1.0 if use_vcolor else 0.0)
	mat.set_shader_parameter("roughness", rough)
	mat.set_shader_parameter("cutout_active", 0.0)
	mat.set_shader_parameter("cutout_radius", cutout_radius)
	mat.set_shader_parameter("cutout_softness", cutout_softness)
	mat.set_shader_parameter("min_alpha", cutout_min_alpha)
	_cutout_materials.append(mat)
	return mat


func _create_stylized_rocks() -> void:
	# 100% opaque solid cutout shader: preserves full depth & water foam + dithers when occluding underwater
	var rock_mat := _make_cutout_occluder_mat(Color("#5f6c72"), false, 0.88)

	var rock_container := Node3D.new()
	rock_container.name = "LakeRocks"
	add_child(rock_container)

	# Emergent & partially submerged low-poly rocks to showcase crisp intersection foam & shallow depth
	var rock_specs := [
		{"pos": Vector3(-14.5, -0.15, -13.5), "scale": Vector3(2.2, 1.35, 1.8), "rot": 0.4},
		{"pos": Vector3(-16.2, -0.55, -16.0), "scale": Vector3(1.6, 0.9, 1.5), "rot": 1.2},
		{"pos": Vector3(13.8, -0.1, -15.2), "scale": Vector3(2.5, 1.5, 2.0), "rot": -0.6},
		{"pos": Vector3(11.4, -0.65, -14.0), "scale": Vector3(1.8, 0.85, 1.4), "rot": 0.9},
		{"pos": Vector3(-6.2, -0.75, -21.5), "scale": Vector3(2.1, 0.8, 1.7), "rot": 2.1},
		{"pos": Vector3(5.8, -0.18, -24.5), "scale": Vector3(2.0, 1.2, 1.9), "rot": -1.3},
	]

	var rock_mesh := SphereMesh.new()
	rock_mesh.radius = 0.8
	rock_mesh.height = 1.4
	rock_mesh.radial_segments = 6
	rock_mesh.rings = 3

	for spec in rock_specs:
		var rock := MeshInstance3D.new()
		rock.mesh = rock_mesh
		rock.material_override = rock_mat
		rock.position = spec["pos"]
		rock.scale = spec["scale"]
		rock.rotation.y = spec["rot"]
		rock_container.add_child(rock)


func _build_crossed_plant_mesh(width: float, height: float, segments: int) -> ArrayMesh:
	# Two crossed vertical segmented ribbons with base strictly at y = 0.0 for smooth underwater sway
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	for plane_idx in range(2):
		var angle := float(plane_idx) * (PI * 0.5)
		var dir := Vector3(cos(angle), 0.0, sin(angle))
		for s in range(segments):
			var t0 := float(s) / float(segments)
			var t1 := float(s + 1) / float(segments)
			var y0 := t0 * height
			var y1 := t1 * height
			var w0 := width * (1.0 - t0 * 0.72) * 0.5
			var w1 := width * (1.0 - t1 * 0.72) * 0.5

			var p00 := -dir * w0 + Vector3(0.0, y0, 0.0)
			var p10 := dir * w0 + Vector3(0.0, y0, 0.0)
			var p01 := -dir * w1 + Vector3(0.0, y1, 0.0)
			var p11 := dir * w1 + Vector3(0.0, y1, 0.0)

			st.set_normal(Vector3(-dir.z, 0.15, dir.x).normalized())
			st.add_vertex(p00)
			st.add_vertex(p10)
			st.add_vertex(p11)

			st.add_vertex(p00)
			st.add_vertex(p11)
			st.add_vertex(p01)

	return st.commit()


func _create_lakebed_details() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 202605
	var bed_y := -2.2

	var details_root := Node3D.new()
	details_root.name = "LakebedDetails"
	add_child(details_root)

	# 1. Lakebed Rocks & Pebbles (MultiMeshInstance3D, Layer 1)
	var rock_mm := MultiMesh.new()
	rock_mm.transform_format = MultiMesh.TRANSFORM_3D
	rock_mm.use_colors = true
	var boulder_mesh := SphereMesh.new()
	boulder_mesh.radius = 0.45
	boulder_mesh.height = 0.65
	boulder_mesh.radial_segments = 6
	boulder_mesh.rings = 3
	rock_mm.mesh = boulder_mesh
	rock_mm.instance_count = 95

	var rock_colors := [Color("#4b5a60"), Color("#3e4d52"), Color("#5c6769"), Color("#35454a")]
	for i in range(rock_mm.instance_count):
		var x := rng.randf_range(-24.0, 24.0)
		var z := rng.randf_range(-36.0, -2.5)
		var sx := rng.randf_range(0.45, 2.1)
		var sy := rng.randf_range(0.32, 1.15)
		var sz := rng.randf_range(0.45, 2.0)
		var basis := Basis.from_euler(Vector3(rng.randf_range(-0.25, 0.25), rng.randf_range(0.0, TAU), rng.randf_range(-0.25, 0.25)))
		basis = basis.scaled(Vector3(sx, sy, sz))
		var pos := Vector3(x, bed_y + sy * 0.18, z)
		rock_mm.set_instance_transform(i, Transform3D(basis, pos))
		rock_mm.set_instance_color(i, rock_colors[i % rock_colors.size()])

	var rock_mat := _make_cutout_occluder_mat(Color.WHITE, true, 0.92)
	var rock_inst := MultiMeshInstance3D.new()
	rock_inst.name = "LakebedRocksMM"
	rock_inst.multimesh = rock_mm
	rock_inst.material_override = rock_mat
	rock_inst.layers = 1
	details_root.add_child(rock_inst)

	# 2. Tall Kelp / Seaweed Strands (MultiMeshInstance3D + Underwater Sway & Cutout Shader, Layer 1)
	var kelp_mm := MultiMesh.new()
	kelp_mm.transform_format = MultiMesh.TRANSFORM_3D
	kelp_mm.use_colors = true
	kelp_mm.mesh = _build_crossed_plant_mesh(0.28, 1.55, 5)
	kelp_mm.instance_count = 160

	var kelp_colors := [Color("#5c8f4f"), Color("#427546"), Color("#6b9952"), Color("#356343")]
	for i in range(kelp_mm.instance_count):
		var x := rng.randf_range(-22.0, 22.0)
		var z := rng.randf_range(-35.0, -3.5)
		var sx := rng.randf_range(0.75, 1.35)
		var sy := rng.randf_range(0.65, 1.25)
		var basis := Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3(sx, sy, sx))
		kelp_mm.set_instance_transform(i, Transform3D(basis, Vector3(x, bed_y - 0.02, z)))
		kelp_mm.set_instance_color(i, kelp_colors[i % kelp_colors.size()])

	var kelp_mat := ShaderMaterial.new()
	kelp_mat.shader = UNDERWATER_PLANT_SHADER
	kelp_mat.set_shader_parameter("base_tint", Color("#4e7c44"))
	kelp_mat.set_shader_parameter("current_speed", 1.15)
	kelp_mat.set_shader_parameter("sway_strength", 0.22)
	kelp_mat.set_shader_parameter("plant_height", 1.55)
	_cutout_materials.append(kelp_mat)

	var kelp_inst := MultiMeshInstance3D.new()
	kelp_inst.name = "UnderwaterKelpMM"
	kelp_inst.multimesh = kelp_mm
	kelp_inst.material_override = kelp_mat
	kelp_inst.layers = 1
	details_root.add_child(kelp_inst)

	# 3. Low Underwater Grass Clumps (MultiMeshInstance3D + Underwater Sway & Cutout Shader, Layer 1)
	var grass_mm := MultiMesh.new()
	grass_mm.transform_format = MultiMesh.TRANSFORM_3D
	grass_mm.use_colors = true
	grass_mm.mesh = _build_crossed_plant_mesh(0.55, 0.52, 3)
	grass_mm.instance_count = 190

	var grass_colors := [Color("#4b783e"), Color("#3a6338"), Color("#638a49"), Color("#2f5734")]
	for i in range(grass_mm.instance_count):
		var x := rng.randf_range(-23.0, 23.0)
		var z := rng.randf_range(-35.0, -3.0)
		var sc := rng.randf_range(0.65, 1.45)
		var basis := Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3(sc, sc * rng.randf_range(0.75, 1.25), sc))
		grass_mm.set_instance_transform(i, Transform3D(basis, Vector3(x, bed_y - 0.01, z)))
		grass_mm.set_instance_color(i, grass_colors[i % grass_colors.size()])

	var grass_mat := ShaderMaterial.new()
	grass_mat.shader = UNDERWATER_PLANT_SHADER
	grass_mat.set_shader_parameter("base_tint", Color("#446e3c"))
	grass_mat.set_shader_parameter("current_speed", 1.45)
	grass_mat.set_shader_parameter("sway_strength", 0.11)
	grass_mat.set_shader_parameter("plant_height", 0.55)
	_cutout_materials.append(grass_mat)

	var grass_inst := MultiMeshInstance3D.new()
	grass_inst.name = "UnderwaterGrassMM"
	grass_inst.multimesh = grass_mm
	grass_inst.material_override = grass_mat
	grass_inst.layers = 1
	details_root.add_child(grass_inst)

	# 4. Sunken Branches & Logs on Lakebed (MultiMeshInstance3D + Cutout Shader, Layer 1)
	var branch_mm := MultiMesh.new()
	branch_mm.transform_format = MultiMesh.TRANSFORM_3D
	branch_mm.use_colors = true
	var branch_mesh := CylinderMesh.new()
	branch_mesh.top_radius = 0.08
	branch_mesh.bottom_radius = 0.15
	branch_mesh.height = 2.4
	branch_mesh.radial_segments = 6
	branch_mm.mesh = branch_mesh
	branch_mm.instance_count = 26

	var wood_colors := [Color("#4a3626"), Color("#3c2d20"), Color("#59422e")]
	for i in range(branch_mm.instance_count):
		var x := rng.randf_range(-20.0, 20.0)
		var z := rng.randf_range(-34.0, -4.5)
		var len_scale := rng.randf_range(0.65, 1.65)
		var rad_scale := rng.randf_range(0.7, 1.35)
		var basis := Basis.from_euler(Vector3(rng.randf_range(-0.15, 0.15), rng.randf_range(0.0, TAU), PI * 0.5 + rng.randf_range(-0.14, 0.14)))
		basis = basis.scaled(Vector3(rad_scale, len_scale, rad_scale))
		branch_mm.set_instance_transform(i, Transform3D(basis, Vector3(x, bed_y + 0.12 * rad_scale, z)))
		branch_mm.set_instance_color(i, wood_colors[i % wood_colors.size()])

	var branch_mat := _make_cutout_occluder_mat(Color.WHITE, true, 0.92)
	var branch_inst := MultiMeshInstance3D.new()
	branch_inst.name = "SunkenBranchesMM"
	branch_inst.multimesh = branch_mm
	branch_inst.material_override = branch_mat
	branch_inst.layers = 1
	details_root.add_child(branch_inst)


func _create_deep_dropoff() -> void:
	var deep_zone: Dictionary = FishingZones.ZONES[2]
	var disc := MeshInstance3D.new()
	disc.name = "DeepDropoffPatch"
	var cyl := CylinderMesh.new()
	cyl.top_radius = deep_zone["radius"] * 0.92
	cyl.bottom_radius = deep_zone["radius"] * 0.92
	cyl.height = 0.02
	cyl.radial_segments = 24
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.027, 0.133, 0.188, 0.45)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	disc.mesh = cyl
	disc.material_override = mat
	disc.position = Vector3(deep_zone["center"].x, 0.02, deep_zone["center"].y)
	add_child(disc)


func _create_lily_pads() -> void:
	var zone: Dictionary = FishingZones.ZONES[0]
	var pad_mat_a := StandardMaterial3D.new()
	pad_mat_a.albedo_color = Color("#3f8f4d")
	pad_mat_a.roughness = 0.75

	var pad_mat_b := StandardMaterial3D.new()
	pad_mat_b.albedo_color = Color("#2e7540")
	pad_mat_b.roughness = 0.78

	var flower_mat := StandardMaterial3D.new()
	flower_mat.albedo_color = Color("#ffd1dc")
	flower_mat.roughness = 0.5

	var container := Node3D.new()
	container.name = "LilyPads"
	add_child(container)

	for i in range(24):
		var angle: float = (float(i) / 24.0) * TAU + float(i % 3) * 0.4
		var frac: float = fmod(float(i) * 1.73, 1.0)
		var dist: float = 1.2 + frac * (float(zone["radius"]) - 1.8)
		var x: float = zone["center"].x + cos(angle) * dist
		var z: float = zone["center"].y + sin(angle) * dist * 0.85
		var radius: float = 0.42 + fmod(float(i) * 0.37, 0.42)

		var pad := MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.top_radius = radius
		cyl.bottom_radius = radius * 0.94
		cyl.height = 0.05
		cyl.radial_segments = 10
		pad.mesh = cyl
		pad.material_override = pad_mat_a if i % 2 == 0 else pad_mat_b
		pad.position = Vector3(x, 0.04, z)
		pad.rotation.y = float(i) * 1.1

		if i % 5 == 0:
			var flower := MeshInstance3D.new()
			var f_mesh := SphereMesh.new()
			f_mesh.radius = 0.14
			f_mesh.height = 0.22
			f_mesh.radial_segments = 6
			f_mesh.rings = 4
			flower.mesh = f_mesh
			flower.material_override = flower_mat
			flower.position = Vector3(0.05, 0.1, 0.0)
			pad.add_child(flower)

		container.add_child(pad)
		lily_pads.append({"node": pad, "phase": float(i) * 0.6})


func _create_sunken_log() -> void:
	var zone: Dictionary = FishingZones.ZONES[1]
	# 100% opaque solid cutout shader: keeps landmark visible + intersection foam intact + dithers when occluding underwater
	var wood_mat := _make_cutout_occluder_mat(Color("#5c3f28"), false, 0.88)
	var moss_mat := _make_cutout_occluder_mat(Color("#4e7a3c"), false, 0.85)
	var rock_mat := _make_cutout_occluder_mat(Color("#5b686e"), false, 0.90)

	var log_group := Node3D.new()
	log_group.name = "SunkenLog"
	log_group.position = Vector3(zone["center"].x, 0.08, zone["center"].y)
	log_group.rotation.y = -0.45
	add_child(log_group)

	var trunk := MeshInstance3D.new()
	var trunk_mesh := CylinderMesh.new()
	trunk_mesh.top_radius = 0.45
	trunk_mesh.bottom_radius = 0.62
	trunk_mesh.height = 7.4
	trunk_mesh.radial_segments = 8
	trunk.mesh = trunk_mesh
	trunk.material_override = wood_mat
	trunk.position = Vector3(0, 0.22, 0)
	trunk.rotation.z = PI * 0.5 - 0.12
	log_group.add_child(trunk)

	var branch := MeshInstance3D.new()
	var branch_mesh := CylinderMesh.new()
	branch_mesh.top_radius = 0.13
	branch_mesh.bottom_radius = 0.24
	branch_mesh.height = 2.6
	branch_mesh.radial_segments = 6
	branch.mesh = branch_mesh
	branch.material_override = wood_mat
	branch.position = Vector3(1.2, 1.02, 0.35)
	branch.rotation = Vector3(0.32, 0.2, -0.52)
	log_group.add_child(branch)

	var stub := MeshInstance3D.new()
	var stub_mesh := CylinderMesh.new()
	stub_mesh.top_radius = 0.11
	stub_mesh.bottom_radius = 0.19
	stub_mesh.height = 1.7
	stub_mesh.radial_segments = 5
	stub.mesh = stub_mesh
	stub.material_override = wood_mat
	stub.position = Vector3(-1.3, 0.65, -0.2)
	stub.rotation = Vector3(-0.25, 0.0, 0.5)
	log_group.add_child(stub)

	var moss := MeshInstance3D.new()
	var moss_mesh := SphereMesh.new()
	moss_mesh.radius = 0.38
	moss_mesh.height = 0.42
	moss_mesh.radial_segments = 6
	moss_mesh.rings = 4
	moss.mesh = moss_mesh
	moss.material_override = moss_mat
	moss.scale = Vector3(1.8, 0.5, 1.0)
	moss.position = Vector3(-0.2, 0.58, 0.05)
	log_group.add_child(moss)

	# Companion rocks emerging around Sunken Log for clear landmark silhouette & intersection foam
	var rock_mesh := SphereMesh.new()
	rock_mesh.radius = 0.72
	rock_mesh.height = 1.1
	rock_mesh.radial_segments = 6
	rock_mesh.rings = 3
	for r_spec in [
		{"pos": Vector3(-2.4, -0.05, 0.85), "scale": Vector3(1.4, 0.9, 1.2)},
		{"pos": Vector3(2.3, -0.1, -0.95), "scale": Vector3(1.2, 0.8, 1.1)},
	]:
		var r := MeshInstance3D.new()
		r.mesh = rock_mesh
		r.material_override = rock_mat
		r.position = r_spec["pos"]
		r.scale = r_spec["scale"]
		log_group.add_child(r)


func _create_shoreline_and_pines() -> void:
	var hill_mat_a := StandardMaterial3D.new()
	hill_mat_a.albedo_color = Color("#2e4a3d")
	hill_mat_a.roughness = 0.92

	var hill_mat_b := StandardMaterial3D.new()
	hill_mat_b.albedo_color = Color("#3b4a59")
	hill_mat_b.roughness = 0.95

	if pine_foliage_material == null:
		pine_foliage_material = ShaderMaterial.new()
		pine_foliage_material.shader = TREE_WIND_SHADER
		pine_foliage_material.set_shader_parameter("albedo_color", Color("#1f3a30"))
		pine_foliage_material.set_shader_parameter("roughness", 0.90)
		pine_foliage_material.set_shader_parameter("wind_speed", 1.45)
		pine_foliage_material.set_shader_parameter("wind_strength", 0.26)
		pine_foliage_material.set_shader_parameter("wind_direction", Vector2(1.0, 0.35))
		pine_foliage_material.set_shader_parameter("gust_detail", 0.35)

	if pine_trunk_material == null:
		pine_trunk_material = ShaderMaterial.new()
		pine_trunk_material.shader = TREE_WIND_SHADER
		pine_trunk_material.set_shader_parameter("albedo_color", Color("#4a3525"))
		pine_trunk_material.set_shader_parameter("roughness", 0.90)
		pine_trunk_material.set_shader_parameter("wind_speed", 1.45)
		pine_trunk_material.set_shader_parameter("wind_strength", 0.26)
		pine_trunk_material.set_shader_parameter("wind_direction", Vector2(1.0, 0.35))
		pine_trunk_material.set_shader_parameter("gust_detail", 0.12)

	var pine_mat := pine_foliage_material
	var trunk_mat := pine_trunk_material

	var shore := Node3D.new()
	shore.name = "Shoreline"
	add_child(shore)

	# Distant low-poly hills
	for i in range(18):
		var angle: float = -PI * 0.92 + (float(i) / 17.0) * PI * 0.84
		var dist: float = 76.0 + float(i % 3) * 14.0
		var height: float = 10.0 + float((i * 7) % 14)
		var radius: float = 18.0 + float((i * 5) % 12)

		var hill := MeshInstance3D.new()
		var cone := CylinderMesh.new()
		cone.top_radius = 0.5
		cone.bottom_radius = radius
		cone.height = height
		cone.radial_segments = 6
		hill.mesh = cone
		hill.material_override = hill_mat_a if i % 2 == 0 else hill_mat_b
		hill.layers = 2 # Layer 2: hidden automatically while camera is underwater
		hill.position = Vector3(cos(angle) * dist, height * 0.42 - 1.5, sin(angle) * dist - 8.0)
		hill.rotation.y = float(i) * 0.7
		shore.add_child(hill)

	# Try loading pine_tree.glb into a single MultiMeshInstance3D (Layer 2) with wind sway over original texture
	var pine_info := AssetLoader.load_pine_tree_mesh_info(7.4)
	if not pine_info.is_empty():
		var pine_mesh: Mesh = pine_info["mesh"]
		var pine_tex: Texture2D = pine_info["texture"]
		var base_s: float = float(pine_info["scale"]) * pine_scale_multiplier
		var base_off: Vector3 = pine_info["offset"] * pine_scale_multiplier

		pine_foliage_material.set_shader_parameter("base_ground_y", -0.2)
		pine_foliage_material.set_shader_parameter("mask_height", 7.8)
		if pine_tex != null:
			pine_foliage_material.set_shader_parameter("albedo_color", Color.WHITE)
			pine_foliage_material.set_shader_parameter("albedo_texture", pine_tex)
			pine_foliage_material.set_shader_parameter("use_texture", 1.0)
		else:
			pine_foliage_material.set_shader_parameter("albedo_color", Color("#1f3a30"))
			pine_foliage_material.set_shader_parameter("use_texture", 0.0)

		var pine_mm := MultiMesh.new()
		pine_mm.transform_format = MultiMesh.TRANSFORM_3D
		pine_mm.mesh = pine_mesh
		pine_mm.instance_count = 42

		var rot_offset_rad := Vector3(
			deg_to_rad(pine_rotation_offset_deg.x),
			deg_to_rad(pine_rotation_offset_deg.y),
			deg_to_rad(pine_rotation_offset_deg.z)
		)
		for i in range(42):
			var angle: float = -PI * 0.96 + (float(i) / 41.0) * PI * 0.92
			var dist: float = 54.0 + float((i * 11) % 16)
			var s: float = (0.85 + fmod(float(i) * 0.29, 0.85)) * base_s
			var yaw: float = fmod(float(i) * 1.73, TAU)
			var basis := Basis.from_euler(Vector3(rot_offset_rad.x, yaw + rot_offset_rad.y, rot_offset_rad.z)).scaled(Vector3.ONE * s)
			var pos := Vector3(cos(angle) * dist, -0.2, sin(angle) * dist - 4.0) + base_off * (s / maxf(base_s, 0.001))
			pine_mm.set_instance_transform(i, Transform3D(basis, pos))

		var pine_inst := MultiMeshInstance3D.new()
		pine_inst.name = "PineTreesMM"
		pine_inst.multimesh = pine_mm
		pine_inst.material_override = pine_foliage_material
		pine_inst.layers = 2 # Layer 2: hidden automatically while camera is underwater
		shore.add_child(pine_inst)
		return

	# Procedural fallback pine tree silhouettes
	var cone1 := CylinderMesh.new()
	cone1.top_radius = 0.0
	cone1.bottom_radius = 1.6
	cone1.height = 4.2
	cone1.radial_segments = 6

	var cone2 := CylinderMesh.new()
	cone2.top_radius = 0.0
	cone2.bottom_radius = 1.2
	cone2.height = 3.2
	cone2.radial_segments = 6

	var trunk_mesh := CylinderMesh.new()
	trunk_mesh.top_radius = 0.24
	trunk_mesh.bottom_radius = 0.32
	trunk_mesh.height = 1.6
	trunk_mesh.radial_segments = 5

	for i in range(42):
		var angle: float = -PI * 0.96 + (float(i) / 41.0) * PI * 0.92
		var dist: float = 54.0 + float((i * 11) % 16)
		var s: float = 0.85 + fmod(float(i) * 0.29, 0.85)

		var tree := Node3D.new()
		var trunk := MeshInstance3D.new()
		trunk.mesh = trunk_mesh
		trunk.material_override = trunk_mat
		trunk.layers = 2 # Layer 2: hidden automatically while camera is underwater
		trunk.position.y = 0.8
		tree.add_child(trunk)

		var c1 := MeshInstance3D.new()
		c1.mesh = cone1
		c1.material_override = pine_mat
		c1.layers = 2
		c1.position.y = 3.2
		tree.add_child(c1)

		var c2 := MeshInstance3D.new()
		c2.mesh = cone2
		c2.material_override = pine_mat
		c2.layers = 2
		c2.position.y = 5.1
		tree.add_child(c2)

		tree.scale = Vector3.ONE * s
		tree.position = Vector3(cos(angle) * dist, -0.2, sin(angle) * dist - 4.0)
		shore.add_child(tree)


func _create_aim_indicator() -> void:
	aim_group = Node3D.new()
	aim_group.name = "AimIndicator"
	add_child(aim_group)

	# High-contrast aim direction line (always rendered above water waves)
	aim_line_mesh = ImmediateMesh.new()
	var line_mat := StandardMaterial3D.new()
	line_mat.albedo_color = Color(1.0, 0.90, 0.08, 0.92)
	line_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	line_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	line_mat.no_depth_test = true
	line_mat.render_priority = 10

	var line_inst := MeshInstance3D.new()
	line_inst.mesh = aim_line_mesh
	line_inst.material_override = line_mat
	aim_group.add_child(line_inst)

	# High-contrast target reticle: dark outer outline ring + vivid yellow/orange inner ring + white center dot
	aim_reticle_root = Node3D.new()
	aim_group.add_child(aim_reticle_root)

	var outer_ring := MeshInstance3D.new()
	var outer_torus := TorusMesh.new()
	outer_torus.inner_radius = 0.62
	outer_torus.outer_radius = 1.04
	outer_torus.rings = 28
	outer_torus.ring_segments = 8
	var outer_mat := StandardMaterial3D.new()
	outer_mat.albedo_color = Color(0.05, 0.07, 0.10, 0.85)
	outer_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	outer_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	outer_mat.no_depth_test = true
	outer_mat.render_priority = 9
	outer_ring.mesh = outer_torus
	outer_ring.material_override = outer_mat
	outer_ring.scale = Vector3(1.0, 0.18, 1.0)
	aim_reticle_root.add_child(outer_ring)

	var inner_ring := MeshInstance3D.new()
	var inner_torus := TorusMesh.new()
	inner_torus.inner_radius = 0.70
	inner_torus.outer_radius = 0.96
	inner_torus.rings = 28
	inner_torus.ring_segments = 8
	var inner_mat := StandardMaterial3D.new()
	inner_mat.albedo_color = Color("#ffe600")
	inner_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	inner_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	inner_mat.no_depth_test = true
	inner_mat.render_priority = 10
	inner_ring.mesh = inner_torus
	inner_ring.material_override = inner_mat
	inner_ring.scale = Vector3(1.0, 0.20, 1.0)
	aim_reticle_root.add_child(inner_ring)

	var center_dot := MeshInstance3D.new()
	var dot_mesh := SphereMesh.new()
	dot_mesh.radius = 0.18
	dot_mesh.height = 0.12
	var dot_mat := StandardMaterial3D.new()
	dot_mat.albedo_color = Color("#ff6f00")
	dot_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dot_mat.no_depth_test = true
	dot_mat.render_priority = 11
	center_dot.mesh = dot_mesh
	center_dot.material_override = dot_mat
	aim_reticle_root.add_child(center_dot)


func set_aim_indicator(is_visible: bool, origin_x: float, origin_z: float, target_x: float, target_z: float) -> void:
	aim_group.visible = is_visible
	if not is_visible:
		return

	# Place strictly above max water wave crest (water_level_y + wave_height + 0.18)
	var wave_h := float(water_material.get_shader_parameter("wave_height")) if water_material != null else 0.08
	var y := wave_h + 0.18

	aim_line_mesh.clear_surfaces()
	aim_line_mesh.surface_begin(Mesh.PRIMITIVE_LINES)
	aim_line_mesh.surface_add_vertex(Vector3(origin_x, y, origin_z))
	aim_line_mesh.surface_add_vertex(Vector3(target_x, y, target_z))
	aim_line_mesh.surface_end()

	aim_reticle_root.position = Vector3(target_x, y, target_z)
	var pulse: float = 1.0 + sin(time * 5.5) * 0.12
	aim_reticle_root.scale = Vector3(pulse, 1.0, pulse)


## Updates the circular see-through cutout mask on all underwater occluder materials.
func update_see_through_cutout(active: bool, target_world_pos: Vector3) -> void:
	var active_f := 1.0 if active else 0.0
	for mat in _cutout_materials:
		mat.set_shader_parameter("cutout_active", active_f)
		mat.set_shader_parameter("cutout_radius", cutout_radius)
		mat.set_shader_parameter("cutout_softness", cutout_softness)
		mat.set_shader_parameter("min_alpha", cutout_min_alpha)
		if active:
			mat.set_shader_parameter("target_world_pos", target_world_pos)


func get_wave_height_at(x: float, z: float) -> float:
	var spd := float(water_material.get_shader_parameter("wave_speed")) if water_material != null else 1.15
	var amp := float(water_material.get_shader_parameter("wave_height")) if water_material != null else 0.09
	var freq := float(water_material.get_shader_parameter("wave_frequency")) if water_material != null else 0.24
	var t := time * spd
	var p := Vector2(x, z)
	var h1 := sin(p.dot(Vector2(0.85, 0.52).normalized()) * freq + t * 1.10) * (amp * 0.48)
	var h2 := sin(p.dot(Vector2(-0.42, 0.91).normalized()) * (freq * 1.38) + t * 1.35) * (amp * 0.28)
	var h3 := sin(p.dot(Vector2(0.28, -0.96).normalized()) * (freq * 2.15) + t * 1.75) * (amp * 0.15)
	return h1 + h2 + h3


func _process(delta: float) -> void:
	time += delta
	for pad_entry in lily_pads:
		var node: Node3D = pad_entry["node"]
		var phase: float = pad_entry["phase"]
		node.position.y = 0.04 + sin(time * 1.6 + phase) * 0.03
