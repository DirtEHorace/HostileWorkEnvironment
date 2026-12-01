extends SceneTree
## Run with godot --headless --path . --script res://tests/polish_smoke.gd.
## Exit 0 means all checks passed; exit 1 means failed; exit 2 means timeout.

var failures := 0
var deadline := 0


func _initialize() -> void:
	deadline = Time.get_ticks_msec() + 30000
	_run.call_deferred()


func _process(_delta: float) -> bool:
	if Time.get_ticks_msec() >= deadline:
		push_error("Polish smoke exceeded its wall-clock deadline")
		quit(2)
	return false


func check(condition: bool, message: String) -> bool:
	if not condition:
		failures += 1
		push_error("Polish smoke: " + message)
	return condition


func _run() -> void:
	var game = load("res://Main.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	await process_frame
	if not check(game.session_menu != null and game.match_guide != null, "Main must create session menu and match guide"):
		quit(1)
		return
	var menu = game.session_menu
	check(get_first_node_in_group("session_menu") == menu, "gameplay must discover Main's session menu")
	check(game.lobby.visible and not menu.match_active, "initial session must be in the lobby")
	game.audio.playback_enabled = false
	game.start_client_match()
	check(menu.match_active, "joining activates the session menu")

	menu.close_menu()
	var escape := InputEventKey.new()
	escape.keycode = KEY_ESCAPE
	escape.physical_keycode = KEY_ESCAPE
	escape.pressed = true
	root.push_input(escape)
	check(menu.is_open and not paused, "Escape must open the menu without pausing simulation")
	escape.echo = true
	root.push_input(escape)
	check(menu.is_open, "key repeat must not close the menu")
	escape.echo = false
	escape.pressed = false
	root.push_input(escape)
	escape.pressed = true
	root.push_input(escape)
	check(not menu.is_open, "a second Escape press must close the menu")
	escape.pressed = false
	root.push_input(escape)

	# Identical labels must retain build-order identity, including late-join trimming.
	var source := DestructibleProp.new()
	source.name = "RepeatedParts"
	game.add_child(source)
	var replica := DestructibleProp.new()
	replica.name = "RepeatedPartsReplica"
	game.add_child(replica)
	for prop in [source, replica]:
		for index in 3:
			prop.add_box_part("Leg", Vector3(index, 0, 0), Vector3.ONE, StandardMaterial3D.new())
	var first := source.release_next_part() as ProjectilePiece
	var second := source.release_next_part()
	replica.sync_remaining_parts(2)
	var replicated := replica.release_next_part()
	check(str(first.name) == "RepeatedParts_Leg_2" and str(second.name) == "RepeatedParts_Leg_1", "repeated part labels need unique stable indices")
	check(str(replicated.name) == "RepeatedPartsReplica_Leg_1", "trimmed replica must release the same original component index")

	game.recap_roster = {1: "Alpha", 2: "Beta", 3: "Gamma"}
	game.recap_scores = {1: 4, 2: 4, 3: 1}
	game._render_leaderboard()
	check(game.recap_winner.text == "Tie: Alpha, Beta", "recap must name both tied leaders in deterministic order")
	check(game.leaderboard.get_child(0).get_child(0).text == "1." and game.leaderboard.get_child(1).get_child(0).text == "1." and game.leaderboard.get_child(2).get_child(0).text == "3.", "tied scores must share rank and skip the next rank")
	game.queue_free()
	await process_frame
	if failures == 0:
		print("Polish smoke passed")
	quit(0 if failures == 0 else 1)
