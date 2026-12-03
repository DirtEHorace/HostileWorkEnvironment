extends SceneTree
## Server-authoritative killstreak stack: earned rewards, F activation, and LIFO use.

const GameScene = preload("res://remake/Rumble.tscn")

var game: Node
var failures := 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	game = GameScene.instantiate()
	root.add_child(game)
	current_scene = game
	await process_frame
	game._add_human(1, "Test Employee")
	game._begin_round()
	game._enter_match()
	await process_frame
	game.phase = "running"
	var player = game.actors[1]
	var victim = game.actors[-1]
	check(game.PROTOCOL == 27, "killstreaks share the current match snapshots")
	check(game.KILLSTREAK_PLANE == 3 and game.KILLSTREAK_RADAR == 6 and game.KILLSTREAK_HR == 9 and game.KILLSTREAK_RIFLE == 12, "killstreak thresholds")
	check(game.PLANE_SECONDS == 20.0 and game.RIFLE_ROUNDS == 60 and is_equal_approx(game.RIFLE_DAMAGE, 50.0), "killstreak contract constants")
	grant_kills(player, victim, 12)
	var streak: Dictionary = game.killstreaks[1]
	check(streak.available == [3, 6, 9, 12], "all four rewards are banked in the ability stack")
	check(int(streak.rifle_ammo) == 0 and int(streak.hr_targets) == 0 and float(streak.radar_until) <= 0.0 and not bool(streak.plane_active), "rewards stay dormant until activated")
	game._update_local_ui(0.016)
	check(game.ui._killstreak_bar != null and game.ui._killstreak_bar.is_visible_in_tree(), "ability bar appears during a match")
	check(game.ui._killstreak_bar.get_parent() == game.ui._hud, "ability bar is part of the match HUD")
	check(is_equal_approx(game.ui._killstreak_bar.anchor_right, 1.0) and is_equal_approx(game.ui._killstreak_bar.anchor_bottom, 1.0), "ability bar is anchored bottom-right")
	check(game.ui._killstreak_bar.available == [3, 6, 9, 12], "earned rewards light the matching ability icons")
	check(game.ui._killstreak_bar.next_tier == 12, "highest banked reward is marked next")
	check(game.ui._status_strip.text.contains("KILLSTREAK 12 READY"), "status strip names the next banked reward")
	await check_stack(player, victim)
	await check_plane_damage(player, victim)
	game.leave_session()
	game.queue_free()
	await process_frame
	print("KILLSTREAKS: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(0 if failures == 0 else 1)


func grant_kills(player, victim, count: int) -> void:
	aim_at(player, victim)
	for index in count:
		victim.health = 100.0
		victim.protected_until = 0.0
		victim.dead_until = 0.0
		victim.motor_enabled = true
		game.ui._clear_notices()
		game._damage(victim, 1, 1000.0, Vector3.ZERO, "chair")
		var notices := notices_text()
		var kills := index + 1
		match kills:
			3: check(not notices.contains("PAPER") and not notices.contains("AIRSTRIKE"), "three kills have no plane announcement")
			6: check(notices.contains("The walls have ears"), "six kills announce camera access")
			9: check(notices.contains("You're fired!"), "nine kills announce HR firing")
			12: check(notices.contains("There's an active shooter in the buildling."), "twelve kills announce the active shooter")
	check(player.score == count, "each KO awards one point")


func aim_at(player, target) -> void:
	player.reset_at(Vector3(0, 0, 0))
	target.reset_at(Vector3(0, 0, -3.0))
	player.aim_yaw = 0.0
	player.aim_pitch = 0.0
	player.rotation.y = 0.0
	player.camera.rotation.x = 0.0


func check_stack(player, victim) -> void:
	victim.reset_at(Vector3(60, 0, 60))
	aim_at(player, victim)
	await physics_frame
	game.perform_action(1, "killstreak", {})
	var state: Dictionary = game.killstreaks[1]
	check(int(state.rifle_ammo) == 60, "F activates the twelve-kill M16 first")
	check(player._rifle_art.is_visible_in_tree(), "active rifle is visible")
	check(state.available == [3, 6, 9], "banked lower rewards remain available")

	game.attack_ready.erase(1)
	# A render update may still sample the rig's pre-teleport eye position.
	player.camera.global_position = victim.global_position + Vector3(0, 1.53, 3)
	game.perform_action(1, "killstreak", {})
	check(victim.health == 50.0, "first F-driven M16 round deals half health")
	game.attack_ready.erase(1)
	game.perform_action(1, "killstreak", {})
	check(victim.health == 0.0, "second F-driven M16 round is lethal")
	for step in game.RIFLE_ROUNDS - 2:
		game.attack_ready.erase(1)
		game.perform_action(1, "killstreak", {})
	state = game.killstreaks[1]
	check(int(state.rifle_ammo) == 0, "all sixty M16 rounds are spent before the next reward")
	check(not player._rifle_art.is_visible_in_tree(), "empty rifle is hidden")
	check(state.available == [3, 6, 9], "lower rewards are still banked after the M16")
	victim.reset_at(Vector3(60, 0, 60))
	await physics_frame

	game.perform_action(1, "killstreak", {})
	state = game.killstreaks[1]
	check(int(state.hr_targets) == 3, "F activates the nine-kill HR firing")
	check(state.available == [3, 6], "HR firing is banked ahead of lower rewards")
	for target_id in [-2, -3, -4]:
		var target = game.actors[target_id]
		aim_at(player, target)
		await physics_frame
		game.attack_ready.erase(1)
		game.perform_action(1, "killstreak", {})
		check(game.burn_effects.has(target.actor_id), "F marks banked HR target %d" % target_id)
		target.reset_at(Vector3(60, 0, 60))
	state = game.killstreaks[1]
	check(int(state.hr_targets) == 0, "three HR marks complete the nine-kill reward")
	check(state.available == [3, 6], "HR firing is consumed before lower rewards")

	game.local_radar_pings.clear()
	game.perform_action(1, "killstreak", {})
	state = game.killstreaks[1]
	check(float(state.radar_until) > game._now(), "F activates the six-kill cameras")
	check(state.available == [3], "only the three-kill reward remains banked")
	game.killstreaks[1]["radar_next"] = 0.0
	game._update_radar_pings()
	check(game.local_radar_pings.size() >= 1, "camera access still produces radar pings")

	game.ui._clear_notices()
	game.perform_action(1, "killstreak", {})
	state = game.killstreaks[1]
	check(game.planes.has(1), "F launches the three-kill paper plane last")
	check(state.available.is_empty(), "the banked stack is empty")
	check(not notices_text().contains("PAPER") and not notices_text().contains("AIRSTRIKE"), "three-kill activation stays silent")
	game._update_local_ui(0.016)
	check(game.ui._prompt.text.contains("DETONATE"), "in-flight prompt includes detonation")
	game.perform_action(1, "killstreak", {})
	check(not game.planes.has(1), "F detonates the active plane")
	game._update_local_ui(0.016)
	check(game.ui._killstreak_bar.available.is_empty() and game.ui._killstreak_bar.next_tier == 0, "ability bar clears when the stack is spent")


func check_plane_damage(player, victim) -> void:
	game.set_physics_process(false)
	var start := Vector3(0, 40, 0)
	player.reset_at(start - Vector3.UP)
	victim.reset_at(start + Vector3.FORWARD * 3.0 - Vector3.UP)
	victim.protected_until = 0.0
	var splash = game.actors[-2]
	splash.reset_at(start + Vector3.RIGHT * 8.0 - Vector3.UP)
	splash.protected_until = 0.0
	await physics_frame
	var plane = game._spawn_plane(1, start, 0.0, 0.0, true)
	var detonated: bool = plane.simulate(0.4, Vector2.ZERO, 0.0, 0.0)
	check(detonated and plane.impact_actor_id == victim.actor_id, "plane ignores its owner and detonates on a direct employee hit")
	splash.reset_at(plane.global_position + Vector3.RIGHT * 2.5 - Vector3.UP)
	splash.protected_until = 0.0
	var owner_health: float = player.health
	game._detonate_plane(1)
	check(is_zero_approx(victim.health), "direct paper airplane impact deals 100 damage")
	check(is_equal_approx(splash.health, 50.0), "paper airplane splash deals half damage at 2.5 m")
	check(player.health == owner_health, "paper airplane blast excludes its owner")


func notices_text() -> String:
	var texts: Array[String] = []
	for notice: Dictionary in game.ui._notices:
		var card: Node = notice.node
		for label in card.find_children("*", "Label", true, false):
			texts.append(str(label.text))
	return " | ".join(texts)


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error("FAIL: " + message)
