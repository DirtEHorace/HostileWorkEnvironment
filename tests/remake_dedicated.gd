extends SceneTree
## Real ENet integration checks; orchestrated by tools/run_remake_dedicated.py.

var game: Node
var failures := 0
var expected := 2
var departed: Array[int] = []
var chair_id := -1
var release := ""


func physics_checks(authoritative: bool) -> void:
	check(game.PROTOCOL == 29, "Protocol 29: personnel, map voting, and arena selection")
	var state: Dictionary = game._snapshot()
	check(state.frame is int and state.supplies.size() == game.arena.pickup_spawns.size() and state.planes.is_empty(), "frame, supplies, and empty plane state")
	for data: Dictionary in state.actors:
		var actor = game.actors[int(data.id)]
		check(actor is Node3D and not actor is PhysicsBody3D, "actor root is Node3D, not a fake physics body")
		check(actor.simulation_enabled == authoritative, "explicit actor simulation_enabled authority")
		check(not data.has("p") and not data.has("v") and data.rig.size() == 11, "eleven-body rig, no root p/v")
		check(actor._rig.bodies.size() == 11 and actor.find_children("*", "RigidBody3D", true, false).size() == 11, "exactly eleven real actor bodies, no extra corpse")
		for body: RigidBody3D in actor._rig.bodies:
			check(body.freeze == (not authoritative or actor.at_workstation), "desk seats freeze authoritative limbs until release")
		for limb: Array in data.rig:
			check(limb.size() == 4 and limb[0] is Transform3D and limb[1] is Vector3 and limb[2] is Vector3 and limb[3] is bool, "rig transform/linear/angular/sleep schema")
		check(data.hp == actor.health and data.parts == actor.remaining_parts, "health and exact components captured")
		check(data.ks is Dictionary and data.ks.has("kills") and data.ks.has("available") and data.ks.available is Array and data.ks.has("plane_active") and int(data.ks.kills) >= 0, "killstreak stack is included in actor snapshots")
		for timer: String in ["protect", "dead"]:
			check(data[timer] >= 0.0 and is_finite(float(data[timer])), "finite relative actor timer " + timer)
		if not authoritative:
			check(actor._rig.targets.size() == 11, "all eleven authoritative limb positions received")
			for limb: Array in actor._rig.targets:
				check(limb.size() == 4 and limb[0] is Transform3D and limb[0].is_finite() and limb[1] is Vector3 and limb[2] is Vector3 and limb[3] is bool, "received rig has finite full physics states")
	for data: Dictionary in state.supplies + state.drops:
		var prop = game.pickups[int(data.id)]
		check(prop.simulation_enabled == authoritative, "explicit furniture simulation_enabled authority")
		check(prop.freeze == (not authoritative or prop.planted or not prop.available or prop.holder_id != 0 or prop.remaining_parts.is_empty()), "actual furniture freeze follows authority/grip/availability")
		check(data.t is Transform3D and data.v is Vector3 and data.w is Vector3 and data.sleep is bool, "furniture t/v/w/sleep schema")
		for key in prop._bodies:
			var slider: bool = WeaponCatalog.joint_spec(prop.kind, key).type == "slider"
			var joint = prop._joints[key]
			check(prop._bodies[key].freeze == prop.freeze and (joint is SliderJoint3D if slider else joint is HingeJoint3D), "articulated body authority and correct joint type")
			check(data.joints.has(key), "articulated physics included in snapshot")
		if chair_id < 0 and not prop.dynamic_drop and prop.kind == "chair" and prop.holder_id == 0:
			chair_id = prop.pickup_id
	for prop: RumblePickup in game.pickups.values():
		if not authoritative and prop.kind == "bookcase":
			check("frame" in prop.remaining_parts and "book_3_1" not in prop.remaining_parts, "client receives partly emptied bookcase")
			break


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
	if not game.has_method("join_game"):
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
	check(game.actors.is_empty() and game.phase == "idle" and game.round_number == 0, "server listens without starting a round")
	check(game.ui == null and game.menu == null, "dedicated skips UI")
	check_match_rules()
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
	var active_round := -1
	var rolling := false
	var sprint_speed := 0.0
	while Time.get_ticks_msec() < deadline:
		await physics_frame
		check(not game.actors.has(1), "actor 1 is never reserved")
		if not rejected_clean and not departed.is_empty():
			check(game.phase == "idle" and humans().is_empty() and game.actors.is_empty(), "version mismatch leaves server idle")
			check(game.pending_peers.is_empty(), "rejected peer removed from pending registrations")
			rejected_clean = true
			print("REJECTION CLEAN")
		if rejected_clean and active_round < 0 and humans().size() == 1 and game.phase == "setup":
			# The full Morning Brief duration is covered by check_match_rules.
			# Keep this network integration run focused on joins and replication.
			if game.map_votes.is_empty():
				game.perform_action(humans()[0], "map_vote", {"round": game.round_number, "option": "stay"})
			game.remaining = minf(game.remaining, 0.2)
		if rejected_clean and active_round < 0 and humans().size() == 1 and game.phase == "running":
			active_round = game.round_number
			game.actors[humans()[0]].score = 7
			game.remaining = 90.0
			game.active_round_play = 60.0
			game.arena.set_felled_mask(1)
			for prop: RumblePickup in game.pickups.values():
				if prop.kind == "bookcase":
					var parts := prop.remaining_parts.duplicate()
					parts.remove_at(parts.find("book_3_1"))
					prop.set_parts(parts)
					break
			game.roof.step(0.0)
			game.roof.breached.append(0)
			game.roof.breached.append(int(game.arena.roof_panels[5].get_meta("exterior_panel")))
			game.arena.set_breaches(game.roof.breached)
			print("ACTIVE ROUND")
		if not full and humans().size() == expected:
			full = true
			joined = humans()
			check(game.round_number == active_round and game.phase == "running" and game.remaining <= 90, "late join preserves running round")
			stable_roster = roster()
			check(game.actors.size() == maxi(5, expected), "real clients replace filler bots")
			check(game.brains.size() == maxi(0, 5 - expected), "replaced bot brains removed")
			print("ROSTER " + roster())
		if full and humans().size() == expected:
			if full_at == 0:
				if not FileAccess.file_exists(release + ".begin"):
					continue
				full_at = Time.get_ticks_msec()
				# An open runway isolates an actual sprinting client from arena obstacles.
				var floor_body := StaticBody3D.new()
				var collision := CollisionShape3D.new()
				var shape := BoxShape3D.new()
				shape.size = Vector3(40, 1, 40)
				collision.shape = shape
				floor_body.add_child(collision)
				game.add_child(floor_body)
				floor_body.position = Vector3(0, 49.5, 0)
				# Keep this lane clear of the sprint/grapple fixture. Exercise actual
				# rocket contact, then observe the server-created desk debris on peers.
				game._new_pickup("desk", WeaponCatalog.component_ids("desk"), Transform3D(Basis.IDENTITY, Vector3(12, 50.02, -4)))
				game.projectile_serial += 1
				game._spawn_shot(game.projectile_serial, joined.front(), "rpg", "memo", 0.0,
					Transform3D(Basis.IDENTITY, Vector3(12, 50.74, 8)), Vector3.FORWARD * 6.0)
				var runner = game.actors[joined.back()]
				runner.reset_at(Vector3(0, 50.1, 8))
				# Tell replicas this test-only relocation is a teleport.
				runner.set_meta("roof_warp", int(runner.get_meta("roof_warp", 0)) + 1)
				game._give_starter(runner)
			check(roster() == stable_roster, "names and slots persist through lifecycle")
			if Time.get_ticks_msec() - full_at < 1800:
				var id: int = joined.back()
				var yaw := (Time.get_ticks_msec() - full_at) * 0.0005
				game.commands[id] = {"move": Vector2.UP, "sprint": true, "yaw": yaw}
				game.command_times[id] = game._now()
				if game.held_bodies.has(id):
					var v: Vector3 = game.actors[id].velocity
					sprint_speed = maxf(sprint_speed, Vector2(v.x, v.z).length())
			if exercised:
				var motion: Dictionary = game.pickups[chair_id].capture_physics()
				chair_motion = chair_motion or motion.v.length() > 0.3
				chair_tilt = chair_tilt or motion.t.basis.y.normalized().dot(Vector3.UP) < 0.98
			if not exercised and Time.get_ticks_msec() - full_at >= 2000:
				exercised = true
				var weighted_walk := RumbleActor.WALK_SPEED * WeaponCatalog.carry_speed_scale("chair", WeaponCatalog.component_ids("chair"))
				check(sprint_speed > weighted_walk + 0.5, "runner exceeds walking speed carrying articulated chair: %.2f" % sprint_speed)
				var chair: RigidBody3D = game.pickups[chair_id]
				check(chair.holder_id == 0 and not chair.dynamic_drop, "impulse selects unheld original chair")
				chair.sleeping = false
				chair.apply_central_impulse(Vector3(3.0, 0.5, 0.0) * chair.mass)
				var victim = game.actors[joined[0]]
				game.phase = "running"
				game.remaining = 60.0
				# Deliver a fresh announcement after both clients have finished
				# loading, independent of how long the late join took.
				game._broadcast("announce", [game.RoofAccess.REVEAL_BANNER, "roof_reveal"])
				game.roof.health = 0.0
				victim.reset_at(Vector3(5, 0.1, 9))
				victim.protected_until = 0.0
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
				var holder: RumbleActor = game.actors[joined.back()]
				var defender: RumbleActor = game.actors[joined.front()]
				for employee in [holder, defender]:
					game._release_hold(employee.actor_id)
				holder.set_pose(Vector3(0, 50.04, 0), 0.0, 0.0)
				defender.set_pose(Vector3(0, 50.04, -0.8), PI, 0.0)
				defender.protected_until = 0.0
				FileAccess.open(release + ".grapple", FileAccess.WRITE).close()
			if revived and not rolling and FileAccess.file_exists(release):
				rolling = true
				game.remaining = 0.0
			if rolling and game.phase == "results":
				game.remaining = 0.0
			if rolling and game.round_number == active_round + 1:
				var ready_for_annex := joined.all(func(id: int) -> bool: return FileAccess.file_exists(release + ".flight" + str(id)))
				if game.phase == "setup" and ready_for_annex and game.map_votes.values().count("annex") == expected:
					game.remaining = 0.0
				elif game.phase == "running" and game.next_map == "annex":
					game.remaining = 0.0
		if full and humans().is_empty():
			check(exercised and revived, "physics lifecycle completed before disconnect")
			check(chair_motion and chair_tilt, "server selected chair captures velocity and tilted rotation")
			check(rejected_clean, "wrong-version disconnect observed")
			check(game.actors.is_empty() and game.brains.is_empty() and game.phase == "idle" and game.remaining == 0.0, "last departure ends the round")
			check(game.pending_peers.is_empty(), "no pending peers after disconnects")
			for id in joined:
				check(id in departed, "real peer disconnect observed")
				for data: Dictionary in [game.actors, game.brains, game.commands, game.command_times, game.charge_starts, game.attack_ready, game.remote_targets]:
					check(not data.has(id), "departed human removed from session bookkeeping")
			FileAccess.open(release + ".idle", FileAccess.WRITE).close()
			while not FileAccess.file_exists(release + ".rejoined") and Time.get_ticks_msec() < deadline:
				await physics_frame
			check(FileAccess.file_exists(release + ".rejoined"), "returning client received a fresh waiting room")
			print("REFILL CLEAN")
			return
	check(false, "server timed out waiting for joins/disconnects")


