class_name RumbleEffects
extends Node3D

const MAX_PARTICLES: int = 24
const BURST_PARTICLES: int = 12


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


func counter(at: Vector3) -> void:
	burst(at, Color("69aaa4"), 1.3)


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
	paint.albedo_color = Color("ffbb49c0")
	cloud.material_override = paint
	add_child(cloud)
	cloud.global_position = at
	var tween := cloud.create_tween().set_parallel(true)
	tween.tween_property(cloud, "scale", Vector3(5.5, 4, 5.5), 0.3).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(paint, "albedo_color", Color("9a7a6500"), 0.4)
	tween.chain().tween_callback(cloud.queue_free)
