extends SceneTree
## Real ENet integration checks; orchestrated by tools/run_remake_dedicated.py.

var game: Node
var failures := 0
var expected := 2
var departed: Array[int] = []
var chair_id := -1
var release := ""


func physics_checks(authoritative: bool) -> void:
	check(game.PROTOCOL == 6, "PROTOCOL6 physics contract")
	var state: Dictionary = game._snapshot()
	check(state.frame is int and state.supplies.size() == 277 and state.planes.is_empty(), "frame, supplies, and empty plane state")
	for data: Dictionary in state.actors:
		var actor = game.actors[int(data.id)]
		check(actor is Node3D and not actor is PhysicsBody3D, "actor root is Node3D, not a fake physics body")
		check(actor.simulation_enabled == authoritative, "explicit actor simulation_enabled authority")
		check(not data.has("p") and not data.has("v") and data.rig.size() == 11, "eleven-body rig, no root p/v")
		check(actor._rig.bodies.size() == 11 and actor.find_children("*", "RigidBody3D", true, false).size() == 11, "exactly eleven real actor bodies, no extra corpse")
		for body: RigidBody3D in actor._rig.bodies:
			check(body.freeze == not authoritative, "actual limb freeze follows authority")
		for limb: Array in data.rig:
			check(limb.size() == 4 and limb[0] is Transform3D and limb[1] is Vector3 and limb[2] is Vector3 and limb[3] is bool, "rig transform/linear/angular/sleep schema")
		check(data.hp == actor.health and data.parts == actor.remaining_parts, "health and exact components captured")
		check(data.ks is Dictionary and data.ks.has("kills") and data.ks.has("available") and data.ks.available is Array and data.ks.has("plane_active") and int(data.ks.kills) >= 0, "killstreak stack is included in actor snapshots")
		for timer: String in ["protect", "counter", "ready", "dead"]:
			check(data[timer] >= 0.0 and is_finite(float(data[timer])), "finite relative actor timer " + timer)
		if not authoritative:
			check(actor._rig.targets.size() == 11, "all eleven authoritative limb positions received")
			for limb: Array in actor._rig.targets:
				check(limb.size() == 4 and limb[0] is Transform3D and limb[0].is_finite() and limb[1] is Vector3 and limb[2] is Vector3 and limb[3] is bool, "received rig has finite full physics states")
	for data: Dictionary in state.supplies + state.drops:
		var prop = game.pickups[int(data.id)]
		check(prop.simulation_enabled == authoritative, "explicit furniture simulation_enabled authority")
		check(prop.freeze == (not authoritative or not prop.available or prop.remaining_parts.is_empty()), "actual furniture freeze follows authority/availability")
		check(data.t is Transform3D and data.v is Vector3 and data.w is Vector3 and data.sleep is bool, "furniture t/v/w/sleep schema")
		for key in prop._bodies:
			check(prop._bodies[key].freeze == prop.freeze and prop._joints[key] is Joint3D, "real articulated body authority, frozen client proxy")
			check(data.joints.has(key), "articulated physics included in snapshot")
		if chair_id < 0 and not prop.dynamic_drop and prop.kind == "chair" and prop.holder_id == 0:
			chair_id = prop.pickup_id


func _initialize() -> void:
	call_deferred("_run")


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error("Dedicated test: " + message)


func humans() -> Array[int]:
	var ids: Array[int] = []
	for id: int in game.actors:
		if id > 0:
			ids.append(id)
	ids.sort()
	return ids


