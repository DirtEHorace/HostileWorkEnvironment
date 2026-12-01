extends SceneTree
## Server-authoritative killstreak awards: plane, cameras, HR firing, and M16.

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
	game.start_game(1, true)
	await process_frame
	game.phase = "running"
	var player = game.actors[1]
	var victim = game.actors[-1]
	check(game.PROTOCOL == 5, "killstreaks share protocol 5 snapshots")
	check(game.KILLSTREAK_PLANE == 3 and game.KILLSTREAK_RADAR == 6 and game.KILLSTREAK_HR == 9 and game.KILLSTREAK_RIFLE == 12, "killstreak thresholds")
	check(game.PLANE_SECONDS == 20.0 and game.RIFLE_ROUNDS == 60 and is_equal_approx(game.RIFLE_DAMAGE, 50.0), "killstreak contract constants")
	grant_kills(player, victim, 12)
	var streak: Dictionary = game.killstreaks[1]
	check(int(streak.kills) == 12, "twelve kills counted")
	check(bool(streak.plane_ready) and float(streak.radar_until) > game._now(), "plane and cameras unlocked")
	check(int(streak.hr_targets) == 3 and int(streak.rifle_ammo) == 60, "HR firing and M16 unlocked")
	check_plane(player, victim)
	check_radar(victim)
	await check_hr(player, victim)
	await check_rifle(player, victim)
	game.leave_session()
	game.queue_free()
	await process_frame
	print("KILLSTREAKS: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(0 if failures == 0 else 1)


func grant_kills(player, victim, count: int) -> void:
	for index in count:
		victim.health = 100.0
		victim.protected_until = 0.0
		victim.dead_until = 0.0
		victim.motor_enabled = true
		game.ui._clear_notices()
		game._damage(victim, 1, 1000.0, Vector3.ZERO, "test")
		var notices := notices_text()
		var kills := index + 1
		match kills:
			3: check(not notices.contains("PAPER") and not notices.contains("AIRSTRIKE"), "three kills have no plane announcement")
			6: check(notices.contains("The walls have ears"), "six kills announce camera access")
			9: check(notices.contains("You're fired!"), "nine kills announce HR firing")
			12: check(notices.contains("There's an active shooter in the buildling."), "twelve kills announce the active shooter")
	check(player.score == count, "each KO awards one point")


func check_plane(player, victim) -> void:
	game._update_local_ui(0.016)
	check(game.ui._counter.text.contains("PAPERWORK AIRSTRIKE READY"), "HUD names the ready paperwork airstrike")
	game.perform_action(1, "plane_launch", {})
	check(game.planes.has(1), "plane spawns on launch")
	var plane = game.planes[1]
	check(is_equal_approx(plane.remaining, game.PLANE_SECONDS), "plane timer starts at twenty seconds")
	check(bool(game.killstreaks[1].plane_active) and not bool(game.killstreaks[1].plane_ready), "launch spends the plane reward")
	game._update_local_ui(0.016)
	check(game.ui._prompt.text.contains("DETONATE"), "in-flight HUD prompt offers detonation")
	game.perform_action(1, "plane_detonate", {})
	check(not game.planes.has(1) and not bool(game.killstreaks[1].plane_active), "left-click detonation removes the plane")
	game.killstreaks[1]["plane_ready"] = true
	game.perform_action(1, "plane_launch", {})
	plane = game.planes[1]
	check(plane.simulate(game.PLANE_SECONDS + 0.1, Vector2.ZERO, player.aim_yaw, player.aim_pitch), "plane expires after twenty seconds")
	game._detonate_plane(1)
	check(not game.planes.has(1), "timer detonation removes the plane")


func check_radar(victim) -> void:
	victim.health = 100.0
	victim.protected_until = 0.0
	game.local_radar_pings.clear()
	game.killstreaks[1]["radar_next"] = 0.0
	game._update_radar_pings()
	check(game.local_radar_pings.size() == 1, "camera ping locates the living rival")
	check(game.local_radar_until > game._now(), "ping remains visible between updates")
	game.killstreaks[1]["radar_next"] = game._now() - 0.1
	game._update_radar_pings()
	check(game.local_radar_pings.size() == 1, "camera pings repeat on the four-second interval")


func aim_at(player, victim) -> void:
	player.reset_at(Vector3(0, 0, 0))
	victim.reset_at(Vector3(0, 0, -3.0))
	player.aim_yaw = 0.0
	player.aim_pitch = 0.0
	player.rotation.y = 0.0
	player.camera.rotation.x = 0.0
	victim.protected_until = 0.0


func check_hr(player, victim) -> void:
	aim_at(player, victim)
	await physics_frame
	victim.health = 100.0
	game.killstreaks[1]["hr_targets"] = 3
	game.killstreaks[1]["hr_selected"] = []
	game.attack_ready.erase(1)
	game.perform_action(1, "hr_target", {})
	check(int(game.killstreaks[1].hr_targets) == 2, "HR marking consumes one of three targets")
	check(game.burn_effects.has(victim.actor_id), "marked employee is burning")
	for step in 20:
		game._update_burn_effects(0.5)
	check(victim.health <= 50.01 and victim.health >= 49.99, "HR burn removes half of base health over ten seconds")
	check(not game.burn_effects.has(victim.actor_id), "burn expires after ten seconds")


func check_rifle(player, victim) -> void:
	aim_at(player, victim)
	await physics_frame
	victim.health = 100.0
	victim.dead_until = 0.0
	game.killstreaks[1]["rifle_ammo"] = 60
	game.attack_ready.erase(1)
	game.perform_action(1, "rifle_fire", {})
	check(victim.health == 50.0, "first M16 round deals half health")
	game.attack_ready.erase(1)
	game.perform_action(1, "rifle_fire", {})
	check(victim.health == 0.0, "second M16 round is lethal")
	check(int(game.killstreaks[1].rifle_ammo) == 58, "two semi-auto rounds were spent")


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
