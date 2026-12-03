extends SceneTree
## godot --headless --path . --script tests/physical_furniture.gd

const Pickup = preload("res://remake/rumble_pickup.gd")
const Catalog = preload("res://remake/weapon_catalog.gd")
var failures := 0
var world: Node3D


func _initialize() -> void:
	_run.call_deferred()


func check(value: bool, message: String) -> void:
	if not value:
		failures += 1
		push_error(message)


func ticks(count: int) -> void:
	for i in range(count):
		await physics_frame
	# Observe the completed physics step, not the pre-step signal.
	await process_frame


func box(pose: Vector3, size: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var resource := BoxShape3D.new()
	resource.size = size
	shape.shape = resource
	body.add_child(shape)
	body.position = pose
	world.add_child(body)
	return body


func prop(type: String, pose: Vector3, simulate: bool = true) -> RumblePickup:
	var body := Pickup.new()
	body.kind = type
	body.simulation_enabled = simulate
	body.position = pose
	world.add_child(body)
	return body


func _run() -> void:
	check(ProjectSettings.get_setting("physics/3d/physics_engine") == "Jolt Physics", "runs against Jolt")
	world = Node3D.new()
	root.add_child(world)
	box(Vector3(0, -0.5, 0), Vector3(180, 1, 180))
	var falling := prop("chair", Vector3(0, 3, 0))
	check(falling.collision_layer == 4 and falling.collision_mask == 15, "collision contract")
	check(falling.get_meta("pickup_ref") == falling, "root hit metadata")
	await ticks(30)
	check(falling.position.y < 2.5 and falling.linear_velocity.y < -1.0, "real gravity")
	await ticks(150)
	check(falling.position.y > -0.2 and falling.position.y < 0.2, "floor support")
	var before := falling.position
	falling.apply_central_impulse(Vector3(45, 0, 0))
	await ticks(30)
	check(falling.position.distance_to(before) > 0.25, "push changes resting position")
	falling.apply_torque_impulse(Vector3(0, 0, 35))
	var tipped := false
	for step in range(30):
		await ticks(1)
		tipped = tipped or falling.global_basis.y.dot(Vector3.UP) < 0.9
	check(tipped, "body can tip and tumble")
	var support := box(Vector3(8, 1, 0), Vector3(3, 0.2, 3))
	var supported := prop("keyboard", Vector3(8, 1.12, 0))
	await ticks(90)
	check(supported.position.y > 1.0, "rests on actual support")
	support.free()
	await ticks(60)
	check(supported.position.y < 0.4, "support removal restores falling without callbacks")
	var partial := prop("chair", Vector3(12, 0, 0), false)
	var full_center := partial.center_of_mass
	var full_mass := partial.mass
	partial.set_parts(PackedStringArray(["left_arm", "seat", "left_arm", "unknown"]))
	check(partial.ammo == 2, "canonical IDs, no duplicates or unknowns")
	check(partial.mass < full_mass and not partial.center_of_mass.is_equal_approx(full_center), "partial mass and COM")
	for shape in partial._shapes:
		check(str(shape.get_meta("component_id")) in partial.remaining_parts, "no removed root shapes")
	check(partial.break_candidate(1.0).is_empty(), "small impacts cannot break")
	check(partial.break_candidate(1000.0) == partial.remaining_parts[0], "stable break selection")
	var wall := box(Vector3(21, 2, 0), Vector3(0.3, 4, 6))
	var held := prop("chair", Vector3(19.5, 0.05, 0))
	var exclusions: Array[RID] = [partial.get_rid()]
	held.begin_hold(2, exclusions)
	check(held.visible and held.freeze, "held body remains visible without free momentum")
	check(partial in held.get_collision_exceptions(), "holder RID collision exclusion")
	var parts := held.remaining_parts.duplicate()
	parts.remove_at(0)
	held.set_parts(parts)
	for member: RigidBody3D in [held] + held._bodies.values():
		check(member in partial.get_collision_exceptions() and partial in member.get_collision_exceptions(), "rebuilt assembly and holder ignore each other")
	var target := Transform3D(Basis(Vector3.UP, 0.7), Vector3(22.5, 1, 0))
	for i in range(120):
		held.drive_hold(target)
		await ticks(1)
	check(held.position.x > wall.position.x and held.global_transform.is_equal_approx(target), "held furniture follows the grip through a wall")
	for member: RigidBody3D in [held] + held._bodies.values():
		check(member.collision_layer == RumbleProjectile.SHIELD_LAYER and member.collision_mask == RumbleProjectile.FLIGHT_LAYER, "held parts only collide with projectiles, never the world")
	held.end_hold()
	check(held.holder_id == 0 and partial not in held.get_collision_exceptions(), "release removes exceptions")
	for member: RigidBody3D in [held] + held._bodies.values():
		check(member not in partial.get_collision_exceptions(), "release restores holder-side contacts")
		check(member.collision_layer == 4 and member.collision_mask == 15, "released parts are solid again")
	held.reset_home(Transform3D(Basis.IDENTITY, Vector3(25, 1, 0)), Catalog.component_ids("chair"))
	held.begin_hold(2, [])
	var hover := held.global_transform
	for i in range(60):
		held.drive_hold(hover)
		await ticks(1)
	check(held.global_position.distance_to(hover.origin) < 0.2, "hold compensates gravity")
	var sprint := Vector3.RIGHT * RumbleActor.RUN_SPEED
	for i in range(90):
		await physics_frame
		hover.origin += sprint / Engine.physics_ticks_per_second
		held.drive_hold(hover)
	check(held.global_transform.is_equal_approx(hover), "chair matches sprinting grip without lag")
	await ticks(5)
	check(held.global_transform.is_equal_approx(hover) and held.linear_velocity.is_zero_approx(), "stopped grip has no carrying momentum")
	held.end_hold()
	var client := prop("copier", Vector3(30, 4, 0), false)
	await ticks(30)
	check(client.freeze and client.position.y == 4.0, "client never integrates gravity")
	var net_pose := Transform3D(Basis.from_euler(Vector3(0.5, 0.8, -0.4)), Vector3(30, 2, 0))
	client.apply_physics({"t": net_pose, "v": Vector3.ONE, "w": Vector3.UP, "sleep": false})
	await ticks(60)
	check(client.global_position.distance_to(net_pose.origin) < 0.01, "client interpolates position")
	check(client.global_basis.get_rotation_quaternion().angle_to(net_pose.basis.get_rotation_quaternion()) < 0.01, "client interpolates full rotation")
	for child: RigidBody3D in client._bodies.values():
		check(child.freeze, "client articulated bodies frozen")
	client.apply_physics({"t": net_pose}, true)
	check(client.global_transform.is_equal_approx(net_pose), "explicit client snap")
	for type in ["toilet", "copier", "fridge", "cabinet", "desk", "chair"]:
		var articulated := prop(type, Vector3(36 + 4 * ["toilet", "copier", "fridge", "cabinet", "desk", "chair"].find(type), 0.05, 0))
		check(articulated._bodies.size() == 1, type + " has real child body")
		if articulated._bodies.is_empty():
			continue
		var id: String = articulated._bodies.keys()[0]
		var child: RigidBody3D = articulated._bodies[id]
		check(child.get_meta("pickup_ref") == articulated and child.collision_layer == 4, "child hit lookup")
		check(articulated in child.get_collision_exceptions(), "child-parent contact excluded")
		check(articulated.mass + child.mass <= 80.01, "assembly mass cap")
		for shape in articulated._shapes:
			check(str(shape.get_meta("component_id")) != id, "joint component not duplicated in root")
		await ticks(120)
		var spec := Catalog.joint_spec(type, id)
		var max_motion := 0.0
		if type == "desk":
			check(articulated._joints[id] is SliderJoint3D, "drawer uses slider")
			child.apply_central_impulse(articulated.global_basis * Vector3(1, 1, -4))
			child.apply_torque_impulse(Vector3(0.2, 0.2, 0.2))
		elif type == "chair":
			articulated.apply_torque_impulse(Vector3.UP * 0.8)
		else:
			child.apply_torque_impulse(articulated.global_basis * spec.axis * (-0.4 if type == "toilet" else 0.8))
		for step in range(180):
			if step == 90 and type == "desk":
				child.apply_central_impulse(articulated.global_basis * Vector3(0, 0, 4))
			await ticks(1)
			var relative := articulated.global_transform.affine_inverse() * child.global_transform
			var rotation := relative.basis.get_rotation_quaternion()
			if rotation.w < 0:
				rotation = -rotation
			var rotation_vector := rotation.get_axis() * rotation.get_angle()
			var displacement: Vector3 = relative * spec.anchor - spec.anchor
			if type == "desk":
				var travel: float = displacement.dot(spec.axis)
				max_motion = maxf(max_motion, travel)
				check(travel >= -0.02 and travel <= 0.22, "drawer stays within both rail stops (2cm transient solver tolerance): %.4f" % travel)
				if step in [89, 179]:
					check(travel >= -0.003 and travel <= 0.203 and child.linear_velocity.distance_to(articulated.linear_velocity) < 0.02, "drawer settles inside rail without drift: %.4f" % travel)
				check((displacement - spec.axis * travel).length() < 0.015 and rotation_vector.length() < 0.05, "drawer locks lateral and angular axes")
			else:
				var angle: float = rotation_vector.dot(spec.axis)
				max_motion = maxf(max_motion, absf(angle))
				check(angle >= spec.limits.x - 0.15 and angle <= spec.limits.y + 0.15, type + " signed hinge limits")
				check((rotation_vector - spec.axis * angle).length() < 0.1 and displacement.length() < 0.02, type + " hinge locks other axes and anchor")
		check(max_motion > (0.15 if type == "desk" else 0.05), type + " impulse produces real relative motion: %.4f" % max_motion)
		if type == "chair":
			check(child.global_basis.y.dot(Vector3.UP) > 0.98 and articulated.global_basis.y.dot(Vector3.UP) > 0.98, "swivel preserves upright base and upper posture")
		check(articulated.component_world_transform(id) == child.global_transform, "detach pose follows child")
		var saved := articulated.capture_physics()
		check(saved.has_all(["t", "v", "w", "sleep", "joints"]) and saved.joints.has(id), "physics packet API")
		var replica := prop(type, Vector3(65, 4, 0), false)
		replica.apply_physics(saved, true)
		await ticks(2)
		check(replica.freeze and replica._bodies[id].freeze and replica.component_world_transform(id).is_equal_approx(saved.joints[id].t), type + " frozen client retains joint pose")
		replica.free()
		saved = articulated.capture_physics()
		var retained := articulated.remaining_parts.duplicate()
		for other_id in retained:
			if other_id != id:
				retained.remove_at(retained.find(other_id))
				break
		articulated.set_parts(retained)
		child = articulated._bodies[id]
		check(child.global_transform.is_equal_approx(saved.joints[id].t), "partial rebuild preserves articulated world pose")
		var ids := articulated.remaining_parts.duplicate()
		ids.remove_at(ids.find(id))
		articulated.set_parts(ids)
		check(not is_instance_valid(child) and articulated._joints.is_empty() and articulated.remaining_parts == ids, "removal deletes child and joint immediately, preserving IDs")
		articulated.reset_home(Transform3D(Basis.IDENTITY, Vector3(articulated.position.x, 2, 0)), Catalog.component_ids(type))
		check(articulated.linear_velocity == Vector3.ZERO and articulated.angular_velocity == Vector3.ZERO, "round reset velocities")
		for reset_child: RigidBody3D in articulated._bodies.values():
			check(reset_child.global_transform == articulated.global_transform, "reset restores child assembly pose")
		check(articulated.remaining_parts == Catalog.component_ids(type), "reset restores canonical IDs")
		articulated.set_parts(PackedStringArray())
		check(articulated._bodies.is_empty() and articulated._joints.is_empty() and articulated._shapes.is_empty(), "depletion removes every shape and constraint")
	partial.set_parts(PackedStringArray())
	check(not partial.visible and partial.freeze and partial._shapes.is_empty(), "depletion has no ghost geometry")
	held.available = false
	check(not held.visible and held.freeze and held.collision_layer == 0, "removed body hidden and frozen")
	# Isolated non-overlapping startup population; map placement is main's responsibility.
	var population: Array[RumblePickup] = []
	var floor_kinds := Array(Catalog.kinds()).filter(func(kind: String) -> bool: return kind not in Catalog.MOUNTED)
	for i in range(277):
		population.append(prop(floor_kinds[i % floor_kinds.size()], Vector3(-70 + (i % 28) * 3, 0.02, 10 + (i / 28) * 3)))
	await ticks(360)
	var asleep := 0
	for body in population:
		check(body._bodies.size() <= 1 and not body.freeze, "dynamic body budget")
		var children_asleep := true
		for child: RigidBody3D in body._bodies.values():
			children_asleep = children_asleep and child.sleeping
		if body.sleeping and children_asleep:
			asleep += 1
	check(asleep == 277, "277 floor assemblies sleep: %d" % asleep)
	print("PHYSICAL FURNITURE: %s (%d failures; %d/277 sleeping)" % ["PASS" if failures == 0 else "FAIL", failures, asleep])
	world.free()
	quit(0 if failures == 0 else 1)
