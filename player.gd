class_name OfficePlayer
extends CharacterBody3D

const PLAYER_COLORS := [
	Color(0.18, 0.42, 0.82), Color(0.78, 0.2, 0.16),
	Color(0.18, 0.62, 0.34), Color(0.68, 0.3, 0.78),
	Color(0.9, 0.55, 0.12), Color(0.12, 0.64, 0.72),
	Color(0.72, 0.68, 0.18), Color(0.65, 0.34, 0.16),
]

@export var move_speed := 7.5
@export var sprint_speed := 11.0
@export var acceleration := 22.0
@export var mouse_sensitivity := 0.0025
@export var pickup_range := 3.8
@export var held_head_clearance := 0.18
@export var min_throw_force := 14.0
@export var max_throw_force := 42.0
@export var jump_height := 1.25
@export var coyote_time := 0.12
@export var jump_buffer_time := 0.12

var gravity := ProjectSettings.get_setting("physics/3d/default_gravity") as float
var camera: Camera3D
var held_object: RigidBody3D
var health := 100.0
var peer_id := 0
var player_name := "Player"
var player_color := PLAYER_COLORS[0]
var charging := false
var charge_started := 0
var remote_target := Transform3D.IDENTITY
var state_send_accumulator := 0.0
var last_shot_aim_point := Vector3.ZERO
var last_shot_launch_direction := Vector3.FORWARD
var last_created_piece: RigidBody3D
var gameplay_enabled := true
var coyote_remaining := 0.0
var jump_buffer_remaining := 0.0
var footstep_distance := 0.0
var airborne_time := 0.0
var last_fall_speed := 0.0
var was_grounded := false
var full_charge_announced := false
var hovered_object: RigidBody3D
var hover_material: StandardMaterial3D
var hover_mesh_overlays: Dictionary = {}
var chaos_gravity_scale := 1.0
var chaos_speed_scale := 1.0
var chaos_slippery := false
var window_focused := true
var camera_roll := 0.0


func _ready() -> void:
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	camera = $Camera3D
	$Hurtbox.body_entered.connect(_on_hurtbox_body_entered)
	remote_target = global_transform
	was_grounded = is_on_floor()
	var local := is_multiplayer_authority()
	camera.current = local
	$Avatar.visible = not local
	if local:
		_create_hover_material()
		if not _session_menu_open():
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _session_menu_open() -> bool:
	var menu := get_tree().get_first_node_in_group("session_menu")
	return menu != null and bool(menu.get("is_open"))


func _session_settings() -> Dictionary:
	var menu := get_tree().get_first_node_in_group("session_menu")
	var settings: Variant = menu.get("settings") if menu else null
	return settings if settings is Dictionary else {}


func _gameplay_input_active() -> bool:
	return gameplay_enabled and window_focused and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and not _session_menu_open()


func _cancel_charge() -> void:
	if charging and is_inside_tree() and is_multiplayer_authority():
		var game := get_tree().current_scene
		if game and game.has_method("request_prop_charge"):
			game.request_prop_charge(peer_id, NodePath(), false)
	charging = false
	charge_started = 0
	set_meta("prop_charge", {})
	jump_buffer_remaining = 0.0
	_stop_charge_audio()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		window_focused = false
		if is_inside_tree() and is_multiplayer_authority():
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
			_cancel_charge()
			_clear_hovered_object()
	elif what == NOTIFICATION_APPLICATION_FOCUS_IN:
		window_focused = true


func _process(delta: float) -> void:
	if not is_multiplayer_authority():
		return
	var settings := _session_settings()
	camera.fov = clampf(float(settings.get("fov", 78.0)), 50.0, 120.0)
	camera_roll = 0.0 if bool(settings.get("reduced_motion", false)) else move_toward(camera_roll, 0.0, delta * 0.5)
	camera.rotation.z = camera_roll
	if not _gameplay_input_active():
		if charging:
			_cancel_charge()
		_clear_hovered_object()


func _exit_tree() -> void:
	_clear_hovered_object()


func _on_hurtbox_body_entered(body: Node3D) -> void:
	if body.has_method("try_hit_player"):
		body.try_hit_player(self)


