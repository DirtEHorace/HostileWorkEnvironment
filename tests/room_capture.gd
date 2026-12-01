extends SceneTree
## DISPLAY=:1 godot --path . --rendering-method gl_compatibility --script tests/room_capture.gd

const Arena = preload("res://remake/office_arena.gd")
const Pickup = preload("res://remake/rumble_pickup.gd")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	create_timer(60.0).timeout.connect(func() -> void: quit(1))
	root.content_scale_size = Vector2i(1280, 720)
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
	root.mode = Window.MODE_WINDOWED
	root.unresizable = true
	root.min_size = Vector2i(1280, 720)
	root.max_size = Vector2i(1280, 720)
	root.size = Vector2i(1280, 720)
	var world := Node3D.new()
	root.add_child(world)
	current_scene = world
	var arena := Arena.new()
	world.add_child(arena)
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
	var camera := Camera3D.new()
	camera.fov = 80
	camera.near = 0.05
	world.add_child(camera)
	camera.make_current()
	var views := {
		"restroom": [Vector3(15, 2.5, 10.5), Vector3(21, 1, 15.5)],
		"cafe": [Vector3(-14.6, 2.5, 8.8), Vector3(-19, 1, 14)],
		"break": [Vector3(-4.3, 1.8, 18.9), Vector3(0, 1.6, 25)],
		"conference": [Vector3(-14.4, 2.5, 4.2), Vector3(-19, 1, -1.5)],
		"upper-lounge": [Vector3(6, 6.2, 9), Vector3(0, 4.6, 14)],
		"toilet": [Vector3(20.5, 1.5, 14), Vector3(20.4, 0.5, 16.7)],
		"workstation": [Vector3(-6.5, 1.7, 1), Vector3(-8.4, 0.9, -1.5)],
	}
	if "--departments" in OS.get_cmdline_user_args():
		views.clear()
		var titles := ["strategy", "design", "sales", "synergy"]
		var centers := [-18.5, -6.2, 6.2, 18.5]
		for i in range(4):
			views[titles[i]] = [Vector3(centers[i] + 2.2, 5.9, -11), Vector3(centers[i], 5.2, -16)]
	for title: String in views:
		camera.position = views[title][0]
		camera.look_at(views[title][1])
		for frame in range(8):
			await process_frame
		await RenderingServer.frame_post_draw
		var path := "/tmp/opencode/component-room-%s.png" % title
		if root.get_texture().get_image().save_png(path) != OK:
			push_error("Room capture failed: " + path)
			quit(1)
			return
		print("ROOM CAPTURE ", path)
	world.queue_free()
	await process_frame
	await process_frame
	quit()
