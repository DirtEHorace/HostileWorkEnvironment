extends Node3D
## Authoritative force-driven rig. Transforms are written only for teleports or replicas.

const PELVIS_HEIGHT := 0.80
# Ground traction in m/s². Counter-strafing bites harder than a normal start.
const GROUND_ACCEL := 115.0
const GROUND_BRAKE := 190.0
const COUNTER_STRAFE := 230.0
const WALKABLE_NORMAL_Y := 0.62
const STEP_CLEARANCE := 0.46
## Snappy jump: a quick rise and a firmer fall, with stored presses and a short
## coyote window so taps near a landing or ledge still fire instead of eating input.
const JUMP_SPEED := 7.6
const EXTRA_JUMP_GRAVITY := 17.5
const EXTRA_DESCENT_GRAVITY := 24.0
const JUMP_BUFFER := 0.12
const COYOTE_TIME := 0.10
# Human-scale gait: cadence rises from walk to run, and the stride wave dwells at the
# plant so each foot reads as a step instead of a constant slide.
const WALK_CADENCE := 4.8
const RUN_CADENCE := 8.6
const GAIT_RUN_SPEED := 8.2
const GAIT_SHAPE := 0.6
const WALK_STRIDE := 0.62
const RUN_STRIDE := 0.92
const WALK_ARM := 0.30
const RUN_ARM := 0.62
const STEP_SURGE := 1.6
const SIDE_SWAY := 0.9
const GAIT_BOB := 2.2
var bodies: Array[RigidBody3D] = []
var rest: Array[Vector3] = []
var targets: Array = []
const PLAYBACK_DELAY := 0.10
const MAX_COAST := 0.05
var _samples: Array = []
var _play_time := 0.0
var _can_coast := false
var grounded := false
var held_pickup: RumblePickup
var stagger := 0.0
var phase := 0.0
var jump_lock := 0.0
var jump_buffer := 0.0
var coyote := 0.0
var in_jump := false
var total_mass := 0.0
var gust_owner := 0
var gust_time := 0.0
var gust_motion := Vector3.ZERO
var scattered := false
var _movement_shape := CapsuleShape3D.new()
var _arm_clearance := BoxShape3D.new()
var _rifle_clearance := BoxShape3D.new()
var rifle_active := false


func build(actor: Node3D, authoritative: bool) -> void:
	_movement_shape.radius = 0.34
	_movement_shape.height = 1.68 - STEP_CLEARANCE
	_arm_clearance.size = Vector3(0.76, 0.42, 0.50)
	_rifle_clearance.size = Vector3(0.25, 0.38, 0.98)
	var positions := [Vector3(0, 0.80, 0), Vector3(0, 1.12, 0), Vector3(0, 1.48, 0),
		Vector3(-0.35, 1.10, 0), Vector3(-0.35, 0.84, 0),
		Vector3(0.35, 1.10, 0), Vector3(0.35, 0.84, 0),
		Vector3(-0.145, 0.56, 0), Vector3(-0.145, 0.23, -0.025),
		Vector3(0.145, 0.56, 0), Vector3(0.145, 0.23, -0.025)]
	var sizes := [Vector3(0.42, 0.20, 0.28), Vector3(0.52, 0.43, 0.30), Vector3(0.36, 0.37, 0.34),
		Vector3(0.16, 0.27, 0.18), Vector3(0.14, 0.25, 0.16),
		Vector3(0.16, 0.27, 0.18), Vector3(0.14, 0.25, 0.16),
		Vector3(0.19, 0.32, 0.22), Vector3(0.19, 0.36, 0.29),
		Vector3(0.19, 0.32, 0.22), Vector3(0.19, 0.36, 0.29)]
	var masses := [12.0, 18.0, 5.0, 3.0, 2.0, 3.0, 2.0, 7.0, 4.0, 7.0, 4.0]
	for i: int in positions.size():
		var body := RigidBody3D.new()
		body.name = "Limb%d" % i
		body.top_level = true
		body.mass = masses[i]
		total_mass += body.mass
		body.collision_layer = 2
		body.collision_mask = 1 | 2 | 4 | 8 | 16
		body.set_meta("actor_id", actor.get("actor_id"))
		body.set_meta("actor", actor)
		body.continuous_cd = true
		body.linear_damp = 0.15
		body.angular_damp = 0.8
		body.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
		body.freeze = not authoritative
		var material := PhysicsMaterial.new()
		material.friction = 0.15 if i < 3 else 0.05
		body.physics_material_override = material
		var collider := CollisionShape3D.new()
		if i >= 3:
			# Rounded arms and shins slide past jambs and desk edges instead
			# of levering the entire jointed rig around a box corner.
			var limb := CapsuleShape3D.new()
			limb.radius = minf(sizes[i].x, sizes[i].z) * 0.5
			limb.height = sizes[i].y
			if i in [3, 5]:
				limb.radius = 0.105
				limb.height = 0.29
			elif i in [4, 6]:
				limb.radius = 0.09
				collider.position.y = -0.04
			collider.shape = limb
		else:
			var shape := BoxShape3D.new()
			shape.size = sizes[i]
			collider.shape = shape
		body.physics_interpolation_mode = PHYSICS_INTERPOLATION_MODE_INHERIT if authoritative else PHYSICS_INTERPOLATION_MODE_OFF
		body.add_child(collider)
		add_child(body)
		body.global_transform = Transform3D(actor.global_basis, actor.global_transform * positions[i])
		bodies.append(body)
		rest.append(positions[i])
	for body: RigidBody3D in bodies:
		for other: RigidBody3D in bodies:
			if body != other:
				body.add_collision_exception_with(other)
	_connect_limbs(actor.global_transform)


