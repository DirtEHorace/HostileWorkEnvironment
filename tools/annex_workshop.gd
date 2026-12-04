extends Node3D

const Arena = preload("res://remake/office_arena.gd")
const SAVE_PATH := "user://annex_layout.cfg"
const TYPES := {
	"workstation": "Workstation", "combat_spawn": "Combat spawn", "filing_wall": "Static wall",
	"cubicle_panel": "Cubicle panel", "plant": "Plant", "table": "Table", "chair": "Chair",
	"copier": "Copier", "water_cooler": "Water cooler", "couch": "Couch",
}
const GRID := 0.5
var _layout := Arena.annex_defaults()
var _architecture := Arena.annex_architecture()
var _footprints: Dictionary[String, Vector2] = {}
var _selected := -1
var _selected_structure := -1
var _edit_structure := false
var _drag_origin := Vector2.ZERO
var _structure_origin := Vector3.ZERO
var _floor := 0.0
var _dragging := false
var _show_routes := true
var _plan := Control.new()
var _toolbar := VBoxContainer.new()
var _kind := OptionButton.new()
var _floor_button := Button.new()
var _status := Label.new()
var _walk_hint := Label.new()
var _world: RumbleArena
var _walk_rig: CharacterBody3D
var _eye: Camera3D


func _ready() -> void:
	get_window().title = "The Annex — Blockout Workshop"
	var overlay := CanvasLayer.new()
	add_child(overlay)
	overlay.add_child(_plan)
	_plan.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_plan.draw.connect(_draw_plan)
	_plan.gui_input.connect(_plan_input)
	_plan.resized.connect(_plan.queue_redraw)
	overlay.add_child(_toolbar)
	_toolbar.position = Vector2(16, 12)
	var title := Label.new()
	title.text = "THE ANNEX / BLOCKOUT WORKSHOP"
	title.add_theme_font_size_override("font_size", 23)
	_toolbar.add_child(title)
	var bar := HBoxContainer.new()
	_toolbar.add_child(bar)
	bar.add_child(_kind)
	for kind: String in TYPES:
		_kind.add_item(TYPES[kind])
	_kind.select(0)
	_floor_button.text = "Level: Ground"
	_floor_button.pressed.connect(_toggle_floor)
	bar.add_child(_floor_button)
	var structure := CheckButton.new()
	structure.text = "Edit Walls & Rails"
	structure.toggled.connect(_set_structure_mode)
	bar.add_child(structure)
	var routes := CheckButton.new()
	routes.text = "Routes"
	routes.button_pressed = true
	routes.toggled.connect(func(active: bool) -> void:
		_show_routes = active
		_plan.queue_redraw())
	bar.add_child(routes)
	_button(bar, "Rotate", _rotate)
	_button(bar, "Delete", _delete)
	_button(bar, "Walk / Validate", _start_walk)
	_button(bar, "Save Layout", _save)
	_button(bar, "Load Layout", _load)
	_button(bar, "Fresh Layout", _fresh_layout)
	_toolbar.add_child(_status)
	_set_status("Click empty space to place; click and drag a marker to move it.")
	structure.button_pressed = "--edit-structure" in OS.get_cmdline_user_args()
	overlay.add_child(_walk_hint)
	_walk_hint.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	_walk_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_walk_hint.hide()


func _button(parent: Control, text: String, pressed: Callable) -> void:
	var button := Button.new()
	button.text = text
	button.pressed.connect(pressed)
	parent.add_child(button)


func _set_status(text: String) -> void:
	_status.text = "%s  |  %s" % ["Ground floor" if _floor == 0.0 else "Galleries", text]


func _map_scale() -> float:
	var span := Vector2(Arena.ANNEX_HALF_SIZE) * 2.0
	return maxf(1.0, minf((_plan.size.x - 48) / span.x, (_plan.size.y - 136) / span.y))


func _map_point(at: Vector2) -> Vector2:
	return _plan.size * 0.5 + Vector2(0, 38) + at * _map_scale()


func _rect(at: Vector2, size: Vector2, color: Color, filled := true) -> void:
	_plan.draw_rect(Rect2(_map_point(at - size * 0.5), size * _map_scale()), color, filled)