func setup(id: int, nickname: String) -> void:
	peer_id = id
	player_name = nickname
	player_color = PLAYER_COLORS[(id - 1) % PLAYER_COLORS.size()]
	name = "Player%d" % id
	set_multiplayer_authority(id)
	$Nameplate.text = nickname
	_apply_avatar_colors()


func _apply_avatar_colors() -> void:
	var clothing := StandardMaterial3D.new()
	clothing.albedo_color = player_color
	clothing.roughness = 0.68
	var skin := StandardMaterial3D.new()
	skin.albedo_color = Color(0.72, 0.48, 0.34)
	skin.roughness = 0.72
	for child in $Avatar.get_children():
		if child is MeshInstance3D:
			child.material_override = skin if child.name == "Head" else clothing


func _unhandled_input(event: InputEvent) -> void:
	if not is_multiplayer_authority():
		return
	if event.is_action_pressed("ui_cancel"):
		_cancel_charge()
		if not get_tree().get_first_node_in_group("session_menu"):
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		return
	if not gameplay_enabled or not window_focused or _session_menu_open():
		_cancel_charge()
		return
	if not _gameplay_input_active():
		# With a session menu, only its Resume action may capture the pointer.
		if event is InputEventMouseButton and event.pressed and not get_tree().get_first_node_in_group("session_menu"):
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		return
	if event.is_action_pressed("interact") and not event.is_echo():
		_toggle_pickup()
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed and held_object and not charging:
				charging = true
				charge_started = Time.get_ticks_msec()
				full_charge_announced = false
				_audio().start_charge()
				get_tree().current_scene.request_prop_charge(peer_id, held_object.get_path(), true)
			elif not event.pressed and charging:
				_throw_held_object()
		elif event.button_index == MOUSE_BUTTON_RIGHT and event.pressed and not held_object:
			_deflect_candidate()


func _physics_process(delta: float) -> void:
	if not is_multiplayer_authority():
		var previous_position := global_position
		global_transform = global_transform.interpolate_with(remote_target, minf(1.0, delta * 14.0))
		var moved := previous_position.distance_to(global_position)
		_update_movement_audio(delta, moved, moved / maxf(delta, 0.001) > 9.0, global_position.y - previous_position.y)
		_update_held_object(delta)
		return
	if not gameplay_enabled:
		velocity = Vector3.ZERO
		_cancel_charge()
		_clear_hovered_object()
		return
	var previous_position := global_position
	var input_active := _gameplay_input_active()
	if not input_active:
		_cancel_charge()
		velocity.x = 0.0
		velocity.z = 0.0
	var input := Input.get_vector("move_left", "move_right", "move_forward", "move_back") if input_active else Vector2.ZERO
	var direction := (global_basis.x * input.x) + (global_basis.z * input.y)
	direction.y = 0.0
	direction = direction.normalized()
	var speed := (sprint_speed if Input.is_action_pressed("sprint") else move_speed) * chaos_speed_scale
	var target_velocity := direction * speed
	var effective_acceleration := acceleration * (0.2 if chaos_slippery else 1.0)
	velocity.x = move_toward(velocity.x, target_velocity.x, effective_acceleration * delta)
	velocity.z = move_toward(velocity.z, target_velocity.z, effective_acceleration * delta)
	var grounded := is_on_floor()
	if grounded:
		coyote_remaining = coyote_time
	else:
		coyote_remaining = maxf(0.0, coyote_remaining - delta)
	if input_active and Input.is_action_just_pressed("jump"):
		jump_buffer_remaining = jump_buffer_time
	else:
		jump_buffer_remaining = maxf(0.0, jump_buffer_remaining - delta)
	if jump_buffer_remaining > 0.0 and coyote_remaining > 0.0:
		velocity.y = sqrt(2.0 * gravity * chaos_gravity_scale * jump_height)
		jump_buffer_remaining = 0.0
		coyote_remaining = 0.0
		_audio().play_jump(global_position, true)
	elif not grounded:
		velocity.y -= gravity * chaos_gravity_scale * delta
	else:
		velocity.y = 0.0
	move_and_slide()
	_update_movement_audio(delta, previous_position.distance_to(global_position), Input.is_action_pressed("sprint"), global_position.y - previous_position.y)
	if charging:
		var charge := get_charge()
		_audio().update_charge(charge)
		if charge >= 0.99 and not full_charge_announced:
			full_charge_announced = true
			_audio().play_ui("full_charge", -6.0)
	_update_held_object(delta)
	_update_hovered_object()
	state_send_accumulator += delta
	if state_send_accumulator >= 0.05:
		state_send_accumulator = 0.0
		var game := get_tree().current_scene
		if game.has_method("submit_player_state"):
			game.submit_player_state(peer_id, global_transform, camera.rotation.x)