func check_match_rules() -> void:
	game._process(game.SETUP_SECONDS + game.match_duration + 1)
	game._physics_process(1.0)
	check(game.remaining == 0 and game.round_number == 0 and game.snapshot_serial == 0 and game.active_round_play == 0, "empty server never advances clocks or snapshots")
	for prop in game.pickups.values():
		check(prop.freeze, "empty server freezes world supplies")
	for id in range(2, 14):
		game._add_human(id, "Employee %d" % id)
		check(game.actors.size() == maxi(5, id - 1) and game.brains.size() == maxi(0, 6 - id), "balance on each join")
		if id == 2:
			check(game.remaining == game.SETUP_SECONDS and game.round_number == 1, "first human starts full setup")
			physics_checks(true)
			game._process(1.0)
		check(game.phase == "setup" and game.remaining == game.SETUP_SECONDS - 1.0, "joining does not restart setup")
		var occupied := {}
		for actor in game.actors.values():
			check(actor.at_workstation and actor.position.distance_to(game.arena.workstation_chairs[game.desk_slots[actor.actor_id]]) < 0.3, "setup stages each employee in their assigned chair")
			occupied[game.desk_slots[actor.actor_id]] = true
			check(actor.weapon_kind.is_empty() and not game.held_bodies.has(actor.actor_id), "setup stages everyone empty-handed")
		check(occupied.size() == game.actors.size(), "every employee has a different workstation")
	var target = game.actors[2]
	game._damage(target, 3, 10, Vector3.ZERO, "chair")
	check(target.health == 100, "countdown blocks damage")
	check(game.SETUP_SECONDS == 45.0, "45-second Morning Brief")
	game._process(game.remaining - 0.1)
	check(game.phase == "setup", "setup continues until the countdown ends")
	game._process(game.remaining)
	check(game.phase == "running" and game.remaining == game.match_duration, "regulation starts at full duration after setup")
	check(not target.at_workstation and not target._rig.bodies[0].freeze, "desk releases the physical rig at regulation")
	var yard := Vector3(0, game.arena.GROUNDS_Y, 22)
	check(game.arena.room_name(yard) == "Grounds", "former annex is open grounds")
	target.reset_at(yard)
	target.protected_until = 0.0
	game._damage(target, 3, 10, Vector3.ZERO, "chair")
	check(target.health == 90, "unprotected employees take damage on the grounds")
	game._peer_left(13)
	game._add_human(14, "Late")
	check(game.arena.room_name(game.actors[14].position).begins_with("L"), "late human joins on floor")
	game._peer_left(14)
	for id in range(12, 1, -1):
		game._peer_left(id)
		var count := id - 2
		check(game.brains.size() == (maxi(0, 5 - count) if count else 0), "balance on each departure")
	check(game.actors.is_empty() and game.phase == "idle" and game.remaining == 0, "abandoned running round closes immediately")