func _draw_plan() -> void:
	_plan.draw_rect(Rect2(Vector2.ZERO, _plan.size), Color("211e25"))
	var half := Arena.ANNEX_HALF_SIZE
	_rect(Vector2.ZERO, Vector2(half) * 2, Color("392f35"))
	_rect(Vector2.ZERO, Arena.ANNEX_ATRIUM, Color("38434b"))
	for piece: Dictionary in _architecture:
		if piece.kind == "gallery":
			var at: Vector3 = piece.position
			_rect(Vector2(at.x, at.z), Vector2(piece.size.x, piece.size.z), Color("637579") if _floor > 0.0 else Color("473d43"))
	for x in range(-half.x, half.x + 1):
		_plan.draw_line(_map_point(Vector2(x, -half.y)), _map_point(Vector2(x, half.y)), Color(1, 1, 1, 0.09))
	for z in range(-half.y, half.y + 1):
		_plan.draw_line(_map_point(Vector2(-half.x, z)), _map_point(Vector2(half.x, z)), Color(1, 1, 1, 0.09))
	_rect(Vector2.ZERO, Arena.ANNEX_SKYLIGHT, Color(0.56, 0.78, 0.86, 0.72), false)
	_draw_structure()
	for ramp: Vector2 in Arena.ANNEX_RAMPS:
		var width: float = Arena.ANNEX_RAMP_WIDTH
		var depth: float = Arena.ANNEX_RAMP_BOTTOM - Arena.ANNEX_RAMP_TOP
		_rect(Vector2(ramp.x, ramp.y * 10), Vector2(width, depth), Color("46575c"))
		for step in range(1, 20):
			var center := Vector2(ramp.x, ramp.y * (Arena.ANNEX_RAMP_BOTTOM - step * 0.4))
			_plan.draw_line(_map_point(center - Vector2.RIGHT * width * 0.5),
				_map_point(center + Vector2.RIGHT * width * 0.5), Color("a0a8a6"))
		for side: int in [-1, 1]:
			var x: float = ramp.x + side * Arena.ANNEX_RAIL_OFFSET
			var bottom := Vector2(x, ramp.y * Arena.ANNEX_RAMP_BOTTOM)
			var top := Vector2(x, ramp.y * Arena.ANNEX_RAMP_TOP)
			_plan.draw_line(_map_point(bottom), _map_point(top), Color("80c5d1"), 2.0)
			for post in range(1, 8):
				_plan.draw_circle(_map_point(bottom.lerp(top, float(post) / depth)), 2.1, Color("c5edf0"))
		if _show_routes:
			var bottom := _map_point(Vector2(ramp.x, ramp.y * Arena.ANNEX_RAMP_BOTTOM))
			var top := _map_point(Vector2(ramp.x, ramp.y * Arena.ANNEX_RAMP_TOP))
			_plan.draw_dashed_line(bottom, top, Color("f0b56f"), 3.0, 8.0)
	_draw_markers()


func _draw_structure() -> void:
	for index in _architecture.size():
		var piece: Dictionary = _architecture[index]
		var at: Vector3 = piece.position
		var size: Vector3 = piece.size
		if _structure_on_floor(piece):
			var selected := index == _selected_structure
			var color := Color("9cdae0") if piece.kind == "rail" else Color("e7e7de")
			var width := maxf(size.x, 4.0 / _map_scale()) if selected else size.x
			var depth := maxf(size.z, 4.0 / _map_scale()) if selected else size.z
			_rect(Vector2(at.x, at.z), Vector2(width, depth), Color("ffca80") if selected else color)
		elif piece.kind == "door" and _floor == 0.0:
			_rect(Vector2(at.x, at.z), Vector2(size.x, size.z), Color("6ca89c"))


func _structure_on_floor(piece: Dictionary) -> bool:
	if piece.kind not in ["wall", "rail"]:
		return false
	var center: Vector3 = piece.position
	var half_height: float = piece.size.y * 0.5
	return center.y - half_height <= _floor + 0.05 and center.y + half_height > _floor + 0.1


