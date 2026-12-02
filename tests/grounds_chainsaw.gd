extends SceneTree

var failed := false


func check(value: bool, message: String) -> void:
	if not value:
		failed = true
		push_error(message)


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var game := preload("res://remake/Rumble.tscn").instantiate()
	root.add_child(game)
	preload("res://tests/match_fixture.gd").stage(game)
	game.set_process(false)
	game.set_physics_process(false)
	game.phase = "running"
	var actor: RumbleActor = game.actors[1]
	var saw: RumblePickup = game.pickups.values().filter(func(p): return p.kind == "chainsaw")[0]
	actor.set_pose(saw.position + Vector3.BACK, 0, 0)
	game.perform_action(1, "pickup", {"id": saw.pickup_id})
	check(actor.weapon_kind == "chainsaw", "grab saw from the grounds")
	var tree: StaticBody3D = game.arena.yard_trees[0]
	actor.set_pose(tree.position + Vector3(0, -1.84, 1.6), 0, 0)
	game._drive_holds()
	await physics_frame
	await physics_frame
	game.perform_action(1, "power_tool")
	check(not tree.visible and tree.collision_layer == 0 and game._snapshot().trees == 1, "cut removes only the struck tree")
	var logs: Array = game.pickups.values().filter(func(p): return p.kind == "felled_tree")
	check(logs.size() == 1 and actor.weapon_kind == "chainsaw", "cut releases a single physical tree without spending saw")
	var victim: RumbleActor = game.actors[-1]
	victim.set_pose(Vector3(10, 50, -1.55), PI, 0)
	actor.set_pose(Vector3(10, 50, 0), 0, 0)
	game._drive_holds()
	victim.protected_until = 0
	game.attack_ready.clear()
	await physics_frame
	await physics_frame
	game.perform_action(1, "power_tool")
	var hp := victim.health
	game.perform_action(1, "power_tool")
	check(hp < 100 and victim.health == hp, "saw hurts employees and respects contact cooldown")
	if logs.size() == 1:
		var log: RumblePickup = logs[0]
		actor.set_pose(log.global_position + Vector3(0, -1.84, 1.6), 0, 0)
		game.perform_action(1, "pickup", {"id": log.pickup_id})
		game._drive_holds()
		game.attack_ready.clear()
		game.perform_action(1, "charge")
		game.perform_action(1, "fire")
		var shot: RumbleProjectile = game.projectiles.get(game.projectile_serial)
		check(shot != null and shot.kind == "felled_tree" and shot.heavy, "throw the felled tree as one heavy weapon")
	game._begin_round()
	check(tree.visible and tree.collision_layer == 1 and game.arena.felled_mask == 0, "trees return next round")
	game.queue_free()
	await process_frame
	print("GROUNDS CHAINSAW: ", "FAIL" if failed else "PASS")
	quit(int(failed))
