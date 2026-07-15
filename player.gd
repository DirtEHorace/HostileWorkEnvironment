extends CharacterBody3D

@export var move_speed := 7.0
@export var acceleration := 18.0
@export var mouse_sensitivity := 0.0025
@export var max_look_angle := 1.35
@export var pickup_range := 3.5
@export var hold_distance := 2.0
@export var hold_height_offset := -0.15
@export var hold_follow_speed := 18.0
@export var throw_force := 18.0

var gravity := ProjectSettings.get_setting("physics/3d/default_gravity") as float
var camera: Camera3D
var held_object: RigidBody3D


func _ready() -> void:
	camera = $Camera3D
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		return

	if event is InputEventMouseButton and event.pressed:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		if event.button_index == MOUSE_BUTTON_LEFT:
			_throw_held_object()

	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_E:
		_toggle_pickup()

	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		rotate_y(-event.relative.x * mouse_sensitivity)
		camera.rotate_x(-event.relative.y * mouse_sensitivity)
		camera.rotation.x = clampf(camera.rotation.x, -max_look_angle, max_look_angle)


func _physics_process(delta: float) -> void:
	var input := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var direction := (global_basis.x * input.x) + (global_basis.z * input.y)
	direction.y = 0.0
	direction = direction.normalized()

	var target_velocity := direction * move_speed
	velocity.x = move_toward(velocity.x, target_velocity.x, acceleration * delta)
	velocity.z = move_toward(velocity.z, target_velocity.z, acceleration * delta)

	if not is_on_floor():
		velocity.y -= gravity * delta
	else:
		velocity.y = 0.0

	move_and_slide()
	_update_held_object(delta)


func _toggle_pickup() -> void:
	if held_object:
		_drop_held_object()
		return

	var query := PhysicsRayQueryParameters3D.create(camera.global_position, camera.global_position + -camera.global_basis.z * pickup_range)
	query.exclude = [get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return

	var body := hit["collider"] as RigidBody3D
	if not body or not body.is_in_group("pickupable"):
		return

	held_object = body
	held_object.freeze = true
	held_object.linear_velocity = Vector3.ZERO
	held_object.angular_velocity = Vector3.ZERO


func _drop_held_object() -> void:
	if not held_object:
		return

	held_object.freeze = false
	held_object = null


func _throw_held_object() -> void:
	if not held_object:
		return

	var object := held_object
	held_object = null
	object.freeze = false
	object.linear_velocity = Vector3.ZERO
	object.angular_velocity = Vector3.ZERO
	object.apply_central_impulse(-camera.global_basis.z * throw_force)
	object.apply_torque_impulse(Vector3(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)) * throw_force * 0.25)


func _update_held_object(delta: float) -> void:
	if not held_object:
		return

	var target_position := camera.global_position + -camera.global_basis.z * hold_distance + Vector3.UP * hold_height_offset
	held_object.global_position = held_object.global_position.lerp(target_position, minf(1.0, hold_follow_speed * delta))