func roster() -> String:
	var entries: Array[String] = []
	for id: int in game.actors:
		var actor = game.actors[id]
		entries.append("%d:%s:%s" % [id, actor.nickname, str(actor.is_bot)])
	entries.sort()
	return JSON.stringify(entries)


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	for arg in args:
		if arg.begins_with("--clients="):
			expected = arg.get_slice("=", 1).to_int()
		if arg.begins_with("--release="):
			release = arg.trim_prefix("--release=")
	game = load("res://remake/Rumble.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	if not game.has_method("start_game"):
		quit(1)
		return
	if "--dedicated-server" in args:
		await server()
	elif "--bad-version" in args:
		await bad_version()
	else:
		await client()
	game.leave_session()
	game.queue_free()
	await process_frame
	if failures == 0:
		print("DEDICATED PASS")
	quit(0 if failures == 0 else 1)


func server() -> void:
	await process_frame
	check(game.dedicated and game.multiplayer.is_server(), "dedicated authority")
	check(game.actors.size() == 7 and humans().is_empty(), "seven bots and no Player1 at startup")
	check(game.ui == null and game.menu == null, "dedicated skips UI")
	check(game.pickups.size() == 284, "277 originals plus seven dynamic held starter chairs")
	# An explicit node property must override the server's default authority.
	var explicit_actor = game.actors.values()[0]
	explicit_actor.simulation_enabled = false
	for body: RigidBody3D in explicit_actor._rig.bodies:
		check(body.freeze, "explicit simulation_enabled=false freezes server rig")
	explicit_actor.simulation_enabled = true
	for body: RigidBody3D in explicit_actor._rig.bodies:
		check(not body.freeze and not body.sleeping, "explicit simulation_enabled=true wakes authoritative rig")
	physics_checks(true)
	for actor in game.actors.values():
		check(actor.is_bot and not actor.is_local, "only nonlocal bots at startup")
	game.multiplayer.peer_disconnected.connect(func(id: int) -> void: departed.append(id))
	print("DEDICATED READY")
	var deadline := Time.get_ticks_msec() + 60000
	var full := false
	var rejected_clean := false
	var joined: Array[int] = []
	var full_at := 0
	var exercised := false
	var revived := false
	var stable_roster := ""
	var chair_motion := false
	var chair_tilt := false
	while Time.get_ticks_msec() < deadline:
		await physics_frame
		check(not game.actors.has(1), "actor 1 is never reserved")
		if not rejected_clean and not departed.is_empty():
			check(humans().is_empty() and game.actors.size() == 7, "version mismatch leaves bot roster unchanged")
			check(game.pending_peers.is_empty(), "rejected peer removed from pending registrations")
			rejected_clean = true
			print("REJECTION CLEAN")
		if not full and humans().size() == expected:
			full = true
			joined = humans()
			stable_roster = roster()
			check(game.actors.size() == 8, "real clients fill eight slots and replace bots")
			check(game.brains.size() == 8 - expected, "replaced bot brains removed")
			print("ROSTER " + roster())
		if full and humans().size() == expected:
			if full_at == 0:
				if not FileAccess.file_exists(release + ".begin"):
					continue
				full_at = Time.get_ticks_msec()
			check(roster() == stable_roster, "names and slots persist through lifecycle")
			if exercised:
				var motion: Dictionary = game.pickups[chair_id].capture_physics()
				chair_motion = chair_motion or motion.v.length() > 0.3
				chair_tilt = chair_tilt or motion.t.basis.y.normalized().dot(Vector3.UP) < 0.98
			if not exercised and Time.get_ticks_msec() - full_at >= 2000:
				exercised = true
				var chair: RigidBody3D = game.pickups[chair_id]
				check(chair.holder_id == 0 and not chair.dynamic_drop, "impulse selects unheld original chair")
				chair.sleeping = false
				chair.apply_central_impulse(Vector3(3.0, 0.5, 0.0) * chair.mass)
				var victim = game.actors[joined[0]]
				game.phase = "running"
				game.remaining = 60.0
				victim.protected_until = 0.0
				victim.counter_until = game._now() + 0.75
				game.counter_ready[victim.actor_id] = game._now() + 4.0
				var nodes: int = victim._rig.get_child_count()
				game._damage(victim, 0, 1000.0, Vector3(3, 0, 0), "chair")
				check(victim.health == 0.0 and not victim.motor_enabled, "server KO disables motors")
				check(victim._rig.get_child_count() == nodes, "KO reuses limbs/joints, no fake corpse nodes")
				check(absf(victim.dead_until - game._now() - 3.0) < 0.1, "server three-second respawn delay")
				physics_checks(true)
				print("EXERCISE chair=%d victim=%d" % [chair_id, joined[0]])
			if exercised and not revived and Time.get_ticks_msec() - full_at >= 6500:
				revived = true
				check(game.actors[joined[0]].health > 0.0 and game.actors[joined[0]].motor_enabled, "server respawn restores health and motors")
				print("LIFECYCLE CLEAN")
		if full and humans().is_empty():
			check(exercised and revived, "physics lifecycle completed before disconnect")
			check(chair_motion and chair_tilt, "server selected chair captures velocity and tilted rotation")
			check(rejected_clean, "wrong-version disconnect observed")
			check(game.actors.size() == 7 and game.brains.size() == 7, "disconnects refill configured seven bots")
			check(game.pending_peers.is_empty(), "no pending peers after disconnects")
			for id in joined:
				check(id in departed, "real peer disconnect observed")
				for data: Dictionary in [game.actors, game.brains, game.commands, game.command_times, game.charge_starts, game.attack_ready, game.counter_ready, game.counter_scores, game.remote_targets]:
					check(not data.has(id), "departed human removed from session bookkeeping")
			print("REFILL CLEAN")
			return
	check(false, "server timed out waiting for joins/disconnects")


func bad_version() -> void:
	# Keep the real node path and RPC table, replacing only automatic registration.
	for connection in game.multiplayer.connected_to_server.get_connections():
		game.multiplayer.connected_to_server.disconnect(connection.callable)
	game.multiplayer.connected_to_server.connect(func() -> void: game.register_employee.rpc_id(1, game.PROTOCOL + 1, "Wrong Version"))
	game.join_game("127.0.0.1")
	var deadline := Time.get_ticks_msec() + 15000
	while game.connecting and Time.get_ticks_msec() < deadline:
		await physics_frame
	check("Incompatible game build" in game.ui._lobby_message.text, "explicit version rejection received over RPC")
	check(game.phase == "lobby" and not game.connecting and game.actors.is_empty(), "rejected client returns to empty lobby")
	check(game.multiplayer.multiplayer_peer is OfflineMultiplayerPeer, "rejected client closes ENet")


func client() -> void:
	game.ui.name_input.text = "Dedicated Test"
	game.join_game("127.0.0.1")
	var deadline := Time.get_ticks_msec() + 40000
	while (game.connecting or humans().size() != expected) and Time.get_ticks_msec() < deadline:
		await physics_frame
	check(not game.connecting and humans().size() == expected, "all real humans replicated")
	if game.connecting or humans().size() != expected:
		return
	var id: int = game.multiplayer.get_unique_id()
	check(id > 1 and game.actors.has(id) and not game.actors.has(1), "own actor exists, no dedicated Player1")
	check(game.actors.size() == 8, "eight replicated employees")
	print("ROSTER " + roster())
	physics_checks(false)
	var stable_roster := roster()
	var victim_id: int = humans()[0]
	var victim = game.actors[victim_id]
	var victim_instance: int = victim.get_instance_id()
	var victim_nodes: int = victim._rig.get_child_count()
	var saw_ko := false
	var saw_revive := false
	var saw_counter := false
	var saw_motion := false
	var saw_tilt := false
	print("CLIENT READY")
	deadline = Time.get_ticks_msec() + 15000
	while not FileAccess.file_exists(release + ".begin") and Time.get_ticks_msec() < deadline:
		await physics_frame
	check(FileAccess.file_exists(release + ".begin"), "all clients ready before physics exercise")
	var initial_frame: int = game.last_snapshot
	var observed_frame := initial_frame
	var end := Time.get_ticks_msec() + 10000
	while Time.get_ticks_msec() < end:
		await physics_frame
		if game.last_snapshot == observed_frame:
			continue
		observed_frame = game.last_snapshot
		check(roster() == stable_roster, "full roster names persist during observation")
		var target: Dictionary = game.pickups[chair_id]._target
		if not target.is_empty() and Time.get_ticks_msec() > end - 8500:
			saw_motion = saw_motion or target.v.length() > 0.3
			saw_tilt = saw_tilt or target.t.basis.y.normalized().dot(Vector3.UP) < 0.98
		saw_counter = saw_counter or victim.counter_until > game._now()
		if victim.health <= 0.0:
			if not saw_ko:
				physics_checks(false)
				check(victim.dead_until > game._now() and game.counter_ready[victim_id] > game._now(), "received KO and counter recovery timers")
			saw_ko = true
			check(not victim.motor_enabled and victim._rig.targets.size() == 11, "KO motors disabled, all eleven body poses received")
			check(victim._rig.get_child_count() == victim_nodes, "client KO adds no limb/joint nodes")
		elif saw_ko:
			saw_revive = true
			check(victim.motor_enabled and victim.get_instance_id() == victim_instance, "respawn reuses actor and restores motors")
	check(game.last_snapshot > initial_frame + 10, "snapshots continue during ten-second observation")
	check(saw_ko and saw_revive and saw_counter, "client lifecycle KO=%s revive=%s counter=%s" % [saw_ko, saw_revive, saw_counter])
	check(saw_motion and saw_tilt, "selected chair snapshot motion=%s tilt=%s" % [saw_motion, saw_tilt])
	physics_checks(false)
	print("PHYSICS CLEAN chair=%d victim=%d" % [chair_id, victim_id])
	for shot in game.projectiles.values():
		check(not shot.simulation_enabled and shot.component_id in game.Catalog.component_ids(shot.kind), "dedicated client projectiles retain component type without authority simulation")
		check(shot.heavy == bool(game.Catalog.component(shot.kind, shot.component_id).heavy), "replicated physical weight derives from component metadata")
	check(game.phase in ["warmup", "running", "overtime"], "client remains in live match")
	print("SNAPSHOTS %d" % (game.last_snapshot - initial_frame))
	print("OBSERVED")
	deadline = Time.get_ticks_msec() + 15000
	while not FileAccess.file_exists(release) and Time.get_ticks_msec() < deadline:
		await physics_frame
	check(FileAccess.file_exists(release), "all clients finish observation before any disconnect")
	game.leave_session()
	check(game.actors.is_empty() and game.remote_targets.is_empty() and game.snapshot_parts.is_empty(), "client leave clears replicated state")
