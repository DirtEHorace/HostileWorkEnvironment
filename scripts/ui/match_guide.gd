class_name MatchGuide
extends CanvasLayer
## Main owns the session: set practice_mode, host/spawn, then call start_practice().
## Spawn at PRACTICE_SPAWN facing +Z (yaw PI). No main/player ownership changes.

const PRACTICE_SPAWN := Vector3(-5, 0.9, 9)
const SUPPLY_POSITION := Vector3(-6.5, 0, 9.5)
const TARGET_POSITIONS := [Vector3(-7, 1.5, 12), Vector3(-5, 1.5, 12), Vector3(-3, 1.5, 12)]
const AMBER := Color(0.96, 0.67, 0.14)
const REFRESH_INTERVAL := 0.25
const TARGET_RESET_SECONDS := 0.85

enum Lesson { PICKUP, TARGETS, FULL_CHARGE, OVERCHARGE, COMPLETE }

var practice_active := false
var lesson := Lesson.PICKUP
var target_hits := 0
var _range: Node3D
var _supply: OfficeProp
var _targets: Array[Area3D] = []
var _last_piece_id := 0
var _refresh_remaining := 0.0
var _supply_serial := 0
var _practice_panel: PanelContainer
var _prompt: Label
var _counter: Label
var _score_panel: PanelContainer
var _rows: GridContainer
var _score_hint: Label


func _ready() -> void:
	layer = 20
	_build_ui()
	get_viewport().size_changed.connect(_resize)
	_resize()


func start_practice() -> bool:
	var game := get_tree().current_scene
	if not _solo_practice(game):
		push_warning("MatchGuide requires practice_mode and an active solo listen session before start_practice().")
		return false
	practice_active = true
	lesson = Lesson.PICKUP
	target_hits = 0
	var player := _local_player(game)
	_last_piece_id = player.last_created_piece.get_instance_id() if is_instance_valid(player.last_created_piece) else 0
	if not is_instance_valid(_range):
		_build_range()
	for target in _targets:
		target.set_meta("reset_at", 0)
		_set_target_visual(target, false)
	_update_prompt(player)
	return true


func stop_practice() -> void:
	practice_active = false
	if is_instance_valid(_range):
		_range.queue_free()
	_range = null
	_supply = null
	_targets.clear()
	_practice_panel.hide()


func _solo_practice(game: Node) -> bool:
	if not is_instance_valid(game) or not bool(game.get("practice_mode")):
		return false
	if not bool(game.get("match_running")) or not multiplayer.is_server() or not multiplayer.get_peers().is_empty():
		return false
	var players := game.get("players") as Node
	var roster: Dictionary = game.get("roster")
	return players != null and players.get_child_count() == 1 and roster.size() == 1 and _local_player(game) != null


func _local_player(game: Node) -> OfficePlayer:
	var players := game.get("players") as Node
	return players.get_node_or_null("Player%d" % multiplayer.get_unique_id()) as OfficePlayer if players else null


func _process(delta: float) -> void:
	var game := get_tree().current_scene
	if not is_instance_valid(game):
		return
	var menu := get_tree().get_first_node_in_group("session_menu")
	var menu_open := menu != null and bool(menu.get("is_open"))
	if practice_active and not _solo_practice(game):
		stop_practice()
	var playing := bool(game.get("match_running")) and not bool(game.get("dedicated_server"))
	var normal_match := playing and not bool(game.get("practice_mode"))
	var show_scores := normal_match and not menu_open and Input.is_physical_key_pressed(KEY_TAB) and get_window().has_focus()
	var just_opened := show_scores and not _score_panel.visible
	_score_panel.visible = show_scores
	_score_hint.visible = normal_match and not menu_open and not show_scores
	_practice_panel.visible = practice_active and not menu_open
	if practice_active:
		_observe_practice(_local_player(game))
	_refresh_remaining -= delta
	if _refresh_remaining > 0.0 and not just_opened:
		return
	_refresh_remaining = REFRESH_INTERVAL
	if show_scores:
		_update_scores(game)
	if practice_active:
		_maintain_range(_local_player(game))
		_update_prompt(_local_player(game))


