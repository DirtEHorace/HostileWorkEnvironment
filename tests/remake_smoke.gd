extends SceneTree
## Run with --script; optional -- --test-server / --test-client --port=N.

var game: Node
var failures := 0


func _initialize() -> void:
	call_deferred("_run")


func check(value: bool, message: String) -> void:
	if not value:
		failures += 1
		push_error("Remake test: " + message)


func wait_real(seconds: float) -> void:
	var deadline := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < deadline:
		await physics_frame


func _run() -> void:
	var scene = load("res://remake/Rumble.tscn")
	if scene == null or not scene.can_instantiate():
		push_error("Remake test: scene failed to load")
		quit(1)
		return
	game = scene.instantiate()
	root.add_child(game)
	current_scene = game
	if not game.has_method("join_game"):
		push_error("Remake test: main script did not compile")
		quit(1)
		return
	var args := OS.get_cmdline_user_args()
	if "--test-client" in args:
		await network_client()
	elif "--dedicated-server" in args:
		await network_server()
	elif "--test-bots" in args:
		await bots()
	else:
		await gameplay()
	if failures == 0:
		print("REMAKE TEST PASS")
	game.leave_session()
	game.queue_free()
	await process_frame
	quit(0 if failures == 0 else 1)


func gameplay() -> void:
	preload("res://tests/match_fixture.gd").stage(game)
	check(current_scene == game and game.actors.size() == 5, "current scene and four bots")
	# Stop scheduling only; tests call the real authoritative methods themselves.
	game.set_physics_process(false)
	game.set_process(false)
	var deadline := Time.get_ticks_msec() + 30000
	while not game.arena.navigation_ready and Time.get_ticks_msec() < deadline:
		await physics_frame
	await physics_frame
	check(game.arena.navigation_ready, "navigation ready within 30 seconds")
	if not game.arena.navigation_ready:
		return
	check(game.arena.validate_navigation(), "navigation connectivity")
	game.phase = "running"
	game.remaining = 60.0
	var actor = game.actors[1]
	var target = game.actors[-1]
	for employee in game.actors.values():
		employee.is_bot = false
	actor.reset_at(Vector3(0, 50, 0))
	target.reset_at(Vector3(5, 50, 0))
	check(not game._input_active(), "headless gameplay input is intentionally inactive")
	var before: Vector3 = actor.position
	for index in 12:
		await physics_frame
		actor.simulate(1.0 / 60.0, {"move": Vector2.RIGHT, "yaw": 0.0})
	check(actor.position.x > before.x + 0.1, "direct simulate moves actor")
	actor.reset_at(Vector3(0, 50, 0))
	game.perform_action(1, "fire")
	check(game.projectiles.is_empty(), "fire requires authoritative charge")
	game.perform_action(1, "charge")
	var started: float = game.charge_starts.get(1, -1.0)
	game.perform_action(1, "charge")
	check(game.charge_starts.get(1) == started, "duplicate charge preserves start")
	game.perform_action(1, "fire", {"heavy": true, "elapsed": 99.0})
	check(game.projectiles.size() == 1, "quick action creates one projectile")
	if game.projectiles.is_empty():
		return
	var quick = game.projectiles.values()[0]
	check(quick.component_id == "left_arm" and quick.charged < 0.1 and actor.remaining_parts == game.Catalog.component_ids("chair").slice(1), "payload cannot forge charge; quick consumes exact first component")
	game.perform_action(1, "charge")
	check(not game.charge_starts.has(1), "recovery rejects immediate charge")
	await wait_real(0.6)
	game.perform_action(1, "charge")
	await wait_real(1.0)
	game.perform_action(1, "fire")
	check(game.projectiles.size() == 2, "elapsed real charge creates second projectile")
	var heavy = game.projectiles.get(game.projectile_serial)
	check(heavy != null and heavy.component_id == "right_arm" and is_equal_approx(heavy.charged, 1.0) and actor.remaining_parts == game.Catalog.component_ids("chair").slice(2), "full real charge consumes only the next component")
	if heavy == null:
		return
	check(heavy.heavy == bool(game.Catalog.component("chair", "right_arm").heavy), "physical heaviness is independent of charge")
	check(is_equal_approx(heavy.velocity.length(), float(game.Catalog.component("chair", "right_arm").speed) * 1.45) and is_equal_approx(heavy.damage, float(game.Catalog.component("chair", "right_arm").damage) * 1.5), "full charge scales component speed and damage")
	# Counter coverage needs a physically heavy piece, not a charged light arm.
	heavy = game._spawn_shot(8999, 1, "chair", "base", 0.0, Transform3D(Basis.IDENTITY, Vector3(0, 85, 0)), Vector3.FORWARD * 11.0)
	check(heavy.heavy, "chair base is physically heavy even uncharged")
	# Isolated contact checks exercise counter authority without altering its guard.
	target.aim_yaw = PI
	quick.velocity = Vector3.FORWARD * 18.0
	game.perform_action(-1, "counter")
	var counter_end: float = target.counter_until
	game.perform_action(-1, "counter")
	check(target.counter_until == counter_end, "counter cooldown cannot extend window")
	game._shot_contact(quick, target, target.position, Vector3.BACK)
	check(quick.owner_id == -1 and quick.simulation_enabled and target.health == 100.0, "quick parry reflects ownership without damage")
	check(game.counter_scores.get(-1, 0) == 1, "counter score increments")
	await wait_real(1.15)
	game.perform_action(-1, "counter")
	heavy.velocity = Vector3.FORWARD * 11.0
	var counter_damage: float = heavy.damage * 0.3
	game._shot_contact(heavy, target, target.position, Vector3.BACK)
	check(is_equal_approx(target.health, 100.0 - counter_damage), "heavy counter reduces component damage to 30 percent")
	game._damage(target, 1, 200.0, Vector3.ZERO, "chair")
	check(target.health == 0 and target.deaths == 1 and actor.score == 1, "lethal damage updates deaths and score")
	game._damage(target, 1, 200.0, Vector3.ZERO, "chair")
	check(actor.score == 1, "dead target cannot award duplicate KO")
	await wait_real(1.6)
	game._physics_process(1.0 / 60.0)
	check(target.health == 100 and target.ammo == 5 and target.protected_until > game._now(), "timed respawn restores weapon and protection")
	game._damage(target, 1, 20.0, Vector3.ZERO, "chair")
	check(target.health == 100, "respawn protection blocks damage")
	var prop = game.pickups.values()[0]
	# Relocate the fixture above the arena to isolate reach/availability from furniture.
	prop.position = Vector3(0, 50, -1)
	actor.reset_at(Vector3(0, 50, 0))
	actor.set_weapon("")
	await physics_frame
	game.perform_action(1, "pickup", {"id": prop.pickup_id})
	check(not prop.available and prop.holder_id == 1 and game.pickup_returns.has(prop.pickup_id), "pickup depletes supply and schedules restock")
	var held_parts: PackedStringArray = actor.remaining_parts.duplicate()
	game.perform_action(1, "drop")
	game.perform_action(1, "pickup", {"id": prop.pickup_id})
	check(actor.weapon_kind == prop.kind and actor.remaining_parts == held_parts, "unsupported drop retains exact inventory; depleted supply cannot refresh parts")
	# Only the isolated restock timer is prepared directly; combat clocks above are real.
	game.pickup_returns[prop.pickup_id] = Time.get_ticks_msec() * 0.001 - 0.01
	game._process(0.0)
	check(prop.available and not game.pickup_returns.has(prop.pickup_id), "expired supply timer restocks")
	await sweep_tests()
	for employee in game.actors.values():
		employee.score = 2
	game.remaining = 0.0
	game._process(0.0)
	check(game.phase == "overtime", "nonzero tied scores enter overtime")
	game.remaining = 0.0
	game._process(0.0)
	check(game.phase == "results" and "DRAW" in game.ui._results_title.text, "tied overtime produces draw results")
	check(game.projectiles.is_empty() and game.charge_starts.is_empty(), "results clear shots and charges")
	var previous_round: int = game.round_number
	game.remaining = 0.0
	game._process(0.0)
	check(game.phase == "setup" and game.round_number == previous_round + 1, "results automatically reset round")
	for employee in game.actors.values():
		check(employee.score == 0 and employee.deaths == 0 and employee.health == 100 and employee.ammo == 5, "round restores employee state")
	check(game.counter_scores.is_empty() and game.attack_ready.is_empty(), "round resets combat bookkeeping")
	game.leave_session()
	check(game.phase == "lobby" and game.actors.is_empty() and game.projectiles.is_empty() and game.commands.is_empty(), "leave clears session")
	check(game.multiplayer.multiplayer_peer is OfflineMultiplayerPeer, "leave restores offline peer")
	for supply in game.pickups.values():
		check(supply.available and supply.holder_id == 0, "leave releases supplies")


