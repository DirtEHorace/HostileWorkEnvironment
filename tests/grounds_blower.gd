extends SceneTree

var failed := false


func check(value: bool, message: String) -> void:
	if not value:
		failed = true
		push_error(message)


func barrier(parent: Node, at: Vector3, size: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	var collision := CollisionShape3D.new()
	collision.shape = shape
	body.add_child(collision)
	body.position = at
	parent.add_child(body)
	return body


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
	var victim: RumbleActor = game.actors[-1]
	var blower: RumblePickup = game.pickups.values().filter(func(p): return p.kind == "leaf_blower")[0]
	actor.set_pose(blower.position + Vector3.BACK, 0, 0)
	game.perform_action(1, "pickup", {"id": blower.pickup_id})
	check(actor.weapon_kind == "leaf_blower", "pick up outdoor blower")
	game._release_hold(victim.actor_id)
	barrier(game, Vector3(0, 49.5, -4), Vector3(20, 1, 20))
	var cover := barrier(game, Vector3(0, 51, -1.8), Vector3(4, 2.5, 0.15))
	var wall := barrier(game, Vector3(0, 51, -6), Vector3(4, 3, 0.25))
	actor.set_pose(Vector3(0,50,0), 0,0)
	victim.reset_at(Vector3(0,50,-3.3))
	game._drive_holds()
	await physics_frame
	await physics_frame
	game.perform_action(1, "power_tool")
	check(victim._rig.gust_time == 0, "cover blocks airflow")
	cover.free()
	for pass_index in 2:
		victim.reset_at(Vector3(0,50,-3.3))
		var furniture: RumblePickup
		if pass_index == 1:
			wall.free()
			furniture = game._new_pickup("copier", WeaponCatalog.component_ids("copier"), Transform3D(Basis.IDENTITY, Vector3(0,50,-5.1)))
		game.attack_ready.clear()
		await physics_frame
		await physics_frame
		game.perform_action(1, "power_tool")
		check(victim.health == 100 and victim._rig.gust_owner == 1, "wind launches without instant damage")
		for i in 55:
			await physics_frame
			if victim._rig.gust_time > 0:
				game._check_gust_crash(victim, 1.0/60)
			if victim.health < 100:
				break
		check(victim.health < 100 and victim.position.z < -3.6, "physical crash damages launched player, fixture %s" % pass_index)
		if furniture:
			check(furniture.remaining_parts.size() < WeaponCatalog.component_ids("copier").size(), "body breaks copier components on contact")
	game.queue_free()
	await process_frame
	print("GROUNDS BLOWER: ", "FAIL" if failed else "PASS")
	quit(int(failed))
