extends SceneTree
## Real main-loop acceptance; no per-frame transform writes or accelerated simulation.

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
		push_error("Physics integration: " + message)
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
	print("PHYSICS INTEGRATION: %s (%d checks, %d failures)" % ["PASS" if failures == 0 else "FAIL", checks, failures])
	quit(0 if failures == 0 else 1)


func box(at: Vector3, size: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	collision.shape = shape
	body.add_child(collision)
	body.position = at
	game.add_child(body)
	return body


func _run() -> void:
	var scene = load("res://remake/Rumble.tscn")
	if not check(scene != null, "default game scene loads"):
		await finish()
		return
	game = scene.instantiate()
	root.add_child(game)
	current_scene = game
	var api_ok := true
	for method in ["join_game", "perform_action", "_give_starter", "_drive_holds", "_release_hold", "_snapshot"]:
		api_ok = check(game.has_method(method), "required Main helper " + method) and api_ok
	if not api_ok:
		await finish()
		return
	if not check(game.get("held_bodies") is Dictionary, "held_bodies is actor ID -> pickup ID dictionary"):
		await finish()
		return
	await world_stability()
	preload("res://tests/match_fixture.gd").stage(game)
	# Keep Main's physics, timers, holds, projectiles, and respawn loop enabled.
	# Only autonomous input is disabled for reproducible action fixtures.
	for employee in game.actors.values():
		employee.is_bot = false
	game.phase = "running"
	game.remaining = 120.0
	if not check(game.actors.has(1) and game.actors.has(-1), "default session creates player and bots"):
		await finish()
		return
	box(Vector3(0, 49.5, 0), Vector3(80, 1, 80))
	var actor = game.actors[1]
	var victim = game.actors[-1]
	for employee in game.actors.values():
		game._release_hold(employee.actor_id)
		employee.set_weapon("")
	actor.reset_at(Vector3(0, 50.05, 0))
	victim.reset_at(Vector3(15, 50.05, 0))
	await wait_real(0.3)
	game._give_starter(actor)
	var deadline := Time.get_ticks_msec() + 4000
	while not game.held_bodies.has(1) and Time.get_ticks_msec() < deadline:
		await wait_real(0.1)
	check(game.held_bodies.has(1) and actor.weapon_kind == "chair", "clear-space starter becomes a physical chair within 4s")
	var starter = game.pickups.get(game.held_bodies.get(1, -1))
	game._release_hold(1)
	actor.set_weapon("")
	if is_instance_valid(starter):
		starter.reset_home(Transform3D(Basis.IDENTITY, Vector3(30, 50.05, 20)), starter.remaining_parts)
	furniture_impact(actor)
	await hold_and_fire(actor)
	await obstructed_quick_throws(actor)
	await desk_followup(actor)
	await held_shield(actor)
	await debris_and_damage(actor, victim)
	await knockout(actor, victim)
	await finish()


func world_stability() -> void:
	check(game.pickups.size() == game.arena.pickup_spawns.size(), "initial scene has all authored world props, got %d" % game.pickups.size())
	var identities := {}
	for id in game.pickups:
		var prop = game.pickups[id]
		identities[id] = prop.get_instance_id()
		var dormant_food: bool = Catalog.FOOD.has(prop.kind)
		check(prop is RigidBody3D and prop.simulation_enabled and prop.freeze == (prop.kind in Catalog.MOUNTED or dormant_food) and prop.gravity_scale > 0.0,
			"world prop %s simulates gravity unless mounted or dormant food (%s)" % [id, prop.kind])
	var initial: Dictionary = game._snapshot()
	print("PHYSICS WORLD initial raw_snapshot_bytes=%d props=%d" % [var_to_bytes(initial).size(), game.pickups.size()])
	var started := Time.get_ticks_msec()
	var frames_before := Engine.get_physics_frames()
	var max_speed := 0.0
	var finite := true
	var bounded := true
	for sample in 30:
		await wait_real(0.5)
		for prop in game.pickups.values():
			for body in [prop] + prop._bodies.values():
				finite = finite and body.global_transform.is_finite() and body.linear_velocity.is_finite() and body.angular_velocity.is_finite()
				bounded = bounded and body.global_position.y > -8.0 and body.global_position.length() < 200.0
				max_speed = maxf(max_speed, body.linear_velocity.length())
	var asleep := 0
	var max_final_speed := 0.0
	for id in identities:
		var prop = game.pickups.get(id)
		check(is_instance_valid(prop) and prop.get_instance_id() == identities[id], "world identity survives 15s: %s" % id)
		if not is_instance_valid(prop):
			continue
		asleep += int(prop.sleeping)
		max_final_speed = maxf(max_final_speed, prop.linear_velocity.length())
	check(finite and bounded, "full world remains finite and inside arena bounds for 15s")
	check(max_final_speed < 5.0, "settled world has no explosive motion: max %.3f m/s" % max_final_speed)
	print("PHYSICS WORLD elapsed_ms=%d physics_ticks=%d sleeping=%d/%d peak_speed=%.3f final_speed=%.3f raw_snapshot_bytes=%d" % [
		Time.get_ticks_msec() - started, Engine.get_physics_frames() - frames_before, asleep, game.arena.pickup_spawns.size(), max_speed, max_final_speed, var_to_bytes(game._snapshot()).size()])


func hold_and_fire(actor: Node) -> void:
	var prop: Node
	for candidate in game.pickups.values():
		if candidate.kind == "chair" and not candidate.dynamic_drop:
			prop = candidate
			break
	if not check(prop != null, "authored chair fixture exists"):
		return
	var ids := Catalog.component_ids("chair")
	prop.reset_home(Transform3D(Basis.IDENTITY, Vector3(0, 50.05, -1.6)), ids)
	await wait_real(0.2)
	var identity: int = prop.get_instance_id()
	var pose: Transform3D = prop.global_transform
	game.perform_action(1, "pickup", {"id": prop.pickup_id})
	if not check(game.held_bodies.get(1, -1) == prop.pickup_id, "pickup registers the actual rigid identity"):
		return
	check(prop.global_transform.is_equal_approx(pose), "pickup does not teleport")
	check(prop.visible and prop.freeze and prop.holder_id == 1, "held pickup remains visible and gripped")
	check(not actor._world_carry.visible and not actor._view_carry.visible, "no duplicate held meshes")
	game._drive_holds()
	check(prop.linear_velocity.is_zero_approx(), "grip does not impart momentum")
	await wait_real(0.8)
	pose = prop.global_transform
	game.perform_action(1, "drop")
	check(game.pickups.get(prop.pickup_id) == prop and prop.get_instance_id() == identity, "drop preserves same rigid body")
	check(prop.remaining_parts == ids and actor.remaining_parts.is_empty(), "drop transfers exact parts")
	check(prop.global_transform.is_equal_approx(pose) and not prop.freeze, "flat-floor drop does not teleport or freeze")
	game.perform_action(1, "pickup", {"id": prop.pickup_id})
	if not check(game.held_bodies.get(1, -1) == prop.pickup_id, "same body can be reacquired"):
		return
	# Walk up to a wall with the chair still extended in front.
	var wall := box(Vector3(0, 52, -3.0), Vector3(8, 4, 0.15))
	game.set_physics_process(false)
	for i in 55:
		actor.simulate(1.0 / 60.0, {"move": Vector2.UP})
		game._drive_holds()
		await physics_frame
	actor.simulate(1.0 / 60.0, {})
	game.set_physics_process(true)
	game._drive_holds()
	check(game.held_bodies.get(1, -1) == prop.pickup_id, "wall cannot dislodge a held item")
	var held_bounds: AABB = prop.global_transform * prop._carry_bounds()
	check(prop.visible and held_bounds.position.z >= -2.93, "the chair stays visible on the player's side of the wall")
	check(actor.position.z < -2.05 and actor.position.z > -2.93, "the chair retracts so the player can approach the wall")
	var start_x: float = actor.position.x
	game.set_physics_process(false)
	for i in 24:
		actor.simulate(1.0 / 60.0, {"move": Vector2(1.0, -0.55)})
		game._drive_holds()
		await physics_frame
	actor.simulate(1.0 / 60.0, {"yaw": 0.6})
	game._drive_holds()
	held_bounds = prop.global_transform * prop._carry_bounds()
	check(actor.position.x > start_x + 0.9 and prop.visible and held_bounds.position.z >= -2.93,
		"with the chair touching the wall, the player can strafe and turn without crossing it")
	actor.simulate(1.0 / 60.0, {"yaw": PI * 0.5})
	game._drive_holds()
	game.set_physics_process(true)
	# A post at the shoulder obstructs the assembly sweep while leaving
	# the forward-facing component itself clear.
	var post := box(actor.position + Vector3.UP * 1.2, Vector3.ONE * 0.08)
	await physics_frame
	game._drive_holds()
	check(prop.carry_blocked, "the carry sweep is obstructed at the moment of the click")
	for index in ids.size():
		var deadline := Time.get_ticks_msec() + 2500
		while game._now() < float(game.attack_ready.get(1, 0.0)) and Time.get_ticks_msec() < deadline:
			await wait_real(0.05)
		check(game._now() >= float(game.attack_ready.get(1, 0.0)), "fire recovery bounded")
		var source: Transform3D = prop.component_world_transform(ids[index])
		var bounds: AABB = Catalog.component("chair", ids[index]).bounds
		var expected := Transform3D(source.basis, source * bounds.get_center())
		var serial: int = game.projectile_serial + 1
		game.perform_action(1, "charge")
		game.perform_action(1, "fire")
		if not check(game.projectiles.has(serial), "fire produces component " + ids[index]):
			break
		var shot = game.projectiles[serial]
		check(shot.component_id == ids[index] and shot.global_transform.is_equal_approx(expected), "source component detaches at physical pose, not camera: " + ids[index])
		check(prop.get_instance_id() == identity and prop.remaining_parts == ids.slice(index + 1), "same body loses exactly one component: " + ids[index])
		if index + 1 < ids.size():
			check(prop.visible and prop.freeze and game.held_bodies.get(1, -1) == prop.pickup_id, "partial assembly stays physically held")
		if index == 0:
			check(shot.global_position.z >= -2.93, "the piece launches on the holder's side of the wall")
			post.free()
			wall.free()
			await wait_real(0.1)
			check(not prop.carry_blocked and prop.visible, "the grip extends again when clear space opens")
			pose = prop.global_transform
			game.perform_action(1, "drop")
			check(game.pickups.get(prop.pickup_id) == prop and prop.get_instance_id() == identity and prop.remaining_parts == ids.slice(1), "partial drop preserves same body and exact missing component")
			check(prop.global_transform.is_equal_approx(pose) and not game.held_bodies.has(1), "partial drop releases in place")
			game.perform_action(1, "pickup", {"id": prop.pickup_id})
			if not check(game.held_bodies.get(1, -1) == prop.pickup_id and actor.remaining_parts == ids.slice(1), "partial reacquisition never restores fired component"):
				break
	check(actor.ammo == 0 and actor.remaining_parts.is_empty() and prop.remaining_parts.is_empty(), "full dismantling reaches zero without regenerated parts")
	check(not game.held_bodies.has(1) and (not prop.visible or prop.is_queued_for_deletion()), "depletion releases hold and removes ghost geometry")


func obstructed_quick_throws(actor: Node) -> void:
	var ids := Catalog.component_ids("chair")
	var prop: RumblePickup = game._new_pickup("chair", ids, actor.global_transform)
	game._take_hold(actor, prop)
	game._drive_holds()
	var aim: Vector3 = actor.get_aim_direction()
	var eye: Vector3 = actor.camera.global_position
	var wall := box(eye + aim * 0.55, Vector3(8, 4, 0.12))
	wall.look_at(wall.position + aim)
	await physics_frame
	for index in 2:
		# First piece intersects the wall; second is stranded far beyond it.
		var source := prop.component_world_transform(ids[index])
		var bounds: AABB = Catalog.component("chair", ids[index]).bounds
		var center: Vector3 = source * bounds.get_center()
		prop.drive_hold(prop.global_transform.translated(wall.position + aim * (8.0 * index) - center))
		prop.carry_blocked = true
		while game.projectiles.size() < 64:
			game.projectile_serial += 1
			var debris = game._spawn_shot(game.projectile_serial, 1, "chair", ids[0], 0.0,
				Transform3D(Basis.IDENTITY, Vector3(30, 52, 20)), Vector3.ZERO)
			debris.armed = false
		var serial: int = game.projectile_serial + 1
		game.perform_action(1, "quick_throw")
		if check(game.projectiles.has(serial), "blocked quick throw succeeds with a full projectile pool"):
			var shot = game.projectiles[serial]
			check((shot.position - wall.position).dot(aim) < 0.0, "blocked component releases on the player's side")
			check(shot.linear_velocity.dot(aim) > 0.0, "piece travels toward the aimed-at wall")
		check(prop.remaining_parts == ids.slice(index + 1) and game.projectiles.size() == 64, "click removes one part and replaces one projectile")
	game._release_hold(1, false)
	game._remove_drop(prop.pickup_id)
	wall.free()


func desk_followup(actor: Node) -> void:
	# Clear leftover fired pieces so stray debris cannot chip the fresh desk.
	for id in game.projectiles.keys():
		if game.projectiles.has(id):
			game._remove_shot(game.projectiles[id])
	var ids := Catalog.component_ids("desk")
	var prop: RumblePickup = game._new_pickup("desk", ids, actor.global_transform)
	game._take_hold(actor, prop)
	game._drive_holds()
	await wait_real(0.7)
	game.perform_action(1, "charge")
	await wait_real(Catalog.FULL_CHARGE_SECONDS)
	var drawer_pose := prop.component_world_transform(ids[0])
	var drawer_art := prop._bodies[ids[0]].get_node(NodePath(ids[0])) as Node3D
	check(drawer_art.global_position.distance_to(drawer_pose.origin) > 0.035, "wind-up moves the visible drawer off its physics pose")
	check(prop._model.position.length() > 0.035, "desk and articulated drawer wind up together")
	var serial: int = game.projectile_serial + 1
	game.perform_action(1, "fire")
	if check(game.projectiles.has(serial), "desk drawer launches"):
		check(game.projectiles[serial].charged == 1.0, "half-second hold fully charges drawer")
		game.attack_ready[1] = game._now() + 0.35
		game.perform_action(1, "charge")
		game.perform_action(1, "fire")
		game.perform_action(1, "fire")
		check(prop.remaining_parts == ids.slice(1), "buffer cannot fire before recovery")
		await wait_real(0.45)
		check(prop.remaining_parts == ids.slice(2), "early tap releases exactly one follow-up drawer")
		check(game.projectiles.has(serial + 1) and game.projectiles[serial + 1].charged < 0.01, "buffer adds no charge")
	game._release_hold(1)
	game._remove_drop(prop.pickup_id)


func held_shield(actor: Node) -> void:
	actor.protected_until = 0.0
	for id in game.projectiles.keys():
		if game.projectiles.has(id):
			game._remove_shot(game.projectiles[id])
	var chair_ids := Catalog.component_ids("chair")
	var chair: RumblePickup = game._new_pickup("chair", chair_ids, Transform3D(Basis.IDENTITY, Vector3(8, 50.05, 0)))
	game._take_hold(actor, chair)
	game._drive_holds()
	await wait_real(0.15)
	for member: RigidBody3D in [chair] + chair._bodies.values():
		check(member.collision_layer == RumbleProjectile.SHIELD_LAYER and member.collision_mask == RumbleProjectile.FLIGHT_LAYER, "held object only collides with projectiles")
	var before := chair.remaining_parts.size()
	var health: float = actor.health
	game.projectile_serial += 1
	var shot: RumbleProjectile = game._spawn_shot(game.projectile_serial, -1, "chair", "base", 0.0,
		Transform3D(Basis.IDENTITY, actor.global_position + Vector3(1, 1, 0)), Vector3.ZERO)
	shot.armed = true
	shot.impact_velocity = Vector3.LEFT * 20.0
	check(chair.shield_absorb(shot.mass, 20.0, "impact").parts >= 1, "unit: comparable piece chips the shield")
	game._shot_contact(shot, chair, shot.global_position, Vector3.UP)
	check(not shot.armed, "held object stops a thrown piece")
	check(chair.remaining_parts.size() < before, "blocked piece removes part of the shield")
	check(is_equal_approx(actor.health, health), "small blocked piece does not damage the holder")
	game._remove_shot(shot)
	game._release_hold(1)
	game._remove_drop(chair.pickup_id)

	for kind in ["chair", "server_rack"]:
		var ids := Catalog.component_ids(kind)
		var prop: RumblePickup = game._new_pickup(kind, ids, Transform3D(Basis.IDENTITY, Vector3(8, 50.05, 0)))
		game._take_hold(actor, prop)
		game._drive_holds()
		await wait_real(0.1)
		var hp: float = actor.health
		game.projectile_serial += 1
		var rocket: RumbleProjectile = game._spawn_shot(game.projectile_serial, -1, "rpg", "memo", 1.0,
			Transform3D(Basis.IDENTITY, actor.global_position + Vector3(1, 1, 0)), Vector3.ZERO)
		rocket.armed = true
		rocket.impact_velocity = Vector3.LEFT * 30.0
		game._shot_contact(rocket, prop, rocket.global_position, Vector3.UP)
		check(actor.health < hp, kind + " rocket penetration hurts the holder")
		if kind == "chair":
			check(not game.held_bodies.has(1) and not prop.available, "rocket destroys the chair shield")
		else:
			check(prop.remaining_parts.size() == 1, "rocket leaves the server rack at one part")
			game._release_hold(1)
			game._remove_drop(prop.pickup_id)
		actor.health = 100.0
		actor.protected_until = 0.0
		await wait_real(0.1)


func furniture_impact(actor: Node) -> void:
	var parts := Catalog.component_ids("chair")
	var pose := Transform3D(Basis.IDENTITY, Vector3(25, 50.05, 8))
	var prop: RumblePickup = game._new_pickup("chair", parts, pose)
	game.projectile_serial += 1
	var launch := pose.translated(Vector3(0, 0.6, 3))
	var shot: RumbleProjectile = game._spawn_shot(game.projectile_serial, actor.actor_id,
		"chair", "base", 0.0, launch, Vector3.FORWARD * 25.0)
	var debris_id := shot.projectile_id + 1
	shot.contacted.emit(shot, prop, prop.global_position, Vector3.BACK)

	var debris: RumbleProjectile = game.projectiles.get(debris_id)
	if check(is_instance_valid(debris), "furniture impact registers detached debris"):
		check(debris.owner_id == 0 and not debris.armed and not debris.freeze,
			"impact debris stays physical without an owner or damage")
		check(debris.component_id == parts[0] and prop.remaining_parts == parts.slice(1),
			"impact removes exactly the component spawned as debris")
		game._remove_shot(debris)
	game._remove_shot(shot)
	game._remove_drop(prop.pickup_id)


func debris_and_damage(actor: Node, victim: Node) -> void:
	game._release_hold(1)
	actor.set_weapon("")
	victim.protected_until = 0.0
	var rids: Array[RID] = victim.collision_rids()
	check(rids.size() == 11, "server victim has eleven collidable limbs")
	game.projectile_serial += 1
	var shot = game._spawn_shot(game.projectile_serial, 1, "chair", "seat", 0.0,
		Transform3D(Basis.IDENTITY, Vector3(20, 51, 8)), Vector3.ZERO)
	var serial: int = shot.projectile_id
	var health: float = victim.health
	# Headless matches normally mute their already initialized voice pool.
	var was_enabled: bool = game.audio.playback_enabled
	game.audio.playback_enabled = true
	var cues_before: int = game.audio.events_played
	# Deliver limb contacts through Main's real signal handler, including duplicates.
	shot.impact_velocity = Vector3.LEFT * 20.0
	shot.knockback = 17.0
	victim.velocity = Vector3.RIGHT * 5.0
	for limb in victim._rig.bodies:
		game._shot_contact(shot, limb, limb.global_position, Vector3.UP)
	check(is_equal_approx(victim.health, health - shot.damage), "one projectile damages same player only once across eleven limbs")
	check(victim._rig.stagger == 0.0, "a thrown chair hits a moving player without weakening movement controls")
	check(game.audio.events_played == cues_before + 1, "one body thud across all limb contacts, without UI tone or hard impact")
	game.audio.playback_enabled = was_enabled
	check(shot.has_hit(victim.actor_id), "Main records victim identity")
	check(game.projectiles.get(serial) == shot and not shot.is_queued_for_deletion() and not shot.freeze,
		"Main preserves physical projectile after hit")
	if not is_instance_valid(shot) or shot.is_queued_for_deletion():
		return
	check(shot.life > 24.0 and shot.life <= 25.0, "hit does not shorten 25-second debris lifetime")
	await wait_real(5.0)
	if not check(is_instance_valid(shot) and game.projectiles.has(serial), "hit debris survives and settles for 5s"):
		return
	check(not shot.armed and not shot.freeze, "rest disarms debris without deleting physical body")
	var pose: Transform3D = shot.global_transform
	actor.reset_at(Vector3(pose.origin.x, 50.05, pose.origin.z + 1.5))
	await wait_real(0.1)
	pose = shot.global_transform
	var existing: Array = game.pickups.keys()
	game.perform_action(1, "pickup_piece", {"id": serial})
	var recovered: Node
	for id in game.pickups:
		if id not in existing:
			recovered = game.pickups[id]
	check(not game.projectiles.has(serial), "pickup_piece consumes resting projectile identity")
	if check(recovered != null, "pickup_piece creates one-component pickup"):
		check(recovered.remaining_parts == PackedStringArray(["seat"]), "recovery retains exact single component")
		var bounds: AABB = Catalog.component("chair", "seat").bounds
		check((recovered.component_world_transform("seat") * bounds.get_center()).distance_to(pose.origin) < 0.001 and recovered.global_basis.is_equal_approx(pose.basis), "recovery preserves physical component world pose")
		await wait_real(0.1)
		game.perform_action(1, "drop")
		check(recovered.holder_id == 0 and recovered.collision_layer == RumbleProjectile.DEBRIS_LAYER and (recovered.collision_mask & 2) == 0, "recovered debris remains walk-through when dropped")
	game.projectile_serial += 1
	var timed = game._spawn_shot(game.projectile_serial, 1, "chair", "seat", 0.0,
		Transform3D(Basis.IDENTITY, Vector3(-20, 51, 8)), Vector3.ZERO)
	var timed_id: int = timed.projectile_id
	await wait_real(23.0)
	check(game.projectiles.has(timed_id), "contacted floor debris persists until near 25s, not first impact")
	var deadline := Time.get_ticks_msec() + 4000
	while game.projectiles.has(timed_id) and Time.get_ticks_msec() < deadline:
		await wait_real(0.1)
	check(not game.projectiles.has(timed_id), "Main cleans expired debris within bounded real physics time")


func knockout(actor: Node, victim: Node) -> void:
	victim.reset_at(Vector3(15, 50.05, 0))
	victim.protected_until = 0.0
	var identity: int = victim.get_instance_id()
	var rids: Array[RID] = victim.collision_rids()
	# Count actual bodies, including limbs outside actor's visual hierarchy.
	var body_count := game.find_children("*", "RigidBody3D", true, false).size()
	var started: float = game._now()
	game._damage(victim, actor.actor_id, 1000.0, Vector3.RIGHT * 3.0, "chair")
	check(victim.health == 0.0 and not victim.motor_enabled, "KO sets health zero and disables motors")
	check(absf(victim.dead_until - started - 3.0) < 0.15, "Main KO duration is three seconds")
	await wait_real(2.5)
	check(victim.health == 0.0 and victim.collision_rids() == rids, "same rig remains physical throughout KO")
	check(game.find_children("*", "RigidBody3D", true, false).size() <= body_count, "KO does not spawn duplicate ragdoll")
	var deadline := Time.get_ticks_msec() + 2000
	while victim.health <= 0.0 and Time.get_ticks_msec() < deadline:
		await wait_real(0.05)
	check(victim.health == 100.0 and victim.motor_enabled and victim.get_instance_id() == identity and victim.collision_rids() == rids, "Main respawn resets the same eleven bodies and restores motors")
	for limb: Array in victim.capture_physics():
		check(limb[0].is_finite() and limb[1].is_finite() and limb[2].is_finite(), "respawn body state finite")
