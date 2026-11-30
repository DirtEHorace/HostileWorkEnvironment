extends SceneTree
## Isolated authored-map integration, independent of the game coordinator.

const Arena = preload("res://remake/office_arena.gd")
const Pickup = preload("res://remake/rumble_pickup.gd")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var world := Node3D.new()
	root.add_child(world)
	current_scene = world
	var arena := Arena.new()
	world.add_child(arena)
	var props: Array[StaticBody3D] = []
	for index in arena.pickup_spawns.size():
		var entry: Dictionary = arena.pickup_spawns[index]
		var prop := Pickup.new()
		prop.pickup_id = index
		prop.kind = entry.kind
		prop.position = entry.position
		prop.rotation.y = entry.yaw
		prop.home_position = entry.position
		prop.support_id = entry.get("support_id", -1)
		world.add_child(prop)
		arena.track_pickup(prop)
		props.append(prop)
	var deadline := Time.get_ticks_msec() + 30000
	while not arena.navigation_ready and Time.get_ticks_msec() < deadline:
		await physics_frame
	await physics_frame
	var valid: bool = arena.navigation_ready and arena.validate_navigation()
	var space := world.get_world_3d().direct_space_state
	var capsule := CapsuleShape3D.new()
	capsule.radius = Arena.ACTOR_RADIUS
	capsule.height = Arena.ACTOR_HEIGHT
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = capsule
	query.collision_mask = 1 | 4
	query.margin = 0.002
	var edges := 0
	for id in arena._graph.get_point_ids():
		var point: Vector3 = arena._graph.get_point_position(id)
		query.transform.origin = point + Vector3.UP * (Arena.ACTOR_HEIGHT * 0.5 + 0.06)
		query.motion = Vector3.ZERO
		if not space.intersect_shape(query, 1).is_empty():
			push_error("Live capsule node blocked at %s" % point)
			valid = false
		for neighbor in arena._graph.get_point_connections(id):
			if neighbor <= id:
				continue
			query.motion = arena._graph.get_point_position(neighbor) - point
			edges += 1
			if space.cast_motion(query)[0] < 0.999:
				push_error("Live capsule edge blocked: %s -> %s" % [point, point + query.motion])
				valid = false
	var approaches := 0
	var supports := 0
	for prop in props:
		if prop.support_id >= 0:
			supports += 1
			if prop.support_id != int(arena.pickup_spawns[prop.pickup_id].support_id):
				valid = false
		var reachable := false
		for id in arena._graph.get_point_ids():
			var point: Vector3 = arena._graph.get_point_position(id)
			var eye := point + Vector3.UP * 1.3
			if absf(point.y - prop.position.y) > 1.3 or eye.distance_to(prop.interaction_point()) > 2.5:
				continue
			var ray := PhysicsRayQueryParameters3D.create(eye, prop.interaction_point(), 1 | 4)
			var hit := space.intersect_ray(ray)
			if not hit.is_empty() and hit.collider == prop:
				reachable = true
				approaches += 1
				break
		if not reachable:
			push_error("No live pickup approach: %d %s" % [prop.pickup_id, prop.kind])
			valid = false
	# Every named room and both circulation bands need a connected approach.
	for floor_y in [0.0, Arena.SECOND_FLOOR_Y]:
		for point in [Vector3(-18.5, floor_y, -12), Vector3(-6.2, floor_y, -12), Vector3(6.2, floor_y, -12), Vector3(18.5, floor_y, -12), Vector3(-19, floor_y, 4), Vector3(19, floor_y, 4), Vector3(-19, floor_y, 9), Vector3(19, floor_y, 10), Vector3(0, floor_y, 9), Vector3(0, floor_y, -8), Vector3(0, floor_y, 0)]:
			var route: PackedVector3Array = arena.get_route(arena.spawn_points[0], point)
			if route.is_empty() or route[-1].distance_to(point) > 0.05:
				push_error("No room approach: %s at %s" % [arena.room_name(point), point])
				valid = false
			for step in range(route.size() - 1):
				query.transform.origin = route[step] + Vector3.UP * (Arena.ACTOR_HEIGHT * 0.5 + 0.06)
				query.motion = route[step + 1] - route[step]
				if space.cast_motion(query)[0] < 0.999:
					push_error("Room route intersects live furnishing: %s" % arena.room_name(point))
					valid = false
	# Simulate main removing/moving the desk and its supported tabletop stack.
	# A bot knocked into the old footprint must reconnect to the existing graph.
	var desk: RumblePickup = props[0]
	var desk_home: Vector3 = desk.global_position
	var workstation: Array[StaticBody3D] = [desk]
	for prop in props:
		if prop.support_id == desk.pickup_id:
			workstation.append(prop)
	for state in ["removed", "moved", "restored"]:
		for prop in workstation:
			prop.set_available(state != "removed")
			prop.global_position = prop.home_position + (Vector3(3, 0, 0) if state == "moved" else Vector3.ZERO)
		await physics_frame
		await physics_frame
		var from: Vector3 = desk_home if state != "restored" else desk_home + Vector3(-2, 0, 0)
		var target: Vector3 = Vector3(desk_home.x, desk_home.y, -10) if state != "restored" else desk_home + Vector3(2, 0, 0)
		var route: PackedVector3Array = arena.get_route(from, target)
		if route.is_empty() or route[-1].distance_to(target) > 0.05:
			push_error("Desk footprint regression: no route after %s" % state)
			valid = false
		if state == "restored" and arena._clear(desk_home, desk_home):
			push_error("Restored desk lost its navigation reservation")
			valid = false
		for step in range(route.size() - 1):
			query.transform.origin = route[step] + Vector3.UP * (Arena.ACTOR_HEIGHT * 0.5 + 0.06)
			query.motion = route[step + 1] - route[step]
			if not space.intersect_shape(query, 1).is_empty() or space.cast_motion(query)[0] < 0.999:
				push_error("Desk footprint regression: %s route cuts live collision" % state)
				valid = false
	# Picking up any assembly must remove its collider and attached shadow;
	# the arena must not leave a second baked furniture body underneath it.
	for prop in props:
		prop.set_available(false)
	await physics_frame
	await physics_frame
	for prop in props:
		if prop.collision_layer != 0 or not prop._shape.disabled or prop._shadow.is_visible_in_tree() or prop._model.is_visible_in_tree():
			push_error("Pickup left collision/art behind: %d %s" % [prop.pickup_id, prop.kind])
			valid = false
		var overlap := PhysicsShapeQueryParameters3D.new()
		overlap.shape = prop._shape.shape
		overlap.transform = prop.global_transform * prop._shape.transform
		overlap.transform.basis = overlap.transform.basis.scaled(Vector3.ONE * 0.98)
		overlap.collision_mask = 1 | 4
		if not space.intersect_shape(overlap, 1).is_empty():
			push_error("Pickup left a phantom body: %d %s" % [prop.pickup_id, prop.kind])
			valid = false
	print("COMPONENT ARENA %s pickups=%d approaches=%d supports=%d nodes=%d edges=%d rooms=22 stairs=2 removal_checks=%d vacancy_checks=3" % ["PASS" if valid else "FAIL", props.size(), approaches, supports, arena._graph.get_point_count(), edges, props.size()])
	world.queue_free()
	await process_frame
	await process_frame
	quit(0 if valid else 1)