func _unhandled_key_input(event: InputEvent) -> void:
	var menu := get_tree().get_first_node_in_group("session_menu")
	if practice_active and (menu == null or not bool(menu.get("is_open"))) and event is InputEventKey:
		if event.physical_keycode == KEY_F6 and event.pressed and not event.echo:
			start_practice()
			get_viewport().set_input_as_handled()


func _physics_process(_delta: float) -> void:
	if not practice_active:
		return
	# CCD can stop a fast part at the backing without emitting an Area overlap.
	# Listen to its existing contact monitor as well; both paths share deduplication.
	for node in get_tree().get_nodes_in_group("projectile"):
		var piece := node as ProjectilePiece
		if not piece:
			continue
		var callback := _on_projectile_contact.bind(piece)
		if not piece.body_entered.is_connected(callback):
			piece.body_entered.connect(callback)


func _on_projectile_contact(body: Node, piece: ProjectilePiece) -> void:
	var target := body.get_parent() as Area3D if is_instance_valid(body) else null
	if target != null and target in _targets:
		_on_target_body_entered(piece, target)


func _observe_practice(player: OfficePlayer) -> void:
	if lesson == Lesson.PICKUP and is_instance_valid(player.held_object):
		lesson = Lesson.TARGETS
	var piece := player.last_created_piece as ProjectilePiece
	if not is_instance_valid(piece) or piece.get_instance_id() == _last_piece_id:
		return
	_last_piece_id = piece.get_instance_id()
	# arm() timestamps the actual release; merely holding or canceling LMB never passes.
	if piece.thrown_by != player.peer_id or piece.armed_at < player.charge_started:
		return
	var held_ms := piece.armed_at - player.charge_started
	if lesson == Lesson.FULL_CHARGE and held_ms >= 1100:
		lesson = Lesson.OVERCHARGE
	elif lesson == Lesson.OVERCHARGE and held_ms >= 1485:
		lesson = Lesson.COMPLETE


func _build_range() -> void:
	_range = Node3D.new()
	_range.name = "PracticeRange"
	# Keeping all range nodes under this layer makes scene teardown self-contained.
	add_child(_range)
	for index in TARGET_POSITIONS.size():
		var target := Area3D.new()
		target.name = "Target%d" % (index + 1)
		target.position = TARGET_POSITIONS[index]
		target.collision_layer = 0
		target.collision_mask = 8
		target.monitorable = false
		target.set_meta("reset_at", 0)
		_range.add_child(target)
		var sensor := CollisionShape3D.new()
		var sensor_shape := BoxShape3D.new()
		sensor_shape.size = Vector3(1.3, 1.5, 1.2)
		sensor.shape = sensor_shape
		target.add_child(sensor)
		var backing := StaticBody3D.new()
		backing.collision_layer = 1
		backing.collision_mask = 8
		backing.position.z = 0.45
		target.add_child(backing)
		var collision := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = Vector3(1.3, 1.5, 0.12)
		collision.shape = shape
		backing.add_child(collision)
		var face := MeshInstance3D.new()
		face.name = "Face"
		face.position.z = 0.45
		var mesh := BoxMesh.new()
		mesh.size = shape.size
		face.mesh = mesh
		var material := StandardMaterial3D.new()
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		face.material_override = material
		target.add_child(face)
		var caption := Label3D.new()
		caption.name = "Caption"
		caption.position = Vector3(0, 1.0, 0)
		caption.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		caption.font_size = 36
		target.add_child(caption)
		target.body_entered.connect(_on_target_body_entered.bind(target))
		_targets.append(target)
		_set_target_visual(target, false)
	_maintain_range(_local_player(get_tree().current_scene))