func _connect_limbs(pose: Transform3D) -> void:
	var links := [[0, 1, Vector3(0, 0.92, 0)], [1, 2, Vector3(0, 1.32, 0)],
		[1, 3, Vector3(-0.30, 1.23, 0)], [3, 4, Vector3(-0.35, 0.97, 0)],
		[1, 5, Vector3(0.30, 1.23, 0)], [5, 6, Vector3(0.35, 0.97, 0)],
		[0, 7, Vector3(-0.145, 0.72, 0)], [7, 8, Vector3(-0.145, 0.40, 0)],
		[0, 9, Vector3(0.145, 0.72, 0)], [9, 10, Vector3(0.145, 0.40, 0)]]
	for link: Array in links:
		var joint := ConeTwistJoint3D.new()
		joint.top_level = true
		add_child(joint)
		joint.global_transform = Transform3D(pose.basis, pose * link[2])
		joint.set_param(ConeTwistJoint3D.PARAM_SWING_SPAN, 0.8 if int(link[1]) < 3 else 1.2)
		joint.set_param(ConeTwistJoint3D.PARAM_TWIST_SPAN, 0.45)
		joint.node_a = joint.get_path_to(bodies[link[0]])
		joint.node_b = joint.get_path_to(bodies[link[1]])


func scatter(blast_push: Vector3) -> void:
	if scattered:
		return
	scattered = true
	for joint in get_children():
		if joint is ConeTwistJoint3D:
			joint.free()
	var center := bodies[1].global_position
	for limb in bodies:
		var outward := center.direction_to(limb.global_position)
		var kick := outward * randf_range(4.5, 7.5) + Vector3.UP * randf_range(3, 5) + blast_push.limit_length(4)
		limb.apply_central_impulse(limb.mass * kick)
		limb.angular_velocity = Vector3(randf_range(-9, 9), randf_range(-7, 7), randf_range(-9, 9))


func collision_rids() -> Array[RID]:
	var result: Array[RID] = []
	for body: RigidBody3D in bodies:
		result.append(body.get_rid())
	return result


func set_authoritative(value: bool) -> void:
	for body: RigidBody3D in bodies:
		body.freeze = not value
		body.sleeping = false


func movement_exclusions() -> Array[RID]:
	var result := collision_rids()
	if is_instance_valid(held_pickup):
		result.append_array(held_pickup.collision_rids())
	return result


func teleport(feet: Vector3, yaw: float) -> void:
	clear_gust()
	var facing := Basis(Vector3.UP, yaw)
	for i: int in bodies.size():
		bodies[i].global_transform = Transform3D(facing, feet + facing * rest[i])
		bodies[i].linear_velocity = Vector3.ZERO
		bodies[i].angular_velocity = Vector3.ZERO
		bodies[i].sleeping = false
		bodies[i].reset_physics_interpolation()
	if scattered:
		_connect_limbs(Transform3D(facing, feet))
		scattered = false
	targets.clear()
	_samples.clear()
	stagger = 0.0
	jump_lock = 0.0
	jump_buffer = 0.0
	coyote = 0.0
	in_jump = false
	grounded = false


