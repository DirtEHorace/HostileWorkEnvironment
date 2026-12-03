extends SceneTree

var game: Node
var failures := 0


func _initialize() -> void:
	call_deferred("_run")


func check(value: bool, message: String) -> void:
	if not value:
		failures += 1
		push_error("Drop test: " + message)


func box(at: Vector3, size: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.position = at
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	collision.shape = shape
	body.add_child(collision)
	game.add_child(body)
	return body


func _run() -> void:
	game = load("res://remake/Rumble.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	if not game.has_method("join_game"):
		push_error("Drop test: main script did not compile")
		quit(1)
		return
	preload("res://tests/match_fixture.gd").stage(game)
	game.set_process(false)
	game.set_physics_process(false)
	game.phase = "running"
	game.remaining = 60.0
	var base_count: int = game.pickups.size()
	check(base_count == game.arena.pickup_spawns.size(), "all authored objects are supplies")
	var high_base = game.pickups[base_count - 1]
	var high_instance: int = high_base.get_instance_id()
	var actor = game.actors[1]
	actor.reset_at(Vector3(0, 50, 0))
	actor.aim_yaw = 0.0
	actor.set_weapon("chair", game.Catalog.component_ids("chair").slice(0, 2))
	game.actors[-1].position = Vector3(30, 50, 0)
	await physics_frame
	await physics_frame
	game.perform_action(1, "drop")
	check(actor.ammo == 2 and game.pickups.size() == base_count, "no floor retains inventory")
	var ledge := box(Vector3(0, 49.5, -1.1), Vector3(0.15, 1, 0.15))
	await physics_frame
	await physics_frame
	game.perform_action(1, "drop")
	check(actor.ammo == 2 and game.drop_expirations.is_empty(), "centre support alone cannot balance authored shape on ledge")
	ledge.queue_free()
	box(Vector3(0, 49.5, 0), Vector3(60, 1, 60))
	await physics_frame
	await physics_frame
	for kind in ["chair", "keyboard", "monitor", "cushion", "extinguisher", "copier"]:
		var parts: PackedStringArray = game.Catalog.component_ids(kind).slice(0, 2)
		actor.set_weapon(kind, parts)
		game.perform_action(1, "drop")
		var id: int = game.pickup_serial
		check(id >= base_count and game.pickups.has(id) and game.pickups[id].dynamic_drop, "authored " + kind + " drop has dynamic identity beyond arena supplies")
		if not game.pickups.has(id):
			continue
		var prop = game.pickups[id]
		check(actor.weapon_kind.is_empty() and prop.remaining_parts == parts and prop.holder_id == 0, "drop transfers exact inventory and bots can see it")
		var bounds: AABB = game.Catalog.assembly_bounds(kind, parts)
		check(prop.position.distance_to(actor.position) < 3.4 and is_equal_approx(prop.position.y + bounds.position.y, 50.025), "supported reachable component bounds")
		check(float(game.drop_expirations[id]) - game._now() > 59.0 and float(game.drop_expirations[id]) - game._now() <= 60.0, "sixty second expiry")
		game.perform_action(1, "pickup", {"id": id})
		check(actor.weapon_kind == kind and actor.remaining_parts == parts, "roundtrip preserves exact remaining components")
		check(not game.pickups.has(id) and not game.drop_expirations.has(id) and not game.pickup_returns.has(id), "acquisition removes all dynamic bookkeeping")
		game.perform_action(1, "pickup", {"id": id})
		check(actor.ammo == 2, "duplicate pickup cannot refresh inventory")
		await process_frame
		await physics_frame
	# A thin closed enclosure leaves clear candidate floors outside, but no path.
	var walls: Array = []
	walls.append(box(Vector3(0, 51, -0.65), Vector3(4, 2, 0.03)))
	walls.append(box(Vector3(0, 51, 0.65), Vector3(4, 2, 0.03)))
	walls.append(box(Vector3(-0.65, 51, 0), Vector3(0.03, 2, 4)))
	walls.append(box(Vector3(0.65, 51, 0), Vector3(0.03, 2, 4)))
	await physics_frame
	await physics_frame
	game.perform_action(1, "drop")
	check(actor.ammo == 2 and game.drop_expirations.is_empty(), "thin walls forbid teleporting to clear floor")
	var base = game.pickups[0]
	var home: Vector3 = base.position
	base.position = actor.position
	actor.set_weapon("keyboard", PackedStringArray(["spacebar"]))
	var incoming: PackedStringArray = base.remaining_parts.duplicate()
	game.perform_action(1, "pickup", {"id": 0})
	check(actor.weapon_kind == "keyboard" and actor.remaining_parts == PackedStringArray(["spacebar"]) and game.drop_expirations.is_empty(), "blocked swap retains outgoing exact inventory")
	check(base.available and base.remaining_parts == incoming and base.holder_id == 0 and not game.pickup_returns.has(0), "blocked swap retains incoming inventory and availability atomically")
	actor.set_weapon("")
	game.perform_action(1, "pickup", {"id": 0})
	check(actor.remaining_parts == incoming and not base.available and float(game.pickup_returns.get(0, 0.0)) - game._now() > 17.0, "empty hand acquires full supply with eighteen second restock")
	actor.set_weapon("")
	game.pickup_returns[0] = game._now() - 1.0
	game._process(0.0)
	check(base.position == home and base.available and base.remaining_parts == game.Catalog.component_ids(base.kind), "restock restores the original support position and full assembly")
	base.position = actor.position
	await physics_frame
	await physics_frame
	game.perform_action(1, "pickup", {"id": 0})
	check(actor.remaining_parts == game.Catalog.component_ids(base.kind), "original restock gives full exact assembly")
	base.position = home
	base.set_available(true)
	game.pickup_returns.erase(0)
	actor.set_weapon("copier", game.Catalog.component_ids("copier").slice(0, 2))
	for wall in walls:
		wall.queue_free()
	await process_frame
	await physics_frame
	# A front obstruction should choose a clear side rather than reject all drops.
	var front := box(Vector3(0, 50.6, -1.5), Vector3(0.8, 1.2, 1.0))
	await physics_frame
	await physics_frame
	game.perform_action(1, "drop")
	check(actor.weapon_kind.is_empty(), "side fallback succeeds")
	var first: int = game.pickup_serial
	if game.pickups.has(first):
		check(absf(game.pickups[first].position.x) > 0.5, "side fallback position")
	front.queue_free()
	game._clear_drops()
	await process_frame
	await physics_frame
	# Swap drops the previous inventory, and the new one retains its own ammo.
	actor.set_weapon("keyboard", game.Catalog.component_ids("keyboard").slice(1, 4))
	game.perform_action(1, "drop")
	var swapped: int = game.pickup_serial
	actor.set_weapon("chair", PackedStringArray(["seat"]))
	await physics_frame
	game.perform_action(1, "pickup", {"id": swapped})
	check(actor.weapon_kind == "keyboard" and actor.remaining_parts == game.Catalog.component_ids("keyboard").slice(1, 4), "swap equips incoming exact components")
	check(game.drop_expirations.size() == 1, "swap places old weapon")
	if not game.drop_expirations.is_empty():
		var old = game.pickups[game.drop_expirations.keys()[0]]
		check(old.kind == "chair" and old.remaining_parts == PackedStringArray(["seat"]), "swap preserves outgoing exact component")
	game._clear_drops()
	await process_frame
	await physics_frame
	for index in 16:
		actor.position = Vector3((index % 4) * 4, 50, (index / 4) * 4)
		actor.set_weapon("keyboard", PackedStringArray(["spacebar"]))
		game.perform_action(1, "drop")
		await physics_frame
	check(game.drop_expirations.size() == 16, "sixteen drops allowed")
	actor.position = Vector3(-10, 50, 0)
	actor.set_weapon("keyboard", PackedStringArray(["spacebar"]))
	var serial: int = game.pickup_serial
	game.perform_action(1, "drop")
	check(game.pickup_serial == serial and actor.remaining_parts == PackedStringArray(["spacebar"]), "cap rejects without losing exact inventory or reusing identity")
	var capped_drop = game.pickups[game.drop_expirations.keys()[0]]
	var capped_id: int = capped_drop.pickup_id
	var capped_parts: PackedStringArray = capped_drop.remaining_parts.duplicate()
	actor.set_weapon("chair", PackedStringArray(["seat"]))
	actor.position = capped_drop.position + Vector3.BACK
	await physics_frame
	game.perform_action(1, "pickup", {"id": capped_drop.pickup_id})
	check(actor.weapon_kind == "keyboard" and actor.remaining_parts == capped_parts and not game.pickups.has(capped_id) and game.drop_expirations.size() == 16 and game.pickup_serial == serial + 1, "dynamic swap reserves its incoming slot at the drop cap")
	check(game.pickups[game.pickup_serial].kind == "chair" and game.pickups[game.pickup_serial].remaining_parts == PackedStringArray(["seat"]), "capped swap conserves the exact outgoing assembly")
	var state: Dictionary = bytes_to_var(var_to_bytes(game._snapshot()))
	check(state.drops.size() == 16 and state.supplies.size() == base_count, "snapshot separates dynamic drops from all supply states")
	game._clear_drops()
	game._apply_snapshot(state)
	check(game.pickups.size() == base_count + 16, "snapshot reconstructs dynamic nodes")
	for data: Dictionary in state.drops:
		var prop = game.pickups[int(data.id)]
		check(prop.dynamic_drop and prop.kind == data.kind and prop.remaining_parts == PackedStringArray(data.parts) and prop.position == data.p and is_equal_approx(prop.rotation.y, data.y), "descriptor reconstructs exact authoritative state")
	var instance: int = game.pickups[int(state.drops[0].id)].get_instance_id()
	game._apply_snapshot(state)
	check(game.pickups[int(state.drops[0].id)].get_instance_id() == instance, "repeated snapshots retain stable nodes")
	state.drops[0].p += Vector3.RIGHT
	state.drops[0].y = 0.7
	game._apply_snapshot(state)
	check(game.pickups[int(state.drops[0].id)].position == state.drops[0].p and is_equal_approx(game.pickups[int(state.drops[0].id)].rotation.y, 0.7), "regular snapshot applies authoritative position and yaw")
	state.drops = []
	game._apply_snapshot(state)
	check(game.pickups.size() == base_count, "absent descriptors remove dynamic nodes only")
	await process_frame
	await physics_frame
	actor.position = Vector3(0, 50, 0)
	actor.set_weapon("chair", game.Catalog.component_ids("chair").slice(0, 2))
	game.perform_action(1, "drop")
	var expired: int = game.pickup_serial
	game.drop_expirations[expired] = game._now() - 1.0
	game.perform_action(1, "pickup", {"id": expired})
	check(actor.weapon_kind.is_empty(), "action rejects expiry even before frame cleanup")
	actor.set_weapon("chair", game.Catalog.component_ids("chair").slice(0, 2))
	await process_frame
	await physics_frame
	game.perform_action(1, "drop")
	expired = game.pickup_serial
	game.drop_expirations[expired] = game._now() - 1.0
	await process_frame
	await process_frame
	check(not game.pickups.has(expired) and game.drop_expirations.is_empty(), "frame cleanup expires without node timers")
	game.perform_action(1, "pickup", {"id": expired})
	check(actor.weapon_kind.is_empty(), "expired identity cannot be acquired")
	actor.set_weapon("chair", game.Catalog.component_ids("chair").slice(0, 2))
	game.perform_action(1, "drop")
	var destroyed: int = game.pickup_serial
	if game.pickups.has(destroyed):
		game.pickups[destroyed].set_available(false)
		game.pickup_returns[destroyed] = game._now() + 12.0
	await process_frame
	await process_frame
	check(not game.pickups.has(destroyed) and not game.pickup_returns.has(destroyed), "unavailable dynamic never restocks")
	actor.set_weapon("chair", game.Catalog.component_ids("chair").slice(0, 2))
	game.perform_action(1, "drop")
	serial = game.pickup_serial
	game._begin_round()
	check(game.pickups.size() == base_count and game.drop_expirations.is_empty() and game.pickup_serial == serial, "round reset preserves bases and session serial")
	check(game.pickups[base_count - 1].get_instance_id() == high_instance and not high_base.dynamic_drop and high_base.available and high_base.remaining_parts == game.Catalog.component_ids(high_base.kind), "authored object ID above 44 survives reset with full geometry")
	await process_frame
	await physics_frame
	game.phase = "running"
	actor.position = Vector3(0, 50, 0)
	game.perform_action(1, "drop")
	check(game.pickup_serial > serial and not game.drop_expirations.is_empty(), "next round allocates a fresh session identity")
	game.leave_session()
	check(game.pickups.size() == base_count and game.drop_expirations.is_empty(), "leave removes dynamic bookkeeping only")
	game.queue_free()
	await process_frame
	if failures == 0:
		print("REMAKE DROPS PASS")
	quit(0 if failures == 0 else 1)
