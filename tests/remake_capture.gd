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
	game.ui.set_connecting(true)
	if not game.ui._cancel.has_focus() or game.ui.name_input.editable:
		push_error("Connection state did not move focus to Cancel")
		quit(1)
		return
	game.ui.set_connecting(false)
	game.ui.settings_requested.emit()
	if not game.menu._first_setting.has_focus():
		push_error("Settings did not focus its first slider")
		quit(1)
		return
	game.menu.close_menu()
	preload("res://tests/match_fixture.gd").stage(game)
	game.phase = "running"
	game.remaining = 240.0
	var actor: Node3D = game.actors[1]
	game._release_hold(1)
	var pos := Vector3(-7.55, 0.04, -12.84)
	var direction := (Vector3(-6.2, 0.83, -15) -pos -Vector3.UP*1.53).normalized()
	game.local_yaw = atan2(-direction.x, -direction.z)
	game.local_pitch = asin(direction.y)
	actor.set_pose(pos, game.local_yaw, game.local_pitch)
	game.menu.close_menu()
	await create_timer(0.25).timeout
	var desk: RumblePickup
	for prop: RumblePickup in game.pickups.values():
		if prop.kind == "desk" and prop.home_position.distance_to(Vector3(-6.2,0,-15)) < 0.1:
			desk = prop
			break
	game.perform_action(1, "pickup", {"id": desk.pickup_id})
	if desk.holder_id != 1:
		push_error("Accounts desk was not picked up")
		quit(1)
		return
	await create_timer(0.32).timeout
	game._update_local_ui(0.0)
	await _capture("gameplay")
	game.perform_action(1, "charge")
	game.perform_action(1, "fire")
	if "drawer_0" in desk.remaining_parts:
		push_error("Accounts desk did not release its drawer")
		quit(1)
		return
	game._update_local_ui(0.0)
	await _capture("throw", 1)
	if game.ui._diagram.remaining != desk.remaining_parts or game.ui._diagram.kind != "desk":
		push_error("Equipment drawing does not match the held desk after the throw")
		quit(1)
		return
	game._release_hold(1)
	game.set_physics_process(false)
	game.set_process(false)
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


func _capture(view: String, frames := 8) -> void:
	for frame in frames:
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
