class_name ProjectilePiece
extends RigidBody3D

const MIN_DAMAGE_SPEED := 2.0

var display_name := "Debris"
var damage_multiplier := 1.0
var audio_material := "plastic"
var thrown_by := 0
var armed_at := 0
var previous_velocity := Vector3.ZERO
var previous_position := Vector3.ZERO
var hit_players: Dictionary = {}
var projectile_shape: Shape3D
var network_size := Vector3.ONE
var network_color := Color(0.42, 0.44, 0.46)
var network_roughness := 0.5
var network_metallic := 0.0
var network_emission_enabled := false
var network_emission := Color.BLACK
var network_emission_energy := 1.0
var last_impact_audio_at := 0


func _physics_process(_delta: float) -> void:
	if thrown_by != 0 and sleeping:
		_disarm()
	if multiplayer.is_server() and thrown_by != 0 and not sleeping:
		_check_swept_hurtbox()
		_check_overlapping_hurtboxes()
	previous_velocity = linear_velocity
	previous_position = global_position


func configure(piece_name: String, piece_size: Vector3, piece_material: Material, piece_mass: float, multiplier := 1.0, piece_audio_material := "plastic") -> void:
	display_name = piece_name
	network_size = piece_size
	if piece_material is StandardMaterial3D:
		var standard := piece_material as StandardMaterial3D
		network_color = standard.albedo_color
		network_roughness = standard.roughness
		network_metallic = standard.metallic
		network_emission_enabled = standard.emission_enabled
		network_emission = standard.emission
		network_emission_energy = standard.emission_energy_multiplier
	damage_multiplier = multiplier
	audio_material = piece_audio_material
	mass = maxf(0.15, piece_mass)
	linear_damp = 0.12
	angular_damp = 0.1
	continuous_cd = true
	contact_monitor = true
	max_contacts_reported = 6
	collision_layer = 8
	collision_mask = 7
	set_meta("pickup_layer", collision_layer)
	set_meta("pickup_mask", collision_mask)
	add_to_group("pickupable")
	add_to_group("projectile")

	var mesh_instance := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = piece_size
	mesh.material = piece_material
	mesh_instance.mesh = mesh
	add_child(mesh_instance)

	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = piece_size
	projectile_shape = shape
	collision.shape = shape
	add_child(collision)
	body_entered.connect(_on_body_entered)
	previous_position = global_position


func network_descriptor() -> Dictionary:
	return {
		"display_name": display_name,
		"size": network_size,
		"color": network_color,
		"roughness": network_roughness,
		"metallic": network_metallic,
		"emission_enabled": network_emission_enabled,
		"emission": network_emission,
		"emission_energy": network_emission_energy,
		"mass": mass,
		"damage_multiplier": damage_multiplier,
		"audio_material": audio_material,
	}


func arm(peer_id: int) -> void:
	thrown_by = peer_id
	armed_at = Time.get_ticks_msec()
	hit_players.clear()
	previous_position = global_position
	previous_velocity = linear_velocity
	sleeping = false


func begin_hold() -> void:
	_disarm()
	previous_velocity = Vector3.ZERO
	previous_position = global_position
	sleeping = true


func deflect(peer_id: int, direction: Vector3) -> void:
	arm(peer_id)
	if _is_rigid_simulation_authority():
		freeze = false
		sleeping = false
		linear_velocity = direction.normalized() * maxf(15.0, previous_velocity.length() * 1.2)
		angular_velocity += Vector3(6.0, 9.0, -7.0)


func _on_body_entered(body: Node) -> void:
	if body.has_method("take_projectile_hit"):
		try_hit_player(body)
	else:
		_report_impact_audio(body)
	_report_chaos_impact(body)
	if _is_rigid_simulation_authority() and body is RigidBody3D and body.freeze and body.is_in_group("pickupable"):
		body.freeze = false
		if body.has_method("knock_loose"):
			body.knock_loose()


func get_audio_material() -> String:
	return audio_material


func _report_impact_audio(body: Node) -> void:
	if not multiplayer.is_server():
		return
	if body is RigidBody3D and body.has_method("get_audio_material") and get_instance_id() > body.get_instance_id():
		return
	var now := Time.get_ticks_msec()
	if now - last_impact_audio_at < 120:
		return
	var relative_velocity := previous_velocity
	if body is RigidBody3D:
		relative_velocity -= (body as RigidBody3D).linear_velocity
	var speed := relative_velocity.length()
	if speed < 2.0:
		return
	last_impact_audio_at = now
	var game := get_tree().current_scene
	if game.has_method("report_impact_audio"):
		game.report_impact_audio(global_position, audio_material, clampf((speed - 2.0) / 12.0, 0.0, 1.0))


func _report_chaos_impact(body: Node) -> void:
	if not multiplayer.is_server():
		return
	var relative_velocity := previous_velocity
	if body is RigidBody3D:
		relative_velocity -= (body as RigidBody3D).linear_velocity
	var speed := relative_velocity.length()
	if speed < 4.0:
		return
	var game := get_tree().current_scene
	if game.has_method("report_chaos_impact"):
		game.report_chaos_impact(self, body, speed)


func try_hit_player(body: Node) -> void:
	if not multiplayer.is_server():
		return
	if thrown_by == 0:
		return
	# Only pre-contact object motion can hurt a player. This prevents a player
	# from creating their own "impact" by running into resting debris.
	var impact_velocity := previous_velocity
	var speed := impact_velocity.length()
	if speed < MIN_DAMAGE_SPEED:
		return
	if not body.has_method("take_projectile_hit"):
		return
	var victim_id := int(body.get("peer_id"))
	if victim_id == thrown_by or hit_players.has(victim_id):
		return
	var direction := impact_velocity.normalized()
	if direction.length_squared() < 0.001 and body is Node3D:
		direction = ((body as Node3D).global_position - global_position).normalized()
	if body.take_projectile_hit(thrown_by, clampf(mass * speed * damage_multiplier, 6.0, 65.0), direction, self):
		hit_players[victim_id] = true


func _disarm() -> void:
	thrown_by = 0
	armed_at = 0
	hit_players.clear()


func _check_swept_hurtbox() -> void:
	if previous_position == Vector3.ZERO or previous_position.distance_squared_to(global_position) < 0.0001:
		return
	var query := PhysicsRayQueryParameters3D.create(previous_position, global_position)
	query.collision_mask = 16
	query.collide_with_bodies = false
	query.collide_with_areas = true
	query.exclude = [get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if not hit.is_empty():
		_try_hit_hurtbox(hit["collider"])


func _check_overlapping_hurtboxes() -> void:
	if not projectile_shape:
		return
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = projectile_shape
	query.transform = global_transform
	query.collision_mask = 16
	query.collide_with_bodies = false
	query.collide_with_areas = true
	query.exclude = [get_rid()]
	for hit in get_world_3d().direct_space_state.intersect_shape(query, 8):
		_try_hit_hurtbox(hit["collider"])


func _try_hit_hurtbox(collider: Object) -> void:
	if collider is Area3D:
		var player := (collider as Area3D).get_parent()
		if player:
			try_hit_player(player)


func _is_rigid_simulation_authority() -> bool:
	var game := get_tree().current_scene
	return game.has_method("is_rigid_simulation_authority") and game.is_rigid_simulation_authority()
