class_name DestructibleProp
extends RigidBody3D

const MIN_DAMAGE_SPEED := 2.0

@export var display_name := "Office Prop"
@export var starts_frozen := true
@export var throw_damage_multiplier := 1.0
@export var audio_material := "plastic"

var _parts: Array[Dictionary] = []
var thrown_by := 0
var armed_at := 0
var previous_velocity := Vector3.ZERO
var hit_players: Dictionary = {}
var last_impact_audio_at := 0


func _physics_process(_delta: float) -> void:
	if thrown_by != 0 and sleeping:
		_disarm()
	previous_velocity = linear_velocity


func _ready() -> void:
	_parts.clear()
	_build_parts()
	add_to_group("pickupable")
	add_to_group("destructible_prop")
	collision_layer = 4
	collision_mask = 15
	set_meta("pickup_layer", collision_layer)
	set_meta("pickup_mask", collision_mask)
	linear_damp = 0.18
	angular_damp = 0.16
	continuous_cd = true
	contact_monitor = true
	max_contacts_reported = 8
	freeze = starts_frozen
	body_entered.connect(_on_body_entered)
	_recalculate_mass()


func _build_parts() -> void:
	pass


func add_box_part(part_name: String, part_position: Vector3, part_size: Vector3, part_material: Material, damage_multiplier := 1.0) -> void:
	var index := _parts.size()
	var mesh_instance := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = part_size
	mesh.material = part_material
	mesh_instance.name = part_name
	mesh_instance.position = part_position
	mesh_instance.mesh = mesh
	mesh_instance.set_meta("part_index", index)
	add_child(mesh_instance)

	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = part_size
	collision.name = "%sCollision" % part_name
	collision.position = part_position
	collision.shape = shape
	collision.set_meta("part_index", index)
	add_child(collision)

	_parts.append({
		"index": index,
		"name": part_name,
		"position": part_position,
		"size": part_size,
		"material": part_material,
		"damage_multiplier": damage_multiplier,
		"audio_material": _part_audio_material(part_name),
		"mesh": mesh_instance,
		"collision": collision,
	})


func release_next_part() -> RigidBody3D:
	if _parts.is_empty() or not get_parent():
		return null

	var part: Dictionary = _parts.pop_back()
	var piece := ProjectilePiece.new()
	# Original build order survives late-join trimming and repeated part labels.
	piece.name = "%s_%s_%d" % [name, part["name"], part["index"]]
	get_parent().add_child(piece)
	piece.global_transform = global_transform * Transform3D(Basis.IDENTITY, part["position"])
	piece.reset_physics_interpolation()
	var size: Vector3 = part["size"]
	piece.configure("%s %s" % [display_name, part["name"]], size, part["material"], _part_mass(size), part["damage_multiplier"], part["audio_material"])
	_on_part_released(str(part["name"]), piece, size)
	part["mesh"].queue_free()
	part["collision"].queue_free()
	_recalculate_mass()
	return piece


func remaining_parts() -> int:
	return _parts.size()


func next_part_mass() -> float:
	if _parts.is_empty():
		return 0.0
	return _part_mass(_parts.back()["size"])


func next_part_descriptor() -> Dictionary:
	if _parts.is_empty():
		return {}
	var part: Dictionary = _parts.back()
	return {"position": part["position"], "size": part["size"]}


func next_part_audio_material() -> String:
	return str(_parts.back()["audio_material"]) if not _parts.is_empty() else audio_material


func get_audio_material() -> String:
	return audio_material


func _part_audio_material(_part_name: String) -> String:
	return audio_material


func sync_remaining_parts(count: int) -> void:
	while _parts.size() > maxi(0, count):
		var part: Dictionary = _parts.pop_back()
		part["mesh"].queue_free()
		part["collision"].queue_free()
		_on_part_removed(str(part["name"]))
	_recalculate_mass()


func _on_part_released(_part_name: String, _piece: RigidBody3D, _size: Vector3) -> void:
	pass


func _on_part_removed(_part_name: String) -> void:
	pass


func arm(peer_id: int) -> void:
	thrown_by = peer_id
	armed_at = Time.get_ticks_msec()
	hit_players.clear()
	previous_velocity = linear_velocity


func begin_hold() -> void:
	_disarm()
	previous_velocity = Vector3.ZERO
	sleeping = true


func deflect(peer_id: int, direction: Vector3) -> void:
	arm(peer_id)
	if _is_rigid_simulation_authority():
		freeze = false
		sleeping = false
		linear_velocity = direction.normalized() * maxf(12.0, previous_velocity.length() * 1.15)
		angular_velocity += Vector3(4.0, 7.0, -5.0)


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
	if thrown_by == 0 or not body.has_method("take_projectile_hit"):
		return
	var victim_id := int(body.get("peer_id"))
	if victim_id == thrown_by or hit_players.has(victim_id):
		return
	# Ignore velocity imparted by the player during this contact. Only an
	# already-moving thrown prop is allowed to deal damage.
	var impact_velocity := previous_velocity
	if impact_velocity.length() < MIN_DAMAGE_SPEED:
		return
	var direction := impact_velocity.normalized()
	if direction.length_squared() < 0.001 and body is Node3D:
		direction = ((body as Node3D).global_position - global_position).normalized()
	if body.take_projectile_hit(thrown_by, clampf(mass * impact_velocity.length() * throw_damage_multiplier, 8.0, 75.0), direction, self):
		hit_players[victim_id] = true


func _disarm() -> void:
	thrown_by = 0
	armed_at = 0
	hit_players.clear()


func _recalculate_mass() -> void:
	var total := 0.0
	for part in _parts:
		total += _part_mass(part["size"])
	mass = maxf(0.25, total)


func _part_mass(size: Vector3) -> float:
	return clampf(size.x * size.y * size.z * 1.7, 0.18, 5.0)


func _is_rigid_simulation_authority() -> bool:
	var game := get_tree().current_scene
	return game.has_method("is_rigid_simulation_authority") and game.is_rigid_simulation_authority()
