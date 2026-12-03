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
	var spitballs: int = kit.SPITBALLS
	toward = kit.items[spitballs].global_position + Vector3.UP * 0.035 - view.eye.global_position
	view.yaw = atan2(-toward.x, -toward.z)
	view.pitch = asin(toward.normalized().y)
	view.update_eye(0.0)
	root.push_input(interact, true)
	check(kit.modes[spitballs] == kit.IN_HAND, "Interact equips the spitballs from the desk")
	root.push_input(attack, true)
	check(kit.modes[spitballs] == kit.IN_FLIGHT and game.projectiles.is_empty(), "Attack shoots a harmless spitball")
	var impacts: int = kit.impacts
	kit.items[spitballs].global_position = head + Vector3.RIGHT * 0.30
	kit.speeds[spitballs] = Vector3.LEFT * 24.0
	kit.step(0.025, game.actors[1], game.actors)
	check(kit.impacts > impacts and kit.modes[spitballs] == kit.ON_DESK and victim.health == 100,
		"spitballs register an impact and return to the desk without damage")
	Input.action_release("jump")
	game._process(game.remaining)
	check(game.desk_kits.is_empty() and not is_instance_valid(kit), "buzzer removes even airborne stationery")
	check(game.actors[1].camera.is_current() and not view.screen.visible and not ui.desktop.visible, "round end restores gameplay camera and removes desktop")
	game.leave_session()
	game.queue_free()
	await process_frame
	print("WORKSTATION: ", "PASS" if failures == 0 else "FAIL")
	quit(int(failures != 0))
