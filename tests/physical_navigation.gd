extends SceneTree

const Arena = preload("res://remake/office_arena.gd")
const Actor = preload("res://remake/rumble_actor.gd")
const Bot = preload("res://remake/rumble_bot.gd")
const Pickup = preload("res://remake/rumble_pickup.gd")

class Game:
	extends Node3D
	var phase := "running"
	var actors: Dictionary = {}
	var pickups: Dictionary = {}
	var projectiles: Dictionary = {}
	var charge_starts: Dictionary = {}
	var arena: RumbleArena
	var actions: Array[String] = []

	func perform_action(_id: int, _action: String, _payload: Dictionary) -> void:
		actions.append(_action)

var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func _run() -> void:
	var game := Game.new()
	root.add_child(game)
	current_scene = game
	game.arena = Arena.new()
	game.add_child(game.arena)
	for id in game.arena.pickup_spawns.size():
		var entry: Dictionary = game.arena.pickup_spawns[id]
		var prop := Pickup.new()
		prop.pickup_id = id
		prop.kind = entry.kind
		prop.position = entry.position
		prop.rotation.y = entry.yaw
		prop.home_position = entry.position
		prop.support_id = entry.get("support_id", -1)
		game.add_child(prop)
		game.arena.track_pickup(prop)
		game.pickups[id] = prop
	var actor := Actor.new()
	actor.actor_id = 1
	actor.position = Vector3(-5, 0, 9)
	game.add_child(actor)
	var enemy := Actor.new()
	enemy.actor_id = 2
	enemy.simulation_enabled = false
	enemy.position = Vector3(5, 0, 9)
	game.add_child(enemy)
	# The frozen target marks the route endpoint. Its limbs must not form a
	# static platform the navigating actor can climb instead of reaching it.
	for body: RigidBody3D in enemy._rig.bodies:
		body.collision_layer = 0
		body.collision_mask = 0
	game.actors = {1: actor, 2: enemy}
	while not game.arena.navigation_ready:
		await physics_frame
	await physics_frame
	check(game.pickups.size() == game.arena.pickup_spawns.size(), "Authored office and grounds pickups")
	check(actor.collision_rids().size() > 1, "Actor exposes physical ragdoll bodies")
	for rid in actor.collision_rids():
		check(rid in game.arena._excluded, "Initial graph excludes external ragdoll bodies")
	var nodes: int = game.arena._graph.get_point_count()
	var desk: RumblePickup = game.pickups[0]
	var home: Transform3D = desk.global_transform
	desk.freeze = true
	# Remove the supported stack so it cannot mask the desk reservation checks.
	for prop: RumblePickup in game.pickups.values():
		if prop.support_id == desk.pickup_id:
			prop.set_available(false)
	for state in ["held", "moved", "rotated", "unavailable"]:
		desk.global_transform = home
		desk.set_available(state != "unavailable")
		desk.holder_id = 1 if state == "held" else 0
		if state == "moved":
			desk.global_position += Vector3(3, 0, 0)
		if state == "rotated":
			desk.rotate_y(PI * 0.5)
		check(game.arena._clear(home.origin, home.origin), "%s desk releases original reservation" % state)
		check(not game.arena.get_route(home.origin + Vector3.UP, Vector3(home.origin.x, 0, -10)).is_empty(), "%s elevated feet recover to walk floor" % state)
	check(nodes == game.arena._graph.get_point_count(), "Moving props does not rebuild graph")
	var idle_bot := Bot.new()
	actor.motor_enabled = false
	var idle: Dictionary = idle_bot.think(1.0 / 60.0, actor, game)
	check(idle.move == Vector2.ZERO and not idle.jump and not idle.sprint and game.actions.is_empty(), "Inactive motors receive no movement or repeated actions")
	actor.motor_enabled = true
	var all_pickups: Dictionary = game.pickups
	game.pickups = {desk.pickup_id: desk}
	desk.set_available(true)
	desk.holder_id = 2
	idle_bot.think(1.0 / 60.0, actor, game)
	check(idle_bot._pickup_id == -1 and not game.actions.has("pickup"), "Visible held rigid pickup is never a candidate")
	game.pickups = all_pickups
	desk.holder_id = 0
	desk.set_available(true)
	desk.global_transform = home
	for x in [-11.0, 11.0]:
		for height in [0.0, 3.6]:
			var feet := Vector3(x, height, 17 if height == 0.0 else 7)
			var route: PackedVector3Array = game.arena.get_route(feet + Vector3.UP * 0.3, Vector3(x, 1.8, 12) + Vector3.UP * 0.3)
			check(not route.is_empty(), "Spring-offset feet route onto either stair")
			if not route.is_empty():
				check(route[0].distance_to(feet) < 0.05, "Route starts on actual support")
	# A live relocated obstacle is not architecture; local body sweeps must
	# negotiate its new location without changing the authored graph.
	desk.freeze = false
	desk.global_position = Vector3(0, home.origin.y, 9)
	desk.linear_velocity = Vector3(0.15, 0, 0)
	await physics_frame
	check(not game.arena.get_route(Vector3(-5, 0, 9), Vector3(5, 0, 9)).is_empty(), "Moved rigid prop leaves global route available")
	var journeys: Array = [[Vector3(-5, 0, 9), Vector3(5, 0, 9)]]
	for x in [-11.0, 11.0]:
		journeys.append([Vector3(x, 0, 17), Vector3(x, 3.6, 7)])
		journeys.append([Vector3(x, 3.6, 7), Vector3(x, 0, 17)])
	for journey: Array in journeys:
		actor.reset_at(journey[0])
		actor.set_weapon("chair")
		enemy.set_pose(journey[1], 0, 0)
		enemy.protected_until = INF
		var bot := Bot.new()
		var arrived := false
		for frame in range(1800):
			# Route/choice timers use wall time; force refresh periodically in fast runs.
			if frame % 48 == 0:
				bot._route_at = 0.0
			actor.simulate(1.0 / 60.0, bot.think(1.0 / 60.0, actor, game))
			await physics_frame
			if actor.global_position.distance_to(journey[1]) < 0.9:
				arrived = true
				break
		check(arrived, "Motor bot route %s -> %s ended at %s" % [journey[0], journey[1], actor.global_position])
		print("PHYSICAL ROUTE %s -> %s arrived=%s feet=%s" % [journey[0], journey[1], arrived, actor.global_position])
	print("PHYSICAL NAVIGATION: %d failures" % failures)
	game.queue_free()
	await process_frame
	quit(0 if failures == 0 else 1)
