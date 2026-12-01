class_name MatchGuide
extends CanvasLayer

const AMBER := Color(0.96, 0.67, 0.14)
const REFRESH_INTERVAL := 0.25

var _refresh_remaining := 0.0
var _score_panel: PanelContainer
var _rows: GridContainer
var _score_hint: Label


func _ready() -> void:
	layer = 20
	_build_ui()
	get_viewport().size_changed.connect(_resize)
	_resize()


func _process(delta: float) -> void:
	var game := get_tree().current_scene
	if not is_instance_valid(game):
		return
	var menu := get_tree().get_first_node_in_group("session_menu")
	var menu_open := menu != null and bool(menu.get("is_open"))
	var playing := bool(game.get("match_running")) and not bool(game.get("dedicated_server"))
	var show_scores := playing and not menu_open and Input.is_physical_key_pressed(KEY_TAB) and get_window().has_focus()
	var just_opened := show_scores and not _score_panel.visible
	_score_panel.visible = show_scores
	_score_hint.visible = playing and not menu_open and not show_scores
	_refresh_remaining -= delta
	if _refresh_remaining > 0.0 and not just_opened:
		return
	_refresh_remaining = REFRESH_INTERVAL
	if show_scores:
		_update_scores(game)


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
	var score_width := minf(580.0, viewport_size.x - 32.0)
	_score_panel.position = Vector2((viewport_size.x - score_width) * 0.5, 160.0)
	_score_panel.size = Vector2(score_width, 0)
	_score_hint.position = Vector2(viewport_size.x - 180.0, 24.0)
