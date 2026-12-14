class_name AssetLoader
extends RefCounted

## Hybrid AssetLoader for Godot 4 (Drop-in Tripo AI .glb + Procedural Fallback):
## - Loads `.glb` models from `res://assets/models/<name>.glb` (fallback `res://models/<name>.glb`).
## - Auto-centers and auto-scales external GLBs via combined AABB so dimensions match gameplay scale.
## - Preserves original `albedo_texture` and switches filtering to PS1 Nearest-Mipmap.
## - Falls back cleanly to low-poly procedural meshes if any `.glb` is missing or fails to load.

static func _transform_aabb(aabb: AABB, xform: Transform3D) -> AABB:
	var corners: Array[Vector3] = [
		aabb.position,
		aabb.position + Vector3(aabb.size.x, 0, 0),
		aabb.position + Vector3(0, aabb.size.y, 0),
		aabb.position + Vector3(0, 0, aabb.size.z),
		aabb.position + Vector3(aabb.size.x, aabb.size.y, 0),
		aabb.position + Vector3(aabb.size.x, 0, aabb.size.z),
		aabb.position + Vector3(0, aabb.size.y, aabb.size.z),
		aabb.position + aabb.size,
	]
	var min_v := Vector3(INF, INF, INF)
	var max_v := Vector3(-INF, -INF, -INF)
	for c in corners:
		var tc: Vector3 = xform * c
		min_v = min_v.min(tc)
		max_v = max_v.max(tc)
	return AABB(min_v, max_v - min_v)


static func _compute_local_aabb(node: Node, parent_xform: Transform3D) -> AABB:
	var current_xform := parent_xform
	if node is Node3D:
		current_xform = parent_xform * (node as Node3D).transform

	var result := AABB()
	var has_mesh := false
	if node is VisualInstance3D:
		result = _transform_aabb((node as VisualInstance3D).get_aabb(), current_xform)
		has_mesh = true

	for child in node.get_children():
		var child_aabb := _compute_local_aabb(child, current_xform)
		if child_aabb.size.length_squared() > 0.0:
			if not has_mesh:
				result = child_aabb
				has_mesh = true
			else:
				result = result.merge(child_aabb)
	return result


static func _resolve_glb_path(model_name: String) -> String:
	var primary := "res://assets/models/%s.glb" % model_name
	if ResourceLoader.exists(primary):
		return primary
	var legacy := "res://models/%s.glb" % model_name
	if ResourceLoader.exists(legacy):
		return legacy
	return ""


## Recursively sets TEXTURE_FILTER_NEAREST_WITH_MIPMAPS on all materials inside a GLB
## while preserving original albedo_texture and applying optional color tint.
static func apply_ps1_nearest_filter(node: Node, tint_color: Color = Color.WHITE) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.mesh != null:
			var surf_count := mi.mesh.get_surface_count()
			for s in range(surf_count):
				var mat: Material = mi.get_surface_override_material(s)
				if mat == null:
					mat = mi.mesh.surface_get_material(s)
				if mat is BaseMaterial3D:
					var dup := (mat as BaseMaterial3D).duplicate() as BaseMaterial3D
					dup.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
					if tint_color != Color.WHITE:
						dup.albedo_color = dup.albedo_color * tint_color
					mi.set_surface_override_material(s, dup)
	for child in node.get_children():
		apply_ps1_nearest_filter(child, tint_color)


static func extract_albedo_texture(mi: MeshInstance3D) -> Texture2D:
	if mi == null:
		return null
	if mi.material_override is BaseMaterial3D:
		var tex := (mi.material_override as BaseMaterial3D).albedo_texture
		if tex != null:
			return tex
	if mi.mesh != null and mi.mesh.get_surface_count() > 0:
		var ov := mi.get_surface_override_material(0)
		if ov is BaseMaterial3D and (ov as BaseMaterial3D).albedo_texture != null:
			return (ov as BaseMaterial3D).albedo_texture
		var sm := mi.mesh.surface_get_material(0)
		if sm is BaseMaterial3D and (sm as BaseMaterial3D).albedo_texture != null:
			return (sm as BaseMaterial3D).albedo_texture
	return null


