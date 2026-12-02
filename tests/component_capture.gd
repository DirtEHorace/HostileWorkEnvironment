extends SceneTree
## DISPLAY=:1 timeout 60s godot --path . --rendering-method forward_plus --audio-driver Dummy --script tests/component_capture.gd

const Catalog = preload("res://remake/weapon_catalog.gd")
var game: Node
var actor: Node3D
var failures := 0
var checks := 0
var full_bounds := AABB()
var full_transform := Transform3D.IDENTITY
var full_model_id := 0


func _initialize() -> void:
	_run.call_deferred()


func check(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error("Component capture: " + message)


func bounds(node: Node3D, parent := Transform3D.IDENTITY) -> AABB:
	var placement: Transform3D = parent * node.transform
	if node is MeshInstance3D:
		return placement * node.mesh.get_aabb()
	var result := AABB()
	var first := true
	for child in node.get_children():
		if child is Node3D:
			var part := bounds(child, placement)
			result = part if first else result.merge(part)
			first = false
	return result


func aim(position: Vector3, target: Vector3) -> void:
	var direction := (target - position - Vector3.UP * 1.53).normalized()
	actor.set_pose(position, atan2(-direction.x, -direction.z), asin(direction.y))


func wait_real(seconds: float, simulate_shots := false) -> void:
	var deadline := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < deadline:
		await physics_frame
		if simulate_shots:
			for shot in game.projectiles.values():
				shot.simulate(1.0 / Engine.physics_ticks_per_second)


func visual_state(ids: PackedStringArray) -> void:
	check(actor.remaining_parts == ids and actor.ammo == ids.size(), "exact remaining IDs and ammo")
	check(actor._component_roots.size() == 2, "both held models exist")
	for roots: Dictionary in actor._component_roots:
		var visible_count := 0
		for id: String in roots:
			check(roots[id].visible == ids.has(id), "visibility for " + id)
			visible_count += int(roots[id].visible)
		check(visible_count == ids.size(), "visible roots match ammo")
	var model: Node3D = actor._view_carry.get_child(0)
	check(model.get_instance_id() == full_model_id, "depletion preserves model identity")
	check(model.transform.is_equal_approx(full_transform), "full-assembly fit stays fixed")
	check(bounds(model).is_equal_approx(full_bounds), "full local-view bounds stay fixed, including hidden pieces")
	check(actor.get_next_component_name() == ids[0], "next component follows live catalog order")
	if actor._highlighted_component != ids[0]:
		print("VISUAL ARTIFACT: idle next-piece accent absent for ", actor.weapon_kind, "/", ids[0])


func capture(title: String) -> void:
	game.menu.close_menu()
	game._update_local_ui(0.0)
	await process_frame
	await RenderingServer.frame_post_draw
	var path := "/tmp/opencode/components-%s.png" % title
	check(root.get_texture().get_image().save_png(path) == OK, "save " + path)
	print("COMPONENT CAPTURE ", path, " remaining=", actor.remaining_parts)
	for shot in game.projectiles.values():
		shot.simulation_enabled = false
		game._remove_shot(shot)
	await process_frame


func acquire(kind: String) -> bool:
	var supply: Node3D
	var closest := INF
	var entrance := Vector3(20.5, 0.02, 14.0) if kind == "toilet" else Vector3(-6.5, 0.02, 1.0)
	for prop in game.pickups.values():
		if prop.kind == kind and prop.available and prop.position.distance_to(entrance) < closest:
			supply = prop
			closest = prop.position.distance_to(entrance)
	check(supply != null, "real " + kind + " supply exists")
	if supply == null:
		return false
	# Try the existing room-capture entrance first, then nearby floor approaches.
	var approaches := [entrance]
	for offset in [Vector3(0, 0, -1.8), Vector3(0, 0, 1.8), Vector3(1.8, 0, 0), Vector3(-1.8, 0, 0)]:
		approaches.append(Vector3(supply.position.x, 0.02, supply.position.z) + offset)
	for position: Vector3 in approaches:
		aim(position, supply.interaction_point())
		await physics_frame
		await physics_frame
		game.perform_action(1, "pickup", {"id": supply.pickup_id})
		if actor.weapon_kind == kind:
			break
	check(actor.weapon_kind == kind and not supply.available, "real " + kind + " pickup accepted")
	if actor.weapon_kind != kind:
		return false
	print("ACQUIRED ", kind, " supply=", supply.pickup_id, " at=", actor.position, " order=", Catalog.component_ids(kind))
	aim(Vector3(15, 0.02, 10.5), Vector3(21, 1, 15.5))
	await wait_real(0.3)
	var model: Node3D = actor._view_carry.get_child(0)
	full_model_id = model.get_instance_id()
	full_transform = model.transform
	full_bounds = bounds(model)
	return true


func fire_piece(kind: String, index: int) -> bool:
	while game._now() < float(game.attack_ready.get(1, 0.0)):
		await physics_frame
	var ids := Catalog.component_ids(kind)
	var serial: int = game.projectile_serial
	game.perform_action(1, "charge")
	check(game.charge_starts.has(1), "real charge accepted")
	await wait_real(0.2)
	check(actor._highlighted_component == ids[index], "charging accents exact next component")
	var roots: Dictionary = actor._component_roots[1]
	for id: String in roots:
		for mesh: MeshInstance3D in roots[id].find_children("*", "MeshInstance3D", true, false):
			check((mesh.material_overlay != null) == (id == ids[index]), "charge overlay membership " + id)
	var expected_charge := clampf((float(game._now()) - float(game.charge_starts[1])) / Catalog.FULL_CHARGE_SECONDS, 0.0, 1.0)
	game.perform_action(1, "fire")
	check(game.projectile_serial == serial + 1, "exactly one real projectile per release")
	if not game.projectiles.has(serial + 1):
		return false
	var shot = game.projectiles[serial + 1]
	check(shot.component_id == ids[index], "projectile is exact catalog-next piece")
	check(absf(shot.charged - expected_charge) < 0.02, "charge uses real elapsed time")
	await wait_real(0.15, true)
	visual_state(ids.slice(index + 1))
	return true


func _run() -> void:
	create_timer(58.0).timeout.connect(func() -> void: push_error("Component capture timed out"); quit(1))
	root.content_scale_size = Vector2i(1280, 720)
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
	root.mode = Window.MODE_WINDOWED
	root.size = Vector2i(1280, 720)
	root.unresizable = true
	game = load("res://remake/Rumble.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	if not game.has_method("join_game"):
		push_error("Component capture: main did not compile")
		quit(1)
		return
	preload("res://tests/match_fixture.gd").stage(game)
	root.focus_exited.disconnect(game.menu._on_focus_lost)
	game.menu.set_process_input(false)
	game.menu.close_menu()
	game.set_process(false)
	game.set_physics_process(false)
	game.set_process_unhandled_input(false)
	game.phase = "running"
	game.remaining = 120.0
	for employee in game.actors.values():
		employee.is_bot = false
	actor = game.actors[1]
	actor.reset_at(Vector3(15, 0.02, 10.5))
	actor.set_weapon("")
	for kind in ["toilet", "chair"]:
		if not await acquire(kind):
			break
		visual_state(Catalog.component_ids(kind))
		await capture(kind + "-full")
		for index in range(2):
			if not await fire_piece(kind, index):
				break
			if kind == "toilet" or index == 1:
				await capture(kind + ("-one" if index == 0 else "-two"))
		if kind == "toilet":
			game.perform_action(1, "drop")
			var drop = game.pickups.get(game.pickup_serial)
			check(actor.weapon_kind.is_empty() and actor._view_carry.get_child_count() == 0, "drop leaves empty first-person hands")
			check(drop != null and drop.dynamic_drop, "real world drop created")
			if drop != null and drop.dynamic_drop:
				var ids := Catalog.component_ids(kind).slice(2)
				check(drop.remaining_parts == ids and drop._model.get_child_count() == ids.size(), "world drop preserves partial count")
				for part in drop._model.get_children():
					check(ids.has(str(part.get_meta("component_id", ""))), "world drop exact component identity")
				aim(actor.position, drop.interaction_point())
			await wait_real(0.3)
			await capture("toilet-drop")
			if drop != null and drop.dynamic_drop:
				game._remove_drop(drop.pickup_id)
				await process_frame
	game.leave_session()
	await create_timer(0.15).timeout
	game.queue_free()
	await process_frame
	await process_frame
	print("COMPONENT CAPTURE %s (%d checks, %d failures)" % ["PASS" if failures == 0 else "FAIL", checks, failures])
	quit(0 if failures == 0 else 1)
