extends SceneTree

const Projectile = preload("res://remake/rumble_projectile.gd")
const Catalog = preload("res://remake/weapon_catalog.gd")

var failures := 0
var world: Node3D
var shots: Array[RumbleProjectile] = []
var contacts: Array[Dictionary] = []


func _initialize() -> void:
	_run.call_deferred()


func check(value: bool, message: String) -> void:
	if not value:
		failures += 1
		push_error("Rigid projectiles: " + message)


func frames(count: int) -> void:
	for index in count:
		await physics_frame
		for shot in shots:
			if is_instance_valid(shot):
				shot.simulate(1.0 / Engine.physics_ticks_per_second)
		await process_frame


func body(at: Vector3, size: Vector3) -> StaticBody3D:
	var result := StaticBody3D.new()
	result.position = at
	var collision := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	collision.shape = box
	result.add_child(collision)
	world.add_child(result)
	return result


func shot(at: Vector3, motion: Vector3, enabled: bool = true) -> RumbleProjectile:
	var result := Projectile.new()
	result.kind = "chair"
	result.component_id = Catalog.component_ids("chair")[0]
	result.position = at
	result.velocity = motion
	result.simulation_enabled = enabled
	check(result.linear_velocity == motion, "velocity setter works before add_child")
	world.add_child(result)
	shots.append(result)
	result.contacted.connect(func(projectile, collider, point, normal):
		contacts.append({"shot": projectile, "body": collider, "point": point, "normal": normal}))
	return result


func _run() -> void:
	world = Node3D.new()
	root.add_child(world)
	for kind in Catalog.kinds():
		for id in Catalog.component_ids(kind):
			var component := Projectile.new()
			component.kind = kind
			component.component_id = id
			component.simulation_enabled = false
			world.add_child(component)
			var entries := Catalog.physics_shapes(kind, PackedStringArray([id]))
			var bounds: AABB = Catalog.component(kind, id)["bounds"]
			var index := 0
			for child in component.get_children():
				if child is CollisionShape3D:
					var expected: Transform3D = entries[index]["transform"]
					expected.origin -= bounds.get_center()
					check(child.transform.is_equal_approx(expected), "centered assembly collision " + kind + "/" + id)
					check(child.shape != entries[index]["shape"], "cached catalog shapes never mutated")
					index += 1
			check(index == entries.size() and index > 0, "compound shapes attached " + kind + "/" + id)
			var expected_model := Catalog.make_component_model(kind, id, true)
			for mesh_index in expected_model.get_child_count():
				check(component._model.get_child(mesh_index).transform.is_equal_approx(expected_model.get_child(mesh_index).transform),
					"centered real-scale model " + kind + "/" + id)
			expected_model.free()
			component.free()
	var wall := body(Vector3.ZERO, Vector3(12, 12, 0.04))
	var floor_body := body(Vector3(0, -4, 0), Vector3(100, 0.2, 100))
	await frames(2)
	var fast := shot(Vector3(0, 0, 4), Vector3(0, 0, -30))
	fast.gravity_scale = 0.0
	check(fast.continuous_cd and fast.life == 25.0, "CCD and bounded debris lifetime defaults")
	var launch_pose := fast.transform
	fast.simulate(0.01)
	check(fast.transform == launch_pose, "simulate never integrates transforms")
	check(is_equal_approx(fast.mass, Catalog.component(fast.kind, fast.component_id)["mass"]), "catalog component mass")
	await frames(20)
	var wall_contacts := 0
	for contact in contacts:
		if contact.shot == fast and contact.body == wall:
			wall_contacts += 1
			check(absf(contact.point.z) < 0.2, "actual wall contact point")
			check(contact.normal.z > 0.9, "actual wall contact normal")
	check(wall_contacts == 1, "thin 0.04 wall at speed 30 delivers once")
	check(fast.position.z > 0.0 and fast.velocity.z > 0.0, "engine CCD and restitution bounce")
	check(not fast.freeze and fast.simulation_enabled, "hit preserves simulated debris")
	check(fast.impact_velocity.z < 0.0, "incoming velocity survives bounce")
	fast.free()

	var spinning := shot(Vector3(10, 8, 0), Vector3.ZERO)
	spinning.angular_velocity = Vector3(2, 3, 1)
	var initial_basis := spinning.basis
	await frames(12)
	check(not spinning.basis.is_equal_approx(initial_basis), "engine angular rotation")
	check(spinning.position.y < 8 and spinning.velocity.y < 0, "engine gravity")
	spinning.free()

	var owned := shot(Vector3(0, 0, 4), Vector3(0, 0, -30))
	owned.gravity_scale = 0.0
	owned.owner_body = wall
	owned.arm(7, [wall.get_rid()])
	owned.record_hit(42)
	check(owned.has_hit(42) and not owned.has_hit(43), "victim hit record")
	await frames(10)
	for contact in contacts:
		check(contact.shot != owned, "owner collision exceptions suppress own contacts")
	await frames(12)
	check(owned.get_collision_exceptions().is_empty(), "owner exception released after travel and grace time")
	var old_position := owned.position
	owned.deflect(8, Vector3.BACK, [])
	check(owned.position == old_position and owned.velocity.length() <= 30.0, "deflection bounded without teleport")
	check(owned.armed and not owned.has_hit(42) and owned.owner_id == 8, "new throw clears victims and re-arms")
	check(owned.owner_body == null, "deflection discards stale owner reference")
	await frames(20)
	var rethrow_contacts := 0
	for contact in contacts:
		if contact.shot == owned and contact.body == wall:
			rethrow_contacts += 1
	check(rethrow_contacts == 1, "new owner can hit previous owner once")
	owned.free()

	var resting := shot(Vector3(12, -2, 0), Vector3.ZERO)
	await frames(300)
	check(not resting.armed and not resting.get_meta("armed"), "rest/sleep permanently disarms")
	check(not resting.freeze, "rest remains physical and recoverable")
	contacts.clear()
	resting.apply_central_impulse(Vector3(1, 1, 0) * resting.mass)
	await frames(45)
	check(not resting.armed and contacts.is_empty(), "waking debris cannot hit again")
	resting.free()

	var client := shot(Vector3(20, 10, 0), Vector3(0, -30, 0), false)
	var initial := client.transform
	await frames(30)
	check(client.freeze and client.gravity_scale == 0 and client.transform == initial, "client never simulates motion")
	check(client.life == 25.0, "client lifecycle untouched")
	var snapshot := {"t": Transform3D(Basis.from_euler(Vector3(0.2, 0.3, 0.4)), Vector3(22, 5, 1)),
		"v": Vector3(1, 2, 3), "w": Vector3(3, 2, 1), "sleep": true, "armed": false}
	client.apply_physics(snapshot, true)
	check(client.capture_physics() == snapshot, "snapshot pose, velocities, sleep, armed roundtrip")
	snapshot["t"].origin += Vector3.RIGHT
	client.apply_physics(snapshot)
	await frames(30)
	check(client.position.distance_to(snapshot["t"].origin) < 0.05, "client snapshot interpolation")
	client.free()

	var timed := shot(Vector3(30, 10, 0), Vector3.ZERO)
	var expirations: Array = []
	timed.expired.connect(func(_projectile): expirations.append(true))
	timed.life = 0.02
	await frames(5)
	check(expirations.size() == 1 and not timed.armed, "expiration emitted once")
	timed.free()
	floor_body.free()
	world.free()
	print("RIGID PROJECTILES: %d failures" % failures)
	quit(0 if failures == 0 else 1)
