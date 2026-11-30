extends SceneTree

const Bot = preload("res://remake/rumble_bot.gd")
const Actor = preload("res://remake/rumble_actor.gd")
const Pickup = preload("res://remake/rumble_pickup.gd")
const Catalog = preload("res://remake/weapon_catalog.gd")

class Game:
	extends Node3D
	var phase := "running"
	var actors: Dictionary = {}
	var pickups: Dictionary = {}
	var projectiles: Dictionary = {}
	var charge_starts: Dictionary = {}
	var arena: Node3D
	var actions: Array[String] = []

	func perform_action(id: int, action: String, _payload: Dictionary) -> void:
		actions.append(action)
		if action == "charge":
			charge_starts[id] = Time.get_ticks_msec() * 0.001
		elif action in ["cancel", "fire", "shove", "counter"]:
			charge_starts.erase(id)

var failures := 0


func _initialize() -> void:
	call_deferred("_run")


func check(value: bool, message: String) -> void:
	if not value:
		failures += 1
		push_error(message)


func _run() -> void:
	var game := Game.new()
	root.add_child(game)
	var actor := Actor.new()
	actor.actor_id = 1
	game.add_child(actor)
	var enemy := Actor.new()
	enemy.actor_id = 2
	enemy.position = Vector3(0, 0, -10)
	game.add_child(enemy)
	game.actors = {1: actor, 2: enemy}
	actor.set_weapon("chair", Catalog.component_ids("chair"))
	await physics_frame
	await physics_frame
	var bot := Bot.new()
	bot.skill = 1.0
	bot.think(0.1, actor, game)
	check(bot._hold == 1.0 and game.actions.has("charge"), "Distant target chooses charged current component")
	check(bot._charge_component == actor.remaining_parts[0], "Charge tracks first remaining component")
	await create_timer(1.05).timeout
	bot.think(0.1, actor, game)
	check(game.actions.has("fire"), "Charged shot releases")
	var recovery: float = Catalog.component("chair", actor.remaining_parts[0]).recovery
	var now: float = Time.get_ticks_msec() * 0.001
	check(bot._attack_at - now >= recovery + 0.14 and bot._attack_at - now <= recovery + 0.41, "Recovery comes from current component")

	enemy.position.z = -5.0
	enemy.velocity.x = 2.0
	bot._attack_at = INF
	bot.think(0.1, actor, game)
	check(bot._hold == 0.2, "Nearby target chooses normal throw")
	var speed: float = Catalog.component("chair", actor.remaining_parts[0]).speed
	var expected_yaw: float = atan2(-2.0 * minf(5.0 / speed, 1.5), 5.0)
	check(is_equal_approx(actor.aim_yaw, expected_yaw), "Normal lead uses current component speed")
	enemy.position.z = -10.0
	bot.think(0.1, actor, game)
	expected_yaw = atan2(-2.0 * minf(10.0 / (speed * 1.45), 1.5), 10.0)
	check(is_equal_approx(actor.aim_yaw, expected_yaw), "Charged lead boosts same component speed")

	bot._charge_started = now
	game.charge_starts[1] = now
	bot._last_sight_at = now - 1.1
	enemy.health = 0.0
	bot.think(0.1, actor, game)
	check(not game.charge_starts.has(1) and bot._charge_started < 0.0, "Lost sight cancels authoritative charge")
	bot._charge_started = now
	game.charge_starts[1] = now
	actor.set_weapon("chair", PackedStringArray([actor.remaining_parts[-1]]))
	bot.think(0.1, actor, game)
	check(not game.charge_starts.has(1) and bot._charge_started < 0.0, "Same-kind component change cancels charge")
	bot._charge_kind = actor.weapon_kind
	bot._charge_component = actor.remaining_parts[0]
	bot._charge_started = now
	bot.think(0.1, actor, game)
	check(bot._charge_started < 0.0, "Authoritative state clear discards local hold")

	actor.set_weapon("", PackedStringArray())
	var pickup := Pickup.new()
	pickup.kind = "cabinet"
	pickup.pickup_id = 245
	pickup.position = Vector3(0, 0, -1.5)
	game.add_child(pickup)
	game.pickups[245] = pickup
	await physics_frame
	await physics_frame
	var eye := actor.position + Vector3.UP * 1.4
	check(bot._visible(actor, eye, pickup.interaction_point(), pickup), "Target bounds do not self-occlude")
	game.actions.clear()
	bot.think(0.1, actor, game)
	check(game.actions.has("pickup"), "Large pickup uses bounds interaction")
	check(bot._unreachable.has(245), "Rejected authoritative pickup is temporarily skipped")
	bot._pickup_at = 0.0
	game.actions.clear()
	bot.think(0.1, actor, game)
	check(not game.actions.has("pickup"), "Rejected pickup does not repeat")
	var blocker := StaticBody3D.new()
	blocker.collision_layer = 4
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(3, 3, 0.1)
	shape.shape = box
	blocker.add_child(shape)
	blocker.position = Vector3(0, 1.4, -0.5)
	game.add_child(blocker)
	await physics_frame
	await physics_frame
	check(not bot._visible(actor, eye, pickup.interaction_point(), pickup), "Other pickup geometry occludes target")
	blocker.collision_layer = 1
	await physics_frame
	await physics_frame
	check(not bot._visible(actor, eye, pickup.interaction_point(), pickup), "Arena geometry occludes target")
	game.free()
	print("Bot component checks: ", "PASS" if failures == 0 else str(failures) + " failures")
	quit(0 if failures == 0 else 1)
