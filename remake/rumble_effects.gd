class_name RumbleEffects
extends Node3D

const MAX_PARTICLES: int = 24
const BURST_PARTICLES: int = 12


func scatter_desk_prop(at: Vector3, kind: String) -> void:
	var menu := get_tree().get_first_node_in_group("session_menu")
	if DisplayServer.get_name() == "headless" or (menu and menu.get("reduced_motion")):
		return
	var prop := WeaponCatalog.make_model(kind)
	add_child(prop)
	prop.global_position = at
	var drift := Vector3(randf_range(-2.4, 2.4), 2.0, randf_range(1.4, 3.2))
	var tween := prop.create_tween()
	tween.tween_method(func(t: float) -> void:
		prop.global_position = at + drift * t - Vector3.UP * (2.9 * t * t)
		prop.rotation = Vector3(3.0, 5.0, -2.0) * t
		prop.scale = Vector3.ONE * (1.0 - 0.95 * t * t)
	, 0.0, 1.0, 0.65)
	tween.tween_callback(prop.queue_free)


func burst(at: Vector3, color: Color, strength: float = 1.0) -> void:
	if not is_inside_tree() or strength <= 0.0:
		return
	var menu := get_tree().get_first_node_in_group("session_menu")
	var reduced_motion := menu != null and bool(menu.get("reduced_motion"))
	var reduced_flashes := menu != null and bool(menu.get("reduced_flashes"))
	var count := mini(4 if reduced_motion or reduced_flashes else BURST_PARTICLES, MAX_PARTICLES - get_child_count())
	var power := clampf(strength, 0.1, 2.0)
	var paint := StandardMaterial3D.new()
	paint.albedo_color = color.lerp(Color("777d79"), 0.5) if reduced_flashes else color
	paint.albedo_color.a = 1.0
	paint.roughness = 1.0
	var paper := StandardMaterial3D.new()
	paper.albedo_color = Color("aaa797") if reduced_flashes else Color("ddd5bc")
	paper.roughness = 1.0
	for i in range(count):
		var piece := MeshInstance3D.new()
		var mesh := BoxMesh.new()
		mesh.size = Vector3(0.12, 0.012, 0.085) if i % 2 == 0 else Vector3(0.055, 0.065, 0.05)
		piece.mesh = mesh
		piece.material_override = paper if i % 2 == 0 else paint
		piece.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(piece)
		piece.global_position = at
		piece.rotation = Vector3(randf_range(-1.0, 1.0), randf_range(-PI, PI), randf_range(-1.0, 1.0))
		var drift := Vector3(randf_range(-1.0, 1.0), randf_range(0.3, 1.1), randf_range(-1.0, 1.0)) * power
		if reduced_motion:
			drift *= 0.08
		var origin := at
		var duration := randf_range(0.35, 0.6)
		# Mesh-only debris works with the headless renderer; each tween dies with its node.
		var tween := piece.create_tween()
		tween.tween_method(func(t: float) -> void:
			piece.global_position = origin + drift * t - Vector3.UP * (0.08 if reduced_motion else 1.5) * t * t
			piece.scale = Vector3.ONE * maxf(0.001, 1.0 - t * t)
		, 0.0, 1.0, duration)
		tween.tween_callback(piece.queue_free)


func block(at: Vector3) -> void:
	burst(at, Color("69aaa4"), 1.3)


func wind(at: Vector3, direction: Vector3) -> void:
	var menu := get_tree().get_first_node_in_group("session_menu")
	if DisplayServer.get_name() == "headless" or (menu and menu.get("reduced_motion")):
		return
	var windlines := CPUParticles3D.new()
	windlines.one_shot = true
	windlines.amount = 14
	windlines.lifetime = 0.32
	windlines.explosiveness = 0.6
	windlines.direction = direction
	windlines.spread = 14
	windlines.initial_velocity_min = 12
	windlines.initial_velocity_max = 21
	windlines.gravity = Vector3.ZERO
	windlines.particle_flag_align_y = true
	var streak := BoxMesh.new()
	streak.size = Vector3(0.025, 0.38, 0.025)
	var mist := StandardMaterial3D.new()
	mist.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mist.albedo_color = Color("e1eddc60")
	streak.material = mist
	windlines.mesh = streak
	add_child(windlines)
	windlines.global_position = at
	windlines.finished.connect(windlines.queue_free)
	windlines.restart()


func blood_burst(at: Vector3) -> void:
	var menu := get_tree().get_first_node_in_group("session_menu")
	var reduced := menu != null and bool(menu.get("reduced_motion"))
	var paint := StandardMaterial3D.new()
	paint.albedo_color = Color("ab1024")
	paint.roughness = 0.42
	var drop := SphereMesh.new()
	drop.radius = 0.047
	drop.height = 0.14
	drop.radial_segments = 6
	drop.rings = 2
	drop.material = paint
	var spray := CPUParticles3D.new()
	spray.mesh = drop
	spray.amount = 24 if reduced else 110
	spray.one_shot = true
	spray.explosiveness = 0.97
	spray.lifetime = 0.65
	spray.direction = Vector3.UP
	spray.spread = 130
	spray.gravity = Vector3.DOWN * 14
	spray.initial_velocity_min = 2
	spray.initial_velocity_max = 4 if reduced else 9
	spray.scale_amount_min = 0.45
	spray.scale_amount_max = 1.6
	spray.particle_flag_align_y = true
	add_child(spray)
	spray.global_position = at
	spray.finished.connect(spray.queue_free)
	spray.restart()
	# Leave short-lived spots only on surfaces actually reached by the spray.
	var spot := CylinderMesh.new()
	spot.height = 0.006
	spot.top_radius = 1
	spot.bottom_radius = 1
	spot.radial_segments = 9
	spot.material = paint
	var stains := Node3D.new()
	add_child(stains)
	for i in range(6 if reduced else 18):
		var direction := Vector3(cos(i * 2.4), randf_range(-1.8, 0.3), sin(i * 2.4)).normalized()
		var query := PhysicsRayQueryParameters3D.create(at, at + direction * 4.0, 1)
		var hit := get_world_3d().direct_space_state.intersect_ray(query)
		if hit.is_empty():
			continue
		var splat := MeshInstance3D.new()
		splat.mesh = spot
		splat.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		stains.add_child(splat)
		var normal: Vector3 = hit.normal
		var radius := randf_range(0.07, 0.23)
		splat.global_transform = Transform3D(Basis(Quaternion(Vector3.UP, normal)).scaled_local(
			Vector3(radius, 1, radius * randf_range(0.6, 1.45))), hit.position + normal * 0.008)
	var cleanup := stains.create_tween()
	cleanup.tween_interval(3.0)
	cleanup.tween_callback(stains.queue_free)


func memo_blast(at: Vector3) -> void:
	burst(at, Color("ffa331"), 2.0)
	var menu := get_tree().get_first_node_in_group("session_menu")
	if menu and (menu.get("reduced_motion") or menu.get("reduced_flashes")):
		return
	var cloud := MeshInstance3D.new()
	cloud.mesh = SphereMesh.new()
	cloud.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var paint := StandardMaterial3D.new()
	paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	paint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	paint.albedo_color = Color("fff0b8ed")
	cloud.material_override = paint
	add_child(cloud)
	cloud.global_position = at
	var tween := cloud.create_tween().set_parallel(true)
	tween.tween_property(cloud, "scale", Vector3(5.5, 4, 5.5), 0.12).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(paint, "albedo_color", Color("9a7a6500"), 0.18)
	tween.chain().tween_callback(cloud.queue_free)