func clear_gust() -> void:
	if gust_time > 0.0:
		for body in bodies:
			body.max_contacts_reported = 0
	gust_time = 0.0
	gust_owner = 0


func launch_gust(owner: int, direction: Vector3, speed: float) -> void:
	var kick := direction * clampf(speed - bodies[0].linear_velocity.dot(direction), 0, speed)
	if kick.length() < 0.5:
		return
	gust_owner = owner
	gust_time = 0.95
	stagger = maxf(stagger, gust_time)
	gust_motion = bodies[0].linear_velocity + kick
	for body in bodies:
		body.max_contacts_reported = 6
		body.apply_central_impulse(body.mass * kick)


## Sample actual contact normals against pre-solver motion. A floor sliding
## under a horizontally blown employee isn't a head-on crash.
func gust_contact(delta: float) -> Dictionary:
	if gust_time <= delta:
		clear_gust()
		return {}
	gust_time -= delta
	var impact := {}
	var hardest := 4.0
	for body in bodies:
		var state := PhysicsServer3D.body_get_direct_state(body.get_rid())
		if not state:
			continue
		for i in state.get_contact_count():
			var obstacle := state.get_contact_collider_object(i) as CollisionObject3D
			if not obstacle or not (obstacle.collision_layer & (1 | 4)) or (held_pickup and (obstacle == held_pickup or held_pickup.is_ancestor_of(obstacle))):
				continue
			var normal := state.get_contact_local_normal(i)
			var closing := -gust_motion.dot(normal)
			if closing > hardest:
				hardest = closing
				impact = {"obstacle": obstacle, "point": state.get_contact_local_position(i), "speed": closing, "owner": gust_owner, "motion": gust_motion}
	if impact.is_empty():
		gust_motion = bodies[0].linear_velocity
	else:
		clear_gust()
	return impact


static func ground_velocity(horizontal: Vector3, wish: Vector3, delta: float) -> Vector3:
	var traction := GROUND_ACCEL
	if wish.is_zero_approx():
		traction = GROUND_BRAKE
	elif wish.dot(horizontal) < 0.0:
		traction = COUNTER_STRAFE
	return horizontal.move_toward(wish, traction * delta)


func slide_motion(pelvis_position: Vector3, motion: Vector3, excluded: Array[RID], yaw := 0.0, pitch := 0.0) -> Vector3:
	if motion.is_zero_approx():
		return motion
	var space := get_world_3d().direct_space_state
	var query := PhysicsShapeQueryParameters3D.new()
	query.collision_mask = 1 | 4
	query.exclude = excluded
	query.margin = 0.004
	# Leave room below the capsule for ordinary steps; the physical legs
	# still collide with treads and small loose pieces.
	var core := pelvis_position + Vector3.UP * (STEP_CLEARANCE + _movement_shape.height * 0.5 - PELVIS_HEIGHT)
	var aim := Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, pitch)
	var shoulder := pelvis_position + Vector3.UP * 0.61
	var boundaries := [
		[_movement_shape, Transform3D(Basis.IDENTITY, core)],
		[_arm_clearance, Transform3D(aim, shoulder + aim * Vector3(0.0, -0.23, -0.48))],
	]
	if rifle_active:
		boundaries.append([_rifle_clearance, Transform3D(aim, shoulder + aim * Vector3(0.16, -0.16, -0.82))])
	var moved := Vector3.ZERO
	var remaining := motion
	var normals: Array[Vector3] = []
	# At a corner the first touch can involve different shapes on different
	# walls. Always advance the whole body to the earliest contact.
	for _pass in 3:
		for boundary: Array in boundaries:
			query.shape = boundary[0]
			query.transform = boundary[1].translated(moved)
			query.motion = Vector3.ZERO
			var normal := _wall_normal(space.get_rest_info(query), query.shape == _movement_shape)
			if not normal.is_zero_approx():
				normals.append(normal)
		remaining = _along_contacts(remaining, normals)
		if remaining.is_zero_approx():
			break
		var safe := 1.0
		var collision_normal := Vector3.ZERO
		for boundary: Array in boundaries:
			query.shape = boundary[0]
			query.transform = boundary[1].translated(moved)
			query.motion = remaining
			var fractions := space.cast_motion(query)
			if fractions[0] < safe:
				safe = fractions[0]
				query.transform.origin += remaining * fractions[1] + remaining.normalized() * 0.006
				query.motion = Vector3.ZERO
				collision_normal = _wall_normal(space.get_rest_info(query), query.shape == _movement_shape)
		moved += remaining * safe
		if safe >= 1.0 or collision_normal.is_zero_approx():
			break
		normals.append(collision_normal)
		remaining *= 1.0 - safe
	return moved