static func _try_load_glb(model_name: String, target_length: float, ground_at_zero: bool = false, tint_color: Color = Color.WHITE) -> Node3D:
	var path := _resolve_glb_path(model_name)
	if path == "":
		return null
	var res := ResourceLoader.load(path)
	if not (res is PackedScene):
		return null

	var inst: Node = (res as PackedScene).instantiate()
	if not (inst is Node3D):
		inst.queue_free()
		return null

	var raw_model := inst as Node3D
	var wrapper := Node3D.new()
	wrapper.name = "GLB_%s" % model_name
	wrapper.add_child(raw_model)

	# Compute combined local AABB across all MeshInstance3D children
	var aabb := _compute_local_aabb(raw_model, Transform3D.IDENTITY)
	var max_dim: float = maxf(maxf(aabb.size.x, aabb.size.y), maxf(aabb.size.z, 0.001))
	var s: float = target_length / max_dim
	var center: Vector3 = aabb.position + aabb.size * 0.5

	raw_model.scale = Vector3.ONE * s
	raw_model.position = Vector3(
		-center.x * s,
		-aabb.position.y * s if ground_at_zero else -center.y * s,
		-center.z * s
	)

	apply_ps1_nearest_filter(raw_model, tint_color)
	wrapper.set_meta("is_glb", true)
	wrapper.set_meta("normalized_scale", s)
	return wrapper


## Extracts the first MeshInstance3D's Mesh, albedo_texture, and normalized scale/offset
## from `pine_tree.glb` for high-FPS MultiMeshInstance3D rendering.
static func load_pine_tree_mesh_info(target_height: float = 7.2) -> Dictionary:
	var path := _resolve_glb_path("pine_tree")
	if path == "":
		return {}
	var res := ResourceLoader.load(path)
	if not (res is PackedScene):
		return {}

	var inst := (res as PackedScene).instantiate()
	if not (inst is Node3D):
		inst.queue_free()
		return {}

	var first_mi := _find_first_mesh_instance(inst)
	if first_mi == null or first_mi.mesh == null:
		inst.queue_free()
		return {}

	var mesh: Mesh = first_mi.mesh
	var tex: Texture2D = extract_albedo_texture(first_mi)
	var aabb := mesh.get_aabb()
	var height := maxf(aabb.size.y, 0.001)
	var s := target_height / height
	var center := aabb.position + aabb.size * 0.5
	var base_offset := Vector3(-center.x * s, -aabb.position.y * s, -center.z * s)

	inst.queue_free()
	return {
		"mesh": mesh,
		"texture": tex,
		"scale": s,
		"offset": base_offset,
	}


static func _find_first_mesh_instance(node: Node) -> MeshInstance3D:
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		return node as MeshInstance3D
	for child in node.get_children():
		var found := _find_first_mesh_instance(child)
		if found != null:
			return found
	return null


static func load_bass(accent_color: Color = Color("#3a6b35"), is_trophy: bool = false) -> Node3D:
	var glb := _try_load_glb("bass", 1.0, false)
	if glb != null:
		return glb
	return create_procedural_bass(accent_color, is_trophy)


static func load_boat() -> Node3D:
	var glb := _try_load_glb("boat", 4.8, true)
	if glb != null:
		return glb
	return create_procedural_boat()


static func load_lure(lure_type: String = "popper", crankbait_tint: Color = Color("#ffe066")) -> Node3D:
	var tint := Color.WHITE if lure_type == "popper" else crankbait_tint
	var glb := _try_load_glb("lure_popper", 0.42, false, tint)
	if glb == null:
		glb = _try_load_glb("lure", 0.42, false, tint)
	if glb != null:
		return glb
	return create_procedural_lure(lure_type)


static func load_rod_handle() -> Node3D:
	var glb := _try_load_glb("rod", 0.6, false)
	if glb != null:
		return glb
	return create_procedural_rod_handle()


static func _make_mat(color: Color, roughness: float = 0.55, metallic: float = 0.05) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = roughness
	mat.metallic = metallic
	return mat


