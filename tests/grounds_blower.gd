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
	# The victim is outside the nine-metre cone: only the moving object can score.
	var lane := Vector3(6, 50, 0)
	actor.set_pose(lane, 0, 0)
	game._drive_holds()
	victim.reset_at(lane + Vector3.FORWARD * 10.1)
	victim.health = 5
	var score := actor.score
	var pose := Transform3D(Basis.IDENTITY, lane + Vector3(0, 0.84, -6.2))
	var stone: RumblePickup = game._new_pickup("garden_rock", WeaponCatalog.component_ids("garden_rock"), pose)
	var screen := barrier(game, lane + Vector3(0, 1, -4), Vector3(3, 3, 0.2))
	await physics_frame
	await physics_frame
	game.attack_ready.clear()
	game.perform_action(1, "power_tool")
	check(stone.wind_owner == 0, "wall shields loose objects from airflow")
	screen.free()
	await physics_frame
	game.attack_ready.clear()
	game.perform_action(1, "power_tool")
	check(stone.wind_owner == 1 and victim.health == 5 and victim._rig.gust_owner == 0, "gust launches the stone, not the distant victim")
	for i in 65:
		await physics_frame
		if victim.health <= 0:
			break
	check(stone.position.z < -9 and victim.health <= 0 and actor.score == score + 1, "blown object scores on actual impact beyond blower range")
	stone.reset_home(Transform3D(Basis.IDENTITY, lane + Vector3.RIGHT * 4), stone.remaining_parts)
	check(stone.wind_owner == 0, "reset furniture cannot retain blower damage")
	victim.reset_at(lane + Vector3.FORWARD * 10.1)
	game.projectile_serial += 1
	var debris: RumbleProjectile = game._spawn_shot(game.projectile_serial, 0, "keyboard", "spacebar", 0, pose, Vector3.ZERO)
	debris.armed = false
	game.attack_ready.clear()
	await physics_frame
	game.perform_action(1, "power_tool")
	check(debris.armed and debris.owner_id == 1, "wind sends loose debris back into play")
	var landed := false
	for i in 65:
		await physics_frame
		landed = victim.health < 100
		if landed:
			break
	check(landed, "blown debris damages a player outside the direct wind cone")
	game.queue_free()
	await process_frame
	print("GROUNDS BLOWER: ", "FAIL" if failed else "PASS")
	quit(int(failed))