func sweep_tests() -> void:
	var wall := StaticBody3D.new()
	wall.position = Vector3(0, 80, -2)
	wall.collision_layer = 1
	var collision := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(4, 4, 0.05)
	collision.shape = box
	wall.add_child(collision)
	game.add_child(wall)
	await physics_frame
	await physics_frame
	for index in 2:
		var shot = game._spawn_shot(9000 + index, 1, "chair", "left_arm" if index == 0 else "base", float(index), Transform3D(Basis.IDENTITY, Vector3(0, 80, 0)), Vector3(0, 0, -200))
		shot.simulate(0.05)
		check(not game.projectiles.has(shot.projectile_id), "swept projectile hits thin wall instead of tunneling")
	var overlap = game._spawn_shot(9002, 1, "chair", "left_arm", 0.0, Transform3D(Basis.IDENTITY, wall.position), Vector3.ZERO)
	overlap.simulate(0.01)
	check(not game.projectiles.has(9002), "starting overlap contacts wall")
	var expired = game._spawn_shot(9003, 1, "chair", "left_arm", 0.0, Transform3D(Basis.IDENTITY, Vector3(0, 90, 0)), Vector3.RIGHT)
	expired.life = 0.01
	expired.simulate(0.1)
	check(not game.projectiles.has(9003), "projectile expires at lifetime")
	wall.queue_free()
	await process_frame