func _draw_markers() -> void:
	for i in _layout.size():
		var entry: Dictionary = _layout[i]
		var at: Vector3 = entry.position
		if not _on_floor(at):
			continue
		var pos := _map_point(Vector2(at.x, at.z))
		var color := Color("7fcaa6") if entry.kind in ["plant", "combat_spawn"] else Color("aaa0c6")
		if not _edit_structure and i == _selected:
			color = Color("ffca80")
		var half := _fixture_size(entry.kind) * _map_scale() * 0.5
		var outline := PackedVector2Array()
		for corner: Vector2 in [Vector2(-half.x, -half.y), Vector2(half.x, -half.y), half, Vector2(-half.x, half.y)]:
			outline.append(pos + corner.rotated(-entry.yaw))
		_plan.draw_colored_polygon(outline, Color(color, 0.42))
		outline.append(outline[0])
		_plan.draw_polyline(outline, color, 2.0 if i == _selected else 1.25)
		_plan.draw_circle(pos, 4.0, color)
		_plan.draw_line(pos, pos + Vector2.UP.rotated(-entry.yaw) * 9, color, 2.0)
		if not _edit_structure and i == _selected:
			_plan.draw_string_outline(ThemeDB.fallback_font, pos + Vector2(10, -10), TYPES[entry.kind],
				HORIZONTAL_ALIGNMENT_LEFT, -1, 14, 4, Color("24222a"))
			_plan.draw_string(ThemeDB.fallback_font, pos + Vector2(10, -10), TYPES[entry.kind],
				HORIZONTAL_ALIGNMENT_LEFT, -1, 14, color)


func _fixture_size(kind: String) -> Vector2:
	if not _footprints.has(kind):
		match kind:
			"workstation":
				_footprints[kind] = Vector2(1.5, 1.65)
			"combat_spawn":
				_footprints[kind] = Vector2(0.62, 0.62)
			"filing_wall":
				_footprints[kind] = Vector2(0.18, 2.5)
			_:
				var bounds: AABB = Arena.Catalog.assembly_bounds(kind, Arena.Catalog.component_ids(kind))
				_footprints[kind] = Vector2(bounds.size.x, bounds.size.z)
	return _footprints[kind]


func _on_floor(at: Vector3) -> bool:
	return is_equal_approx(at.y, _floor)


func _can_place(at: Vector3) -> bool:
	if _floor > 0.0:
		var from_center := absf(absf(at.x) - Arena.ANNEX_GALLERY_X)
		return from_center <= Arena.ANNEX_GALLERY.x * 0.5 - 0.2 and absf(at.z) <= Arena.ANNEX_GALLERY.y * 0.5 - 0.2
	return absf(at.x) < Arena.ANNEX_HALF_SIZE.x and absf(at.z) < Arena.ANNEX_HALF_SIZE.y


func _plan_input(event: InputEvent) -> void:
	if _edit_structure:
		_structure_input(event)
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_dragging = event.pressed
		if not event.pressed:
			return
		_selected = -1
		for i in _layout.size():
			var at: Vector3 = _layout[i].position
			if _on_floor(at) and _map_point(Vector2(at.x, at.z)).distance_to(event.position) <= 9.0:
				_selected = i
				break
		if _selected < 0:
			var at := _position_on_plan(event.position)
			if not _can_place(at):
				_dragging = false
				_set_status("Place mezzanine fixtures on a shaded gallery deck." if _floor > 0.0 else "Place fixtures inside the exterior walls.")
				_plan.queue_redraw()
				return
			_layout.append({"kind": TYPES.keys()[_kind.selected], "position": at, "yaw": 0.0})
			_selected = _layout.size() - 1
		var entry: Dictionary = _layout[_selected]
		_set_status("%s selected · %d fixtures" % [TYPES[entry.kind], _layout.size()])
		_plan.queue_redraw()
	elif event is InputEventMouseMotion and _dragging and _selected >= 0:
		var at := _position_on_plan(event.position)
		if _can_place(at):
			_layout[_selected].position = at
			_plan.queue_redraw()


func _set_structure_mode(enabled: bool) -> void:
	_edit_structure = enabled
	_kind.disabled = enabled
	_clear_selection()
	_set_status("Click a wall or railing and drag to move it." if enabled else
		"Click empty space to place; click and drag a fixture to move it.")
	_plan.queue_redraw()


