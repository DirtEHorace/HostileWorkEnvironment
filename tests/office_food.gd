extends SceneTree

const Catalog = preload("res://remake/weapon_catalog.gd")
var game: Node
var employee: RumbleActor
var failures := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func food_at(kind: String) -> RumblePickup:
	for prop: RumblePickup in game.pickups.values():
		if prop.kind == kind and not prop.dynamic_drop:
			return prop
	return null


func take(kind: String, approach: Vector3) -> void:
	var supply := food_at(kind)
	var at := supply.global_position
	employee.reset_at(Vector3(at.x, at.y - (1.1 if kind == "rotten_banana" else 0.8), at.z) + approach)
	game._release_hold(1, false)
	await physics_frame
	var start: float = game._now()
	game.perform_action(1, "pickup", {"id": supply.pickup_id})
	var held: RumblePickup = employee._rig.held_pickup
	check(is_instance_valid(held) and held != supply and held.kind == kind and not supply.available, kind + " is held separately from its source")
	var delay: float = float(game.pickup_returns.get(supply.pickup_id, 0.0)) - start
	check(absf(delay - float(Catalog.FOOD[kind].respawn)) < 0.05, kind + " starts its respawn timer on pickup")


func run() -> void:
	game = load("res://remake/Rumble.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	await physics_frame
	preload("res://tests/match_fixture.gd").stage(game)
	game.set_physics_process(false)
	game.set_process(false)
	employee = game.actors[1]
	check(not food_at("apple").available, "food is dormant in setup")
	game.phase = "running"
	await physics_frame
	await take("sandwich", Vector3.FORWARD)
	employee.health = 20.0
	game.perform_action(1, "killstreak")
	check(is_equal_approx(employee.health, 95.0) and employee.weapon_kind.is_empty(), "F eats the sandwich for 75 HP in the break room")
	await take("apple", Vector3.BACK)
	employee.health = 90.0
	game.perform_action(1, "killstreak")
	check(is_equal_approx(employee.health, 100.0) and employee.weapon_kind.is_empty(), "F eats the apple and caps at 100 HP")
	await take("rotten_banana", Vector3.LEFT)
	employee.protected_until = game._now() + 10.0
	game.perform_action(1, "killstreak")
	check(employee.poisoned and employee.health == 100.0, "banana starts poison without instant damage")
	game._update_food_poison(2.0)
	game.ui.update_hud({"health": employee.health, "poisoned": employee.poisoned})
	check(employee.poisoned and is_equal_approx(employee.health, 92.0) and game.ui._health_bar.get_theme_stylebox("fill") == game.ui._poison_fill, "poison ticks through protection and colors the health bar")
	game._update_food_poison(3.0)
	game.ui.update_hud({"health": employee.health, "poisoned": employee.poisoned})
	check(not employee.poisoned and is_equal_approx(employee.health, 80.0), "poison ends after five seconds and deals 20 damage")
	check(game.ui._health_bar.get_theme_stylebox("fill") != game.ui._poison_fill, "the health bar returns to its normal color")
	check(employee.score == 0, "eating food awards no score")

	game.next_event = 0.0
	game.remaining = 120.0
	game._process(0.0)
	check(not food_at("apple").available and not food_at("sandwich").available and not food_at("rotten_banana").available, "office restock leaves food timers alone")
	for kind: String in Catalog.FOOD:
		var supply := food_at(kind)
		game.pickup_returns[supply.pickup_id] = game._now()
		game._process(0.0)
		check(supply.available, kind + " returns when its timer is due")
		employee.reset_at(Vector3(0, 40, 0))
		var serving: RumblePickup = game._new_pickup(kind, Catalog.component_ids(kind), Transform3D(Basis.IDENTITY, employee.position))
		game._take_hold(employee, serving)
		game._drive_holds(0.1)
		game.charge_starts[1] = game._now() - 1.0
		game.attack_ready.erase(1)
		game.perform_action(1, "fire")
		var shot: RumbleProjectile = game.projectiles.get(game.projectile_serial)
		if not is_instance_valid(shot):
			check(false, kind + " can be thrown")
			continue
		var life: float = Catalog.FOOD[kind].throw_life
		var damage: float = Catalog.FOOD[kind].damage
		check(shot.kind == kind and shot.damage == damage and shot.life == life, kind + " uses fixed damage and starts its lifetime at release")
		var target: RumbleActor = game.actors[-1]
		target.reset_at(Vector3(0, 40, -5))
		game._shot_contact(shot, target, target.position + Vector3.UP, Vector3.BACK)
		check(target.health == 100.0 - damage and not target.poisoned, kind + " deals impact damage without applying its eating effect")
		shot.simulate(life - 0.1)
		check(game.projectiles.has(shot.projectile_id), kind + " still exists before expiry")
		shot.simulate(0.11)
		check(not game.projectiles.has(shot.projectile_id), kind + " expires even without touching the ground")
	game.leave_session()
	game.queue_free()
	await process_frame
	print("OFFICE FOOD: ", "PASS" if failures == 0 else "FAIL")
	quit(int(failures != 0))