static func create_procedural_bass(accent_color: Color, is_trophy: bool) -> Node3D:
	var root := Node3D.new()
	root.name = "ProceduralBass"
	root.set_meta("is_glb", false)

	var body_mat := _make_mat(accent_color, 0.25 if is_trophy else 0.42, 0.35 if is_trophy else 0.08)
	var belly_mat := _make_mat(Color("#f4e3a1") if is_trophy else Color("#d9e0c5"), 0.5)
	var stripe_mat := _make_mat(Color("#1b2b18"), 0.6)
	var fin_mat := _make_mat(Color("#d9a441") if is_trophy else Color("#4f6d43"), 0.55)

	var body := MeshInstance3D.new()
	var body_mesh := SphereMesh.new()
	body_mesh.radius = 0.22
	body_mesh.height = 0.44
	body_mesh.radial_segments = 10
	body_mesh.rings = 6
	body.mesh = body_mesh
	body.material_override = body_mat
	body.scale = Vector3(0.62, 0.92, 2.05)
	root.add_child(body)

	var belly := MeshInstance3D.new()
	var belly_mesh := SphereMesh.new()
	belly_mesh.radius = 0.19
	belly_mesh.height = 0.38
	belly_mesh.radial_segments = 8
	belly_mesh.rings = 5
	belly.mesh = belly_mesh
	belly.material_override = belly_mat
	belly.scale = Vector3(0.55, 0.52, 1.72)
	belly.position = Vector3(0, -0.09, 0.02)
	root.add_child(belly)

	var stripe := MeshInstance3D.new()
	var stripe_mesh := BoxMesh.new()
	stripe_mesh.size = Vector3(0.27, 0.045, 0.56)
	stripe.mesh = stripe_mesh
	stripe.material_override = stripe_mat
	stripe.position = Vector3(0, 0.02, 0)
	root.add_child(stripe)

	var dorsal := MeshInstance3D.new()
	var dorsal_mesh := PrismMesh.new()
	dorsal_mesh.size = Vector3(0.05, 0.22, 0.34)
	dorsal.mesh = dorsal_mesh
	dorsal.material_override = fin_mat
	dorsal.position = Vector3(0, 0.21, -0.04)
	dorsal.rotation.x = -0.25
	root.add_child(dorsal)

	var tail_pivot := Node3D.new()
	tail_pivot.name = "TailPivot"
	tail_pivot.position = Vector3(0, 0, -0.38)
	root.add_child(tail_pivot)

	var tail := MeshInstance3D.new()
	var tail_mesh := PrismMesh.new()
	tail_mesh.size = Vector3(0.04, 0.34, 0.26)
	tail.mesh = tail_mesh
	tail.material_override = fin_mat
	tail.position = Vector3(0, 0, -0.13)
	tail.rotation.x = PI * 0.5
	tail_pivot.add_child(tail)

	var fin_mesh := PrismMesh.new()
	fin_mesh.size = Vector3(0.04, 0.16, 0.12)
	for side in [-1.0, 1.0]:
		var fin := MeshInstance3D.new()
		fin.mesh = fin_mesh
		fin.material_override = fin_mat
		fin.position = Vector3(side * 0.13, -0.05, 0.12)
		fin.rotation = Vector3(0.3, 0.0, -side * 0.9)
		root.add_child(fin)

	var eye_mat := StandardMaterial3D.new()
	eye_mat.albedo_color = Color("#f4e04d")
	eye_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var pupil_mat := StandardMaterial3D.new()
	pupil_mat.albedo_color = Color("#111111")
	pupil_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

	var eye_mesh := SphereMesh.new()
	eye_mesh.radius = 0.036
	eye_mesh.height = 0.072
	var pupil_mesh := SphereMesh.new()
	pupil_mesh.radius = 0.02
	pupil_mesh.height = 0.04

	for side in [-1.0, 1.0]:
		var eye := MeshInstance3D.new()
		eye.mesh = eye_mesh
		eye.material_override = eye_mat
		eye.position = Vector3(side * 0.10, 0.055, 0.30)
		root.add_child(eye)

		var pupil := MeshInstance3D.new()
		pupil.mesh = pupil_mesh
		pupil.material_override = pupil_mat
		pupil.position = Vector3(side * 0.118, 0.055, 0.318)
		root.add_child(pupil)

	return root


static func create_procedural_boat() -> Node3D:
	var root := Node3D.new()
	root.name = "ProceduralBoat"
	root.set_meta("is_glb", false)

	var hull_mat := _make_mat(Color("#7a4b2a"), 0.72)
	var trim_mat := _make_mat(Color("#d9c5a0"), 0.65)
	var deck_mat := _make_mat(Color("#4e5d66"), 0.8)
	var seat_mat := _make_mat(Color("#a33b2e"), 0.6)
	var box_mat := _make_mat(Color("#c94c38"), 0.45)

	var hull := MeshInstance3D.new()
	var hull_mesh := BoxMesh.new()
	hull_mesh.size = Vector3(2.1, 0.72, 4.2)
	hull.mesh = hull_mesh
	hull.material_override = hull_mat
	hull.position = Vector3(0, 0.25, 0.3)
	root.add_child(hull)

	var bow := MeshInstance3D.new()
	var bow_mesh := PrismMesh.new()
	bow_mesh.size = Vector3(2.1, 1.5, 0.72)
	bow.mesh = bow_mesh
	bow.material_override = hull_mat
	bow.rotation.x = -PI * 0.5
	bow.position = Vector3(0, 0.25, -2.55)
	root.add_child(bow)

	var deck := MeshInstance3D.new()
	var deck_mesh := BoxMesh.new()
	deck_mesh.size = Vector3(1.82, 0.12, 3.85)
	deck.mesh = deck_mesh
	deck.material_override = deck_mat
	deck.position = Vector3(0, 0.56, 0.22)
	root.add_child(deck)

	var rail_mesh := BoxMesh.new()
	rail_mesh.size = Vector3(0.14, 0.16, 4.25)
	for side in [-1.0, 1.0]:
		var rail := MeshInstance3D.new()
		rail.mesh = rail_mesh
		rail.material_override = trim_mat
		rail.position = Vector3(side * 1.02, 0.65, 0.3)
		root.add_child(rail)

	var bench := MeshInstance3D.new()
	var bench_mesh := BoxMesh.new()
	bench_mesh.size = Vector3(1.78, 0.14, 0.55)
	bench.mesh = bench_mesh
	bench.material_override = seat_mat
	bench.position = Vector3(0, 0.72, 0.65)
	root.add_child(bench)

	var tackle := MeshInstance3D.new()
	var tackle_mesh := BoxMesh.new()
	tackle_mesh.size = Vector3(0.55, 0.32, 0.36)
	tackle.mesh = tackle_mesh
	tackle.material_override = box_mat
	tackle.position = Vector3(-0.56, 0.76, -0.8)
	tackle.rotation.y = 0.25
	root.add_child(tackle)

	return root