func _input(event: InputEvent) -> void:
	if not is_multiplayer_authority() or not _gameplay_input_active():
		return
	if event is InputEventMouseMotion:
		var sensitivity := float(_session_settings().get("mouse_sensitivity", mouse_sensitivity))
		rotate_y(-event.relative.x * sensitivity)
		camera.rotation.x = clampf(camera.rotation.x - event.relative.y * sensitivity, -1.35, 1.35)


func _toggle_pickup() -> void:
	if not gameplay_enabled:
		return
	if held_object:
		_drop_held_object()
		return
	var body := _get_pickup_candidate()
	if not body:
		return
	_clear_hovered_object()
	_request_prop_action("pickup", body.get_path(), -camera.global_basis.z)


func _deflect_candidate() -> void:
	var body := _get_pickup_candidate()
	if body and body.has_method("deflect") and _candidate_is_moving(body):
		_request_prop_action("deflect", body.get_path(), -camera.global_basis.z)


func _candidate_is_moving(body: RigidBody3D) -> bool:
	if held_object or body.collision_layer == 0:
		return false
	var motion := body.linear_velocity
	if not _is_rigid_simulation_authority():
		# Client bodies are frozen; the host's latest sample carries their motion.
		var tracks: Variant = get_tree().current_scene.get("rigid_tracks")
		if tracks is Dictionary:
			var track: Dictionary = tracks.get(str(body.get_path()), {})
			var samples: Array = track.get("samples", [])
			if not samples.is_empty():
				motion = samples.back()[2]
	return motion.length_squared() >= 4.0


