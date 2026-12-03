extends SceneTree
## Authoritative dismantling and isolated late-join state simulation.

const Catalog = preload("res://remake/weapon_catalog.gd")
var game: Node
var failures := 0
var checks := 0


func _initialize() -> void:
	_run.call_deferred()


func check(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error("Component integration: " + message)


func wait_real(seconds: float) -> void:
	var deadline := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < deadline:
		await physics_frame


func actor_visual(actor: Node, ids: PackedStringArray) -> void:
	check(actor.remaining_parts == ids and actor.ammo == ids.size(), "actor stores exact IDs and derived count")
	check(actor._component_roots.size() == 2, "both held views exist")
	for roots: Dictionary in actor._component_roots:
		for id: String in roots:
			check(roots[id].visible == (id in ids), "held visibility matches exact ID " + id)


func geometry(model: Node3D, kind: String, id: String) -> void:
	var expected := Catalog.make_component_model(kind, id, true)
	check(model.get_meta("component_id", "") == id, "projectile visual identifies exact removed piece")
	check(model.get_child_count() == expected.get_child_count(), "projectile preserves component mesh count")
	for index in mini(model.get_child_count(), expected.get_child_count()):
		var actual := model.get_child(index) as MeshInstance3D
		var source := expected.get_child(index) as MeshInstance3D
		check(actual.mesh == source.mesh and actual.material_override == source.material_override and (model.transform * actual.transform).is_equal_approx(expected.transform * source.transform), "projectile preserves authored mesh, material and relative geometry with exactly one throw scale")
	expected.free()


func _run() -> void:
	var scene = load("res://remake/Rumble.tscn")
	game = scene.instantiate()
	root.add_child(game)
	current_scene = game
	if not game.has_method("join_game"):
		push_error("Component integration: main script did not compile")
		quit(1)
		return
	preload("res://tests/match_fixture.gd").stage(game)
	game.set_process(false)
	game.set_physics_process(false)
	game.phase = "running"
	game.remaining = 120.0
	for employee in game.actors.values():
		employee.is_bot = false
	var actor = game.actors[1]
	var other = game.actors[-1]
	actor.reset_at(Vector3(0, 50, 0))
	actor.set_weapon("")
	other.reset_at(Vector3(20, 50, 0))
	other.set_weapon("")
	var floor_body := StaticBody3D.new()
	floor_body.position = Vector3(0, 49.5, 0)
	var collision := CollisionShape3D.new()
	var floor_shape := BoxShape3D.new()
	floor_shape.size = Vector3(60, 1, 60)
	collision.shape = floor_shape
	floor_body.add_child(collision)
	game.add_child(floor_body)
	var toilet: Node3D
	for prop in game.pickups.values():
		if prop.kind == "toilet":
			toilet = prop
			break
	check(toilet != null, "arena contains a real toilet supply")
	if toilet != null:
		toilet.position = Vector3(0, 50, -2)
		await physics_frame
		await physics_frame
		game.perform_action(1, "pickup", {"id": toilet.pickup_id})
		var ids := Catalog.component_ids("toilet")
		check(not toilet.available and actor.weapon_kind == "toilet", "real toilet acquired")
		actor_visual(actor, ids)
		var fired := PackedStringArray()
		for index in ids.size():
			var holder = actor if index < 2 else other
			while game._now() < float(game.attack_ready.get(holder.actor_id, 0.0)):
				await physics_frame
			var serial: int = game.projectile_serial
			game.perform_action(holder.actor_id, "charge")
			check(game.charge_starts.has(holder.actor_id), "real charge accepted")
			# Exercise tap, intermediate and saturated charge on the real timeline.
			if index == 1:
				await wait_real(Catalog.FULL_CHARGE_SECONDS * 0.5)
			elif index >= 2:
				await wait_real(1.0)
			game.perform_action(holder.actor_id, "fire", {"heavy": true, "elapsed": 99.0})
			check(game.projectile_serial == serial + 1 and game.projectiles.has(serial + 1), "one shot per release")
			if not game.projectiles.has(serial + 1):
				break
			var shot = game.projectiles[serial + 1]
			fired.append(shot.component_id)
			check(shot.component_id == ids[index] and holder.remaining_parts == ids.slice(index + 1), "each fire removes only exact next toilet ID")
			var spec := Catalog.component("toilet", ids[index])
			check(shot.heavy == bool(spec.heavy), "physical heaviness independent of hold duration")
			check(is_equal_approx(shot.velocity.length(), float(spec.speed) * lerpf(1.0, 1.45, shot.charged)) and is_equal_approx(shot.damage, float(spec.damage) * lerpf(1.0, 1.5, shot.charged)), "continuous component speed and damage scaling")
			check(shot.charged < 0.1 if index == 0 else (shot.charged > 0.4 and shot.charged < 0.8 if index == 1 else is_equal_approx(shot.charged, 1.0)), "charge follows real elapsed timeline, not forged payload")
			geometry(shot._model, "toilet", ids[index])
			if index == 1:
				game.perform_action(1, "drop")
				var drop = game.pickups.get(game.pickup_serial)
				check(actor.remaining_parts.is_empty() and drop != null and drop.dynamic_drop, "drop after two fires transfers ownership")
				if drop == null:
					break
				check(drop.remaining_parts == ids.slice(2), "drop preserves missing first two components")
				check(drop._model.get_child_count() == ids.size() - 2, "partial drop geometry contains remaining components only")
				await late_join(game._snapshot(), drop.pickup_id)
				other.position = actor.position
				actor.position = Vector3(20, 50, 0)
				await physics_frame
				await physics_frame
				game.perform_action(-1, "pickup", {"id": drop.pickup_id})
				check(not game.pickups.has(drop.pickup_id), "different actor acquisition removes dynamic identity")
				actor_visual(other, ids.slice(2))
		check(fired == ids and other.remaining_parts.is_empty() and other.weapon_kind.is_empty(), "two actors finish same toilet exactly once with no restored or lost pieces")
	await support_removal()
	game.leave_session()
	game.queue_free()
	await process_frame
	print("COMPONENT INTEGRATION %s (%d checks, %d failures)" % ["PASS" if failures == 0 else "FAIL", checks, failures])
	quit(0 if failures == 0 else 1)


func late_join(snapshot: Dictionary, drop_id: int) -> void:
	var viewport := SubViewport.new()
	viewport.own_world_3d = true
	root.add_child(viewport)
	var replica = load("res://remake/Rumble.tscn").instantiate()
	viewport.add_child(replica)
	replica.set_process(false)
	replica.set_physics_process(false)
	var api := SceneMultiplayer.new()
	var peer := ENetMultiplayerPeer.new()
	check(peer.create_client("127.0.0.1", 17998) == OK, "client-only peer for isolated snapshot simulation")
	api.multiplayer_peer = peer
	set_multiplayer(api, replica.get_path())
	var state: Dictionary = bytes_to_var(var_to_bytes(snapshot))
	replica._apply_snapshot(state)
	check(state.supplies.size() == game.arena.pickup_spawns.size(), "late join carries every authored indoor and outdoor supply")
	var drop = replica.pickups[drop_id]
	check(drop.dynamic_drop and drop.remaining_parts == Catalog.component_ids("toilet").slice(2), "late join reconstructs partial toilet drop")
	for data: Dictionary in state.shots:
		var shot = replica.projectiles[int(data.id)]
		check(shot.component_id == data.component and is_equal_approx(shot.charged, data.charge) and not shot.simulation_enabled, "late join reconstructs exact projectile type and non-authority simulation")
		check(shot.transform.is_equal_approx(Transform3D(data.b, data.p)) and shot.velocity == data.v, "late join reconstructs launch geometry and motion")
		geometry(shot._model, shot.kind, shot.component_id)
	# Same count, different IDs must update both held views and pickup geometry.
	var first := PackedStringArray(["left_arm", "seat"])
	var second := PackedStringArray(["right_arm", "base"])
	state.actors[0].w = "chair"
	state.actors[0].parts = first
	state.drops[0].parts = Catalog.component_ids("toilet").slice(0, 2)
	replica._apply_snapshot(state)
	var employee = replica.actors[int(state.actors[0].id)]
	actor_visual(employee, first)
	state.actors[0].parts = second
	state.drops[0].parts = Catalog.component_ids("toilet").slice(2, 4)
	replica._apply_snapshot(state)
	actor_visual(employee, second)
	check(drop.remaining_parts == PackedStringArray(state.drops[0].parts), "same-count snapshot replaces exact drop IDs")
	for part: Node in drop._model.get_children():
		check(str(part.get_meta("component_id")) in drop.remaining_parts, "same-count drop visual has correct component IDs")
	var model_id: int = drop._model.get_instance_id()
	var actor_model_id: int = employee._view_carry.get_child(0).get_instance_id()
	replica._apply_snapshot(state)
	actor_visual(employee, second)
	check(drop._model.get_instance_id() == model_id and employee._view_carry.get_child(0).get_instance_id() == actor_model_id, "identical snapshots are visually idempotent without rebuilding")
	var supply_state: Dictionary = state.supplies[-1]
	var supply = replica.pickups[int(supply_state.id)]
	var supply_instance: int = supply.get_instance_id()
	supply_state.parts = Catalog.component_ids(supply.kind).slice(1)
	supply_state.p += Vector3.DOWN * 0.25
	supply_state.support = -1
	supply_state.available = false
	state.shots = []
	replica._apply_snapshot(state)
	check(supply.pickup_id > 44 and not supply.dynamic_drop and supply.remaining_parts == PackedStringArray(supply_state.parts) and supply.position == supply_state.p and supply.support_id == -1 and not supply.available, "supply snapshot applies exact missing parts, availability, position and support above ID 44")
	check(replica.projectiles.is_empty(), "snapshot removes absent projectile identities")
	supply_state.available = true
	replica._apply_snapshot(state)
	check(supply.get_instance_id() == supply_instance and supply.available and supply._model.get_child_count() == supply.remaining_parts.size(), "supply reappearance preserves partial geometry and stable authored identity")
	replica.leave_session()
	viewport.queue_free()
	await process_frame


func support_removal() -> void:
	var desk: Node3D
	var children: Array = []
	for prop in game.pickups.values():
		if prop.support_id >= 0 and game.pickups[prop.support_id].kind == "desk":
			desk = game.pickups[prop.support_id]
			break
	check(desk != null, "arena supplies include real supported desk items")
	if desk == null:
		return
	for prop in game.pickups.values():
		if prop.support_id == desk.pickup_id:
			children.append({"node": prop, "p": prop.position, "parts": prop.remaining_parts.duplicate()})
	var actor = game.actors[1]
	actor.set_weapon("")
	actor.position = desk.position + Vector3(0, 0.05, -1.5)
	await physics_frame
	await physics_frame
	game.perform_action(1, "pickup", {"id": desk.pickup_id})
	check(not desk.available and actor.weapon_kind == "desk", "real desk pickup removes support")
	await physics_frame
	await physics_frame
	check(desk.collision_layer == 0 and desk._shape.disabled, "removed desk leaves no invisible support collider")
	for data: Dictionary in children:
		var prop = data.node
		check(prop.available and prop.support_id == -1 and prop.remaining_parts == data.parts, "supported real item survives with exact parts")
		check(prop.position.y < data.p.y - 0.2, "desk contents settle rather than float at old desktop")
		var bounds := Catalog.assembly_bounds(prop.kind, prop.remaining_parts)
		var bottom: Vector3 = prop.global_transform * Vector3(bounds.get_center().x, bounds.position.y, bounds.get_center().z)
		var query := PhysicsRayQueryParameters3D.create(bottom + Vector3.UP * 0.02, bottom - Vector3.UP * 0.08, 1 | 4)
		query.exclude = [prop.get_rid()]
		check(not prop.get_world_3d().direct_space_state.intersect_ray(query).is_empty(), "settled real item has nearby physical support, not floating geometry")
