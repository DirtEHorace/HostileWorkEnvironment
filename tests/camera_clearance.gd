extends SceneTree
## Run with a display: godot --rendering-method gl_compatibility --script tests/camera_clearance.gd

const Actor = preload("res://remake/rumble_actor.gd")


func _initialize() -> void:
	run.call_deferred()


func panel(z: float, size: Vector3, color: Color) -> StaticBody3D:
	var body := StaticBody3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	var collision := CollisionShape3D.new()
	collision.shape = shape
	body.add_child(collision)
	var art := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = color
	mesh.material = material
	art.mesh = mesh
	body.add_child(art)
	root.add_child(body)
	body.position.z = z
	return body


func arm_points(arm: Dictionary) -> Array[Vector3]:
	return [arm.upper.global_transform * (Vector3.DOWN * 0.5), arm.upper.global_transform * (Vector3.UP * 0.5),
		arm.lower.global_transform * (Vector3.DOWN * 0.5), arm.lower.global_transform * (Vector3.UP * 0.5),
		arm.cuff.global_transform * (Vector3.DOWN * 0.5), arm.cuff.global_transform * (Vector3.UP * 0.5), arm.hand.global_position]


func connected(points: Array[Vector3]) -> bool:
	return points[1].distance_to(points[2]) < 0.002 and points[3].distance_to(points[4]) < 0.002 and points[5].distance_to(points[6]) < 0.002


func run() -> void:
	root.size = Vector2i(640, 360)
	panel(-1, Vector3(14, 12, 0.1), Color.GREEN)
	panel(-2, Vector3(24, 20, 0.1), Color.RED)
	var actor := Actor.new()
	actor.is_local = true
	actor.simulation_enabled = false
	root.add_child(actor)
	actor.reset_at(Vector3.ZERO)
	await physics_frame
	await physics_frame
	var rig := actor.capture_physics()
	rig[2][0].origin.z = -1.45
	# Force a correction that puts the *head* across a thin wall.
	actor.apply_physics(rig, true)
	for yaw: float in [0.0, -0.6, 0.6]:
		actor.simulate(0.016, {"move": Vector2.UP, "sprint": true, "yaw": yaw})
		await process_frame
		await RenderingServer.frame_post_draw
		var image := root.get_texture().get_image()
		for x: float in [0.1, 0.5, 0.9]:
			var pixel := image.get_pixel(int(image.get_width() * x), int(image.get_height() * 0.38))
			if pixel.g < 0.5 or pixel.r > 0.3:
				push_error("Near wall did not occlude marker: %s at yaw %s" % [pixel, yaw])
				quit(1)
				return
	actor.reset_at(Vector3.ZERO)
	actor.simulate(0.016, {"yaw": 0.0})
	var close_wall := panel(-0.38, Vector3(4, 4, 0.08), Color.GREEN)
	await physics_frame
	await physics_frame
	for attempt in range(2):
		actor.animate_action("fire")
		for dt: float in [0.016, 0.056, 0.12]:
			actor._process(dt)
			for arm in actor._view_arms:
				var points := arm_points(arm)
				if not actor._view.visible or not connected(points) or points[6].z - 0.095 < -0.34:
					push_error("Throwing arms detach, disappear, or extend through a close wall")
					quit(1)
					return
	actor.reset_at(Vector3.ZERO)
	close_wall.free()
	await physics_frame
	await physics_frame
	actor._process(0.016)
	var resting := [arm_points(actor._view_arms[0]), arm_points(actor._view_arms[1])]
	for index in 2:
		var side := -1.0 if index == 0 else 1.0
		var flank := panel(0.0, Vector3(0.08, 4, 4), Color.GREEN)
		flank.position.x = side * 0.465
		await physics_frame
		await physics_frame
		actor.simulate(0.016, {"move": Vector2(side, 0.0)})
		actor._process(0.016)
		var blocked := arm_points(actor._view_arms[index])
		var free_arm := arm_points(actor._view_arms[1 - index])
		if not connected(blocked) or blocked[0].distance_to(resting[index][0]) > 0.005:
			push_error("Side contact disconnected or displaced the shoulder")
			quit(1)
			return
		if blocked[1].x * side + 0.09 > 0.425 or free_arm[6].distance_to(resting[1 - index][6]) > 0.005:
			push_error("Side contact clipped the blocked arm or displaced the free arm")
			quit(1)
			return
		flank.free()
		await physics_frame
		await physics_frame
	print("CAMERA CLEARANCE: thin walls occlude correctly and arms stay linked on front and side contact")
	quit()
