extends SceneTree

var failures := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func run() -> void:
	var game = load("res://remake/Rumble.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	await physics_frame
	preload("res://tests/match_fixture.gd").stage(game)
	game.phase = "running"
	var ride = game.segway
	var actor: RumbleActor = game.actors[1]
	var target: RumbleActor = game.actors[-1]
	actor.set_pose(ride.HOME + Vector3.BACK * 1.4, 0, -0.25)
	game.perform_action(1, "segway")
	check(actor.riding and ride.rider == 1, "Board at reception")
	game.perform_action(-1, "segway")
	check(ride.rider == 1, "One rider only")
	target.set_pose(actor.position + Vector3.FORWARD * 0.85, 0, 0)
	target.protected_until = 0.0
	actor.velocity = Vector3.FORWARD * 9
	ride.step(game)
	check(target.health < 100 and actor.velocity.length() < 6, "Ram damages target and slows rider")
	var hp := target.health
	actor.velocity = Vector3.FORWARD * 9
	ride.step(game)
	check(target.health == hp, "Sustained contact cannot farm damage")
	target.set_pose(actor.position + Vector3.FORWARD * 3, 0, 0)
	ride.step(game)
	target.health = 1
	target.set_pose(actor.position + Vector3.FORWARD * 0.85, 0, 0)
	ride.step(game)
	check(target.health == 0 and actor.score == 1, "Fresh collision credits knockout")
	game.perform_action(1, "segway")
	check(not actor.riding and ride.rider == 0, "Interact parks the Segway")
	game.queue_free()
	await process_frame
	print("Segway failures: ", failures)
	quit(int(failures != 0))
