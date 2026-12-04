extends SceneTree
## Floor Manager: a server-owned non-combatant who sweeps up dropped furniture
## and spent debris, leaves reserved/objective loot alone, and replicates.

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
		push_error("Floor Manager: " + message)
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
	print("FLOOR MANAGER: %s (%d checks, %d failures)" % ["PASS" if failures == 0 else "FAIL", checks, failures])
	quit(0 if failures == 0 else 1)


func make_drop(kind: String, at: Vector3) -> RumblePickup:
	var prop: RumblePickup = game._new_pickup(kind, Catalog.component_ids(kind), Transform3D(Basis.IDENTITY, at))
	prop.freeze = true
	prop.linear_velocity = Vector3.ZERO
	return prop


func wait_gone(container: Dictionary, id: int, seconds: float) -> bool:
	var deadline := Time.get_ticks_msec() + int(seconds * 1000.0)
	while container.has(id) and Time.get_ticks_msec() < deadline:
		await wait_real(0.1)
	return not container.has(id)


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
	await wait_real(0.4)

	var open: Vector3 = game.arena.spawn_points[0] + Vector3.UP * 0.05
	game._spawn_floor_manager()
	var fm = game.floor_manager
	if not check(is_instance_valid(fm), "the server spawns a floor manager"):
		await finish()
		return
	fm.global_position = open
	await wait_real(0.1)

	check(fm.collision_layer == 0, "the floor manager is not on a collision layer")
	check(not game.actors.values().has(fm), "the floor manager is not an employee")
	check(not fm.has_method("take_hit"), "the floor manager cannot be damaged")

	var near: Vector3 = open + Vector3(0.7, 0.25, 0.0)

	# An armed throw is still in flight: leave it for the projectile system.
	var armed = game._spawn_shot(9001, 0, "keyboard", "spacebar", 0.0, Transform3D(Basis.IDENTITY, near), Vector3.ZERO)
	armed.freeze = true
	check(game.floor_manager_target(fm.global_position).is_empty(), "armed projectiles are not litter")
	game._remove_shot(armed)

	# Objective loot and power tools are recovered elsewhere, never swept away.
	var key: RumblePickup = make_drop("helicopter_key", near)
	check(game.floor_manager_target(fm.global_position).is_empty(), "objective items stay recoverable")
	game._remove_drop(key.pickup_id)
	var saw: RumblePickup = make_drop("chainsaw", near)
	check(game.floor_manager_target(fm.global_position).is_empty(), "power tools are not swept away")
	game._remove_drop(saw.pickup_id)

	# Spent debris is swept up.
	var debris = game._spawn_shot(9002, 0, "keyboard", "spacebar", 0.0, Transform3D(Basis.IDENTITY, near), Vector3.ZERO)
	debris.armed = false
	debris.freeze = true
	var pick: Dictionary = game.floor_manager_target(fm.global_position)
	check(int(pick.get("id", -1)) == debris.projectile_id, "spent debris is targeted")
	check(String(pick.get("kind", "")) == "debris", "spent debris is labelled as debris")
	check(await wait_gone(game.projectiles, debris.projectile_id, 5.0), "the floor manager sweeps spent debris")
	check(fm.collected >= 1, "sweeping increments the collected count")

	# Player-dropped furniture is swept up too.
	var chair: RumblePickup = make_drop("chair", near)
	check(await wait_gone(game.pickups, chair.pickup_id, 5.0), "the floor manager collects dropped furniture")
	check(fm.collected >= 2, "furniture counts toward cleanup")

	# The snapshot and client application both carry her.
	var state: Dictionary = game._snapshot()
	check(state.has("floor_manager") and not state.floor_manager.is_empty(), "snapshots replicate the floor manager")
	var ghost = preload("res://remake/rumble_floor_manager.gd").new()
	root.add_child(ghost)
	ghost.apply_physics(fm.capture_physics(), true)
	check(ghost.global_position.distance_to(fm.global_position) < 0.01, "clients apply the floor manager pose")
	ghost.free()

	# With nothing left to clean she keeps patrolling rather than freezing.
	var before: Vector3 = fm.global_position
	await wait_real(2.5)
	check(fm.global_position.distance_to(before) > 0.2, "with a clean floor she keeps patrolling")

	await finish()