func network_server() -> void:
	for employee in game.actors.values():
		employee.is_bot = false
	var deadline := Time.get_ticks_msec() + 25000
	var client_id := 0
	while client_id == 0 and Time.get_ticks_msec() < deadline:
		await physics_frame
		for id in game.actors:
			if id > 1:
				client_id = id
	check(client_id > 1, "network client registered")
	if client_id == 0:
		return
	game.phase = "running"
	game.remaining = 60.0
	game.actors[client_id].reset_at(Vector3(0, 100, 0))
	var moved := false
	var heavy_seen := false
	while not heavy_seen and Time.get_ticks_msec() < deadline:
		await physics_frame
		moved = moved or game.actors[client_id].position.x > 0.5
		for shot in game.projectiles.values():
			heavy_seen = heavy_seen or (shot.owner_id == client_id and shot.charged >= 0.99 and shot.component_id == "left_arm")
	check(moved, "remote input moves authoritative actor")
	check(heavy_seen and game.actors[client_id].remaining_parts == game.Catalog.component_ids("chair").slice(1), "client RPC charge/fire consumes one authoritative component")
	await wait_real(0.5)
	game.leave_session()
	await wait_real(0.5)


func network_client() -> void:
	game.join_game("127.0.0.1")
	var deadline := Time.get_ticks_msec() + 25000
	while (game.connecting or game.phase != "running") and Time.get_ticks_msec() < deadline:
		await physics_frame
	check(game.phase == "running", "client receives running snapshot")
	if game.phase != "running":
		return
	# Headless input is inactive; don't let its neutral commands overwrite the test RPC.
	game.set_physics_process(false)
	var id: int = game.multiplayer.get_unique_id()
	check(game.actors.has(id) and game.actors.size() == 5, "snapshot includes local client and filler bots")
	for index in 40:
		game.input_command.rpc_id(1, {"move": Vector2.RIGHT, "yaw": 0.0, "pitch": 1.0})
		await wait_real(0.02)
	check(game.remote_targets.has(id) and game.remote_targets[id].p.x > 0.5, "movement returns in authoritative snapshots")
	game.action_request.rpc_id(1, "charge", {"yaw": 0.0, "pitch": 1.0})
	await wait_real(1.0)
	game.action_request.rpc_id(1, "fire", {"yaw": 0.0, "pitch": 1.0})
	var heavy_seen := false
	while game.phase != "lobby" and Time.get_ticks_msec() < deadline:
		await physics_frame
		for shot in game.projectiles.values():
			heavy_seen = heavy_seen or (shot.owner_id == id and shot.charged >= 0.99 and shot.component_id == "left_arm" and not shot.heavy)
	check(heavy_seen, "charged light component replicated to client")
	check(game.phase == "lobby" and game.actors.is_empty() and not game.connecting, "server disconnect recovers client to lobby")


func bots() -> void:
	preload("res://tests/match_fixture.gd").stage(game)
	game.remaining = 5.0
	await wait_real(17.0)
	check(game.actors.size() == 5 and game.projectile_serial >= 5, "filler bots leave setup and engage")
