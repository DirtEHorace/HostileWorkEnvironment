extends SceneTree
## godot --headless --path . --script tests/remake_endurance.gd

const Bot = preload("res://remake/rumble_bot.gd")
const MAX_SECONDS := 90.0

var game: Node
var failures: Dictionary = {}
var stats: Dictionary = {}
var pending_returns: Dictionary = {}
var started := 0.0
var peak_projectiles := 0
var returns := 0
var late_pickups := 0
var results_seen := 0
var restarts := 0
var floor_distance := [0.0, 0.0]
var round_shots := 0
var round_kos := 0


func _initialize() -> void:
	call_deferred("_run")


func check(value: bool, message: String) -> void:
	if not value and not failures.has(message):
		failures[message] = true
		push_error("ENDURANCE: " + message)


func _run() -> void:
	Engine.time_scale = 1.0
	started = Time.get_ticks_msec() * 0.001
	var scene = load("res://remake/Rumble.tscn")
	if scene == null or not scene.can_instantiate():
		push_error("ENDURANCE: scene failed to load")
		quit(1)
		return
	game = scene.instantiate()
	root.add_child(game)
	current_scene = game
	if not game.has_method("join_game"):
		push_error("ENDURANCE: game script failed to compile")
		quit(1)
		return
	game.match_duration = game.SETUP_SECONDS + 15.0
	preload("res://tests/match_fixture.gd").stage(game)
	# Exercise the full eight-rig simulation budget.
	for index in range(4, 7):
		game._spawn_actor(-index - 1, game.BOT_NAMES[index], true)
	check(game.actors.size() == 8, "eight actors spawned")
	check(not game._input_active(), "headless local input stays inactive")
	game.actors[1].is_bot = true
	game.brains[1] = Bot.new()
	# A 20s round can reset supplies before a bot's first 18s return expires.
	# Seed one depleted supply; leave its real clock and production restock intact.
	var return_fixture = game.pickups.values()[0]
	return_fixture.set_available(false)
	return_fixture.holder_id = 1
	game.pickup_returns[return_fixture.pickup_id] = game._now() + 18.0
	pending_returns[return_fixture.pickup_id] = game.pickup_returns[return_fixture.pickup_id]
	for id in game.actors:
		stats[id] = {"distance": 0.0, "routes": 0, "shots": 0, "kos": 0,
			"last": game.actors[id].position, "health": 100.0, "score": 0,
			"min_y": INF, "max_y": -INF, "pickups": 0}
	# child_entered_tree observes even shots removed in their first physics tick.
	game.child_entered_tree.connect(func(child: Node) -> void:
		if child.get_script() == game.Shot and stats.has(child.owner_id):
			stats[child.owner_id].shots += 1
	)
	var next_sample := 5.0
	var previous_round: int = game.round_number
	var previous_phase: String = game.phase
	while Time.get_ticks_msec() * 0.001 - started < MAX_SECONDS and restarts < 3:
		await process_frame
		if game.phase == "setup":
			game.remaining = minf(game.remaining, 5.0)
		var elapsed := Time.get_ticks_msec() * 0.001 - started
		var new_round: bool = game.round_number != previous_round
		if new_round:
			restarts += 1
			check(game.round_number == previous_round + 1 and previous_phase == "results", "automatic results restart advances one round")
			check(game.ui._hud.visible and not game.ui._results.visible, "restart restores HUD and hides results")
			check(game.pickup_returns.is_empty(), "restart clears pending returns")
			for prop in game.pickups.values():
				check(prop.available and prop.holder_id == 0, "restart releases pickup holders")
			pending_returns.clear()
			previous_round = game.round_number
			print("ENDURANCE restart=%d HUD=%s results=%s" % [restarts, game.ui._hud.visible, game.ui._results.visible])
		check(is_finite(game.remaining), "finite match clock")
		check(game.projectiles.size() <= 96, "projectile cap <= 96")
		peak_projectiles = maxi(peak_projectiles, game.projectiles.size())
		for shot in game.projectiles.values():
			check(shot.position.is_finite() and shot.velocity.is_finite() and is_finite(shot.life), "finite projectile state")
			check(shot.component_id in game.Catalog.component_ids(shot.kind) and shot.charged >= 0.0 and shot.charged <= 1.0, "projectile has exact valid component and continuous charge")
			check(shot.heavy == bool(game.Catalog.component(shot.kind, shot.component_id).heavy), "projectile physical weight follows component, not charge")
		for id in game.actors:
			var actor = game.actors[id]
			check(actor.ammo == actor.remaining_parts.size(), "actor count reflects exact parts")
			check(actor.weapon_kind.is_empty() == actor.remaining_parts.is_empty(), "empty assembly and weapon state agree")
			if not actor.weapon_kind.is_empty():
				for part: String in actor.remaining_parts:
					check(part in game.Catalog.component_ids(actor.weapon_kind) and actor.remaining_parts.count(part) == 1, "actor inventory contains unique recipe components")
			var data: Dictionary = stats[id]
			var p: Vector3 = game.arena.to_local(actor.global_position)
			check(p.is_finite() and actor.velocity.is_finite() and is_finite(actor.health) and is_finite(actor.aim_yaw) and is_finite(actor.aim_pitch), "finite actor state id=%d" % id)
			check(absf(p.x) <= 25.0 and absf(p.z) <= 18.0 and p.y >= -0.25 and p.y <= 7.1, "actor inside floor envelope id=%d" % id)
			data.min_y = minf(data.min_y, p.y)
			data.max_y = maxf(data.max_y, p.y)
			var distance: float = actor.position.distance_to(data.last)
			# Exclude round resets, dead bodies, and respawn teleportation.
			if not new_round and actor.health > 0.0 and data.health > 0.0 and distance < 1.0:
				data.distance += distance
				var brain = game.brains[id]
				if brain._waypoint < brain._route.size() and distance > 0.001:
					data.routes += 1
					if actor.is_on_floor():
						if absf(p.y) < 0.25:
							floor_distance[0] += distance
						elif absf(p.y - game.arena.SECOND_FLOOR_Y) < 0.25:
							floor_distance[1] += distance
			if not new_round:
				data.kos += maxi(0, actor.score - int(data.score))
			data.score = actor.score
			data.health = actor.health
			data.last = actor.position
		for id in pending_returns.keys():
			if not game.pickup_returns.has(id):
				var prop = game.pickups[id]
				check(prop.available and prop.holder_id == 0, "timed return releases holder pickup=%d" % id)
				check(game._now() >= float(pending_returns[id]), "return respects real deadline")
				returns += 1
				pending_returns.erase(id)
		for id in game.pickup_returns:
			if not pending_returns.has(id):
				pending_returns[id] = game.pickup_returns[id]
				var holder: int = game.pickups[id].holder_id
				if stats.has(holder):
					stats[holder].pickups += 1
					if elapsed > 45.0:
						late_pickups += 1
		for prop in game.pickups.values():
			check(prop.position.is_finite(), "finite pickup state")
			check(prop.ammo == prop.remaining_parts.size() and not prop.remaining_parts.is_empty(), "pickup retains exact nonempty components")
			check(not prop.available or prop.holder_id == 0, "available pickups have holder zero")
		if game.phase == "overtime":
			game.remaining = minf(game.remaining, 2.0)
		if game.phase == "results" and previous_phase != "results":
			results_seen += 1
			check(game.ui._results.visible and not game.ui._hud.visible, "results UI visible before shortening recap")
			check(game.projectiles.is_empty() and game.charge_starts.is_empty(), "results clear projectiles and charges")
			var shots: int = game.projectile_serial
			var kos := 0
			for data in stats.values():
				kos += int(data.kos)
			check(shots > round_shots, "bots fire in round %d" % results_seen)
			check(kos > round_kos, "bots score in round %d" % results_seen)
			round_shots = shots
			round_kos = kos
			game.remaining = 0.25
		previous_phase = game.phase
		if elapsed >= next_sample:
			print_stats(elapsed)
			next_sample += 5.0
	check(results_seen == 3 and restarts == 3, "three completed rounds and actual restarts within 90 seconds")
	check(Time.get_ticks_msec() * 0.001 - started > 45.0, "persistent session exceeds 45 seconds")
	check(game.arena.navigation_ready, "navigation ready")
	check(returns > 0, "observed natural timed supply returns, not round resets")
	check(late_pickups > 0, "bots replenish after 45 seconds")
	for floor_index in 2:
		check(floor_distance[floor_index] > 5.0, "actual routed travel on floor %d exceeds 5m" % floor_index)
	for id in stats:
		check(stats[id].distance > 5.0 and stats[id].routes > 0, "bot travels actual routes id=%d" % id)
		check(stats[id].shots > 0, "bot fires id=%d" % id)
	print_stats(Time.get_ticks_msec() * 0.001 - started)
	game.leave_session()
	for prop in game.pickups.values():
		check(prop.available and prop.holder_id == 0, "leave releases all pickup holders")
	game.queue_free()
	await process_frame
	print("REMAKE ENDURANCE %s failures=%d results=%d restarts=%d" % ["PASS" if failures.is_empty() else "FAIL", failures.size(), results_seen, restarts])
	quit(0 if failures.is_empty() else 1)


func print_stats(elapsed: float) -> void:
	print("ENDURANCE t=%.1fs round=%d phase=%s shots=%d peak=%d returns=%d late_pickups=%d routed_floor_m=%s" % [elapsed, game.round_number, game.phase, game.projectile_serial, peak_projectiles, returns, late_pickups, floor_distance])
	for id in stats:
		var data: Dictionary = stats[id]
		print("  bot=%d shots=%d KOs=%d pickups=%d distance=%.1fm route_samples=%d position=%s y_range=%.2f..%.2f" % [id, data.shots, data.kos, data.pickups, data.distance, data.routes, game.actors[id].position, data.min_y, data.max_y])
