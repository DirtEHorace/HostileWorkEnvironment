extends SceneTree
## Finite rendered inspection: run with DISPLAY=:1 and gl_compatibility.

var game: Node3D
var suffix := ""


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	create_timer(60.0).timeout.connect(func() -> void: quit(1))
	if "--compact" in OS.get_cmdline_user_args():
		root.content_scale_size = Vector2i(800, 600)
		suffix = "-800x600"
	game = load("res://remake/Rumble.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	root.mode = Window.MODE_WINDOWED
	var capture_size := Vector2i(800, 600) if not suffix.is_empty() else Vector2i(1280, 720)
	root.unresizable = true
	root.min_size = capture_size
	root.max_size = capture_size
	root.size = capture_size
	# Render at the requested canvas resolution even under a tiling window manager.
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
	await _capture("lobby")
	preload("res://tests/match_fixture.gd").stage(game)
	game.phase = "running"
	game.remaining = 240.0
	game.set_physics_process(false)
	game.set_process(false)
	var actor: Node3D = game.actors[1]
	actor.set_pose(Vector3(-5, 0, 9), -0.35, 0.0)
	game.local_yaw = -0.35
	game.local_pitch = 0.0
	game._update_local_ui(0.0)
	await _capture("gameplay")
	actor.set_pose(Vector3(-2, 3.6, 7), -0.15, -0.12)
	game._update_local_ui(0.0)
	await _capture("upper")
	game.ui.set_scoreboard(game.standings(), true)
	await _capture("standings")
	game.ui.show_results(game.standings(), "PERFORMANCE REVIEW", 12.0)
	await _capture("results")
	game.leave_session()
	await create_timer(0.1).timeout
	game.queue_free()
	await process_frame
	await process_frame
	quit()


func _capture(view: String) -> void:
	for frame in 8:
		await process_frame
		if game.menu.is_open:
			game.menu.close_menu()
	await RenderingServer.frame_post_draw
	var path := "/tmp/opencode/remake-" + view + suffix + ".png"
	var error := root.get_texture().get_image().save_png(path)
	if error != OK:
		push_error("Capture failed: " + path)
		quit(1)
	print("CAPTURE ", path, " canvas=", game.ui._root.size, " image=", root.get_texture().get_size())