func _structure_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_dragging = false
		if not event.pressed:
			return
		_selected_structure = _structure_at(event.position)
		if _selected_structure >= 0:
			_dragging = true
			_drag_origin = event.position
			_structure_origin = _architecture[_selected_structure].position
			var piece: Dictionary = _architecture[_selected_structure]
			_set_status("%s selected · Drag to move, Rotate to turn 90°, or Delete to remove." % piece.kind.capitalize())
		else:
			_set_status("Click one of the white walls or blue gallery railings on this floor.")
		_plan.queue_redraw()
	elif event is InputEventMouseMotion and _dragging and _selected_structure >= 0:
		var delta: Vector2 = (event.position - _drag_origin) / _map_scale()
		var target := _structure_origin + Vector3(snappedf(delta.x, GRID), 0.0, snappedf(delta.y, GRID))
		if absf(target.x) <= Arena.ANNEX_HALF_SIZE.x and absf(target.z) <= Arena.ANNEX_HALF_SIZE.y:
			_architecture[_selected_structure].position = target
			_plan.queue_redraw()


func _structure_at(point: Vector2) -> int:
	var closest := -1
	var best := 7.0
	for i in _architecture.size():
		var piece: Dictionary = _architecture[i]
		if not _structure_on_floor(piece):
			continue
		var center := _map_point(Vector2(piece.position.x, piece.position.z))
		var half := Vector2(piece.size.x, piece.size.z) * _map_scale() * 0.5
		var delta := (point - center).abs() - half
		var distance := Vector2(maxf(0, delta.x), maxf(0, delta.y)).length()
		if distance < best:
			best = distance
			closest = i
	return closest


func _clear_selection() -> void:
	_selected = -1
	_selected_structure = -1
	_dragging = false


func _position_on_plan(point: Vector2) -> Vector3:
	var meters := (point - _map_point(Vector2.ZERO)) / _map_scale()
	return Vector3(snappedf(meters.x, GRID), _floor, snappedf(meters.y, GRID))


func _toggle_floor() -> void:
	_floor = Arena.SECOND_FLOOR_Y if _floor == 0.0 else 0.0
	_floor_button.text = "Level: Ground" if _floor == 0.0 else "Level: Mezzanine"
	_clear_selection()
	_set_status("White: walls · Teal: doorways · Blue: railings · Gold: stairs up")
	_plan.queue_redraw()


func _rotate() -> void:
	if _edit_structure and _selected_structure >= 0:
		var size: Vector3 = _architecture[_selected_structure].size
		_architecture[_selected_structure].size = Vector3(size.z, size.y, size.x)
		_plan.queue_redraw()
	elif _selected >= 0:
		_layout[_selected].yaw = fposmod(_layout[_selected].yaw + PI / 4, TAU)
		_plan.queue_redraw()


func _delete() -> void:
	if _edit_structure and _selected_structure >= 0:
		_architecture.remove_at(_selected_structure)
		_clear_selection()
		_set_status("Structure removed from this layout.")
		_plan.queue_redraw()
	elif _selected >= 0:
		_layout.remove_at(_selected)
		_selected = -1
		_plan.queue_redraw()


func _fresh_layout() -> void:
	_layout = Arena.annex_defaults()
	_architecture = Arena.annex_architecture()
	_clear_selection()
	if _floor != 0.0:
		_toggle_floor()
	_set_status("Fresh layout loaded. Saved layout is still available under Load Layout.")
	_plan.queue_redraw()


func _save(path := SAVE_PATH) -> void:
	var file := ConfigFile.new()
	file.set_value("annex", "fixtures", _layout)
	file.set_value("annex", "architecture", _architecture)
	var error := file.save(path)
	_set_status("Saved to " + ProjectSettings.globalize_path(path) if error == OK else error_string(error))