func _on_target_body_entered(body: Node3D, target: Area3D) -> void:
	if not practice_active or not _solo_practice(get_tree().current_scene) or lesson == Lesson.PICKUP:
		return
	var piece := body as ProjectilePiece
	if not piece or piece.thrown_by != multiplayer.get_unique_id() or piece.freeze:
		return
	if maxf(piece.previous_velocity.length(), piece.linear_velocity.length()) < ProjectilePiece.MIN_DAMAGE_SPEED:
		return
	var now := Time.get_ticks_msec()
	if now < int(target.get_meta("reset_at", 0)):
		return
	# A bouncing piece scores once per target per throw, even after the visual resets.
	var hit_key := "practice_hit_%d" % target.get_instance_id()
	if int(piece.get_meta(hit_key, -1)) == piece.armed_at:
		return
	piece.set_meta(hit_key, piece.armed_at)
	target_hits += 1
	target.set_meta("reset_at", now + int(TARGET_RESET_SECONDS * 1000.0))
	_set_target_visual(target, true)
	if lesson == Lesson.TARGETS and target_hits >= 3:
		lesson = Lesson.FULL_CHARGE
	_update_prompt(_local_player(get_tree().current_scene))


func _set_target_visual(target: Area3D, hit: bool) -> void:
	var face := target.get_node("Face") as MeshInstance3D
	(face.material_override as StandardMaterial3D).albedo_color = AMBER.darkened(0.75) if hit else AMBER
	(target.get_node("Caption") as Label3D).text = "HIT / RESETTING" if hit else "%s / READY" % target.name.to_upper()


func _maintain_range(player: OfficePlayer) -> void:
	var now := Time.get_ticks_msec()
	for target in _targets:
		if int(target.get_meta("reset_at", 0)) > 0 and now >= int(target.get_meta("reset_at")):
			target.set_meta("reset_at", 0)
			_set_target_visual(target, false)
	if is_instance_valid(_supply) and player.held_object != _supply:
		if _supply.global_position.distance_to(SUPPLY_POSITION) > 4.0 or _supply.remaining_parts() == 0:
			_supply.queue_free()
			_supply = null
	if not is_instance_valid(_supply):
		_supply_serial += 1
		_supply = OfficeProp.new()
		_supply.name = "PracticeChair%d" % _supply_serial
		_supply.display_name = "Practice Chair"
		_supply.kind = OfficeProp.Kind.CHAIR
		_supply.accent_color = AMBER
		_supply.position = SUPPLY_POSITION
		_range.add_child(_supply)
	# Bound range debris without touching map props or anything currently held.
	for child in _range.get_children():
		if child is ProjectilePiece and child != player.held_object:
			if not child.has_meta("practice_cleanup_at"):
				child.set_meta("practice_cleanup_at", now + 20000)
			elif now >= int(child.get_meta("practice_cleanup_at")):
				child.queue_free()


func _update_prompt(player: OfficePlayer) -> void:
	match lesson:
		Lesson.PICKUP:
			_prompt.text = "1 / EQUIPMENT\nLook down at the nearby amber Practice Chair. Walk close and press E to grab it."
		Lesson.TARGETS:
			_prompt.text = "2 / TARGET PRACTICE\nAim at the amber targets. Hold LMB briefly, then release to fire a part. Land 3 hits; targets reset automatically."
		Lesson.FULL_CHARGE:
			_prompt.text = "3 / FULL POWER\nHold LMB until the charge reaches 100% (1.1 seconds), then RELEASE to fire a part."
		Lesson.OVERCHARGE:
			_prompt.text = "4 / OVERCHARGE\nFire another part: hold LMB past full charge for at least 1.5 seconds, then RELEASE. Expect extra power and recoil."
		Lesson.COMPLETE:
			_prompt.text = "ORIENTATION COMPLETE\nKeep practicing. Targets reset, and a fresh chair replaces an empty one. Try moving while firing or throwing recovered debris."
	if lesson != Lesson.PICKUP and not is_instance_valid(player.held_object):
		_prompt.text += "\nNeed parts? Grab the amber chair near your starting position with E."
	_counter.text = "RANGE HITS  %d   |   F6 Restart lessons   |   Esc Menu" % target_hits


