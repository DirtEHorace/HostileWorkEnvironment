extends SceneTree

var failures := 0


func _initialize() -> void:
	call_deferred("run")


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func run() -> void:
	var game := preload("res://remake/Rumble.tscn").instantiate()
	root.add_child(game)
	preload("res://tests/match_fixture.gd").stage(game)
	game.set_physics_process(false)
	game.set_process(false)
	game.phase = "running"
	var launchers: Array = game.pickups.values().filter(func(p): return p.kind == "rpg")
	check(launchers.size() == 1, "exactly one launcher per round")
	var prop: RumblePickup = launchers[0]
	check(game.arena.room_name(prop.position).begins_with("L"), "launcher is on the office floor")
	game.drop_expirations[prop.pickup_id] = -1
	prop.sleeping = true
	game._expire_drops()
	check(game.pickups.has(prop.pickup_id), "unclaimed memo survives ordinary drop expiry")
	var actor: RumbleActor = game.actors[1]
	actor.set_pose(Vector3(0, 50, 0), 0.0, 0.0)
	prop.reset_home(Transform3D(Basis.IDENTITY, Vector3(0, 50, -1)), WeaponCatalog.component_ids("rpg"))
	game.perform_action(1, "pickup", {"id": prop.pickup_id})
	game._drive_holds()
	var aimed := prop.grip_pose(Vector3.ZERO, 0.7, -0.9)
	var aim := Basis(Vector3.UP, 0.7) * Basis(Vector3.RIGHT, -0.9) * Vector3.FORWARD
	check((-aimed.basis.z).dot(aim) > 0.999, "held rocket nose follows aim, including steep pitch")
	check(actor.weapon_kind == "rpg", "normal pickup equips launcher")
	game.perform_action(1, "charge")
	game.perform_action(1, "fire")
	var shot: RumbleProjectile = game.projectiles.get(game.projectile_serial)
	check(shot != null and shot.is_office_rocket(), "tap fires a live memo")
	if shot:
		check(shot.armed and shot.charged < 0.8 and is_equal_approx(shot.velocity.length(), 48), "tap launches a full-speed rocket")
		check(prop.remaining_parts == PackedStringArray(["tube"]), "only spent tube remains")
		var at := shot.position + Vector3.FORWARD * 8
		var wall := StaticBody3D.new()
		var collision := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = Vector3(0.25, 8, 8)
		collision.shape = shape
		wall.add_child(collision)
		wall.position = at + Vector3.RIGHT
		game.add_child(wall)
		var victim: RumbleActor = game.actors[-1]
		victim.set_pose(at + Vector3.LEFT - Vector3.UP, 0, 0)
		victim.protected_until = 0
		victim.health = 100
		var outer: RumbleActor = game.actors[-3]
		outer.set_pose(at + Vector3.LEFT * 6 - Vector3.UP, 0, 0)
		outer.protected_until = 0
		var outside: RumbleActor = game.actors[-4]
		outside.set_pose(at + Vector3.LEFT * 8.5 - Vector3.UP, 0, 0)
		outside.protected_until = 0
		var behind: RumbleActor = game.actors[-2]
		behind.set_pose(at + Vector3.RIGHT * 2 - Vector3.UP, 0, 0)
		behind.protected_until = 0
		game.projectile_serial += 1
		var debris: RumbleProjectile = game._spawn_shot(game.projectile_serial, 0, "fence_board", "board", 0,
			Transform3D(Basis.IDENTITY, at + Vector3.LEFT * 3), Vector3.ZERO)
		debris.armed = false
		game.projectile_serial += 1
		var sheltered: RumbleProjectile = game._spawn_shot(game.projectile_serial, 0, "fence_board", "board", 0,
			Transform3D(Basis.IDENTITY, at + Vector3.RIGHT * 3), Vector3.ZERO)
		sheltered.armed = false
		await physics_frame
		await physics_frame
		game._shot_contact(shot, wall, at, Vector3.LEFT)
		check(not shot.armed and not game.projectiles.has(shot.projectile_id), "first impact consumes memo")
		await physics_frame
		check(debris.linear_velocity.x < -3 and debris.angular_velocity.length() > 2, "Blast flings and tumbles loose debris")
		check(absf(sheltered.linear_velocity.x) < 0.1, "Solid wall shields loose debris from impulse")
		check(victim.health == 0 and behind.health == 100, "blast kills only the exposed employee")
		check(outer.health > 0 and outer.health < 100 and outside.health == 100, "same impact deals falloff damage to a second employee and stops at the radius")
		check(victim._rig.scattered and victim._rig.find_children("*", "ConeTwistJoint3D", false, false).is_empty(), "rocket KO separates the physical limbs")
		check(game.effects.find_children("*", "CPUParticles3D", false, false).size() == 1, "lethal blast emits one blood spray")
		for i in 8:
			await physics_frame
		check(victim._rig.bodies[4].global_position.distance_to(victim._rig.bodies[6].global_position) > 1.1, "arms fly apart after rocket KO")
		victim.reset_at(Vector3.ZERO)
		check(not victim._rig.scattered and victim._rig.find_children("*", "ConeTwistJoint3D", false, false).size() == 10, "respawn reconnects every limb")
	var old_id := prop.pickup_id
	# Exercise actual physics contacts at launch speed, beyond the drift onset.
	var origin := Vector3(0, 90, 0)
	var panel := StaticBody3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(6, 6, 0.05)
	var collider := CollisionShape3D.new()
	collider.shape = box
	panel.add_child(collider)
	game.add_child(panel)
	panel.position = origin + Vector3.FORWARD * 38
	game.projectile_serial += 1
	var fast: RumbleProjectile = game._spawn_shot(game.projectile_serial, 0, "rpg", "memo", 0,
		Transform3D(Basis.IDENTITY, origin), Vector3.FORWARD * 48)
	fast.enable_handheld_drift()
	var hit: Array = []
	fast.contacted.connect(func(_p, body, _at, _normal): hit.append(body))
	var bent := false
	for i in 90:
		await physics_frame
		if not is_instance_valid(fast) or not fast.armed:
			break
		fast.simulate(1.0 / Engine.physics_ticks_per_second)
		var distance := origin.distance_to(fast.position)
		var angle := rad_to_deg(Vector3.FORWARD.angle_to(fast.velocity))
		if distance < 10:
			check(angle < 0.01, "close-range flight follows the crosshair")
		if distance > 31 and distance < 36:
			bent = angle > 2 and angle < 3.1
	check(bent, "handheld flight develops a slight long-range veer")
	check(hit == [panel], "fast rocket detonates on first thin panel")
	game._begin_round()
	check(not game.pickups.has(old_id) and game.pickups.values().filter(func(p): return p.kind == "rpg").size() == 1, "new round replaces spent launcher")
	game.queue_free()
	await process_frame
	print("OFFICE RPG: ", "PASS" if failures == 0 else "FAIL")
	quit(int(failures > 0))
