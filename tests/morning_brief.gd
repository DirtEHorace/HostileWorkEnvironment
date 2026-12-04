extends SceneTree

const Game = preload("res://remake/Rumble.tscn")
const Personnel = preload("res://remake/personnel.gd")
const Ballot = preload("res://remake/arena_ballot.gd")
const Splash = preload("res://remake/studio_splash.gd")
const Workshop = preload("res://tools/AnnexWorkshop.tscn")
var failures := 0


func _initialize() -> void:
	call_deferred("run")


func check(condition: bool, what: String) -> void:
	if not condition:
		failures += 1
		push_error(what)


func run() -> void:
	var splash := Splash.new()
	var splash_done := [false]
	splash.finished.connect(func() -> void: splash_done[0] = true)
	root.add_child(splash)
	check(splash._art.texture == Splash.ART and splash._art.offset_bottom == -68,
		"the studio image is loaded directly with a separate footer")
	splash._sequence.custom_step(1.0)
	check(is_equal_approx(splash._art.modulate.a, 0.5), "the studio image fades in")
	var skip := InputEventAction.new()
	skip.action = "ui_accept"
	skip.pressed = true
	splash._input(skip)
	check(splash_done[0], "accept skips the intro")
	await process_frame
	var game = Game.instantiate()
	root.add_child(game)
	await physics_frame
	await physics_frame
	game.ui._open_lobby_personnel()
	check(game.ui._lobby_editor._preview != null, "Appearance shows a 3D character preview")
	game.ui._close_lobby_personnel()
	game._add_human(1, "Map Tester")
	game._begin_round()
	game._process(0.25)
	var actor: RumbleActor = game.actors[1]
	var kit = game.desk_kits[1]
	var quarter: int = game.round_number
	check(kit._clock.text == "00:45", "the physical clock shows 45 seconds")
	game.ui._show_workstation_app("personnel")
	check(game.ui._personnel_editor._preview != null, "the CRT Personnel File has its own preview")
	game.ui._show_workstation_app("vote")
	check(game.ui._vote_buttons["stay"].visible and not game.ui._vote_buttons["office"].visible,
		"Stay Here is the single vote tile for the current map")
	var profile := Personnel.clean(null)
	profile[0] = 3
	profile[2] = 4
	profile[3] = 2
	profile[4] = 1
	profile[9] = 2
	profile[10] = 1
	profile[11] = 2
	game.perform_action(1, "personnel", {"round": quarter, "choices": profile})
	game._process(1.0)
	check(actor.personnel == profile and actor._torso.material_override == actor._jacket_cloth
		and not actor._ties[0].visible and not actor._haircuts[0].visible,
		"the authority applies the selected outfit to the actor")
	check(kit._clock.text == "00:44" and kit._finish.visible and kit._plate.visible and kit._accessories[1].visible,
		"the clock counts down and desk selections appear on the physical desk")
	profile[0] = 255
	check(Personnel.clean(profile)[0] == 0, "out-of-range appearances fall back to defaults")
	game.perform_action(1, "map_vote", {"round": quarter, "option": "random"})
	check(game.map_votes.get(1) == "random", "Random registers as a vote")
	game.perform_action(1, "map_vote", {"round": quarter, "option": "random"})
	check(not game.map_votes.has(1), "clicking a selected option retracts it")
	game.perform_action(1, "map_vote", {"round": quarter - 1, "option": "office"})
	check(not game.map_votes.has(1), "a delayed vote cannot change a later ballot")
	game.perform_action(1, "map_vote", {"round": quarter, "option": "annex"})
	game._process(game.remaining)
	check(game.map_id == "office" and game.next_map == "annex" and game.phase == "running",
		"the closing vote selects Annex for the next round only")
	game._finish_round()
	game._process(game.remaining)
	await physics_frame
	await physics_frame
	await process_frame
	check(game.phase == "setup" and game.map_id == "annex" and game.arena.workstation_chairs.size() == 12,
		"the next Morning Brief opens in the voted arena with twelve desks")
	check(game.arena.validate_navigation() and game.arena._stairs.size() == 4,
		"the Annex has four working gallery approaches and connected combat spawns")
	var state: Dictionary = game._snapshot()
	var snapshot: Dictionary = bytes_to_var(var_to_bytes(state))
	check(snapshot.map == "annex" and snapshot.map_votes.is_empty()
		and snapshot.actors[0].personnel[3] == 2, "arena and wardrobe survive snapshot encoding")
	check(Ballot.decide({1: "stay"}, "annex") == "annex", "an extension vote retains the current map")
	check(Ballot.MAPS.has(Ballot.decide({}, "annex")), "an empty ballot selects an available map")
	game.leave_session()
	check(game.map_id == "office" and game.actors.is_empty(), "leaving Annex safely restores the original lobby")
	game.queue_free()
	await process_frame
	var workshop = Workshop.instantiate()
	root.add_child(workshop)
	await process_frame
	var initial_fixtures: int = workshop._layout.size()
	workshop._kind.select(5)
	click_plan_at(workshop, Vector2(0, -7))
	check(workshop._layout.size() == initial_fixtures + 1 and workshop._on_floor(workshop._layout.back().position),
		"a ground click adds and displays a fixture on the schematic")
	workshop._toggle_floor()
	click_plan_at(workshop, Vector2(0, 0))
	check(workshop._layout.size() == initial_fixtures + 1, "the mezzanine editor rejects the open atrium")
	click_plan_at(workshop, Vector2(11, 1.5))
	check(workshop._layout.size() == initial_fixtures + 2 and workshop._on_floor(workshop._layout.back().position),
		"a mezzanine click adds a visible fixture at the gallery height")
	await process_frame
	click_plan_at(workshop, Vector2(11, 1.5))
	check(workshop._layout.size() == initial_fixtures + 2 and workshop._selected == initial_fixtures + 1,
		"clicking a mezzanine fixture selects it instead of placing a duplicate")
	workshop._fresh_layout()
	check(workshop._layout.size() == initial_fixtures and workshop._floor == 0.0,
		"Fresh Layout restores the default design in memory")
	workshop._set_structure_mode(true)
	workshop._toggle_floor()
	click_plan_at(workshop, Vector2(8.52, 0))
	check(workshop._selected_structure >= 0 and workshop._architecture[workshop._selected_structure].kind == "rail",
		"gallery railings can be selected in structure mode")
	workshop._toggle_floor()
	drag_plan_to(workshop, Vector2(16.35, -4.5), Vector2(16.85, -4.5))
	var moved_index: int = workshop._selected_structure
	check(moved_index >= 0 and is_equal_approx(workshop._architecture[moved_index].position.x, 16.85),
		"dragging a default wall translates it on the half-metre grid")
	var save_path := "user://annex_test_%d.cfg" % OS.get_process_id()
	workshop._save(save_path)
	workshop._fresh_layout()
	check(is_equal_approx(workshop._architecture[moved_index].position.x, 16.35),
		"fresh layout also restores the original walls")
	workshop._load(save_path)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(save_path))
	check(is_equal_approx(workshop._architecture[moved_index].position.x, 16.85), "the moved wall survives save and load")
	workshop._start_walk()
	await physics_frame
	await physics_frame
	await process_frame
	check(workshop._world.validate_navigation() and workshop._eye.is_current(),
		"the editable blockout starts a first-person walk-through with valid routes")
	var space: PhysicsDirectSpaceState3D = workshop.get_world_3d().direct_space_state
	var moved_wall := space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(15, 1.5, -4.5), Vector3(18, 1.5, -4.5), 1))
	check(not moved_wall.is_empty() and is_equal_approx(moved_wall.position.x, 16.76),
		"walking the layout uses the moved wall for collision")
	check(space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(-11, 4.95, 0), Vector3(11, 4.95, 0), 1)).is_empty(),
		"the balconies retain a clear cross-atrium sightline")
	check(not space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(-11, 4.95, -4.5), Vector3(21, 1.5, -4.5), 1)).is_empty(),
		"the mezzanine cannot see into the offices through the ground-floor doorway")
	var roof_hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(0, 7, 0), Vector3(0, 12, 0), 1))
	check(not roof_hit.is_empty() and roof_hit.position.y > 10, "the atrium has overhead glass at the full ceiling height")
	check(not space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(13, 3.1, 8), Vector3(12, 3.1, 8), 1)).is_empty(),
		"the staircase has a railing post below its handrail")
	workshop.queue_free()
	await process_frame
	print("MORNING BRIEF: ", "PASS" if failures == 0 else "%d failures" % failures)
	quit(int(failures != 0))


func click_plan_at(workshop: Node3D, at: Vector2) -> void:
	drag_plan_to(workshop, at, at)


func drag_plan_to(workshop: Node3D, from: Vector2, to: Vector2) -> void:
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.position = workshop._map_point(from)
	click.global_position = click.position
	click.pressed = true
	root.push_input(click, true)
	if from != to:
		var drag := InputEventMouseMotion.new()
		drag.button_mask = MOUSE_BUTTON_MASK_LEFT
		drag.position = workshop._map_point(to)
		drag.global_position = drag.position
		drag.relative = drag.position - click.position
		root.push_input(drag, true)
		click.position = drag.position
		click.global_position = drag.global_position
	click.pressed = false
	root.push_input(click, true)