func _load(path := SAVE_PATH) -> void:
	var file := ConfigFile.new()
	if file.load(path) != OK:
		_set_status("No saved layout found.")
		return
	var layout: Variant = file.get_value("annex", "fixtures", [])
	if not layout is Array or layout.size() > 200:
		_set_status("Invalid layout.")
		return
	for entry in layout:
		if not entry is Dictionary or not TYPES.has(entry.get("kind")) or not entry.get("position") is Vector3 \
				or not entry.position.is_finite() or not entry.get("yaw") is float or not is_finite(entry.yaw):
			_set_status("Invalid fixture in saved layout.")
			return
	var architecture: Variant = file.get_value("annex", "architecture", Arena.annex_architecture())
	if not architecture is Array or architecture.size() > 200:
		_set_status("Invalid architecture in saved layout.")
		return
	for piece in architecture:
		if not piece is Dictionary or piece.get("kind") not in ["wall", "rail", "door", "gallery", "office roof"] \
				or not piece.get("position") is Vector3 or not piece.position.is_finite() \
				or not piece.get("size") is Vector3 or not piece.size.is_finite() \
				or minf(piece.size.x, minf(piece.size.y, piece.size.z)) <= 0.0:
			_set_status("Invalid structure in saved layout.")
			return
	_layout = layout
	_architecture.assign(architecture)
	_clear_selection()
	_plan.queue_redraw()
	_set_status("Loaded your saved layout.")


func _start_walk() -> void:
	_world = Arena.new()
	_world.map_id = "annex"
	_world.annex_layout = _layout.duplicate(true)
	_world.annex_structure = _architecture.duplicate(true)
	add_child(_world)
	for id in _world.pickup_spawns.size():
		var entry: Dictionary = _world.pickup_spawns[id]
		var prop := RumblePickup.new()
		prop.simulation_enabled = false
		prop.pickup_id = id
		prop.kind = entry.kind
		prop.position = entry.position
		prop.rotation.y = entry.yaw
		prop.support_id = entry.support_id
		_world.add_child(prop)
		_world.track_pickup(prop)
	_walk_rig = CharacterBody3D.new()
	_walk_rig.collision_layer = 0
	_walk_rig.collision_mask = 1 | 4
	_walk_rig.floor_snap_length = 0.3
	_world.add_child(_walk_rig)
	var collision := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = Arena.ACTOR_RADIUS
	capsule.height = Arena.ACTOR_HEIGHT
	collision.shape = capsule
	collision.position.y = Arena.ACTOR_HEIGHT * 0.5
	_walk_rig.add_child(collision)
	_eye = Camera3D.new()
	_eye.position.y = 1.54
	_walk_rig.add_child(_eye)
	_eye.make_current()
	_walk_rig.position = Vector3(0, 0.08, 7)
	if _selected >= 0 and _layout[_selected].kind == "combat_spawn":
		_walk_rig.position = _layout[_selected].position + Vector3.UP * 0.08
	_plan.hide()
	_toolbar.hide()
	_walk_hint.show()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	_walk_hint.text = "WASD walk · Shift sprint · Space jump · Esc return to plan"


func _unhandled_input(event: InputEvent) -> void:
	if not is_instance_valid(_world):
		return
	if event.is_action_pressed("ui_cancel"):
		var valid := _world.validate_navigation()
		_world.queue_free()
		_world = null
		_walk_hint.hide()
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		_plan.show()
		_toolbar.show()
		_set_status("Spawns and all four gallery routes are reachable." if valid else "Validation found a blocked route or missing spawn.")
	elif event is InputEventMouseMotion:
		_walk_rig.rotate_y(-event.relative.x * 0.003)
		_eye.rotation.x = clampf(_eye.rotation.x - event.relative.y * 0.003, -1.4, 1.4)


func _physics_process(delta: float) -> void:
	if not is_instance_valid(_world):
		return
	var input := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var speed := RumbleActor.RUN_SPEED if Input.is_physical_key_pressed(KEY_SHIFT) else RumbleActor.WALK_SPEED
	var move := _walk_rig.basis * Vector3(input.x, 0, input.y) * speed
	_walk_rig.velocity.x = move.x
	_walk_rig.velocity.z = move.z
	if _walk_rig.is_on_floor() and Input.is_action_just_pressed("jump"):
		_walk_rig.velocity.y = 6.0
	else:
		_walk_rig.velocity.y -= 18.0 * delta
	_walk_rig.move_and_slide()
	var origin := _eye.global_position
	var ray := PhysicsRayQueryParameters3D.create(origin, origin - _eye.global_basis.z * 35.0, 1 | 4)
	var hit := get_world_3d().direct_space_state.intersect_ray(ray)
	var distance := "35m+" if hit.is_empty() else "%.1fm" % origin.distance_to(hit.position)
	_walk_hint.text = "WASD walk · Shift sprint · Space jump · Esc return to plan   |   Sightline: %s\n\n+" % distance
