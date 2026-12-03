extends SceneTree
## Drive the monitor from window coordinates rather than invoking UI button signals.

var game: Node
var failures := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func capture(label: String) -> void:
	if "--capture-workstation" in OS.get_cmdline_user_args():
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("/tmp/opencode/workstation-%s.png" % label)


func click(control: Control) -> void:
	var view = game.desk_view
	var uv := control.get_global_rect().get_center() / Vector2(game.ui.crt.size)
	var point: Vector3 = view.screen.to_global(Vector3((uv.x - 0.5) * 0.50, (0.5 - uv.y) * 0.35, 0))
	var pos: Vector2 = view.eye.unproject_position(point)
	var motion := InputEventMouseMotion.new()
	motion.position = pos
	root.push_input(motion, true)
	for down in [true, false]:
		var event := InputEventMouseButton.new()
		event.position = pos
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = down
		root.push_input(event, true)


func run() -> void:
	game = load("res://remake/Rumble.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	root.focus_exited.disconnect(game.menu._on_focus_lost)
	await physics_frame
	preload("res://tests/match_fixture.gd").stage(game)
	root.mode = Window.MODE_WINDOWED
	root.size = Vector2i(1280, 720)
	game.menu.close_menu()
	for frame in 8:
		await process_frame
	var ui = game.ui
	var view = game.desk_view
	check(view.eye.is_current() and not view.focused and ui._chat.visible, "seated free look starts on Slacquer")
	check(ui.desktop.get_viewport() == ui.crt and view.screen.get_parent().kind == "monitor", "desktop belongs to the CRT, not the HUD")
	await capture("seated")
	var original: Vector3 = view.eye.position
	var old_yaw: float = view.yaw
	var look := InputEventMouseMotion.new()
	var neighbor: Vector3 = game.actors[-1].position + Vector3.UP * 1.3
	var toward := neighbor - view.eye.position as Vector3
	var neighbor_yaw := atan2(-toward.x, -toward.z)
	look.relative = Vector2(angle_difference(neighbor_yaw, view.yaw) / game.menu.mouse_sensitivity, 0)
	root.push_input(look, true)
	check(not is_equal_approx(old_yaw, view.yaw) and view.eye.position == original, "look rotates from a fixed chair")
	await capture("around")
	toward = view.screen.global_position - view.eye.position
	var target_yaw := atan2(-toward.x, -toward.z)
	var target_pitch := asin(toward.normalized().y)
	look.relative = Vector2(angle_difference(target_yaw, view.yaw), view.pitch - target_pitch) / game.menu.mouse_sensitivity
	root.push_input(look, true)
	var interact := InputEventAction.new()
	interact.action = "interact"
	interact.pressed = true
	root.push_input(interact, true)
	check(view.focused and ui.crt.gui_get_focus_owner() == ui._composer, "interact focuses the computer and composer")
	game.desk_message(game.round_number, "09:41", "Pat from Payroll", "Has anyone approved the meeting about meeting approvals?")
	await process_frame
	await capture("slacquer")
	click(ui._shop_tab)
	await process_frame
	check(ui._shop.visible, "projected pointer opens Powerups")
	click(ui._buy_buttons["chair"])
	await process_frame
	check(game.uses_alt(1, "chair"), "projected purchase reaches authority")
	click(ui._buy_buttons["table"])
	await process_frame
	await process_frame
	check(game.uses_alt(1, "table") and ui._buy_buttons["desk"].disabled and not ui._buy_buttons["chair"].disabled, "last row is reachable and refunds remain available at zero balance")
	await capture("powerups")
	click(ui._buy_buttons["chair"])
	await process_frame
	await process_frame
	check(not game.uses_alt(1, "chair") and not ui._buy_buttons["desk"].disabled, "refund restores purchasing power in the form")
	click(ui._chat_tab)
	await process_frame
	for letter in "draft":
		var key := InputEventKey.new()
		key.keycode = letter.to_upper().unicode_at(0)
		key.unicode = letter.unicode_at(0)
		key.pressed = true
		root.push_input(key, true)
	var back := InputEventAction.new()
	back.action = "ui_cancel"
	back.pressed = true
	root.push_input(back, true)
	check(not view.focused and not game.menu.is_open and ui._composer.text == "draft", "Back preserves draft and returns to looking around")
	var kit = game.desk_kits[1]
	view.looking_ahead = false
	toward = kit.items[1].position + Vector3.UP * 0.035 - view.eye.global_position
	view.yaw = atan2(-toward.x, -toward.z)
	view.pitch = asin(toward.normalized().y)
	view.update_eye(0.0)
	root.push_input(interact, true)
	check(kit.modes[1] == kit.IN_HAND, "looking at stapler and pressing Interact picks it up")
	Input.action_press("jump")
	view.yaw = -PI / 2
	view.pitch = 0.08
	for frame in 21:
		await physics_frame
	check(view.eye.position.y > view.chair_eye.y + 0.28 and kit.rise > 0.28, "hold Jump peeks above the 1.4 m partition")
	check(game.actors[1]._rig.bodies[2].global_basis.z.x < -0.9, "the replicated physical head faces where the seated player looks")
	var attack := InputEventAction.new()
	attack.action = "attack"
	attack.pressed = true
	root.push_input(attack, true)
	check(kit.modes[1] == kit.IN_FLIGHT and game.projectiles.is_empty(), "toss creates a setup prop rather than a combat projectile")
	var victim = game.actors[-1]
	var head: Vector3 = victim._rig.bodies[2].global_position
	kit.items[1].global_position = head + Vector3.RIGHT * 0.30
	kit.speeds[1] = Vector3.LEFT * 9
	kit.step(0.03, game.actors[1], game.actors)
	check(kit.impacts > 0 and kit.speeds[1].x > 0 and victim.health == 100 and victim.velocity.is_zero_approx(), "prank bounces off a coworker without damage or knockback")
	var straw: int = kit.STRAW
	var straw_start: Vector3 = kit.items[straw].global_position
	var straw_end: Vector3 = kit.items[straw].to_global(Vector3.FORWARD * kit.STRAW_LENGTH)
	var desk = game.pickups[game.arena.workstation_desks[game.desk_slots[1]]]
	for end in [straw_start, straw_end]:
		var ray := PhysicsRayQueryParameters3D.create(end + Vector3.UP * 0.025, end + Vector3.DOWN * 0.025, 4)
		var hit: Dictionary = game.get_world_3d().direct_space_state.intersect_ray(ray)
		check(hit.get("collider") == desk and is_equal_approx(end.y - hit.get("position", end).y, kit.STRAW_RADIUS),
			"both ends of the straw rest directly on the desktop")
	toward = straw_start.lerp(straw_end, 0.5) - view.eye.global_position
	view.yaw = atan2(-toward.x, -toward.z)
	view.pitch = asin(toward.normalized().y)
	view.update_eye(0.0)
	root.push_input(interact, true)
	view.update_eye(0.0)
	check(kit.modes[straw] == kit.IN_HAND and is_instance_valid(view.straw_view) and view.straw_view.visible,
		"Interact equips the straw and shows the first-person grip")
	view.yaw = -PI / 2
	view.pitch = 0.08
	view.update_eye(0.0)
	root.push_input(attack, true)
	check(kit.modes[straw] == kit.IN_HAND and kit.pellet.visible and game.projectiles.is_empty(),
		"Attack shoots a separate harmless spitball without dropping the straw")
	check(kit.items[straw].global_transform.is_equal_approx(game.actors[1].desk_straw_pose()),
		"the world straw starts at the seated mouth")
	check(kit.pellet.global_position.is_equal_approx(kit.items[straw].to_global(Vector3.FORWARD * kit.STRAW_LENGTH)),
		"the spitball starts at the open end of the straw")
	var impacts: int = kit.impacts
	kit.pellet.global_position = head + Vector3.RIGHT * 0.30
	kit.pellet_velocity = Vector3.LEFT * 24.0
	kit.step(0.025, game.actors[1], game.actors)
	check(kit.impacts > impacts and kit._stuck_pellets.size() == 1 and not kit.pellet.visible
		and kit.modes[straw] == kit.IN_HAND and victim.health == 100,
		"spitballs stick without damage or unequipping")
	var first = kit._stuck_pellets.front()
	var head_body: RigidBody3D = victim._rig.bodies[2]
	var original_head := head_body.global_transform
	var attached_at: Vector3 = first.surface_position()
	head_body.global_transform = original_head.translated(Vector3.UP * 0.10)
	check(first.surface == head_body and first.surface_position().is_equal_approx(attached_at + Vector3.UP * 0.10),
		"the stuck spitball follows the moving head")
	head_body.global_transform = original_head
	kit.step(0.15, game.actors[1], game.actors)
	root.push_input(attack, true)
	check(kit.pellet.visible, "the same straw can fire again")
	kit.pellet.global_position = straw_start.lerp(straw_end, 0.5) + Vector3.UP * 0.30
	kit.pellet_velocity = Vector3.DOWN * 24.0
	kit.step(0.025, game.actors[1], game.actors)
	check(kit._stuck_pellets.size() == 2 and kit._stuck_pellets.back().surface == desk,
		"another spitball sticks to the desk while the first remains")
	var replica = kit.get_script().new()
	game.add_child(replica)
	replica.build(kit.keyboard, kit.chair, victim, (kit.straw_color + 1) % kit.STRAW_COLORS.size())
	replica.apply(kit.capture(), true)
	check(replica.straw_color == kit.straw_color and replica._straw_mesh.visible
		and replica.capture()[5] == kit.capture()[5],
		"a new observer sees the held straw and both existing impacts")
	kit._step_pellet(first.time_left - 0.05, game.actors)
	check(kit._stuck_pellets.size() == 2, "impacts stay visible until five seconds")
	kit._step_pellet(0.06, game.actors)
	check(kit._stuck_pellets.size() == 1 and not is_instance_valid(first), "the oldest impact expires first")
	replica.apply(kit.capture(), false)
	check(replica._stuck_pellets.size() == 1 and replica.capture()[5] == kit.capture()[5],
		"replicas remove expired impacts")
	replica.free()
	root.push_input(interact, true)
	view.update_eye(0.0)
	check(kit.modes[straw] == kit.ON_DESK and not view.straw_view.visible, "Interact puts the straw back")
	Input.action_release("jump")
	game._process(game.remaining)
	check(game.desk_kits.is_empty() and not is_instance_valid(kit), "buzzer removes even airborne stationery")
	check(game.actors[1].camera.is_current() and not view.screen.visible and not ui.desktop.visible and not is_instance_valid(view.straw_view),
		"round start restores the gameplay camera and removes the setup view")
	game.leave_session()
	game.queue_free()
	await process_frame
	print("WORKSTATION: ", "PASS" if failures == 0 else "FAIL")
	quit(int(failures != 0))
