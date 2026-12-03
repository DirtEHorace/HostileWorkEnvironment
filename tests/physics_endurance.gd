extends SceneTree
## godot --headless --path . --script tests/physics_endurance.gd
## Autonomous acceptance, not the historical kinematic remake_endurance fixture.

const Bot = preload("res://remake/rumble_bot.gd")
const MAX_SECONDS := 110.0
const MAX_LINEAR := 80.0
const MAX_ANGULAR := 100.0

var game: Node
var failures: Dictionary = {}
var stats: Dictionary = {}
var supplies: Dictionary = {}
var old_drops: Array = []
var below_floor: Dictionary = {}
var peaks := {"bodies": 0, "awake": 0, "joints": 0, "projectiles": 0, "dynamic": 0, "snapshot": 0}
var speeds: Dictionary = {}
var started := 0
var ticks := 0
var samples := 0
var results := 0
var restarts := 0
var round_shots := 0
var round_kos := 0


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, key: String, detail: String = "") -> void:
	if ok:
		return
	if not failures.has(key):
		push_error("PHYSICS ENDURANCE: %s %s" % [key, detail])
		failures[key] = 0
	failures[key] += 1


func body_state(body: RigidBody3D, category: String) -> void:
	var pose := body.global_transform
	var linear := body.linear_velocity
	var angular := body.angular_velocity
	var detail := "%s p=%s v=%s w=%s tick=%d" % [body.get_path(), pose.origin, linear, angular, Engine.get_physics_frames()]
	check(pose.is_finite() and linear.is_finite() and angular.is_finite(), category + " finite", detail)
	var peak: Dictionary = speeds.get(category, {"linear": 0.0, "angular": 0.0})
	peak.linear = maxf(peak.linear, linear.length())
	peak.angular = maxf(peak.angular, angular.length())
	speeds[category] = peak
	check(linear.length() <= MAX_LINEAR and angular.length() <= MAX_ANGULAR, category + " speed bounds", detail)
	check(pose.origin.abs().x <= 50.0 and pose.origin.abs().z <= 50.0 and absf(pose.origin.y) <= 50.0, category + " world bounds", detail)
	# Main recovers fallen actors on its next physics tick; allow that tick.
	var identity := body.get_instance_id()
	if pose.origin.y < -8.0:
		if below_floor.has(identity):
			check(Engine.get_physics_frames() - int(below_floor[identity]) <= 1, category + " below floor persists", detail)
		else:
			below_floor[identity] = Engine.get_physics_frames()
	else:
		below_floor.erase(identity)


