extends SceneTree

const Game = preload("res://remake/rumble_game.gd")
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func _run() -> void:
	var game: Game = load("res://remake/Rumble.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	game.phase = "running"
	game.remaining = 120.0
	var attacker: RumbleActor = game._spawn_actor(1, "Attacker", false)
	var target: RumbleActor = game._spawn_actor(2, "Target", false)
	var start := Vector3(0, 50, 0)
	for actor: RumbleActor in [attacker, target]:
		actor.simulation_enabled = false
		actor.set_weapon("")
		actor.protected_until = 0.0
	attacker.set_pose(start, 0, 0)
	target.set_pose(start + Vector3(0.35, 0, -0.60), 0, 0)
	await physics_frame
	await physics_frame

	game.perform_action(1, "bare_attack")
	game._step_punch(attacker, 0.01, false)
	game._step_punch(attacker, 0.05, false)
	check(target.health == 100.0, "Punch has no contact until the arm extends")
	game._step_punch(attacker, 0.06, false)
	check(target.health == 90.0, "The extended arm overlapping the target deals 10 damage")
	game._step_punch(attacker, 0.20, false)
	check(target.health == 90.0, "Remaining in range cannot damage twice in one swing")

	game._step_punch(attacker, 0.01, true)
	game._step_punch(attacker, 0.11, true)
	game._step_punch(attacker, 0.14, true)
	game._step_punch(attacker, 0.11, false)
	check(target.health == 70.0, "Holding Attack starts the next swing as soon as the arm recovers")

	var wall := StaticBody3D.new()
	var collider := CollisionShape3D.new()
	var wall_shape := BoxShape3D.new()
	wall_shape.size = Vector3(1, 2, 0.05)
	collider.shape = wall_shape
	wall.add_child(collider)
	wall.position = start + Vector3(0.35, 1, -0.28)
	game.add_child(wall)
	await physics_frame
	await physics_frame
	game._step_punch(attacker, 0.14, false)
	game.perform_action(1, "bare_attack")
	game._step_punch(attacker, 0.01, false)
	game._step_punch(attacker, 0.11, false)
	check(target.health == 70.0, "A wall blocks the punch even if the extended arm shape reaches the target")
	wall.queue_free()

	target.set_pose(start + Vector3(0.35, 0, -1.10), 0, 0)
	await physics_frame
	await physics_frame
	game.perform_action(1, "bare_attack")
	game._step_punch(attacker, 0.14, false)
	game._step_punch(attacker, 0.11, false)
	check(target.health == 70.0, "A target outside the arm misses even when inside shove range")
	game.perform_action(1, "killstreak")
	check(target.health == 52.0, "The contextual shove still deals 18 damage")
	print("PUNCH: %d failures" % failures)
	quit(0 if failures == 0 else 1)