func _wall_normal(hit: Dictionary, keep_walkable: bool) -> Vector3:
	var normal: Vector3 = hit.get("normal", Vector3.ZERO)
	if keep_walkable and absf(normal.y) >= WALKABLE_NORMAL_Y:
		return Vector3.ZERO
	normal.y = 0.0
	return normal.normalized()


func _along_contacts(motion: Vector3, normals: Array[Vector3]) -> Vector3:
	if _clears_contacts(motion, normals):
		return motion
	var closest := Vector3.ZERO
	var error := motion.length_squared()
	for normal in normals:
		var tangent := motion - normal * motion.dot(normal)
		var distance := tangent.distance_squared_to(motion)
		if distance < error and _clears_contacts(tangent, normals):
			closest = tangent
			error = distance
	return closest


func _clears_contacts(motion: Vector3, normals: Array[Vector3]) -> bool:
	for normal in normals:
		if motion.dot(normal) < -0.0001:
			return false
	return true


static func gait_cadence(speed: float) -> float:
	return lerpf(WALK_CADENCE, RUN_CADENCE, clampf(speed / GAIT_RUN_SPEED, 0.0, 1.0))


## Shaped sine: holds near the extremes (planted foot) and snaps through mid-swing,
## so legs hit the ground in distinct beats rather than gliding continuously.
static func strike_wave(p: float) -> float:
	var s := sin(p)
	return signf(s) * pow(absf(s), GAIT_SHAPE)


