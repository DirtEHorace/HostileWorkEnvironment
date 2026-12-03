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
			var arms: AABB = actor._view.global_transform * actor._arm_bounds
			if not actor._view.visible or arms.position.z < -0.34:
				push_error("Throwing arms disappear or extend through a close wall")
				quit(1)
				return
	close_wall.free()
	await physics_frame
	await physics_frame
	actor._process(0.016)
	if not actor._view.visible:
		push_error("First-person arms did not return in clear space")
		quit(1)
		return
	print("CAMERA CLEARANCE: thin wall occludes marker head-on and at both angles")
	quit()