func _get_pickup_candidate() -> RigidBody3D:
	if not is_inside_tree() or not camera or held_object or not gameplay_enabled:
		return null
	var query := PhysicsRayQueryParameters3D.create(camera.global_position, camera.global_position - camera.global_basis.z * pickup_range)
	query.collision_mask = 13
	query.collide_with_areas = false
	query.exclude = [get_rid(), $Hurtbox.get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return null
	var body := hit.get("collider") as RigidBody3D
	if not body or not body.is_in_group("pickupable") or body.is_queued_for_deletion():
		return null
	if body.has_method("remaining_parts") and int(body.remaining_parts()) <= 0:
		return null
	return body


func _create_hover_material() -> void:
	hover_material = StandardMaterial3D.new()
	hover_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	hover_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	hover_material.albedo_color = Color(1.0, 0.42, 0.04, 0.24)
	hover_material.emission_enabled = true
	hover_material.emission = Color(1.0, 0.24, 0.015)
	hover_material.emission_energy_multiplier = 0.85
	hover_material.render_priority = 1


func _update_hovered_object(ignore_mouse_capture := false) -> void:
	var candidate: RigidBody3D = null if not ignore_mouse_capture and not _gameplay_input_active() else _get_pickup_candidate()
	if candidate != hovered_object:
		_clear_hovered_object()
		hovered_object = candidate
	if not hovered_object:
		return
	var current_meshes: Dictionary = {}
	for node in hovered_object.find_children("*", "MeshInstance3D", true, false):
		var mesh_instance := node as MeshInstance3D
		if not mesh_instance or not mesh_instance.visible or mesh_instance.is_queued_for_deletion() or not mesh_instance.mesh:
			continue
		current_meshes[mesh_instance] = true
		if not hover_mesh_overlays.has(mesh_instance):
			hover_mesh_overlays[mesh_instance] = mesh_instance.material_overlay
		mesh_instance.material_overlay = hover_material
	for mesh in hover_mesh_overlays.keys().duplicate():
		if not is_instance_valid(mesh):
			hover_mesh_overlays.erase(mesh)
		elif not current_meshes.has(mesh):
			(mesh as MeshInstance3D).material_overlay = hover_mesh_overlays[mesh]
			hover_mesh_overlays.erase(mesh)


func _clear_hovered_object() -> void:
	for mesh in hover_mesh_overlays:
		if is_instance_valid(mesh):
			(mesh as MeshInstance3D).material_overlay = hover_mesh_overlays[mesh]
	hover_mesh_overlays.clear()
	hovered_object = null


func _pickup_object(body: RigidBody3D) -> void:
	if held_object == body:
		return
	if held_object:
		return
	_clear_hovered_object()
	held_object = body
	held_object.freeze = true
	held_object.sleeping = true
	held_object.linear_velocity = Vector3.ZERO
	held_object.angular_velocity = Vector3.ZERO
	if held_object.has_method("begin_hold"):
		held_object.begin_hold()
	if not held_object.has_meta("pickup_layer") or int(held_object.get_meta("pickup_layer")) == 0:
		held_object.set_meta("pickup_layer", _default_pickup_layer(held_object))
	if not held_object.has_meta("pickup_mask") or int(held_object.get_meta("pickup_mask")) == 0:
		held_object.set_meta("pickup_mask", _default_pickup_mask(held_object))
	held_object.collision_layer = 0
	held_object.collision_mask = 0
	held_object.set_meta("held_base_basis", held_object.global_basis)
	charging = false
	_stop_charge_audio()
	held_object.set_meta("held_safe_transform", held_object.global_transform)
	_update_held_object(0.0)
	if is_multiplayer_authority():
		_notify("Holding %s" % _held_name())


func _drop_held_object(request_network := true) -> void:
	if not held_object:
		return
	if request_network:
		_request_prop_action("drop", held_object.get_path())
		return
	held_object.freeze = not _is_rigid_simulation_authority()
	_restore_pickup_collision(held_object)
	held_object = null
	charging = false
	_stop_charge_audio()


func _throw_held_object() -> void:
	if not charging or not _gameplay_input_active() or not is_instance_valid(held_object):
		_cancel_charge()
		return
	var charge := clampf(float(Time.get_ticks_msec() - charge_started) / 1100.0, 0.0, 1.5)
	var object := held_object
	var aim_direction := -camera.global_basis.z
	var torque_strength := lerpf(min_throw_force, max_throw_force, charge) * 0.32
	var torque := Vector3(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)) * torque_strength
	charging = false
	charge_started = 0
	_stop_charge_audio()
	var action := "fire_part" if object.has_method("release_next_part") else "throw"
	_request_prop_action(action, object.get_path(), aim_direction, charge, torque)


func network_fire_part(path: NodePath, release_transform: Transform3D, aim_point: Vector3, charge: float, torque: Vector3) -> void:
	last_created_piece = null
	var source := get_node_or_null(path) as RigidBody3D
	if not source or not source.has_method("release_next_part"):
		return
	var piece: RigidBody3D = source.release_next_part()
	if not piece:
		return
	piece.global_transform = release_transform
	piece.reset_physics_interpolation()
	last_created_piece = piece
	charging = false
	_stop_charge_audio()
	last_shot_aim_point = aim_point
	last_shot_launch_direction = (aim_point - release_transform.origin).normalized()
	if last_shot_launch_direction.length_squared() < 0.01:
		last_shot_launch_direction = -camera.global_basis.z
	var simulates := _is_rigid_simulation_authority()
	piece.freeze = not simulates
	if simulates:
		piece.linear_velocity = velocity * 0.45
		piece.angular_velocity = Vector3.ZERO
		if piece.has_method("arm"):
			piece.arm(peer_id)
		_launch_at_aim_point(piece, aim_point, charge, torque)
	if source.remaining_parts() == 0:
		if hovered_object == source:
			_clear_hovered_object()
		if held_object == source:
			held_object = null
		source.queue_free()


func network_throw(path: NodePath, release_transform: Transform3D, aim_point: Vector3, charge: float, torque: Vector3) -> void:
	var object := get_node_or_null(path) as RigidBody3D
	if not object:
		return
	object.global_transform = release_transform
	object.reset_physics_interpolation()
	if held_object == object:
		held_object = null
	charging = false
	_stop_charge_audio()
	last_shot_aim_point = aim_point
	last_shot_launch_direction = (aim_point - release_transform.origin).normalized()
	if last_shot_launch_direction.length_squared() < 0.01:
		last_shot_launch_direction = -camera.global_basis.z
	var simulates := _is_rigid_simulation_authority()
	object.freeze = not simulates
	_restore_pickup_collision(object)
	if simulates:
		object.linear_velocity = velocity * 0.45
		object.angular_velocity = Vector3.ZERO
		if object.has_method("arm"):
			object.arm(peer_id)
		_launch_at_aim_point(object, aim_point, charge, torque)