func step(delta: float, wish: Vector3, yaw: float, jump: bool, motors: bool, riding: bool = false, aim_pitch := 0.0, can_jump := true) -> void:
	stagger = maxf(0.0, stagger - delta)
	jump_lock = maxf(0.0, jump_lock - delta)
	var pelvis := bodies[0]
	var space := get_world_3d().direct_space_state
	var ground_y := -INF
	var excluded := movement_exclusions()
	# Forward support anticipates steps, but cannot teleport over walls or gaps.
	for offset: Vector3 in [Vector3.ZERO, wish.normalized() * 0.42]:
		var start := pelvis.global_position + offset + Vector3.UP * 0.25
		var query := PhysicsRayQueryParameters3D.create(start, start + Vector3.DOWN * 1.55, 1 | 4, excluded)
		var hit := space.intersect_ray(query)
		if not hit.is_empty() and Vector3(hit.normal).y > WALKABLE_NORMAL_Y:
			if offset != Vector3.ZERO and float(hit.position.y) > pelvis.global_position.y - PELVIS_HEIGHT + STEP_CLEARANCE + 0.04:
				continue
			ground_y = maxf(ground_y, hit.position.y)
	var deck := preload("res://remake/segway.gd").DECK_HEIGHT if riding else 0.0
	var support_height := 0.92 if in_jump else 1.12
	grounded = ground_y != -INF and pelvis.global_position.y - ground_y < support_height + deck and jump_lock <= 0.0
	if not motors or not can_jump:
		jump_buffer = 0.0
		coyote = 0.0
	else:
		jump_buffer = JUMP_BUFFER if jump else maxf(0.0, jump_buffer - delta)
		coyote = COYOTE_TIME if grounded else maxf(0.0, coyote - delta)
	if not motors:
		in_jump = false
		return
	var strength := 0.18 if stagger > 0.0 else 1.0
	var horizontal := Vector3(pelvis.linear_velocity.x, 0, pelvis.linear_velocity.z)
	var speed := horizontal.length()
	phase = fposmod(phase + delta * gait_cadence(speed), TAU)
	var gait := clampf(speed / GAIT_RUN_SPEED, 0.0, 1.0)
	var support := 0.0
	if grounded:
		in_jump = false
		support = (ground_y + deck + PELVIS_HEIGHT - pelvis.global_position.y) * 110.0 - pelvis.linear_velocity.y * 18.0 + 9.8
		# The torso rises between steps and dips on each footstrike: two beats per stride.
		support += cos(phase * 2.0) * gait * GAIT_BOB
		support = clampf(support, 0.0, 90.0)
	if jump_buffer > 0.0 and coyote > 0.0:
		# A late ledge jump or buffered landing jump gets the same upward kick.
		var kick := JUMP_SPEED - minf(0.0, pelvis.linear_velocity.y)
		for body: RigidBody3D in bodies:
			body.apply_central_impulse(Vector3.UP * body.mass * kick)
		jump_buffer = 0.0
		coyote = 0.0
		in_jump = true
		jump_lock = 0.18
		grounded = false
		support = 0.0
	var acceleration := ((wish - horizontal) * (7.0 if grounded else 1.8)).limit_length(32.0) * strength
	if not riding and stagger <= 0.0:
		var velocity := ground_velocity(horizontal, wish, delta) if grounded else horizontal + acceleration * delta
		var motion := slide_motion(pelvis.global_position, velocity * delta, excluded, yaw, aim_pitch)
		acceleration = (motion / delta - horizontal) / delta
	# Two footfalls per stride: a zero-mean forward surge reads as planted steps,
	# plus a weight shift over the stance leg, without changing average speed.
	if grounded and not riding and speed > 0.4:
		var heading := wish.normalized() if wish.length_squared() > 0.0001 else horizontal.normalized()
		acceleration += heading * sin(phase * 2.0) * gait * STEP_SURGE * strength
		acceleration += Basis(Vector3.UP, yaw) * Vector3.RIGHT * sin(phase) * gait * SIDE_SWAY * strength
	var stride := lerpf(WALK_STRIDE, RUN_STRIDE, gait)
	var arm_swing := lerpf(WALK_ARM, RUN_ARM, clampf((gait - 0.55) / 0.45, 0.0, 1.0))
	var lift := support * strength
	if in_jump:
		lift -= EXTRA_JUMP_GRAVITY if pelvis.linear_velocity.y > 0.0 else EXTRA_DESCENT_GRAVITY
	for i: int in bodies.size():
		var body := bodies[i]
		body.apply_central_force(body.mass * (acceleration + Vector3.UP * lift))
		var pitch := 0.0
		if riding:
			pitch = -0.85 if i in [3, 4, 5, 6] else 0.0
		elif i >= 7:
			var leg_phase := phase + (PI if i >= 9 else 0.0)
			pitch = strike_wave(leg_phase) * gait * stride
			if i == 8 or i == 10:
				# Rear leg folds at the knee within the joint cone.
				pitch += maxf(0.0, -strike_wave(leg_phase)) * gait * 0.35
		elif i >= 3:
			pitch = -sin(phase + (PI if i >= 5 else 0.0)) * gait * arm_swing
			if i == 4 or i == 6:
				pitch += clampf((gait - 0.6) / 0.4, 0.0, 1.0) * 0.45
		elif i == 1 and grounded:
			# Lean into a run; the head stays level.
			pitch = -clampf((gait - 0.7) / 0.3, 0.0, 1.0) * 0.10
		var desired := Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, pitch)
		var error := (desired * body.global_basis.inverse()).get_rotation_quaternion().normalized()
		if error.w < 0.0:
			error = -error
		var axis := Vector3(error.x, error.y, error.z)
		var rotation_error := axis.normalized() * (2.0 * atan2(axis.length(), error.w)) if axis.length() > 0.00001 else Vector3.ZERO
		# Inertia-scaled PD torque, no orientation assignment or angular locks.
		var angular_accel := (rotation_error * 130.0 - body.angular_velocity * 22.0) * strength
		var inverse_inertia := body.get_inverse_inertia_tensor()
		if absf(inverse_inertia.determinant()) > 0.000001:
			body.apply_torque((inverse_inertia.inverse() * angular_accel).limit_length(body.mass * 35.0))


func impulse(value: Vector3, at: Vector3, can_stagger := true) -> void:
	var body := bodies[0]
	if at.is_finite():
		for candidate: RigidBody3D in bodies:
			if candidate.global_position.distance_squared_to(at) < body.global_position.distance_squared_to(at):
				body = candidate
		body.apply_impulse(value, at - body.global_position)
	else:
		body.apply_central_impulse(value)
	if can_stagger:
		stagger = maxf(stagger, clampf((value.length() / total_mass - 0.6) * 0.18, 0.0, 1.2))
	for limb: RigidBody3D in bodies:
		limb.sleeping = false


func capture() -> Array:
	var result: Array = []
	for body: RigidBody3D in bodies:
		result.append([body.global_transform, body.linear_velocity, body.angular_velocity, body.sleeping])
	return result


# Moving limbs dominate the frequent player packet. Positions retain full
# precision; unit quaternions and velocities need only half floats on replicas.
const WIRE_LIMB_BYTES := 33


