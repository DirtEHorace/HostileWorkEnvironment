extends SceneTree
## Walking CRT bots: monitor throws deploy them, they hunt and punch the nearest
## enemy, one hit removes them, and NPC bots treat them as targets.

const Catalog = preload("res://remake/weapon_catalog.gd")
var game: Node
var failures := 0
var checks := 0


func _initialize() -> void:
	_run.call_deferred()


func check(value: bool, message: String) -> bool:
	checks += 1
	if not value:
		failures += 1
		push_error("CRT bots: " + message)
	return value


func wait_real(seconds: float) -> void:
	var deadline := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < deadline:
		await physics_frame
	await process_frame


func finish() -> void:
	if is_instance_valid(game):
		game.queue_free()
		await process_frame
	print("CRT BOTS: %s (%d checks, %d failures)" % ["PASS" if failures == 0 else "FAIL", checks, failures])
	quit(0 if failures == 0 else 1)


func arm_monitor(actor: Node) -> void:
	var prop = game._new_pickup("monitor", Catalog.component_ids("monitor"), Transform3D(Basis.IDENTITY, actor.position + Vector3(0, 1.0, -1.2)))
	game._take_hold(actor, prop)
	await wait_real(0.4)


func aim_at(actor: Node, at: Vector3) -> void:
	var offset: Vector3 = at - actor.position
	actor.aim_yaw = atan2(-offset.x, -offset.z)
	actor.aim_pitch = 0.0


func throw_part(id: int) -> void:
	game.attack_ready.erase(id)
	var actor = game.actors[id]
	game.perform_action(id, "charge", {"yaw": actor.aim_yaw, "pitch": 0.0})
	game.perform_action(id, "fire", {"yaw": actor.aim_yaw, "pitch": 0.0})