func bad_version() -> void:
	# Even with the retired --host flag, a player launch stays in the join lobby.
	await process_frame
	check(game.phase == "lobby" and game.multiplayer.multiplayer_peer is OfflineMultiplayerPeer and game.actors.is_empty(), "client launch never opens a server")
	check(game.ui.join_requested.is_connected(game.join_game), "lobby join action connects to the server")
	# Keep the real node path and RPC table, replacing only automatic registration.
	for connection in game.multiplayer.connected_to_server.get_connections():
		game.multiplayer.connected_to_server.disconnect(connection.callable)
	game.multiplayer.connected_to_server.connect(func() -> void:
		game.register_employee.rpc_id(1, game.PROTOCOL + 1, "Wrong Version", PackedByteArray()))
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
	var active_round: int = game.round_number
	check(game.phase == "running" and game.remaining > 0 and game.remaining <= 90 and game.standings()[0].score == 7, "clients share active clock and existing leader's score")
	if "--late" in OS.get_cmdline_user_args():
		check(not game.arena.yard_trees[0].visible and game.arena.yard_trees[0].collision_layer == 0, "late client receives felled tree state")
		check(game.arena.room_name(game.actors[id].position).begins_with("L"), "late client starts on the arena floor")
		check(game.roof.door_index >= 0 and game.roof._door.visible, "late client sees the already revealed door")
		check(not game.arena.exterior_panels[0].visible and game.arena.exterior_panels[0].collision_layer == 0,
			"late client receives the existing breach")
		check(not game.arena.roof_panels[5].visible and game.arena.roof_panels[5].collision_layer == 0 and game.arena.roof_panels[6].visible,
			"late client receives the same roof opening and surrounding cover")
	check(id > 1 and game.actors.has(id) and not game.actors.has(1), "own actor exists, no dedicated Player1")
	check(game.actors.size() == maxi(5, expected), "balanced replicated roster")
	print("ROSTER " + roster())
	physics_checks(false)
	check(game.pickups.values().filter(func(p): return p.kind == "rpg").size() == 1, "one shared RPG on join")
	var stable_roster := roster()
	var victim_id: int = humans()[0]
	var victim = game.actors[victim_id]
	var victim_instance: int = victim.get_instance_id()
	var victim_nodes: int = victim._rig.get_child_count()
	var saw_ko := false
	var saw_revive := false
	var saw_motion := false
	var saw_tilt := false
	var saw_reveal := false
	var saw_memo := false
	var saw_desk_debris := false
	var requested_grapple := false
	var punched := false
	var saw_punch := false
	var saw_release := false
	print("CLIENT READY")
	deadline = Time.get_ticks_msec() + 15000
	while not FileAccess.file_exists(release + ".begin") and Time.get_ticks_msec() < deadline:
		await physics_frame
	check(FileAccess.file_exists(release + ".begin"), "all clients ready before physics exercise")
	var initial_frame: int = game.last_snapshot
	var observed_frame := initial_frame
	var complete_frames := 0
	var last_arrival := Time.get_ticks_msec()
	var worst_gap := 0
	var grip_samples := 0
	var end := Time.get_ticks_msec() + 10000
	while Time.get_ticks_msec() < end:
		await physics_frame
		if id == humans().back() and not requested_grapple and FileAccess.file_exists(release + ".grapple"):
			requested_grapple = true
			game.local_yaw = 0.0
			game.action_request.rpc_id(1, "grapple", {"yaw": 0.0, "pitch": 0.0})
		if victim.grapple_holder == humans().back() and game.actors[humans().back()].grapple_target == victim_id:
			if id == humans().back() and not punched:
				punched = true
				game.action_request.rpc_id(1, "bare_attack", {})
				game.action_request.rpc_id(1, "bare_attack", {})
			if victim.health == 90:
				saw_punch = true
				if id == victim_id:
					# A headless viewport can't capture the mouse. Send the
					# same continuous escape command as a playing client.
					game.set_physics_process(false)
					game.input_command.rpc_id(1, {"move": Vector2.ZERO, "slide": true})
		elif saw_punch:
			saw_release = true
			if id == victim_id:
				game.set_physics_process(true)
		if id == humans().back():
			if Time.get_ticks_msec() < end - 8200:
				game.local_yaw += 0.008
			var runner: RumbleActor = game.actors[id]
			var held := runner._rig.held_pickup
			var pelvis: Array = runner._rig.targets[0]
			var height: float = pelvis[0].origin.y
			if is_instance_valid(held) and held.local_grip and height > 50.0:
				# Sample the grip and camera after they both consume the latest pose.
				runner._process(0.0)
				var anchor := runner.camera.global_position - Vector3.UP * 0.33
				var pose := held.grip_pose(anchor, runner.aim_yaw, runner.aim_pitch)
				var bounds := held._carry_bounds()
				var travel := pose * bounds.get_center() - anchor
				var clearance := RumblePickup.clear_visual_travel(runner.get_world_3d().direct_space_state,
					held._carry_shape, Transform3D(pose.basis, anchor), travel, held.collision_rids())
				check(held.visible, "carried chair stays visible on the client")
				if clearance >= 1.0:
					check(held.global_position.distance_to(pose.origin) < 0.08, "chair tracks the turning client's camera in clear space")
					grip_samples += 1
		saw_reveal = saw_reveal or game.ui._event.text == game.RoofAccess.REVEAL_BANNER
		for shot: RumbleProjectile in game.projectiles.values():
			saw_memo = saw_memo or (shot.is_office_rocket() and shot.position.y > 45 and shot.position.z < 5)
			saw_desk_debris = saw_desk_debris or (shot.kind == "desk" and not shot.armed and shot.position.y > 45)
		if game.last_snapshot == observed_frame:
			continue
		observed_frame = game.last_snapshot
		complete_frames += 1
		var arrival := Time.get_ticks_msec()
		worst_gap = maxi(worst_gap, arrival - last_arrival)
		last_arrival = arrival
		check(roster() == stable_roster, "full roster names persist during observation")
		var target: Dictionary = game.pickups[chair_id]._target
		if not target.is_empty() and Time.get_ticks_msec() > end - 8500:
			saw_motion = saw_motion or target.v.length() > 0.3
			saw_tilt = saw_tilt or target.t.basis.y.normalized().dot(Vector3.UP) < 0.98
		if victim.health <= 0.0:
			if not saw_ko:
				physics_checks(false)
				check(victim.dead_until > game._now(), "received KO recovery timer")
			saw_ko = true
			check(not victim.motor_enabled and victim._rig.targets.size() == 11, "KO motors disabled, all eleven body poses received")
			check(victim._rig.get_child_count() == victim_nodes, "client KO adds no limb/joint nodes")
		elif saw_ko:
			saw_revive = true
			check(victim.motor_enabled and victim.get_instance_id() == victim_instance, "respawn reuses actor and restores motors")
	check(game.last_snapshot > initial_frame + 10, "snapshots continue during ten-second observation")
	check(game.local_pose_frame > initial_frame, "local pose datagrams advance independently of complete world snapshots")
	if id == humans().back():
		check(grip_samples >= 5, "observed the local grip tracking the camera on the runway (%d samples)" % grip_samples)
	check(saw_ko and saw_revive, "client lifecycle KO=%s revive=%s" % [saw_ko, saw_revive])
	check(saw_motion and saw_tilt, "selected chair snapshot motion=%s tilt=%s" % [saw_motion, saw_tilt])
	check(saw_reveal, "Both clients display the reveal banner during the round")
	check(saw_memo and saw_desk_debris, "replicated memo flight=%s and blast debris=%s" % [saw_memo, saw_desk_debris])
	check(saw_punch and saw_release and victim.health == 90, "replicated grapple punch=%s released=%s health=%.1f" % [saw_punch, saw_release, victim.health])
	check(game.roof.door_index >= 0 and game.roof._door.visible, "Server-selected door replicated")
	check(game.roof.health == 0.0 and not game.roof.get_node("Helicopter").visible, "Helicopter destruction replicated")
	check(not game.arena.exterior_panels[0].visible and game.arena.exterior_panels[0].collision_layer == 0,
		"Wall breach removes the replicated mesh and collision")
	physics_checks(false)
	print("PHYSICS CLEAN chair=%d victim=%d" % [chair_id, victim_id])
	for shot in game.projectiles.values():
		check(not shot.simulation_enabled and shot.component_id in game.Catalog.component_ids(shot.kind), "dedicated client projectiles retain component type without authority simulation")
		check(shot.heavy == bool(game.Catalog.component(shot.kind, shot.component_id).heavy), "replicated physical weight derives from component metadata")
	check(game.phase in ["setup", "running", "overtime"], "client remains in live match")
	print("SNAPSHOTS %d complete of %d, longest observed gap %d ms" % [complete_frames, game.last_snapshot - initial_frame, worst_gap])
	print("OBSERVED")
	deadline = Time.get_ticks_msec() + 15000
	while not FileAccess.file_exists(release) and Time.get_ticks_msec() < deadline:
		await physics_frame
	check(FileAccess.file_exists(release), "all clients finish observation before any disconnect")
	while game.round_number == active_round and Time.get_ticks_msec() < deadline:
		await physics_frame
	check(game.round_number == active_round + 1 and game.phase == "setup", "client enters shared next round")
	deadline = Time.get_ticks_msec() + 6000
	while not game.ui.desktop.visible and Time.get_ticks_msec() < deadline:
		await process_frame
	game.ui._buy_buttons["chair"].pressed.emit()
	game.ui._select_app(true)
	game.ui._submit_message("Desk check %d" % id)
	while (game.ui._messages.size() < expected or not game.uses_alt(id, "chair")) and Time.get_ticks_msec() < deadline:
		await process_frame
	check(game.uses_alt(id, "chair"), "Office Supply button purchase arrives in the authoritative loadout")
	for human in humans():
		check(("Desk check %d" % human) in game.ui._transcript.get_parsed_text(), "Slacquer delivers each employee's message")
	# One client turns and peeks with the straw while the others observe.
	var roster_ids := humans()
	roster_ids.sort()
	var sender: int = roster_ids[0]
	var kit = game.desk_kits[sender]
	var straw: int = kit.STRAW
	var stripe: int = kit.straw_color
	var desktop: Vector3 = kit.items[straw].to_global(Vector3.FORWARD * kit.STRAW_LENGTH * 0.5)
	if id == sender:
		var view = game.desk_view
		var toward: Vector3 = desktop - view.eye.global_position
		view.looking_ahead = false
		view.yaw = atan2(-toward.x, -toward.z)
		view.pitch = asin(toward.normalized().y)
		view.prop_action.emit("desk_grab", straw)
		view.yaw = PI * 0.5
		view.pitch = 0.08
		Input.action_press("jump")
	var head: RigidBody3D = game.actors[sender]._rig.bodies[2]
	while (kit.modes[straw] != kit.IN_HAND or head.global_basis.z.x < 0.9 or head.global_position.y < kit.chair.y + 1.52) and Time.get_ticks_msec() < deadline:
		await physics_frame
	check(kit.modes[straw] == kit.IN_HAND and head.global_basis.z.x > 0.9 and head.global_position.y > kit.chair.y + 1.52, "clients see the turned head above the divider and equipped straw")
	var mouth: Transform3D = game.actors[sender].desk_straw_pose(true)
	check(kit.items[straw].global_position.distance_to(mouth.origin) < 0.045, "held straw stays attached to the visible mouth")
	if id != sender:
		check(kit._straw_mesh.is_visible_in_tree(), "observers can see the equipped straw")
	var peek_file := FileAccess.open(release + ".peek" + str(id), FileAccess.WRITE)
	peek_file.store_8(stripe)
	peek_file.close()
	if sender == id:
		for peer_id in roster_ids:
			while not FileAccess.file_exists(release + ".peek" + str(peer_id)) and Time.get_ticks_msec() < deadline:
				await physics_frame
			var observed := FileAccess.open(release + ".peek" + str(peer_id), FileAccess.READ)
			check(observed != null and observed.get_8() == stripe, "all clients observe the same desk straw color")
		var view = game.desk_view
		var toward: Vector3 = desktop - view.eye.global_position
		view.yaw = atan2(-toward.x, -toward.z)
		view.pitch = asin(toward.normalized().y)
		view.prop_action.emit("desk_toss", -1)
		Input.action_release("jump")
	while kit._stuck_pellets.is_empty() and Time.get_ticks_msec() < deadline:
		await physics_frame
	check(not kit._stuck_pellets.is_empty() and kit.modes[straw] == kit.IN_HAND,
		"stuck spitballs replicate without throwing the straw")
	deadline = Time.get_ticks_msec() + 7000
	game.ui.map_vote_requested.emit("annex")
	while game.map_votes.get(id) != "annex" and Time.get_ticks_msec() < deadline:
		await physics_frame
	check(game.map_votes.get(id) == "annex", "server replicates map votes (phase=%s ballots=%s)" % [game.phase, game.map_votes])
	game.ui.map_vote_requested.emit("annex")
	while game.map_votes.has(id) and Time.get_ticks_msec() < deadline:
		await physics_frame
	check(not game.map_votes.has(id), "clicking the same map retracts its vote")
	if id == sender:
		var profile: PackedByteArray = game.actors[sender].personnel.duplicate()
		profile[3] = 2
		profile[4] = 2
		game._send_action("personnel", {"round": game.round_number, "choices": profile})
	while game.actors[sender].personnel[4] != 2 and Time.get_ticks_msec() < deadline:
		await physics_frame
	check(game.actors[sender].personnel[3] == 2 and game.actors[sender].personnel[4] == 2,
		"the dressed actor's tie and jacket selections reach both clients")
	FileAccess.open(release + ".flight" + str(id), FileAccess.WRITE).close()
	for peer_id in roster_ids:
		while not FileAccess.file_exists(release + ".flight" + str(peer_id)) and Time.get_ticks_msec() < deadline:
			await physics_frame
	game.ui.map_vote_requested.emit("annex")
	deadline = Time.get_ticks_msec() + 8000
	while (game.map_id != "annex" or not game.desk_kits.has(id)) and Time.get_ticks_msec() < deadline:
		await physics_frame
	check(game.round_number == active_round + 2 and game.phase == "setup" and game.map_id == "annex",
		"both clients switch to the elected arena at the next Morning Brief")
	game.leave_session()
	check(game.actors.is_empty() and game.remote_targets.is_empty() and game.snapshot_parts.is_empty(), "client leave clears replicated state")
	if "--late" not in OS.get_cmdline_user_args():
		deadline = Time.get_ticks_msec() + 8000
		while not FileAccess.file_exists(release + ".idle") and Time.get_ticks_msec() < deadline:
			await physics_frame
		game.join_game("127.0.0.1")
		while game.connecting and Time.get_ticks_msec() < deadline:
			await physics_frame
		check(game.phase == "setup" and game.remaining > 40 and game.round_number == active_round + 3,
			"first reconnect gets a fresh countdown")
		check(game.ui.desktop.visible and game.ui._messages.is_empty(), "fresh workstation opens without old chat")
		FileAccess.open(release + ".rejoined", FileAccess.WRITE).close()