static func pack_pose(states: Array) -> PackedByteArray:
	var packet := PackedByteArray()
	packet.resize(states.size() * WIRE_LIMB_BYTES)
	var offset := 0
	for limb: Array in states:
		var pose: Transform3D = limb[0]
		var rot := pose.basis.orthonormalized().get_rotation_quaternion()
		for axis in 3:
			packet.encode_float(offset + axis * 4, pose.origin[axis])
		packet.encode_half(offset + 12, rot.x)
		packet.encode_half(offset + 14, rot.y)
		packet.encode_half(offset + 16, rot.z)
		packet.encode_half(offset + 18, rot.w)
		for axis in 3:
			packet.encode_half(offset + 20 + axis * 2, clampf(limb[1][axis], -65504.0, 65504.0))
			packet.encode_half(offset + 26 + axis * 2, clampf(limb[2][axis], -65504.0, 65504.0))
		packet[offset + 32] = int(limb[3])
		offset += WIRE_LIMB_BYTES
	return packet


static func unpack_pose(packet: PackedByteArray) -> Array:
	var states := []
	if packet.size() != 11 * WIRE_LIMB_BYTES:
		return states
	for offset in range(0, packet.size(), WIRE_LIMB_BYTES):
		var origin := Vector3.ZERO
		var rot := Quaternion(packet.decode_half(offset + 12), packet.decode_half(offset + 14), packet.decode_half(offset + 16), packet.decode_half(offset + 18))
		var linear := Vector3.ZERO
		var angular := Vector3.ZERO
		for axis in 3:
			origin[axis] = packet.decode_float(offset + axis * 4)
			linear[axis] = packet.decode_half(offset + 20 + axis * 2)
			angular[axis] = packet.decode_half(offset + 26 + axis * 2)
		states.append([Transform3D(Basis(rot.normalized()), origin), linear, angular, packet[offset + 32] != 0])
	return states


func receive(states: Array, snap: bool, sample_time := 0.0) -> void:
	if states.size() != bodies.size():
		return
	for state: Variant in states:
		if not state is Array or state.size() != 4 or not state[0] is Transform3D or not state[1] is Vector3 or not state[2] is Vector3:
			return
		if not state[0].is_finite() or not state[1].is_finite() or not state[2].is_finite():
			return
	targets = states.duplicate(true)
	if snap or _samples.is_empty() or sample_time - float(_samples.back()[0]) > 0.5:
		_samples.clear()
		_can_coast = false
		_play_time = sample_time - PLAYBACK_DELAY
		_pose(targets, targets, 1.0)
	else:
		_can_coast = true
	_samples.append([sample_time, targets])
	if _samples.size() > 12:
		_samples.pop_front()


func advance_playback(delta: float) -> void:
	if _samples.is_empty():
		return
	var newest := float(_samples.back()[0])
	# The server timeline, rather than packet arrival intervals, sets limb speed.
	# Trim clock drift gently; never rewind when two packets arrive together.
	var rate := clampf(1.0 + (newest - _play_time - PLAYBACK_DELAY) * 1.5, 0.9, 1.1)
	_play_time = minf(_play_time + delta * rate, newest + MAX_COAST)
	while _samples.size() > 1 and _play_time >= float(_samples[1][0]):
		_samples.pop_front()
	var first: Array = _samples[0]
	if _samples.size() > 1:
		var second: Array = _samples[1]
		var weight := clampf((_play_time - float(first[0])) / maxf(0.0001, float(second[0]) - float(first[0])), 0, 1)
		_pose(first[1], second[1], weight)
	else:
		# During a short gap keep the whole rig together, then hold it still.
		var root_velocity: Vector3 = targets[0][1] if _can_coast else Vector3.ZERO
		_pose(targets, targets, 1.0, root_velocity.limit_length(14) * maxf(0, _play_time - newest))


func _pose(a: Array, b: Array, weight: float, offset := Vector3.ZERO) -> void:
	for i: int in bodies.size():
		var pose: Transform3D = a[i][0].interpolate_with(b[i][0], weight)
		pose.origin += offset
		bodies[i].global_transform = pose
		bodies[i].linear_velocity = Vector3(a[i][1]).lerp(b[i][1], weight)
		bodies[i].angular_velocity = Vector3(a[i][2]).lerp(b[i][2], weight)
		bodies[i].sleeping = b[i][3]