func _launch_at_aim_point(object: RigidBody3D, aim_point: Vector3, charge: float, torque: Vector3) -> void:
	var direction := aim_point - object.global_position
	if direction.length_squared() < 0.01:
		direction = -camera.global_basis.z
	var normal_charge := minf(charge, 1.0)
	var force := lerpf(min_throw_force, max_throw_force, normal_charge)
	if charge > 1.0:
		force *= lerpf(1.0, 2.15, (charge - 1.0) * 2.0)
	var game := get_tree().current_scene
	if game.has_method("get_throw_force_multiplier"):
		force *= game.get_throw_force_multiplier()
	var mass_scale := clampf(1.6 / sqrt(maxf(object.mass, 0.2)), 0.65, 2.2)
	last_shot_launch_direction = direction.normalized()
	object.apply_central_impulse(last_shot_launch_direction * force * mass_scale)
	object.apply_torque_impulse(torque)


func network_pickup(path: NodePath) -> void:
	var object := get_node_or_null(path) as RigidBody3D
	if object:
		_pickup_object(object)


func network_drop(path := NodePath(), release_transform := Transform3D.IDENTITY) -> void:
	if not path.is_empty():
		var object := get_node_or_null(path) as RigidBody3D
		if object:
			object.global_transform = release_transform
			object.reset_physics_interpolation()
	_drop_held_object(false)


func clear_network_hold() -> void:
	_clear_hovered_object()
	if held_object:
		_restore_pickup_collision(held_object)
	held_object = null
	charging = false
	_stop_charge_audio()


func _restore_pickup_collision(body: RigidBody3D) -> void:
	body.collision_layer = int(body.get_meta("pickup_layer", _default_pickup_layer(body)))
	body.collision_mask = int(body.get_meta("pickup_mask", _default_pickup_mask(body)))


func _default_pickup_layer(body: RigidBody3D) -> int:
	return 8 if body.is_in_group("projectile") else 4 if body.is_in_group("destructible_prop") else 1


func _default_pickup_mask(body: RigidBody3D) -> int:
	return 7 if body.is_in_group("projectile") else 15 if body.is_in_group("destructible_prop") else 1


func _request_prop_action(action: String, path: NodePath, aim_direction := Vector3.ZERO, charge := 0.0, torque := Vector3.ZERO) -> void:
	if not gameplay_enabled:
		return
	var game := get_tree().current_scene
	if game.has_method("request_prop_action"):
		game.request_prop_action(action, peer_id, path, aim_direction, charge, torque)


func _update_held_object(_delta: float) -> void:
	if not held_object:
		return
	var current_basis := held_object.global_basis
	var base_basis: Basis = held_object.get_meta("held_base_basis", current_basis)
	var bases: Array[Basis] = [current_basis]
	if not bases.has(base_basis):
		bases.append(base_basis)
	for axis in [global_basis.x, global_basis.z]:
		var rotated := Basis(axis.normalized(), PI * 0.5) * base_basis
		if not bases.has(rotated):
			bases.append(rotated)
	var target_bottom := global_position.y + 1.08 + held_head_clearance
	for basis in bases:
		var pose := Transform3D(basis, Vector3(global_position.x, 0.0, global_position.z))
		pose.origin.y = target_bottom - _held_visual_bottom_offset_at(held_object, pose)
		if _held_pose_is_clear(held_object, pose):
			held_object.global_transform = pose
			held_object.set_meta("held_safe_transform", pose)
			return
	var safe_pose: Transform3D = held_object.get_meta("held_safe_transform", held_object.global_transform)
	held_object.global_transform = safe_pose


