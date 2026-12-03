extends SceneTree

func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var game = load("res://remake/Rumble.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	preload("res://tests/match_fixture.gd").stage(game)
	game.set_physics_process(false)
	game.set_process(false)
	game.phase = "running"
	var actor: RumbleActor = game.actors[1]
	game._release_hold(1, false)
	var shelf: RumblePickup
	for prop: RumblePickup in game.pickups.values():
		if prop.kind == "bookcase":
			shelf = prop
			break
	shelf.reset_home(Transform3D(Basis.IDENTITY, Vector3(0, 50, -2)), WeaponCatalog.component_ids("bookcase"))
	shelf.freeze = true
	actor.reset_at(Vector3(0, 50, 0))
	await physics_frame
	var book := "book_3_1"
	var point := shelf.to_global(WeaponCatalog.component("bookcase",book).bounds.get_center())
	var direction := actor.camera.global_position.direction_to(point)
	actor.aim_yaw = atan2(-direction.x,-direction.z)
	actor.aim_pitch = asin(direction.y)
	var hit: Dictionary = game._aim_query(actor, 3.4)
	if hit.get("collider") != shelf or game._shelved_book(shelf, hit) != book:
		push_error("Crosshair missed book: %s" % hit)
		quit(1)
		return
	game.perform_action(1, "pickup", {"id":shelf.pickup_id,"book":book})
	if actor.remaining_parts != PackedStringArray([book]) or book in shelf.remaining_parts:
		push_error("Selected book did not transfer to the player's hand")
		quit(1)
		return
	game._drive_holds()
	game.perform_action(1, "quick_throw", {})
	if not actor.weapon_kind.is_empty() or game.projectiles.is_empty():
		push_error("Loose book did not launch")
		quit(1)
		return
	game.perform_action(1, "pickup", {"id":shelf.pickup_id})
	game._drive_holds()
	game.attack_ready.erase(1)
	game.perform_action(1, "quick_throw", {})
	if shelf.holder_id != 0 or shelf.wind_owner != 1 or shelf.remaining_parts.size() != 32 or book in shelf.remaining_parts:
		push_error("Loaded bookcase did not launch intact")
		quit(1)
		return
	print("OFFICE FIXTURES: PASS")
	quit()
