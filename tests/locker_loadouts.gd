extends SceneTree
## Break-room lockers and alt abilities: the safe zone, locker choices, Hot Seat,
## Riot Shield, and the monitor's default throw versus its Mini Computers alt.

const Catalog = preload("res://remake/weapon_catalog.gd")
const LoadoutRules = preload("res://remake/loadouts.gd")
var game: Node
var failures := 0
var checks := 0


func _initialize() -> void:
	_run.call_deferred()


func check(value: bool, message: String) -> bool:
	checks += 1
	if not value:
		failures += 1
		push_error("Lockers: " + message)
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
	print("LOCKERS: %s (%d checks, %d failures)" % ["PASS" if failures == 0 else "FAIL", checks, failures])
	quit(0 if failures == 0 else 1)


func arm(actor: Node, kind: String) -> void:
	var prop = game._new_pickup(kind, Catalog.component_ids(kind), Transform3D(Basis.IDENTITY, actor.position + Vector3(0, 1.0, -1.2)))
	game._take_hold(actor, prop)
	await wait_real(0.4)


func aim_at(actor: Node, at: Vector3) -> void:
	var offset: Vector3 = at - actor.position
	actor.aim_yaw = atan2(-offset.x, -offset.z)
	actor.aim_pitch = 0.0


func throw_part(id: int) -> void:
	game.attack_ready.erase(id)
	var actor = game.actors[id]
	game.perform_action(id, "charge", {"yaw": actor.aim_yaw, "pitch": 0.0})
	game.perform_action(id, "fire", {"yaw": actor.aim_yaw, "pitch": 0.0})