static func create_procedural_lure(lure_type: String = "popper") -> Node3D:
	var root := Node3D.new()
	root.name = "ProceduralLure_%s" % lure_type
	root.set_meta("is_glb", false)
	var is_popper := lure_type == "popper"

	var body_mat := _make_mat(Color("#ff5e4d") if is_popper else Color("#ffd24c"), 0.25, 0.15)
	var accent_mat := _make_mat(Color("#fff6e0") if is_popper else Color("#2db6b3"), 0.3)

	var body := MeshInstance3D.new()
	var body_mesh := CapsuleMesh.new()
	body_mesh.radius = 0.08
	body_mesh.height = 0.36
	body.mesh = body_mesh
	body.material_override = body_mat
	body.rotation.x = PI * 0.5
	root.add_child(body)

	var stripe := MeshInstance3D.new()
	var stripe_mesh := SphereMesh.new()
	stripe_mesh.radius = 0.085
	stripe_mesh.height = 0.15
	stripe.mesh = stripe_mesh
	stripe.material_override = accent_mat
	stripe.position = Vector3(0, 0, -0.06)
	root.add_child(stripe)

	if not is_popper:
		var lip := MeshInstance3D.new()
		var lip_mesh := BoxMesh.new()
		lip_mesh.size = Vector3(0.14, 0.02, 0.14)
		var lip_mat := _make_mat(Color(0.78, 0.95, 1.0, 0.72), 0.15)
		lip_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		lip.mesh = lip_mesh
		lip.material_override = lip_mat
		lip.position = Vector3(0, -0.05, 0.18)
		lip.rotation.x = 0.55
		root.add_child(lip)
	else:
		var tuft := MeshInstance3D.new()
		var tuft_mesh := CylinderMesh.new()
		tuft_mesh.top_radius = 0.0
		tuft_mesh.bottom_radius = 0.06
		tuft_mesh.height = 0.16
		tuft.mesh = tuft_mesh
		tuft.material_override = accent_mat
		tuft.position = Vector3(0, 0, -0.22)
		tuft.rotation.x = -PI * 0.5
		root.add_child(tuft)

	return root


static func create_procedural_rod_handle() -> Node3D:
	var root := Node3D.new()
	root.name = "ProceduralRodHandle"
	root.set_meta("is_glb", false)

	var cork_mat := _make_mat(Color("#c49a6c"), 0.85)
	var reel_mat := _make_mat(Color("#2c3640"), 0.3, 0.65)

	var grip := MeshInstance3D.new()
	var grip_mesh := CylinderMesh.new()
	grip_mesh.top_radius = 0.042
	grip_mesh.bottom_radius = 0.048
	grip_mesh.height = 0.52
	grip.mesh = grip_mesh
	grip.material_override = cork_mat
	grip.rotation.x = PI * 0.5
	grip.position = Vector3(0, 0, 0.12)
	root.add_child(grip)

	var reel := MeshInstance3D.new()
	var reel_mesh := CylinderMesh.new()
	reel_mesh.top_radius = 0.075
	reel_mesh.bottom_radius = 0.075
	reel_mesh.height = 0.12
	reel.mesh = reel_mesh
	reel.material_override = reel_mat
	reel.rotation.z = PI * 0.5
	reel.position = Vector3(0, -0.075, -0.06)
	root.add_child(reel)

	return root
