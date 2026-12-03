extends SceneTree

const Game = preload("res://remake/rumble_game.gd")
const DeskSupplies = preload("res://remake/desk_supplies.gd")
const Catalog = preload("res://remake/weapon_catalog.gd")
const Fixture = preload("res://tests/match_fixture.gd")

var game: Game
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func _toss(id: int, index: int) -> void:
	var kit: DeskSupplies = game.desk_kits[id]
	var aim := kit.items[index].global_position + Vector3.UP * 0.035 - kit.eye()
	var command := {"round": game.round_number, "index": index, "desk_y": atan2(-aim.x, -aim.z),
		"desk_p": atan2(aim.y, Vector2(aim.x, aim.z).length())}
	game.perform_action(id, "desk_grab", command)
	check(kit.modes[index] == DeskSupplies.IN_HAND, "Interact grabs " + DeskSupplies.NAMES[index])
	game.perform_action(id, "desk_toss", command)
	check(kit.modes[index] == DeskSupplies.IN_FLIGHT, "Attack throws " + DeskSupplies.NAMES[index])


func _pop(id: int, index: int, at: Vector3) -> void:
	var kit: DeskSupplies = game.desk_kits[id]
	kit.items[index].global_position = at
	kit.speeds[index] = Vector3.ZERO
	kit.ages[index] = DeskSupplies.GRENADE_DELAY
	kit.step(0.01, game.actors[id], game.actors)
	check(kit.modes[index] == DeskSupplies.SPENT and not kit.items[index].visible, "Spent grenade is hidden and cannot be reused")