func sample(new_round: bool) -> void:
	samples += 1
	check(Engine.time_scale == 1.0 and game.is_physics_processing(), "real physics remains enabled")
	check(game.multiplayer.is_server() and game.multiplayer.multiplayer_peer is OfflineMultiplayerPeer and game.multiplayer.get_peers().is_empty(), "offline authority only, no port")
	check(game.actors.size() == 8 and game.brains.size() == 8, "eight autonomous actors")
	check(is_finite(game.remaining), "finite clock")
	for id in game.actors:
		var actor = game.actors[id]
		var data: Dictionary = stats[id]
		check(actor.get_instance_id() == data.identity and actor.collision_rids() == data.rids, "persistent actor/rig identity %s" % id)
		check(actor.is_bot and actor.simulation_enabled and actor._rig.bodies.size() == 11, "eleven authoritative limbs %s" % id)
		check(actor.global_transform.is_finite() and actor.velocity.is_finite() and is_finite(actor.health) and is_finite(actor.aim_yaw) and is_finite(actor.aim_pitch), "finite actor %s" % id)
		for limb in actor._rig.bodies:
			check(not limb.freeze and limb.get_meta("actor") == actor, "live rig authority %s" % id)
			body_state(limb, "rig")
		var distance: float = actor.position.distance_to(data.last)
		if not new_round and actor.health > 0.0 and data.health > 0.0 and distance < 1.0:
			data.distance += distance
			if distance > 0.001 and game.brains[id]._waypoint < game.brains[id]._route.size():
				data.routes += 1
		if not new_round:
			data.kos += maxi(0, actor.score - int(data.score))
		data.last = actor.position
		data.score = actor.score
		data.health = actor.health
		check(actor.ammo == actor.remaining_parts.size(), "exact actor ammo %s" % id)
		var held = game.pickups.get(game.held_bodies.get(id, -1))
		if game.held_bodies.has(id):
			check(is_instance_valid(held), "no dangling held reference %s" % id)
			if is_instance_valid(held):
				check(held.holder_id == id and held.available and held.freeze and held.visible and not held.remaining_parts.is_empty(), "physical held body %s" % id)
				check(actor.weapon_kind == held.kind and actor.remaining_parts == held.remaining_parts, "no phantom held components %s" % id)
				check(not actor._world_carry.visible and not actor._view_carry.visible, "no duplicate carry %s" % id)
				if data.held != held.get_instance_id() and not new_round:
					data.pickups += 1
				data.held = held.get_instance_id()
		else:
			check(actor.remaining_parts.is_empty() and actor.weapon_kind.is_empty() and not actor.get_meta("physical_hold", false), "empty hands without physical hold %s" % id)
			data.held = 0
	var dynamic := 0
	for id in game.pickups:
		var prop = game.pickups[id]
		dynamic += int(prop.dynamic_drop)
		check(prop is RigidBody3D and prop.simulation_enabled and prop.pickup_id == id, "pickup authority/identity")
		if not prop.dynamic_drop:
			check(supplies.get(id) == prop.get_instance_id(), "authored supply identity")
		check(prop.ammo == prop.remaining_parts.size(), "pickup ammo")
		for part in prop.remaining_parts:
			check(part in game.Catalog.component_ids(prop.kind) and prop.remaining_parts.count(part) == 1, "unique recipe components")
		if prop.holder_id != 0:
			check(game.actors.has(prop.holder_id) and game.held_bodies.get(prop.holder_id, -1) == id, "reverse held graph")
		for body in [prop] + prop._bodies.values():
			body_state(body, "pickup")
			check(body.freeze == (prop.holder_id != 0 or not prop.available or prop.remaining_parts.is_empty()), "pickup/components freeze only when held or unavailable")
		for part in prop._bodies:
			check(part in prop.remaining_parts and prop._bodies[part].get_meta("pickup_ref") == prop and prop._joints.has(part), "articulated component graph")
	for shot in game.projectiles.values():
		check(shot is RigidBody3D and shot.simulation_enabled and not shot.freeze, "projectile authority")
		check(is_finite(shot.life) and shot.component_id in game.Catalog.component_ids(shot.kind), "projectile component/lifetime")
		body_state(shot, "projectile")
	check(game.projectiles.size() <= 64, "projectile cap")
	check(dynamic <= 32 and dynamic == game.drop_expirations.size(), "dynamic cap/registry")
	peaks.projectiles = maxi(peaks.projectiles, game.projectiles.size())
	peaks.dynamic = maxi(peaks.dynamic, dynamic)


func census() -> void:
	var bodies := game.find_children("*", "RigidBody3D", true, false)
	var awake := 0
	var limbs := 0
	var expected: int = 88 + game.pickups.size() + game.projectiles.size()
	var expected_joints := 80
	for prop in game.pickups.values():
		expected += prop._bodies.size()
		expected_joints += prop._joints.size()
	for body in bodies:
		awake += int(not body.freeze and not body.sleeping)
		limbs += int(body.has_meta("actor"))
	var joints := game.find_children("*", "Joint3D", true, false)
	check(limbs == 88 and bodies.size() == expected, "no corpse duplicates/orphan bodies", "actual=%d expected=%d limbs=%d" % [bodies.size(), expected, limbs])
	check(joints.size() == expected_joints, "no orphan joints")
	for joint in joints:
		check(joint.get_node_or_null(joint.node_a) is RigidBody3D and joint.get_node_or_null(joint.node_b) is RigidBody3D, "joint endpoints exist")
	var snapshot: Dictionary = game._snapshot()
	var raw := var_to_bytes(snapshot).size()
	check(raw <= 262144, "raw snapshot budget", "bytes=%d" % raw)
	check(snapshot.actors.size() == 8 and snapshot.supplies.size() == game.arena.pickup_spawns.size() and snapshot.drops.size() <= 32 and snapshot.shots.size() <= 64, "snapshot entity budgets")
	for person in snapshot.actors:
		check(person.rig.size() == 11, "snapshot eleven limbs")
	peaks.bodies = maxi(peaks.bodies, bodies.size())
	peaks.awake = maxi(peaks.awake, awake)
	peaks.joints = maxi(peaks.joints, joints.size())
	peaks.snapshot = maxi(peaks.snapshot, raw)


func report() -> void:
	print("PHYSICS ENDURANCE t=%.2fs tick=%d samples=%d round=%d phase=%s results=%d restarts=%d peaks=%s speeds=%s" % [(Time.get_ticks_msec() - started) * 0.001, Engine.get_physics_frames() - ticks, samples, game.round_number, game.phase, results, restarts, peaks, speeds])
	for id in stats:
		var data: Dictionary = stats[id]
		print("  bot=%s shots=%d KOs=%d pickups=%d distance=%.3fm route_samples=%d position=%s" % [id, data.shots, data.kos, data.pickups, data.distance, data.routes, game.actors[id].position])


