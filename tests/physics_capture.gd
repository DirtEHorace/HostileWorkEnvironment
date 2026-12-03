extends SceneTree
## DISPLAY=:1 godot --path . --rendering-method forward_plus --audio-driver Dummy --script tests/physics_capture.gd
## Real-time rendered fixtures: only input is disabled, never physics or motors.

const Catalog = preload("res://remake/weapon_catalog.gd")
var game: Node
var actor: Node3D
var checks := 0
var failures := 0
var finishing := false


func _initialize() -> void:
	_run.call_deferred()


func check(value: bool, message: String) -> bool:
	checks += 1
	if not value:
		failures += 1
		push_error("Physics capture: " + message)
	return value


func wait_real(seconds: float) -> void:
	await create_timer(seconds).timeout
	await process_frame


func finish() -> void:
	if finishing:
		return
	finishing = true
	if is_instance_valid(game):
		game.leave_session()
		game.audio.stop_all()
		await wait_real(0.2)
		game.queue_free()
		await process_frame
		await process_frame
	print("PHYSICS CAPTURE: %s (%d checks, %d failures)" % ["PASS" if failures == 0 else "FAIL", checks, failures])
	quit(0 if failures == 0 else 1)


func capture(title: String) -> void:
	game.menu.close_menu()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	game._update_local_ui(0.0)
	await process_frame
	await RenderingServer.frame_post_draw
	var dir := OS.get_environment("PHYSICS_CAPTURE_DIR")
	if dir.is_empty():
		dir = OS.get_temp_dir().path_join("opencode")
	DirAccess.make_dir_recursive_absolute(dir)
	var path := "%s/physics-%s.png" % [dir, title]
	check(root.get_texture().get_image().save_png(path) == OK, "save " + path)
	print("PHYSICS IMAGE ", path)


func acquire(kind: String) -> Node3D:
	game._release_hold(1)
	var candidates: Array = game.pickups.values().filter(func(prop: Node) -> bool: return prop.kind == kind and prop.available and not prop.dynamic_drop)
	for prop: Node3D in candidates:
		for offset: Vector3 in [Vector3(0, 0, 1.7), Vector3(1.7, 0, 0), Vector3(0, 0, -1.7), Vector3(-1.7, 0, 0)]:
			var floor_position := Vector3(prop.global_position.x, 0.05, prop.global_position.z)
			actor.reset_at(floor_position + offset)
			var direction := -offset.normalized()
			game.local_yaw = atan2(-direction.x, -direction.z)
			game.local_pitch = 0.0
			await wait_real(0.15)
			game.perform_action(1, "pickup", {"id": prop.pickup_id})
			if game.held_bodies.get(1, -1) == prop.pickup_id:
				check(prop.holder_id == 1 and prop.freeze, "actual " + kind + " body fixed in grip")
				await wait_real(3.0)
				check(not actor._world_carry.visible and not actor._view_carry.visible, "no fake duplicate " + kind)
				print("PHYSICS HOLD ", kind, " actor=", actor.global_position, " prop=", prop.global_position, " camera=", actor.camera.global_position)
				return prop
	check(false, "reachable authored " + kind + " pickup")
	return null


func _run() -> void:
	create_timer(90.0).timeout.connect(func() -> void:
		check(false, "90 second capture deadline")
		finish())
	root.unfocusable = true
	root.mode = Window.MODE_WINDOWED
	root.size = Vector2i(1280, 720)
	root.content_scale_size = root.size
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
	game = load("res://remake/Rumble.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	if not check(game.has_method("join_game"), "Rumble main compiles"):
		await finish()
		return
	game.set_process_input(false)
	game.set_process_unhandled_input(false)
	game.menu.set_process_input(false)
	if root.focus_exited.is_connected(game.menu._on_focus_lost):
		root.focus_exited.disconnect(game.menu._on_focus_lost)
	await capture("lobby")
	preload("res://tests/match_fixture.gd").stage(game)
	game.menu.close_menu()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	for employee: Node in game.actors.values():
		employee.is_bot = false
	game.commands.clear()
	actor = game.actors[1]
	await wait_real(3.0)
	game.phase = "running"
	game.remaining = 120.0
	check(game.actors.size() == 5, "five physical actors")
	for kind: String in ["chair", "toilet"]:
		var prop := await acquire(kind)
		if prop != null:
			await capture("firstperson-" + kind)
	game._release_hold(1)
	var victim: Node3D = game.actors[-1]
	game._release_hold(-1)
	victim.reset_at(Vector3(15, 0.05, 10.5))
	await wait_real(3.0)
	var camera := Camera3D.new()
	game.add_child(camera)
	camera.global_position = victim.global_position + Vector3(3.3, 2.0, 4.0)
	camera.look_at(victim.global_position + Vector3.UP * 0.85)
	camera.make_current()
	var rids: Array = victim.collision_rids()
	check(rids.size() == 11 and victim.motor_enabled, "living active ragdoll has eleven bodies and enabled motors")
	await capture("ragdoll-living")
	victim.protected_until = 0.0
	game._damage(victim, 1, 1000.0, Vector3.RIGHT * 3.0, "chair")
	await wait_real(1.5)
	check(victim.health <= 0.0 and not victim.motor_enabled and victim.collision_rids() == rids, "KO uses the same eleven bodies with motors off")
	await capture("ragdoll-ko")
	# Separate artifact fixture only: an authored toilet is reset once into clear floor space.
	var toilet: Node3D
	for prop: Node3D in game.pickups.values():
		if prop.kind == "toilet" and prop.holder_id == 0:
			toilet = prop
			break
	if check(toilet != null, "toilet hinge fixture exists"):
		toilet.reset_home(Transform3D(Basis.IDENTITY, Vector3(14, 0.05, 10)), Catalog.component_ids("toilet"))
		await wait_real(1.0)
		camera.global_position = Vector3(16.8, 2.3, 12.6)
		camera.look_at(toilet.global_position + Vector3.UP * 0.5)
		check(not toilet._bodies.is_empty(), "toilet has articulated rigid components")
		var before := {}
		for id: String in toilet._bodies:
			var body: RigidBody3D = toilet._bodies[id]
			before[id] = toilet.global_basis.inverse() * body.global_basis
			body.apply_torque_impulse(Vector3.RIGHT * 0.8)
		await wait_real(0.25)
		var moved := false
		for id: String in before:
			moved = moved or not (toilet.global_basis.inverse() * toilet._bodies[id].global_basis).is_equal_approx(before[id])
		check(moved, "knock changes physical hinge angle")
		await capture("toilet-hinge-knocked")
		game.projectile_serial += 1
		var shot = game._spawn_shot(game.projectile_serial, 1, "chair", "seat", 0.0, Transform3D(Basis.IDENTITY, Vector3(14.9, 0.8, 10.7)), Vector3.ZERO)
		await wait_real(3.0)
		check(is_instance_valid(shot) and not shot.armed and not shot.freeze, "floor debris rests as a live physical body")
		await capture("floor-debris")
	await finish()