func _run() -> void:
	game = load("res://remake/Rumble.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	await physics_frame
	Fixture.stage(game)
	await physics_frame
	var kit: DeskSupplies = game.desk_kits[1]
	var other_id := -1
	var slot: int = game.desk_slots[other_id]
	var desk: RumblePickup = game.pickups[game.arena.workstation_desks[slot]]
	var own_desk: RumblePickup = game.pickups[game.arena.workstation_desks[game.desk_slots[1]]]
	check(kit.items[DeskSupplies.SMOKE_GRENADE].visible and kit.items[DeskSupplies.EXPLOSIVE_GRENADE].visible,
		"Each workstation starts with both grenades")

	_toss(1, DeskSupplies.SMOKE_GRENADE)
	var smoke_start := game._now()
	_pop(1, DeskSupplies.SMOKE_GRENADE, desk.position + Vector3.UP)
	check(game.desk_smoke_until >= smoke_start + 5.0 and game.desk_smoke_until <= game._now() + 5.001,
		"Smoke is scheduled for five seconds")
	var snapshot_start := game._now()
	var state := game._snapshot()
	check(float(state.desk_smoke) > 0.0 and float(state.desk_smoke) <= game.desk_smoke_until - snapshot_start + 0.001
		and float(state.desk_smoke) >= game.desk_smoke_until - game._now() - 0.001, "Join state carries the remaining room smoke")
	var replica: DeskSupplies = DeskSupplies.new()
	game.add_child(replica)
	replica.build(kit.keyboard, kit.chair, game.actors[1], 0)
	replica.apply(kit.capture(), true)
	check(not replica.items[DeskSupplies.SMOKE_GRENADE].visible, "Replicas hide spent grenades")
	replica.free()
	kit.step(4.9, game.actors[1], game.actors)
	check(kit.modes[DeskSupplies.SMOKE_GRENADE] == DeskSupplies.SPENT, "Smoke does not restock early")
	kit.step(0.1, game.actors[1], game.actors)
	check(kit.modes[DeskSupplies.SMOKE_GRENADE] == DeskSupplies.ON_DESK, "Smoke restocks after five seconds of setup")

	_toss(1, DeskSupplies.EXPLOSIVE_GRENADE)
	var blast_start := game._now()
	_pop(1, DeskSupplies.EXPLOSIVE_GRENADE, desk.position + Vector3.UP)
	check(game.desk_fire_until == game.desk_smoke_until and game.desk_fire_until >= blast_start + 5.0,
		"Explosive starts five seconds of office fire and smoke")
	check(float(game._snapshot().desk_fire) > 0.0, "Office fire is replicated to joining clients")
	var victim_kit: DeskSupplies = game.desk_kits[other_id]
	var monitor: RumblePickup = game.pickups[game.arena.workstation_monitors[slot]]
	var keyboard: RumblePickup = game.pickups[game.arena.workstation_keyboards[slot]]
	check(not monitor.available and not keyboard.available and victim_kit.modes[1] == DeskSupplies.SCATTERED,
		"The affected cubicle loses its computer and loose supplies")
	check(not desk.available and not desk.visible and desk.collision_layer == 0, "Blast removes the occupied desk and its collider")
	check(own_desk.available and game.actors[other_id].health == 100.0, "Blast leaves other desks and employee health alone")
	if game.desk_blast_returns.has(slot):
		var deadline: float = game.desk_blast_returns[slot]
		check(deadline >= blast_start + 5.0 and deadline <= game._now() + 5.001, "Desk respawn is scheduled for five seconds")
		game._restore_blasted_desks(deadline - 0.01)
		check(not desk.available, "Desk stays destroyed before its deadline")
		game._restore_blasted_desks(deadline)
		check(desk.available and desk.visible and desk.collision_layer != 0, "Desk respawns with its model and collider at the deadline")
		check(monitor.available and keyboard.available, "Cleared equipment is restored with the desk")
	else:
		check(false, "Blast schedules the target desk")

	victim_kit.step(5.0, game.actors[other_id], game.actors)
	kit.step(5.0, game.actors[1], game.actors)
	check(victim_kit.modes[1] == DeskSupplies.ON_DESK and kit.modes[DeskSupplies.EXPLOSIVE_GRENADE] == DeskSupplies.ON_DESK,
		"Loose items and the used explosive restock during setup")
	_toss(other_id, DeskSupplies.SMOKE_GRENADE)
	_toss(1, DeskSupplies.SMOKE_GRENADE)
	_pop(1, DeskSupplies.SMOKE_GRENADE, own_desk.position + Vector3.UP)
	game.desk_smoke_until = 0.0
	var own_slot: int = game.desk_slots[1]
	game.phase = "running"
	check(game.desk_smoke_until > game._now() and game.desk_kits.is_empty(), "The buzzer preserves the effect of a grenade already thrown")
	var explosive: RumblePickup
	for prop: RumblePickup in game.pickups.values():
		if prop.get_meta("desk_grenade_slot", -1) != own_slot:
			continue
		check(prop.kind != "smoke_grenade", "The buzzer does not replenish a grenade still cooling down")
		if prop.kind == "explosive_grenade":
			explosive = prop
	check(is_instance_valid(explosive), "A ready grenade is carried over as a combat pickup")
	if is_instance_valid(explosive):
		var player: RumbleActor = game.actors[1]
		player.set_pose(Vector3(5, 0.08, 8), 0.0, 0.0)
		game._take_hold(player, explosive)
		explosive.drive_hold(game._hold_pose(player, explosive))
		game.perform_action(1, "charge")
		game.perform_action(1, "fire")
		var shot: RumbleProjectile = game.projectiles.get(game.projectile_serial)
		check(shot != null and shot.kind in Catalog.DESK_GRENADES and not game.pickups.has(explosive.pickup_id),
			"Using a live grenade consumes its pickup")
		if shot and shot.kind in Catalog.DESK_GRENADES:
			shot.simulate(DeskSupplies.GRENADE_DELAY + 0.01)
			check(not game.projectiles.has(shot.projectile_id) and game.desk_fire_until > game._now(), "A live grenade detonates and leaves no recoverable debris")
			for prop: RumblePickup in game.pickups.values():
				check(prop.get_meta("desk_grenade_slot", -1) != own_slot, "The used grenade is not restocked after combat starts")
	game._begin_round()
	check(game.desk_smoke_until == 0.0 and game.desk_fire_until == 0.0 and game.desk_kits[1].items[DeskSupplies.SMOKE_GRENADE].visible,
		"A new round clears smoke and fire and resets the desk supply")
	game.leave_session()
	print("DESK GRENADES: %d failures" % failures)
	quit(0 if failures == 0 else 1)
