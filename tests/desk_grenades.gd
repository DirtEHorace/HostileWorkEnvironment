extends SceneTree

const Game = preload("res://remake/rumble_game.gd")
const DeskSupplies = preload("res://remake/desk_supplies.gd")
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
	replica.build(kit.keyboard, kit.chair)
	replica.apply(kit.capture(), true)
	check(not replica.items[DeskSupplies.SMOKE_GRENADE].visible, "Replicas hide spent grenades")
	replica.free()

	_toss(1, DeskSupplies.EXPLOSIVE_GRENADE)
	var blast_start := game._now()
	_pop(1, DeskSupplies.EXPLOSIVE_GRENADE, desk.position + Vector3.UP)
	check(not desk.available and not desk.visible and desk.collision_layer == 0, "Blast removes the occupied desk and its collider")
	check(own_desk.available and game.actors[other_id].health == 100.0, "Blast leaves other desks and employee health alone")
	if game.desk_blast_returns.has(slot):
		var deadline: float = game.desk_blast_returns[slot]
		check(deadline >= blast_start + 5.0 and deadline <= game._now() + 5.001, "Desk respawn is scheduled for five seconds")
		game._restore_blasted_desks(deadline - 0.01)
		check(not desk.available, "Desk stays destroyed before its deadline")
		game._restore_blasted_desks(deadline)
		check(desk.available and desk.visible and desk.collision_layer != 0, "Desk respawns with its model and collider at the deadline")
	else:
		check(false, "Blast schedules the target desk")

	_toss(other_id, DeskSupplies.SMOKE_GRENADE)
	game.desk_smoke_until = 0.0
	game.phase = "running"
	check(game.desk_smoke_until > game._now() and game.desk_kits.is_empty(), "The buzzer preserves the effect of a grenade already thrown")
	game._begin_round()
	check(game.desk_smoke_until == 0.0 and game.desk_kits[1].items[DeskSupplies.SMOKE_GRENADE].visible, "A new round clears smoke and resets the desk supply")
	game.leave_session()
	print("DESK GRENADES: %d failures" % failures)
	quit(0 if failures == 0 else 1)