func _update_movement_audio(delta: float, moved: float, sprinting: bool, vertical_delta: float) -> void:
	if not gameplay_enabled:
		return
	var surface := _floor_audio_surface()
	var grounded := not surface.is_empty()
	if grounded and not was_grounded and airborne_time >= 0.1:
		_audio().play_land(global_position, surface, clampf((last_fall_speed - 3.0) / 10.0, 0.0, 1.0), is_multiplayer_authority())
		airborne_time = 0.0
		last_fall_speed = 0.0
	if grounded:
		if moved > 0.001:
			footstep_distance += moved
			var stride := 3.2 if sprinting else 2.65
			if footstep_distance >= stride:
				footstep_distance = fmod(footstep_distance, stride)
				_audio().play_footstep(surface, global_position, is_multiplayer_authority(), sprinting)
	else:
		if was_grounded and not is_multiplayer_authority() and vertical_delta > 0.025:
			_audio().play_jump(global_position, false)
		airborne_time += delta
		footstep_distance = minf(footstep_distance, 1.0)
		last_fall_speed = maxf(last_fall_speed, -vertical_delta / maxf(delta, 0.001))
	was_grounded = grounded


func _floor_audio_surface() -> String:
	var query := PhysicsRayQueryParameters3D.create(global_position + Vector3.UP * 0.1, global_position + Vector3.DOWN * 1.15)
	query.collision_mask = 1
	query.exclude = [get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return ""
	if global_position.y < 2.0:
		if global_position.x > 13.0 and global_position.z > 7.0:
			return "tile"
		if global_position.x < -13.0 and global_position.z > 6.0:
			return "wood"
	var collider := hit.get("collider") as Node
	return str(collider.get_meta("audio_surface", "carpet")) if collider else "carpet"


func _held_visual_bottom_offset(body: RigidBody3D) -> float:
	return _held_visual_bottom_offset_at(body, body.global_transform)


func _held_visual_bottom_offset_at(body: RigidBody3D, pose: Transform3D) -> float:
	var bottom := INF
	var inverse_body := body.global_transform.affine_inverse()
	for node in body.find_children("*", "MeshInstance3D", true, false):
		var mesh_instance := node as MeshInstance3D
		if not mesh_instance or not mesh_instance.visible or mesh_instance.is_queued_for_deletion() or not mesh_instance.mesh:
			continue
		var bounds := mesh_instance.get_aabb()
		var relative_transform := inverse_body * mesh_instance.global_transform
		for corner in range(8):
			var world_corner := pose * relative_transform * bounds.get_endpoint(corner)
			bottom = minf(bottom, world_corner.y - pose.origin.y)
	return bottom if is_finite(bottom) else 0.0


func _held_pose_is_clear(body: RigidBody3D, pose: Transform3D) -> bool:
	var inverse_body := body.global_transform.affine_inverse()
	for node in body.find_children("*", "CollisionShape3D", true, false):
		var collision := node as CollisionShape3D
		if not collision or collision.disabled or not collision.shape or collision.is_queued_for_deletion():
			continue
		var query := PhysicsShapeQueryParameters3D.new()
		query.shape = collision.shape
		query.transform = pose * inverse_body * collision.global_transform
		query.collision_mask = 1
		query.collide_with_areas = false
		query.collide_with_bodies = true
		query.exclude = [get_rid(), body.get_rid()]
		if not get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty():
			return false
	return true


func take_projectile_hit(attacker_id: int, damage: float, direction: Vector3, source: CollisionObject3D = null) -> bool:
	if attacker_id == peer_id:
		return false
	var game := get_tree().current_scene
	if game.has_method("request_damage"):
		return game.request_damage(peer_id, attacker_id, damage, direction, source)
	return false


func set_authoritative_health(value: float, damage: float, direction: Vector3) -> void:
	health = clampf(value, 0.0, 100.0)
	velocity += direction * minf(damage * 0.12, 6.0)


func apply_damage_kick(direction: Vector3) -> void:
	if not is_multiplayer_authority() or bool(_session_settings().get("reduced_motion", false)):
		return
	var local_direction := camera.global_basis.inverse() * direction
	camera_roll = clampf(-local_direction.x * 0.1, -0.1, 0.1)


func apply_chaos_shake(strength: float) -> void:
	if not is_multiplayer_authority() or bool(_session_settings().get("reduced_motion", false)):
		return
	# Roll leaves the camera's forward aim axis unchanged.
	camera_roll = clampf(randf_range(-0.12, 0.12) * strength, -0.12, 0.12)


func respawn(at: Vector3) -> void:
	_clear_hovered_object()
	_drop_held_object(false)
	health = 100.0
	global_position = at
	remote_target = global_transform
	velocity = Vector3.ZERO
	coyote_remaining = 0.0
	jump_buffer_remaining = 0.0
	_reset_audio_state()
	reset_physics_interpolation()


func snap_to_state(value: Transform3D, pitch := 0.0) -> void:
	global_transform = value
	remote_target = value
	camera.rotation.x = pitch
	velocity = Vector3.ZERO
	_reset_audio_state()
	reset_physics_interpolation()


func set_gameplay_enabled(enabled: bool) -> void:
	gameplay_enabled = enabled
	if not enabled:
		_clear_hovered_object()
		charging = false
		_stop_charge_audio()
		velocity = Vector3.ZERO
		coyote_remaining = 0.0
		jump_buffer_remaining = 0.0


func reset_for_round(at: Vector3) -> void:
	_clear_hovered_object()
	held_object = null
	charging = false
	health = 100.0
	gameplay_enabled = false
	global_position = at
	remote_target = global_transform
	velocity = Vector3.ZERO
	camera.rotation = Vector3.ZERO
	coyote_remaining = 0.0
	jump_buffer_remaining = 0.0
	_reset_audio_state()
	reset_physics_interpolation()


func set_remote_state(value: Transform3D, pitch: float) -> void:
	remote_target = value
	if not is_multiplayer_authority():
		camera.rotation.x = pitch


func get_charge() -> float:
	if not charging:
		return 0.0
	return clampf(float(Time.get_ticks_msec() - charge_started) / 1100.0, 0.0, 1.5)


func get_interaction_text() -> String:
	if not _gameplay_input_active():
		return ""
	if held_object:
		if charging:
			var charge := get_charge()
			if charge > 1.0:
				return "Release LMB: OVERCHARGE %d%%  |  %s" % [roundi((charge - 1.0) * 200.0), "Recoil + burst" if charge >= 1.35 else "Extra power"]
			return "Release LMB: Normal power %d%%  |  Keep holding to overcharge" % roundi(charge * 100.0)
		if held_object.has_method("remaining_parts"):
			return "E Drop  |  Hold/release LMB Fire Part"
		return "E Drop  |  Hold LMB Throw"
	if hovered_object:
		var identity_value: Variant = hovered_object.get("display_name")
		var identity := str(identity_value) if identity_value != null else ""
		var moving := _candidate_is_moving(hovered_object)
		var verb := "Catch" if moving else "Grab"
		var prompt := "E %s %s" % [verb, identity if not identity.is_empty() else hovered_object.name.capitalize()]
		return prompt + ("  |  RMB Deflect" if moving and hovered_object.has_method("deflect") else "")
	return ""


func set_chaos_movement(gravity_scale: float, speed_scale: float, slippery: bool) -> void:
	chaos_gravity_scale = gravity_scale
	chaos_speed_scale = speed_scale
	chaos_slippery = slippery


func get_held_identity() -> String:
	if not held_object:
		return ""
	var identity := str(held_object.get("display_name"))
	return identity if not identity.is_empty() else held_object.name.capitalize()


func get_held_piece_count() -> int:
	if not held_object:
		return 0
	return int(held_object.remaining_parts()) if held_object.has_method("remaining_parts") else 1


func _held_name() -> String:
	return str(held_object.get("display_name")) if held_object else "Object"


func _notify(message: String) -> void:
	var game := get_tree().current_scene
	if game.has_method("show_notice"):
		game.show_notice(message)


func _audio() -> GameAudio:
	return get_tree().current_scene.get_node("Audio") as GameAudio


func _stop_charge_audio() -> void:
	full_charge_announced = false
	if is_inside_tree() and is_multiplayer_authority():
		_audio().stop_charge()


func _reset_audio_state() -> void:
	charging = false
	camera_roll = 0.0
	camera.rotation.z = 0.0
	footstep_distance = 0.0
	airborne_time = 0.0
	last_fall_speed = 0.0
	was_grounded = false
	_stop_charge_audio()


func _is_rigid_simulation_authority() -> bool:
	var game := get_tree().current_scene
	return game.has_method("is_rigid_simulation_authority") and game.is_rigid_simulation_authority()