func _run() -> void:
	Engine.time_scale = 1.0
	started = Time.get_ticks_msec()
	ticks = Engine.get_physics_frames()
	var scene = load("res://remake/Rumble.tscn")
	if scene == null or not scene.can_instantiate():
		push_error("PHYSICS ENDURANCE: scene cannot instantiate")
		quit(1)
		return
	game = scene.instantiate()
	root.add_child(game)
	current_scene = game
	if not game.has_method("join_game"):
		push_error("PHYSICS ENDURANCE: Main failed to compile")
		quit(1)
		return
	game.match_duration = 15.0
	preload("res://tests/match_fixture.gd").stage(game)
	# Exercise the full eight-rig simulation budget.
	for index in range(4, 7):
		game._spawn_actor(-index - 1, game.BOT_NAMES[index], true)
	game.actors[1].is_bot = true
	game.brains[1] = Bot.new()
	for id in game.pickups:
		if not game.pickups[id].dynamic_drop:
			supplies[id] = game.pickups[id].get_instance_id()
	check(supplies.size() == game.arena.pickup_spawns.size(), "all authored indoor and outdoor supplies")
	for id in game.actors:
		var actor = game.actors[id]
		stats[id] = {"identity": actor.get_instance_id(), "rids": actor.collision_rids(), "last": actor.position, "health": actor.health, "score": 0, "shots": 0, "kos": 0, "pickups": 0, "held": 0, "distance": 0.0, "routes": 0}
	game.child_entered_tree.connect(func(child: Node) -> void:
		if child.get_script() == game.Shot and stats.has(child.owner_id):
			stats[child.owner_id].shots += 1
	)
	var previous_round: int = game.round_number
	var previous_phase: String = game.phase
	var next_report := 10.0
	var next_census := 0.0
	while (Time.get_ticks_msec() - started) * 0.001 < MAX_SECONDS and restarts < 2:
		await physics_frame
		await process_frame
		var elapsed := (Time.get_ticks_msec() - started) * 0.001
		var new_round: bool = game.round_number != previous_round
		if new_round:
			restarts += 1
			check(game.round_number == previous_round + 1 and previous_phase == "results" and game.phase == "setup", "automatic next round")
			check(game.remaining > 29.8 and game.remaining <= 30.0, "actual 30 second warmup")
			check(game.projectiles.is_empty() and game.pickup_returns.is_empty() and game.charge_starts.is_empty(), "reset transient registries")
			for identity in old_drops:
				check(not is_instance_id_valid(identity), "old dynamic identities freed at reset")
			for actor in game.actors.values():
				check(actor.score == 0 and actor.deaths == 0 and actor.health == 100.0, "reset actor state")
			# UI updates in Main._process, after SceneTree.process_frame.
			await process_frame
			check(game.ui._hud.visible and not game.ui._results.visible, "restart UI after deferred frame")
		sample(new_round)
		if game.phase == "setup":
			game.remaining = minf(game.remaining, 5.0)
		if game.phase == "results" and previous_phase != "results":
			results += 1
			await process_frame
			check(game.ui._results.visible and not game.ui._hud.visible, "results UI after deferred frame")
			check(game.projectiles.is_empty() and game.charge_starts.is_empty(), "results clear shots/charges")
			var shots := 0
			var kos := 0
			for data in stats.values():
				shots += int(data.shots)
				kos += int(data.kos)
			check(shots > round_shots, "autonomous shots round %d" % results)
			check(kos > round_kos, "autonomous KOs round %d" % results)
			round_shots = shots
			round_kos = kos
		old_drops.clear()
		for prop in game.pickups.values():
			if prop.dynamic_drop:
				old_drops.append(prop.get_instance_id())
		previous_round = game.round_number
		previous_phase = game.phase
		if elapsed >= next_census or new_round:
			census()
			next_census = elapsed + 0.5
		if elapsed >= next_report:
			report()
			next_report += 10.0
	check(results == 2 and restarts == 2, "two completed rounds and resets within 110s")
	check(game.arena.navigation_ready, "navigation ready")
	for id in stats:
		check(stats[id].shots > 0 and stats[id].distance > 5.0 and stats[id].routes > 0, "bot acts plausibly %s" % id)
	report()
	game.leave_session()
	await process_frame
	check(game.held_bodies.is_empty() and game.actors.is_empty() and game.projectiles.is_empty() and game.drop_expirations.is_empty(), "leave clears physical registries")
	for prop in game.pickups.values():
		check(prop.available and prop.holder_id == 0 and supplies.get(prop.pickup_id) == prop.get_instance_id(), "leave restores original supplies")
	game.queue_free()
	await process_frame
	print("PHYSICS ENDURANCE %s failures=%s" % ["PASS" if failures.is_empty() else "FAIL", failures])
	quit(0 if failures.is_empty() else 1)
