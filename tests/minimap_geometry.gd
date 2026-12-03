extends SceneTree
## Verify the circular minimap is backed by floor-specific authored obstacles.

const Arena = preload("res://remake/office_arena.gd")
const Interface = preload("res://remake/rumble_ui.gd")
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var world := Node3D.new()
	root.add_child(world)
	current_scene = world
	var arena := Arena.new()
	world.add_child(arena)
	await physics_frame
	var space := world.get_world_3d().direct_space_state
	var ground := space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(0, 5, 22), Vector3(0, Arena.GROUNDS_Y - 1, 22), 1))
	check(not ground.is_empty() and is_equal_approx(ground.position.y, Arena.GROUNDS_Y), "only the lawn remains behind reception")
	var wall := space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(0, 1, 17), Vector3(0, 1, 19), 1))
	check(not wall.is_empty(), "the reception facade closes the former doorway")
	var lower := arena.minimap_obstacles(0.0)
	var upper := arena.minimap_obstacles(Arena.SECOND_FLOOR_Y)
	check(not lower.is_empty(), "ground floor has mapped obstacles")
	check(not upper.is_empty(), "upper floor has mapped obstacles")
	var lower_has_wall_geometry := false
	var upper_has_wall_geometry := false
	for obstacle: Dictionary in lower:
		var position: Vector3 = obstacle.position
		var size: Vector3 = obstacle.size
		check(position.is_finite() and size.is_finite(), "ground-floor obstacle has finite geometry")
		lower_has_wall_geometry = lower_has_wall_geometry or (size.y > 2.5 and position.y > 1.0 and position.y < 2.5)
	for obstacle: Dictionary in upper:
		var position: Vector3 = obstacle.position
		var size: Vector3 = obstacle.size
		check(position.is_finite() and size.is_finite(), "upper-floor obstacle has finite geometry")
		upper_has_wall_geometry = upper_has_wall_geometry or (size.y > 2.5 and position.y > Arena.SECOND_FLOOR_Y + 1.0 and position.y < Arena.SECOND_FLOOR_Y + 2.5)
	check(lower_has_wall_geometry, "ground-floor map includes ground-floor walls")
	check(upper_has_wall_geometry, "upper-floor map includes upper-floor walls")
	var ui := Interface.new()
	world.add_child(ui)
	await process_frame
	ui.show_match()
	ui.update_minimap(arena, Vector3(12, 0, 7), 0.8, [Vector3(4, 0, -6), Vector3(6, Arena.SECOND_FLOOR_Y, -4)])
	ui.update_killstreaks([3, 6], [12], 6)
	check(ui._killstreak_bar != null and ui._killstreak_bar.is_visible_in_tree(), "ability bar appears during a match")
	check(ui._killstreak_bar.get_parent() == ui._hud, "ability bar is part of the match HUD")
	check(is_equal_approx(ui._killstreak_bar.anchor_right, 1.0) and is_equal_approx(ui._killstreak_bar.anchor_bottom, 1.0), "ability bar is anchored bottom-right")
	check(ui._killstreak_bar.available == [3, 6] and ui._killstreak_bar.active == [12] and ui._killstreak_bar.next_tier == 6, "ability bar tracks available, active, and next rewards")
	check(ui._minimap != null and ui._minimap.is_visible_in_tree(), "minimap appears during a match")
	check(ui._minimap.get_parent() == ui._hud, "minimap is part of the match HUD")
	check(is_equal_approx(ui._minimap.anchor_left, 1.0) and is_equal_approx(ui._minimap.anchor_top, 0.0), "minimap is anchored top-right")
	check(ui._minimap.obstacles.size() == lower.size(), "HUD receives the authored map layout")
	check(ui._minimap.player_position.distance_to(Vector3(12, 0, 7)) < 0.001, "player marker tracks the local actor")
	check(ui._minimap.pings.size() == 1 and is_equal_approx(ui._minimap.pings[0].x, 4.0), "enemy pings are stored and floor-filtered")
	ui.update_minimap(arena, Vector3(0, Arena.SECOND_FLOOR_Y - 0.2, 0), 0.0, [])
	check(is_equal_approx(ui._minimap.floor_y, Arena.SECOND_FLOOR_Y), "stairs hand off to the upper-floor layout")
	check(ui._minimap.obstacles.size() == upper.size(), "upper-floor HUD uses upper-floor obstacles")
	ui.show_lobby()
	check(not ui._minimap.is_visible_in_tree(), "minimap hides outside a match")
	check(not ui._killstreak_bar.is_visible_in_tree(), "ability bar hides outside a match")
	world.free()
	print("MINIMAP GEOMETRY: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(0 if failures == 0 else 1)


func check(condition: bool, label: String) -> void:
	if not condition:
		failures += 1
		push_error("FAIL: " + label)