func _update_scores(game: Node) -> void:
	var roster: Dictionary = game.get("roster")
	var scores: Dictionary = game.get("scores")
	var ids := roster.keys()
	ids.sort_custom(func(a: Variant, b: Variant) -> bool:
		var a_score := int(scores.get(a, 0))
		var b_score := int(scores.get(b, 0))
		return a_score > b_score if a_score != b_score else int(a) < int(b)
	)
	var cell_count := (ids.size() + 1) * 3
	while _rows.get_child_count() > cell_count:
		var cell := _rows.get_child(_rows.get_child_count() - 1)
		_rows.remove_child(cell)
		cell.queue_free()
	while _rows.get_child_count() < cell_count:
		var cell := _label(_rows, "", 18)
		var column := (_rows.get_child_count() - 1) % 3
		cell.custom_minimum_size.x = 42 if column == 0 else 70 if column == 2 else 0
		if column == 1:
			cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			cell.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		else:
			cell.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	for index in cell_count:
		var cell := _rows.get_child(index) as Label
		var column := index % 3
		if index < 3:
			cell.text = ["#", "EMPLOYEE", "KOs"][column]
			cell.modulate = AMBER
		else:
			var rank := index / 3 - 1
			var id: int = int(ids[rank])
			var local := id == multiplayer.get_unique_id()
			cell.text = [str(rank + 1), str(roster[id]).replace("\n", " ").replace("\t", " ") + (" (YOU)" if local else ""), str(scores.get(id, 0))][column]
			cell.modulate = AMBER if local else Color.WHITE


func _build_ui() -> void:
	var theme := Theme.new()
	theme.set_color("font_color", "Label", Color(0.88, 0.9, 0.92))
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.035, 0.045, 0.06, 0.96)
	style.border_color = AMBER.darkened(0.45)
	style.set_border_width_all(1)
	style.content_margin_left = 18
	style.content_margin_right = 18
	style.content_margin_top = 14
	style.content_margin_bottom = 14
	theme.set_stylebox("panel", "PanelContainer", style)
	_practice_panel = PanelContainer.new()
	_practice_panel.theme = theme
	_practice_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_practice_panel)
	var content := VBoxContainer.new()
	content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_theme_constant_override("separation", 10)
	_practice_panel.add_child(content)
	_label(content, "EMPLOYEE ORIENTATION / SOLO", 20).modulate = AMBER
	_prompt = _label(content, "", 17)
	_prompt.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_counter = _label(content, "", 14)
	_counter.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_score_panel = PanelContainer.new()
	_score_panel.theme = theme
	_score_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_score_panel)
	var scores_content := VBoxContainer.new()
	scores_content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	scores_content.add_theme_constant_override("separation", 18)
	_score_panel.add_child(scores_content)
	_label(scores_content, "LIVE PERFORMANCE / HOLD TAB", 22).modulate = AMBER
	_rows = GridContainer.new()
	_rows.columns = 3
	_rows.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rows.add_theme_constant_override("h_separation", 18)
	_rows.add_theme_constant_override("v_separation", 10)
	scores_content.add_child(_rows)
	_score_hint = _label(self, "TAB / Live scores", 16)
	_score_hint.modulate = AMBER
	_practice_panel.hide()
	_score_panel.hide()
	_score_hint.hide()


func _label(parent: Node, text: String, font_size: int) -> Label:
	var label := Label.new()
	label.text = text
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", font_size)
	parent.add_child(label)
	return label


func _resize() -> void:
	var viewport_size := get_viewport().get_visible_rect().size
	var guide_width := minf(490.0, viewport_size.x - 32.0)
	_practice_panel.position = Vector2(viewport_size.x - guide_width - 16.0, 16.0)
	_practice_panel.size = Vector2(guide_width, 0)
	var score_width := minf(580.0, viewport_size.x - 32.0)
	_score_panel.position = Vector2((viewport_size.x - score_width) * 0.5, 160.0)
	_score_panel.size = Vector2(score_width, 0)
	_score_hint.position = Vector2(viewport_size.x - 180.0, 24.0)