func _run() -> void:
	game = load("res://remake/Rumble.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	await wait_real(0.5)
	preload("res://tests/match_fixture.gd").stage(game)
	for employee in game.actors.values():
		employee.is_bot = false
	game.phase = "running"
	game.remaining = 120.0
	var floor_body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = Vector3(80, 1, 80)
	floor_body.add_child(shape)
	floor_body.position = Vector3(0, 49.5, 0)
	game.add_child(floor_body)
	var actor = game.actors[1]
	var victim = game.actors[-1]
	for employee in game.actors.values():
		game._release_hold(employee.actor_id)
		employee.set_weapon("")
		employee.reset_at(Vector3(30 + employee.actor_id * 3, 50.05, 30))
	actor.reset_at(Vector3(0, 50.05, 0))
	victim.reset_at(Vector3(6, 50.05, 0))
	await wait_real(0.4)
	for employee in game.actors.values():
		employee.protected_until = 0.0
	# Mini Computers is the monitor's locker alt; both duelists pick it.
	for id: int in game.actors:
		game.loadouts[id] = PackedStringArray()
	game.loadouts[1] = PackedStringArray(["monitor"])
	game.loadouts[-1] = PackedStringArray(["monitor"])

	await arm_monitor(actor)
	check(actor.weapon_kind == "monitor" and actor.remaining_parts.size() == 4, "holding a four-part monitor")
	aim_at(actor, victim.position)
	var shots_before: int = game.projectiles.size()
	throw_part(1)
	check(game.minions.size() == 1, "monitor throw deploys one CRT bot")
	check(game.projectiles.size() == shots_before, "monitor throw creates no projectile")
	check(actor.remaining_parts.size() == 3, "deploying consumes one monitor component")
	var minion = game.minions.values()[0] if not game.minions.is_empty() else null
	if not check(minion != null and minion.owner_id == 1, "CRT bot belongs to the thrower"):
		await finish()
		return
	check(game.combatant(minion.actor_id) == minion, "combatant lookup resolves CRT bots")
	var start_health: float = victim.health
	var deadline := Time.get_ticks_msec() + 8000
	while victim.health >= start_health and Time.get_ticks_msec() < deadline:
		victim.protected_until = 0.0
		await wait_real(0.1)
	check(victim.health < start_health, "CRT bot walks to the nearest enemy and punches")
	check(minion.target_id == victim.actor_id, "CRT bot targets the nearest enemy")
	check(actor.health == 100.0, "CRT bot never hurts its owner")

	# NPC awareness: with the CRT bot closer than any employee, the bot brain picks it.
	var brain = game.brains.get(-1)
	if brain == null:
		brain = game.Bot.new()
	actor.reset_at(Vector3(-20, 50.05, 0))
	await wait_real(0.2)
	brain._choose_at = 0.0
	brain.think(0.05, victim, game)
	check(brain._enemy_id == minion.actor_id, "NPC bot selects a nearby enemy CRT bot as its target")

	# Two shoves remove it (the fixture's employees are not NPC-controlled, so every hit lands).
	aim_at(victim, minion.position)
	game.attack_ready.erase(-1)
	game.perform_action(-1, "shove", {"yaw": victim.aim_yaw, "pitch": 0.0})
	await process_frame
	check(game.minions.size() == 1 and minion.health == 1.0, "first shove dents but does not destroy the CRT bot")
	aim_at(victim, minion.position)
	game.attack_ready.erase(-1)
	game.perform_action(-1, "shove", {"yaw": victim.aim_yaw, "pitch": 0.0})
	await process_frame
	check(game.minions.is_empty(), "second shove destroys the CRT bot")

	# NPC employees land half of their hits on CRT bots; people land all of them.
	victim.is_bot = true
	var landed := 0
	for i in 4000:
		if game._minion_hit_lands(-1):
			landed += 1
	victim.is_bot = false
	check(landed > 1800 and landed < 2200, "NPC hits on CRT bots land about 50%% of the time (%d / 4000)" % landed)
	var human_landed := true
	for i in 200:
		human_landed = human_landed and game._minion_hit_lands(1)
	check(human_landed, "human hits on CRT bots always land")

	# Two thrown pieces remove it.
	actor.reset_at(Vector3(0, 50.05, 0))
	await wait_real(0.3)
	# Teleporting leaves the held monitor behind, so hand over a fresh one.
	await arm_monitor(actor)
	aim_at(actor, victim.position)
	throw_part(1)
	var second = game.minions.values()[0] if not game.minions.is_empty() else null
	if check(second != null, "second monitor part deploys another bot"):
		var shot = game._spawn_shot(9999, -1, "keyboard", "spacebar", 0.0, Transform3D(Basis.IDENTITY, second.position + Vector3.UP * 0.3), Vector3.ZERO)
		game._shot_contact(shot, second, second.position, Vector3.UP)
		check(game.minions.size() == 1 and second.health == 1.0, "first projectile hit dents the CRT bot")
		var follow_up = game._spawn_shot(9998, -1, "keyboard", "spacebar", 0.0, Transform3D(Basis.IDENTITY, second.position + Vector3.UP * 0.3), Vector3.ZERO)
		game._shot_contact(follow_up, second, second.position, Vector3.UP)
		check(game.minions.is_empty(), "second projectile hit destroys the CRT bot")

	# Rival CRT bots fight each other.
	actor.reset_at(Vector3(-4, 50.05, 0))
	victim.reset_at(Vector3(4, 50.05, 0))
	await wait_real(0.3)
	await arm_monitor(actor)
	await arm_monitor(victim)
	aim_at(actor, Vector3(0, 50, 0))
	aim_at(victim, Vector3(0, 50, 0))
	throw_part(1)
	throw_part(-1)
	check(game.minions.size() == 2, "both employees deploy CRT bots")
	deadline = Time.get_ticks_msec() + 8000
	while game.minions.size() == 2 and Time.get_ticks_msec() < deadline:
		for employee in game.actors.values():
			employee.protected_until = 0.0
		await wait_real(0.1)
	check(game.minions.size() < 2, "rival CRT bots defeat each other")

	# Snapshot replication carries CRT bots, and the round reset clears them.
	throw_part(1)
	var state: Dictionary = game._snapshot()
	check(state.has("minions") and state.minions.size() == game.minions.size(), "snapshot replicates CRT bots")
	# At most six CRT bots at once; the next monitor throw fires a normal piece.
	game._clear_minions()
	for i in game.MAX_MINIONS:
		game._spawn_minion(game.minion_serial + 1, -1, Transform3D(Basis.IDENTITY, Vector3(20 + i, 50.05, 20)), Vector3.ZERO)
	check(game.MAX_MINIONS == 6 and game.minions.size() == 6, "six CRT bots fill the office cap")
	actor.reset_at(Vector3(0, 50.05, 0))
	await wait_real(0.3)
	await arm_monitor(actor)
	aim_at(actor, Vector3(0, 50.05, -10))
	var capped_shots: int = game.projectiles.size()
	throw_part(1)
	check(game.minions.size() == 6, "no seventh CRT bot deploys past the cap")
	check(game.projectiles.size() == capped_shots + 1 and actor.remaining_parts.size() == 3, "a capped monitor throw fires a normal piece")
	game._reset_round_world()
	check(game.minions.is_empty(), "round reset clears CRT bots")
	await finish()