func shot_at(target: Node, owner: int, kind: String, from: Vector3) -> Node:
	var spec: Dictionary = Catalog.component(kind, Catalog.component_ids(kind)[0])
	game.projectile_serial += 1
	var at: Vector3 = target.position + Vector3.UP
	var shot = game._spawn_shot(game.projectile_serial, owner, kind, spec.id if spec.has("id") else Catalog.component_ids(kind)[0], 0.0, Transform3D(Basis.IDENTITY, at), (at - from).normalized() * 12.0)
	shot.impact_velocity = (at - from).normalized() * 12.0
	return shot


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
	var floor_body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = Vector3(80, 1, 80)
	floor_body.add_child(shape)
	floor_body.position = Vector3(0, 49.5, 0)
	game.add_child(floor_body)
	var actor = game.actors[1]
	var victim = game.actors[-1]
	for employee in game.actors.values():
		game._release_hold(employee.actor_id)
		employee.set_weapon("")
		employee.reset_at(Vector3(30 + employee.actor_id * 3, 50.05, 30))
	for id: int in game.actors:
		game.loadouts[id] = PackedStringArray()

	# Lockers: one per employee, inside the break room, all distinct.
	var slots := {}
	for id: int in game.actors:
		slots[game.locker_index(id)] = true
	check(slots.size() == game.actors.size() and not slots.has(-1), "every employee gets a distinct locker")
	check(game.locker_index(1) == 0, "the first human gets the first locker")
	for index in game.arena.LOCKER_COUNT:
		check(game.arena.in_break_room(game.arena.locker_point(index)), "locker %d stands inside the break room" % index)
	check(Array(LoadoutRules.locker_kinds()) == ["chair", "monitor", "desk", "table"], "locker lists only items that have an alt to pick")

	game._begin_round()
	var chair: Vector3 = actor.position
	game.commands[1] = {"move": Vector2.UP, "jump": true}
	await wait_real(0.3)
	check(actor.position.is_equal_approx(chair) and actor.at_workstation, "setup pins employee to chair")
	for kind in ["chair", "table", "desk", "copier"]:
		game.perform_action(1, "purchase", {"kind": kind, "buy": true, "round": game.round_number})
	check(Array(game.loadouts[1]) == ["chair", "table"], "two credits buy exactly two valid upgrades")
	for kind in ["table", "chair"]:
		game.perform_action(1, "purchase", {"kind": kind, "buy": false, "round": game.round_number})
	game.perform_action(1, "purchase", {"kind": "monitor", "buy": true, "round": game.round_number})
	check(Array(game.loadouts[1]) == ["monitor"], "refund restores purchasing power")
	game.ui._select_app(true)
	game.ui._composer.text = "unfinished draft"
	game._process(game.remaining)
	check(not game.ui.desktop.visible and game.ui._composer.text.is_empty(), "round releases focus and clears unfinished chat")
	var locker_spot: Vector3 = game.arena.locker_point(game.locker_index(1))
	actor.reset_at(locker_spot + Vector3.UP * 0.05)
	await wait_real(0.3)
	game.perform_action(1, "purchase", {"kind": "desk", "buy": true, "round": game.round_number})
	check(not game.uses_alt(1, "desk"), "returning to lockers cannot bypass the setup deadline")
	var state: Dictionary = game._snapshot()
	var mine: Dictionary = {}
	for person: Dictionary in state.actors:
		if person.id == 1:
			mine = person
	check(mine.has("alts") and PackedStringArray(mine.alts) == PackedStringArray(["monitor"]), "snapshot replicates locker choices")

	# Safe zone: nothing inside the break room can be hurt, and no attacks start there.
	victim.reset_at(locker_spot + Vector3(0, 0.05, 1.2))
	await wait_real(0.3)
	victim.protected_until = 0.0
	var safe_health: float = victim.health
	game._damage(victim, 1, 25.0, Vector3.ZERO, "shove")
	check(victim.health == safe_health, "employees in the break room take no damage")
	await arm(actor, "chair")
	game.perform_action(1, "charge", {"yaw": actor.aim_yaw, "pitch": 0.0})
	check(not game.charge_starts.has(1), "attacks cannot start inside the break room")
	game._release_hold(1)

	# Default monitor throws a projectile; the alt deploys a CRT bot.
	actor.reset_at(Vector3(0, 50.05, 0))
	victim.reset_at(Vector3(6, 50.05, 0))
	await wait_real(0.4)
	for employee in game.actors.values():
		employee.protected_until = 0.0
	game.loadouts[1] = PackedStringArray()
	await arm(actor, "monitor")
	aim_at(actor, victim.position)
	var shots: int = game.projectiles.size()
	throw_part(1)
	check(game.minions.is_empty() and game.projectiles.size() == shots + 1, "default monitor throws its part")
	game.loadouts[1] = PackedStringArray(["monitor"])
	await arm(actor, "monitor")
	aim_at(actor, victim.position)
	throw_part(1)
	check(game.minions.size() == 1, "Mini Computers alt deploys a CRT bot")
	game._clear_minions()

	# Hot Seat: a chair hit pins the target for half a second.
	game.loadouts[1] = PackedStringArray(["chair"])
	await arm(actor, "chair")
	aim_at(actor, victim.position)
	throw_part(1)
	var seat_shot = game.projectiles.get(game.projectile_serial)
	check(seat_shot != null and seat_shot.has_meta("hot_seat"), "Hot Seat chair pieces are marked")
	if seat_shot:
		var chair_damage: float = Catalog.component("chair", seat_shot.component_id).damage
		check(is_equal_approx(seat_shot.damage, chair_damage * 0.70), "Hot Seat deals 30% less damage than a normal chair throw")
		seat_shot.impact_velocity = Vector3(12, 0, 0)
		game._shot_contact(seat_shot, victim, victim.position + Vector3.UP, Vector3.LEFT)
	var seated_for: float = victim.seated_until - game._now()
	check(seated_for > 0.35 and seated_for <= 0.501, "a Hot Seat hit pins the target for half a second")
	var pinned_at: Vector3 = victim.position
	game.commands[-1] = {"move": Vector2(0, -1), "yaw": victim.aim_yaw, "pitch": 0.0, "sprint": true, "jump": true}
	await wait_real(0.2)
	check(Vector2(victim.position.x - pinned_at.x, victim.position.z - pinned_at.z).length() < 0.6, "a seated employee cannot walk away")
	check(game._snapshot().actors.any(func(p: Dictionary) -> bool: return p.id == -1 and float(p.seat) > 0.0), "seat time replicates")
	await wait_real(0.45)
	game.commands.erase(-1)
	check(victim.seated_until <= game._now(), "the seat releases after half a second")
	game.loadouts[1] = PackedStringArray()
	game._release_hold(1)
	await arm(actor, "chair")
	aim_at(actor, victim.position)
	throw_part(1)
	var plain_shot = game.projectiles.get(game.projectile_serial)
	check(plain_shot != null and not plain_shot.has_meta("hot_seat"), "default chair throws never seat anyone")
	game._release_hold(1)

	# Riot Shield: tables and desks are carried upright and soak one hit per piece.
	for kind: String in LoadoutRules.SHIELD_KINDS:
		game.loadouts[-1] = PackedStringArray([kind])
		victim.reset_at(Vector3(6, 50.05, 0))
		victim.health = 100.0
		await wait_real(0.3)
		aim_at(victim, actor.position)
		await arm(victim, kind)
		aim_at(victim, actor.position)
		var pieces: int = victim.remaining_parts.size()
		check(game.is_shielding(victim), "a Riot Shield %s is up as soon as it is held" % kind)
		var pose: Transform3D = game.pickups[game.held_bodies[-1]].global_transform
		check(absf(pose.basis.y.normalized().dot(Vector3.UP)) < 0.2, "the %s is carried vertically" % kind)
		game.attack_ready.erase(-1)
		game.perform_action(-1, "charge", {"yaw": victim.aim_yaw, "pitch": 0.0})
		game.perform_action(-1, "fire", {"yaw": victim.aim_yaw, "pitch": 0.0})
		check(not game.charge_starts.has(-1) and victim.remaining_parts.size() == pieces, "attacking never throws the %s shield" % kind)
		victim.protected_until = 0.0
		var shield_health: float = victim.health
		var blocks := 0
		for hit in pieces:
			if not game.is_shielding(victim):
				break
			var front = shot_at(victim, 1, "keyboard", actor.position + Vector3.UP)
			game._shot_contact(front, victim, victim.position + Vector3.UP, Vector3.RIGHT)
			blocks += 1
		check(victim.health == shield_health and blocks == pieces, "a %s shield blocks %d front hits, one per piece" % [kind, pieces])
		check(victim.weapon_kind.is_empty() and not game.held_bodies.has(-1), "the %s shield breaks after its last piece" % kind)
		var after = shot_at(victim, 1, "keyboard", actor.position + Vector3.UP)
		game._shot_contact(after, victim, victim.position + Vector3.UP, Vector3.RIGHT)
		check(victim.health < shield_health, "a broken %s shield blocks nothing" % kind)
	check(Catalog.component_ids("table").size() == 2 and Catalog.component_ids("desk").size() == 5, "tables soak 2 hits and desks 5")
	# Shoves are blocked too, and cost a piece; backs stay open.
	victim.health = 100.0
	actor.reset_at(Vector3(4.5, 50.05, 0))
	await wait_real(0.3)
	game.loadouts[-1] = PackedStringArray(["desk"])
	await arm(victim, "desk")
	aim_at(victim, actor.position)
	var desk_pieces: int = victim.remaining_parts.size()
	victim.protected_until = 0.0
	game.attack_ready.erase(1)
	aim_at(actor, victim.position)
	game.perform_action(1, "shove", {"yaw": actor.aim_yaw, "pitch": 0.0})
	check(victim.health == 100.0 and victim.remaining_parts.size() == desk_pieces - 1, "a shove into the shield is blocked and knocks off a piece")
	var back = shot_at(victim, 1, "keyboard", victim.position * 2.0 - actor.position + Vector3.UP)
	game._shot_contact(back, victim, victim.position + Vector3.UP, Vector3.LEFT)
	check(victim.health < 100.0, "hits from behind get past the shield")
	game._release_hold(-1)
	game.loadouts[-1] = PackedStringArray()
	await arm(victim, "table")
	check(not game.is_shielding(victim), "a default table is never a shield")
	# Placing: a carried Riot Shield can be set down upright as cover.
	game._release_hold(-1)
	game.loadouts[-1] = PackedStringArray(["table"])
	victim.reset_at(Vector3(-6, 50.05, 6))
	await wait_real(0.3)
	await arm(victim, "table")
	var planted = game.pickups[game.held_bodies[-1]]
	game.perform_action(-1, "place_shield", {})
	check(not game.held_bodies.has(-1) and victim.weapon_kind.is_empty(), "placing lets go of the shield")
	check(planted.planted and planted.freeze, "a placed shield is planted in place")
	var placed_at: Transform3D = planted.global_transform
	var held_pose: Transform3D = planted.shield_pose(victim.global_position, victim.aim_yaw)
	check(placed_at.origin.distance_to(held_pose.origin) < 0.05 and absf(placed_at.basis.y.normalized().dot(Vector3.UP)) < 0.2, "it stays exactly where it was held, upright")
	await wait_real(1.0)
	check(planted.global_transform.origin.distance_to(placed_at.origin) < 0.01, "a placed shield stays standing")
	var planted_parts: int = planted.remaining_parts.size()
	var into_wall = shot_at(victim, 1, "keyboard", planted.global_position + Vector3(0, 0, -5))
	game._shot_contact(into_wall, planted, planted.global_position, Vector3.BACK)
	check(planted.remaining_parts.size() == planted_parts - 1 and planted.freeze, "a hit on a placed shield knocks off a piece and it keeps standing")
	var last_hit = shot_at(victim, 1, "keyboard", planted.global_position + Vector3(0, 0, -5))
	game._shot_contact(last_hit, planted, planted.global_position, Vector3.BACK)
	check(not planted.available, "a placed table breaks after 2 hits")
	game.loadouts[-1] = PackedStringArray()
	await arm(victim, "table")
	game.perform_action(-1, "place_shield", {})
	check(game.held_bodies.has(-1), "a default table cannot be placed as a shield")
	# Going back into the break room clears your placed shields and CRT bots outside it.
	game._release_hold(-1)
	game.loadouts[-1] = PackedStringArray(["table"])
	# Use clear floor away from the previous table and broken shield pieces.
	victim.reset_at(Vector3(-12, 50.05, 12))
	await wait_real(0.3)
	await arm(victim, "table")
	var trap = game.pickups[game.held_bodies[-1]]
	game.perform_action(-1, "place_shield", {})
	game._spawn_minion(game.minion_serial + 1, -1, Transform3D(Basis.IDENTITY, Vector3(-10, 50.05, 6)), Vector3.ZERO)
	game._spawn_minion(game.minion_serial + 1, 1, Transform3D(Basis.IDENTITY, Vector3(-12, 50.05, 6)), Vector3.ZERO)
	await wait_real(0.3)
	check(trap.planted and trap.available and game.minions.size() == 2, "your placed shield and CRT bot stay while you are out")
	victim.reset_at(locker_spot + Vector3(0, 0.05, 1.2))
	await wait_real(0.3)
	check(not is_instance_valid(trap) or trap.is_queued_for_deletion() or not trap.available, "entering the break room removes your placed shield")
	check(game.minions.size() == 1 and game.minions.values()[0].owner_id == 1, "entering the break room removes your CRT bots but not anyone else's")
	game._clear_minions()
	victim.reset_at(Vector3(-12, 50.05, 18))
	await wait_real(0.3)
	# Respawning clears your placed shields and CRT bots too.
	await arm(victim, "table")
	var respawn_trap = game.pickups[game.held_bodies[-1]]
	game.perform_action(-1, "place_shield", {})
	game._spawn_minion(game.minion_serial + 1, -1, Transform3D(Basis.IDENTITY, Vector3(-10, 50.05, 6)), Vector3.ZERO)
	check(respawn_trap.planted and game.minions.size() == 1, "placed shield and CRT bot are out before the knockout")
	victim.health = 0.0
	victim.dead_until = game._now() - 0.1
	await wait_real(0.3)
	check(not is_instance_valid(respawn_trap) or respawn_trap.is_queued_for_deletion() or not respawn_trap.available, "respawning removes your placed shield")
	check(game.minions.is_empty(), "respawning removes your CRT bots")
	game._clear_minions()
	var accept_a := false
	for event in InputMap.action_get_events("ui_accept"):
		accept_a = accept_a or (event is InputEventJoypadButton and event.button_index == JOY_BUTTON_A)
	check(accept_a, "controller A presses menu and locker buttons")
	check(InputMap.has_action("place_shield"), "Place Shield has an input")
	var ui = game.ui
	var pad := InputEventJoypadButton.new()
	pad.button_index = JOY_BUTTON_X
	pad.pressed = true
	ui._input(pad)
	check(ui.using_controller and ui._binding("interact", "E") == "X" and ui._binding("attack", "LMB") == "RT" and ui._binding("place_shield", "R") == "RS", "controller prompts show Xbox buttons")
	var key := InputEventKey.new()
	key.physical_keycode = KEY_E
	key.pressed = true
	ui._input(key)
	check(not ui.using_controller and ui._binding("interact", "X") == "E", "keyboard prompts come back after a key press")
	await finish()
