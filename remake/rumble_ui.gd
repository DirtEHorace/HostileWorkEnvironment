class_name RumbleUI
extends CanvasLayer
## Presentation only. The caller owns networking, mouse capture, and Tab input.
## HUD units: health 0..100, time in seconds, charge elapsed / 0.9; ready at 1.
## ammo is the remaining part count; next_part is a human-readable component title.

signal play_requested(bot_count: int)
signal host_requested(bot_count: int)
signal join_requested(address: String)
signal leave_requested
signal restart_requested
signal settings_requested

const PAPER := Color("f4ecd9")
const INK := Color("173c43")
const MUTED := Color("53696a")
const ORANGE := Color("bb431d")
const RULE := Color("c9c3af")
const MAP_INK := Color("173c43")
const MAP_PAPER := Color("f4ecd9")

var name_input: LineEdit
var address_input: LineEdit
var bot_selector: SpinBox

var _root: Control
var _lobby: Control
var _lobby_sheet: PanelContainer
var _title: Label
var _lobby_message: Label
var _lobby_controls: Label
var _hud_controls: Label
var _board_controls: Label
var _weapon_hint: Label
var _heavy_cue: Label
var _attack_binding := "LMB"
var _connect_buttons: Array[Button] = []
var _cancel: Button
var _connecting := false
var _hud: Control
var _clock: Label
var _score: Label
var _phase: Label
var _room: Label
var _health: Label
var _health_bar: ProgressBar
var _status: Label
var _weapon: Label
var _next_part: Label
var _ammo: Label
var _charge: ProgressBar
var _counter: Label
var _prompt: Label
var _event: Label
var _crosshair: Reticle
var _minimap: MiniMap
var _killstreak_bar: KillstreakBar
var _feed: VBoxContainer
var _notices: Array[Dictionary] = []
var _results: PanelContainer
var _results_title: Label
var _restart: Button
var _countdown: Label
var _awards: Label
var _results_rows: VBoxContainer
var _scoreboard: PanelContainer
var _scoreboard_rows: VBoxContainer
var _results_signature := ""
var _scoreboard_signature := ""


class Reticle extends Control:

	var charge := 0.0
	var hit_left := 0.0
	var lethal := false
	var quiet := false
	var damage_left := 0.0
	var damage_direction := Vector2.ZERO

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		set_process(false)

	func set_charge(value: float) -> void:
		# Do not round up to ready before the power-throw threshold.
		var next := floorf(clampf(value, 0.0, 1.0) * 100.0) / 100.0
		if next != charge:
			charge = next
			queue_redraw()

	func hit(is_lethal: bool, reduced: bool) -> void:
		lethal = is_lethal
		quiet = reduced
		hit_left = 0.3 if reduced else 0.16
		set_process(true)
		queue_redraw()

	func clear() -> void:
		hit_left = 0.0
		damage_left = 0.0
		charge = 0.0
		set_process(false)
		queue_redraw()

	func damage(direction: Vector2) -> void:
		if not direction.is_finite() or direction.is_zero_approx():
			return
		damage_direction = direction.normalized()
		damage_left = 0.65
		set_process(true)
		queue_redraw()

	func _process(delta: float) -> void:
		var had_hit := hit_left > 0.0
		var had_damage := damage_left > 0.0
		hit_left = maxf(0.0, hit_left - delta)
		damage_left = maxf(0.0, damage_left - delta)
		if (had_hit and hit_left == 0.0) or (had_damage and damage_left == 0.0):
			queue_redraw()
		if hit_left == 0.0 and damage_left == 0.0:
			set_process(false)

	func _draw() -> void:
		var center := size * 0.5
		var color := Color("f4ecd9")
		for direction: Vector2 in [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]:
			draw_line(center + direction * 5.0, center + direction * 10.0, Color("173c43"), 4.0, true)
			draw_line(center + direction * 5.0, center + direction * 10.0, color, 1.5, true)
		if charge > 0.0:
			draw_arc(center, 19.0, -PI / 2.0, TAU - PI / 2.0, 48, Color(0.09, 0.23, 0.26, 0.65), 4.0, true)
			draw_arc(center, 19.0, -PI / 2.0, charge * TAU - PI / 2.0, 48, Color("ef8247") if charge >= 1.0 else color, 2.0, true)
		if damage_left > 0.0:
			var tip := center + damage_direction * 72.0
			var base := center + damage_direction * 57.0
			var side := damage_direction.orthogonal() * 11.0
			for point: Vector2 in [base + side, base - side]:
				draw_line(point, tip, Color("173c43"), 7.0, true)
				draw_line(point, tip, Color("f4ecd9"), 3.0, true)
		if hit_left > 0.0:
			var hit_color := color if quiet else (Color("ef8247") if lethal else color)
			for direction: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]:
				draw_line(center + direction * 12.0, center + direction * (19.0 if lethal else 16.0), Color("173c43"), 5.0, true)
				draw_line(center + direction * 12.0, center + direction * (19.0 if lethal else 16.0), hit_color, 2.0, true)


class MiniMap extends Control:

	static func floor_for(y: float) -> float:
		return RumbleArena.SECOND_FLOOR_Y if y >= RumbleArena.SECOND_FLOOR_Y - 0.3 else 0.0

	var obstacles: Array[Dictionary] = []
	var floor_y := 0.0
	var player_position := Vector3.ZERO
	var player_yaw := 0.0
	var pings: Array[Vector3] = []
	var _center := Vector2(94.0, 94.0)
	var _radius := 86.0
	var _scale := 2.78

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_map_size(map_size: Vector2) -> void:
		custom_minimum_size = map_size
		_center = map_size * 0.5
		_radius = minf(map_size.x, map_size.y) * 0.46
		_scale = _radius / sqrt(25.0 * 25.0 + 18.0 * 18.0)
		queue_redraw()

	func update_map(map_obstacles: Array[Dictionary], level: float, position: Vector3, yaw: float, enemy_pings: Array[Vector3]) -> void:
		obstacles = map_obstacles
		floor_y = level
		player_position = position
		player_yaw = yaw
		pings = []
		for ping: Vector3 in enemy_pings:
			if floor_for(ping.y) == level:
				pings.append(ping)
		queue_redraw()

	func _point(position: Vector3) -> Vector2:
		return _center + Vector2(position.x, position.z) * _scale

	func _draw() -> void:
		draw_circle(_center, _radius, Color(MAP_INK, 0.92))
		for distance in [0.33, 0.66]:
			draw_arc(_center, _radius * distance, 0, TAU, 48, Color(MAP_PAPER, 0.16), 1.0, true)
		draw_line(_center + Vector2(-_radius, 0), _center + Vector2(_radius, 0), Color(MAP_PAPER, 0.12), 1.0)
		draw_line(_center + Vector2(0, -_radius), _center + Vector2(0, _radius), Color(MAP_PAPER, 0.12), 1.0)
		for obstacle: Dictionary in obstacles:
			var position: Vector3 = obstacle.position
			var size: Vector3 = obstacle.size
			var half := Vector2(size.x, size.z) * (_scale * 0.5)
			var point := _point(position)
			var corners := PackedVector2Array([point - half, point + Vector2(half.x, -half.y), point + half, point + Vector2(-half.x, half.y)])
			var inside := true
			for corner: Vector2 in corners:
				inside = inside and corner.distance_to(_center) <= _radius
			if inside:
				draw_colored_polygon(corners, Color("b7ad92"))
		for ping: Vector3 in pings:
			if floor_for(ping.y) != floor_y:
				continue
			var marker := _point(ping)
			if marker.distance_to(_center) <= _radius - 3.0:
				draw_circle(marker, 4.0, Color("ef8247"))
				draw_arc(marker, 6.0, 0, TAU, 20, Color("ef8247"), 1.0, true)
		var player_point := _point(player_position)
		var facing := Vector2(-sin(player_yaw), -cos(player_yaw))
		var tip := player_point + facing * 10.0
		var side := facing.orthogonal() * 5.0
		draw_colored_polygon(PackedVector2Array([tip, player_point - facing * 5.0 + side, player_point - facing * 5.0 - side]), MAP_PAPER)
		draw_arc(_center, _radius, 0, TAU, 64, Color(MAP_PAPER, 0.85), 2.0, true)
		draw_string(ThemeDB.fallback_font, _center + Vector2(-12, -_radius + 14), "N", HORIZONTAL_ALIGNMENT_CENTER, -1, 10, MAP_PAPER)


class KillstreakBar extends Control:

	const TIERS := [3, 6, 9, 12]
	const LABELS := ["AIR", "CAM", "HR", "M16"]

	var available: Array[int] = []
	var active: Array[int] = []
	var next_tier := 0

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_state(available_tiers: Array[int], active_tiers: Array[int], next: int) -> void:
		available = available_tiers.duplicate()
		active = active_tiers.duplicate()
		next_tier = next
		queue_redraw()

	func _draw() -> void:
		var icon := 40.0
		var gap := 8.0
		for index in TIERS.size():
			var tier := int(TIERS[index])
			var rect := Rect2(index * (icon + gap), 4.0, icon, icon)
			var lit := available.has(tier) or active.has(tier)
			var is_next := next_tier == tier
			var fill := Color(ORANGE, 0.92) if lit else Color(INK, 0.72)
			var border := PAPER if is_next else (ORANGE if lit else RULE)
			draw_rect(rect, fill, true)
			draw_rect(rect, border, false, 2.0 if is_next else 1.0)
			var ink := PAPER if lit else MUTED
			draw_string(ThemeDB.fallback_font, rect.position + Vector2(5, 16), LABELS[index], HORIZONTAL_ALIGNMENT_LEFT, -1, 10, ink)
			draw_string(ThemeDB.fallback_font, rect.position + Vector2(5, 31), str(tier), HORIZONTAL_ALIGNMENT_LEFT, -1, 9, ink)
			if active.has(tier):
				draw_circle(rect.end - Vector2(5, 5), 3.5, ORANGE if lit else MUTED)
			if is_next:
				draw_string(ThemeDB.fallback_font, Vector2(rect.position.x + icon * 0.5 - 3.0, 52.0), "F", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, ORANGE)


func _ready() -> void:
	layer = 20
	_root = Control.new()
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.theme = _make_theme()
	add_child(_root)
	_build_lobby()
	_build_hud()
	_build_reports()
	_feed = VBoxContainer.new()
	_feed.add_theme_constant_override("separation", 6)
	_feed.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_feed)
	_place(_feed, Vector2(1, 0), Vector2(1, 0), Vector4(-278, 112, -24, 112))
	_root.resized.connect(_resize)
	_resize()
	show_lobby()
	# Main adds SessionMenu after this UI; connect after its bindings are loaded.
	_refresh_bindings.call_deferred()
	set_process(false)


func _style(background: Color, border: Color = RULE, width: int = 1) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = background
	style.border_color = border
	style.set_border_width_all(width)
	style.content_margin_left = 14
	style.content_margin_right = 14
	style.content_margin_top = 9
	style.content_margin_bottom = 9
	return style


func _make_theme() -> Theme:
	var theme := Theme.new()
	theme.default_font_size = 16
	theme.set_color("font_color", "Label", INK)
	theme.set_color("font_color", "LineEdit", INK)
	theme.set_color("font_placeholder_color", "LineEdit", MUTED)
	theme.set_color("caret_color", "LineEdit", ORANGE)
	theme.set_color("selection_color", "LineEdit", Color("dbcfaa"))
	theme.set_stylebox("normal", "LineEdit", _style(Color("fff9eb")))
	theme.set_stylebox("focus", "LineEdit", _style(Color(0, 0, 0, 0), ORANGE, 2))
	theme.set_stylebox("read_only", "LineEdit", _style(Color("ded8c8")))
	theme.set_stylebox("normal", "Button", _style(PAPER, INK))
	theme.set_stylebox("hover", "Button", _style(Color("e6ddc7"), INK))
	theme.set_stylebox("pressed", "Button", _style(Color("d4c8aa"), INK, 2))
	theme.set_stylebox("disabled", "Button", _style(Color("e0daca"), RULE))
	theme.set_stylebox("focus", "Button", _style(Color(0, 0, 0, 0), ORANGE, 3))
	for state: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		theme.set_color(state, "Button", INK)
	theme.set_color("font_disabled_color", "Button", MUTED)
	theme.set_stylebox("background", "ProgressBar", _style(Color("d2cbb8"), RULE, 0))
	theme.set_stylebox("fill", "ProgressBar", _style(ORANGE, ORANGE, 0))
	theme.set_constant("separation", "VBoxContainer", 8)
	theme.set_constant("separation", "HBoxContainer", 10)
	return theme


func _label(parent: Node, text: String, font_size: int = 16, color: Color = INK) -> Label:
	var label := Label.new()
	label.text = text
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	parent.add_child(label)
	return label


func _wrap(label: Label) -> Label:
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return label


func _button(parent: Node, text: String, action: Callable, primary: bool = false) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size.y = 40
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.pressed.connect(action)
	if primary:
		button.add_theme_stylebox_override("normal", _style(ORANGE, ORANGE))
		button.add_theme_stylebox_override("hover", _style(Color("9d3516"), INK))
		button.add_theme_stylebox_override("pressed", _style(INK, INK))
		for state: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
			button.add_theme_color_override(state, PAPER)
	parent.add_child(button)
	return button


func _box(parent: Node, horizontal: bool = false) -> BoxContainer:
	var box: BoxContainer = HBoxContainer.new() if horizontal else VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(box)
	return box


func _panel(parent: Node) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_theme_stylebox_override("panel", _style(PAPER))
	parent.add_child(panel)
	return panel


func _place(control: Control, start: Vector2, end: Vector2, offsets: Vector4) -> void:
	control.anchor_left = start.x
	control.anchor_top = start.y
	control.anchor_right = end.x
	control.anchor_bottom = end.y
	control.offset_left = offsets.x
	control.offset_top = offsets.y
	control.offset_right = offsets.z
	control.offset_bottom = offsets.w


func _screen() -> Control:
	var control := Control.new()
	control.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(control)
	control.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	return control


func _build_lobby() -> void:
	_lobby = _screen()
	var gradient := Gradient.new()
	gradient.set_color(0, Color(PAPER, 0.98))
	gradient.set_color(1, Color(PAPER, 0.0))
	gradient.add_point(0.44, Color(PAPER, 0.93))
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.fill_from = Vector2.ZERO
	texture.fill_to = Vector2.RIGHT
	var shade := TextureRect.new()
	shade.texture = texture
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_lobby.add_child(shade)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_lobby_sheet = _panel(_lobby)
	_lobby_sheet.add_theme_stylebox_override("panel", _style(Color(PAPER, 0.95), RULE, 0))
	var column := _box(_lobby_sheet)
	column.add_theme_constant_override("separation", 9)
	var eyebrow := _box(column, true)
	var badge := _label(eyebrow, "OFFICE RUMBLE", 16, ORANGE)
	badge.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_label(eyebrow, "FORM 01 / CLOCK IN", 11, MUTED)
	_title = _label(column, "HOSTILE /\nWORK ENVIRONMENT", 48)
	_title.add_theme_constant_override("line_spacing", -9)
	_wrap(_label(column, "PHYSICAL OFFICE / Make a scene.", 20))
	var rule := HSeparator.new()
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(rule)
	_label(column, "01  /  EMPLOYEE DETAILS", 12, ORANGE)
	var identity := _box(column, true)
	var name_column := _box(identity)
	name_column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_label(name_column, "NAME", 11, MUTED)
	name_input = LineEdit.new()
	name_input.placeholder_text = "Your name"
	name_input.text = "Player"
	name_input.max_length = 18
	name_input.custom_minimum_size.y = 38
	name_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_column.add_child(name_input)
	var bots := _box(identity)
	_label(bots, "BOT COLLEAGUES", 11, MUTED)
	bot_selector = SpinBox.new()
	bot_selector.min_value = 1
	bot_selector.max_value = 7
	bot_selector.step = 1
	bot_selector.value = 5
	bot_selector.custom_minimum_size = Vector2(142, 38)
	bots.add_child(bot_selector)
	var actions := _box(column, true)
	_connect_buttons.append(_button(actions, "SOLO  /  CLOCK IN", func() -> void: play_requested.emit(int(bot_selector.value)), true))
	_connect_buttons.append(_button(actions, "HOST", func() -> void: host_requested.emit(int(bot_selector.value))))
	_label(column, "02  /  JOIN AN EXISTING DISPUTE", 12, ORANGE)
	var connection := _box(column, true)
	address_input = LineEdit.new()
	address_input.placeholder_text = "Server address"
	address_input.text = "127.0.0.1"
	address_input.max_length = 255
	address_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	connection.add_child(address_input)
	_connect_buttons.append(_button(connection, "JOIN", _join))
	_connect_buttons.back().size_flags_horizontal = Control.SIZE_FILL
	_connect_buttons.back().custom_minimum_size.x = 84
	address_input.text_submitted.connect(func(_text: String) -> void: _join())
	var footer := _box(column, true)
	_connect_buttons.append(_button(footer, "SETTINGS", func() -> void: settings_requested.emit()))
	_cancel = _button(footer, "CANCEL CONNECTION", func() -> void: leave_requested.emit())
	_cancel.hide()
	_lobby_message = _wrap(_label(column, "", 13, ORANGE))
	_lobby_message.custom_minimum_size.y = 34
	_lobby_message.max_lines_visible = 2
	_wrap(_label(column, "EVERY PIECE COUNTS", 11, ORANGE))
	_lobby_controls = _wrap(_label(column, "", 12, MUTED))
	var settings := ConfigFile.new()
	if settings.load("user://session_settings.cfg") == OK:
		name_input.text = str(settings.get_value("settings", "player_name", "Player")).left(18)
		address_input.text = str(settings.get_value("settings", "server_address", "127.0.0.1")).left(255)


func _join() -> void:
	if _connecting:
		return
	var address := address_input.text.strip_edges()
	if address.is_empty():
		_lobby_message.text = "Enter a server address before joining."
		address_input.grab_focus()
		return
	join_requested.emit(address)


func _binding(action: String, fallback: String) -> String:
	if not InputMap.has_action(action):
		return fallback
	var events := InputMap.action_get_events(action)
	var selected: InputEvent
	# Prefer the first keyboard binding, then mouse, then a controller-only binding.
	for event: InputEvent in events:
		if event is InputEventKey:
			selected = event
			break
	if selected == null:
		for event: InputEvent in events:
			if event is InputEventMouseButton:
				selected = event
				break
	if selected == null:
		if events.is_empty():
			return "UNBOUND"
		selected = events[0]
	if selected is InputEventMouseButton and selected.get_modifiers_mask() == 0:
		match selected.button_index:
			MOUSE_BUTTON_LEFT: return "LMB"
			MOUSE_BUTTON_RIGHT: return "RMB"
			MOUSE_BUTTON_MIDDLE: return "MMB"
	return selected.as_text().replace(" (Physical)", "").replace(" - Physical", "").replace(" (Unicode)", "").replace("Escape", "ESC").to_upper()


func _refresh_bindings() -> void:
	var menu := get_tree().get_first_node_in_group("session_menu")
	if menu != null and not menu.is_connected("settings_changed", _refresh_bindings):
		menu.connect("settings_changed", _refresh_bindings)
	_attack_binding = _binding("attack", "LMB")
	var counter := _binding("counter", "RMB")
	var shove := _binding("shove", "F")
	var slide := _binding("slide", "CTRL")
	var grab := _binding("interact", "E")
	var standings := _binding("scoreboard", "TAB")
	var movement := "/".join([_binding("move_forward", "W"), _binding("move_left", "A"), _binding("move_back", "S"), _binding("move_right", "D")])
	_lobby_controls.text = "Toilets: lids, seats. Furniture: legs, drawers.\nTAP %s / one part   HOLD .9s / same part, harder\n%s timed counter   /   %s killstreak or shove   /   %s BRACE: stronger, slower\n%s grabs / drops physical bodies, including resting debris.\n%s move   /   %s jump   /   %s standings" % [_attack_binding, counter, shove, slide, grab, movement, _binding("jump", "SPACE"), standings]
	_hud_controls.text = "%s TIMED COUNTER   /   %s KILLSTREAK / SHOVE   /   %s BRACE: STRONGER, SLOWER\n%s GRAB / DROP BODY OR RESTING DEBRIS   /   %s STANDINGS   /   %s MENU" % [counter, shove, slide, grab, standings, _binding("ui_cancel", "ESC")]
	_board_controls.text = "%s / BACK TO WORK" % standings
	_counter.text = "%s / COUNTER READY" % counter
	_weapon_hint.text = "TAP %s / ONE PART\nHOLD .9s / SAME PART, HARDER" % _attack_binding


func _bar(parent: Node, maximum: float) -> ProgressBar:
	var bar := ProgressBar.new()
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.max_value = maximum
	bar.show_percentage = false
	bar.custom_minimum_size.y = 6
	parent.add_child(bar)
	return bar


func _build_hud() -> void:
	_hud = _screen()
	var top := _panel(_hud)
	_place(top, Vector2(0.5, 0), Vector2(0.5, 0), Vector4(-160, 20, 160, 96))
	var top_column := _box(top)
	var numbers := _box(top_column, true)
	_clock = _label(numbers, "03:00", 30)
	_clock.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_score = _label(numbers, "0 PTS", 30, ORANGE)
	_phase = _label(top_column, "ON THE CLOCK", 11, MUTED)
	_phase.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_room = _label(_hud, "", 14, PAPER)
	_room.add_theme_color_override("font_shadow_color", INK)
	_room.add_theme_constant_override("shadow_offset_x", 1)
	_room.add_theme_constant_override("shadow_offset_y", 1)
	_place(_room, Vector2.ZERO, Vector2.ZERO, Vector4(24, 24, 220, 64))
	_room.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	var personnel := _panel(_hud)
	_place(personnel, Vector2(0, 1), Vector2(0, 1), Vector4(24, -190, 264, -58))
	var personnel_column := _box(personnel)
	_label(personnel_column, "PERSONNEL / VITALS", 11, MUTED)
	var health_row := _box(personnel_column, true)
	_health = _label(health_row, "100", 32)
	var hp := _label(health_row, "HP", 13, MUTED)
	hp.size_flags_vertical = Control.SIZE_SHRINK_END
	_status = _label(health_row, "ACTIVE", 12, ORANGE)
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_health_bar = _bar(personnel_column, 100)
	_counter = _label(personnel_column, "", 11, ORANGE)
	_counter.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	var equipment := _panel(_hud)
	_place(equipment, Vector2(1, 1), Vector2(1, 1), Vector4(-302, -190, -24, -58))
	var equipment_column := _box(equipment)
	equipment_column.add_theme_constant_override("separation", 4)
	_label(equipment_column, "COMPANY PROPERTY / EQUIPPED", 11, MUTED)
	_weapon = _label(equipment_column, "BARE HANDS", 22)
	_weapon.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_weapon.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	var parts_row := _box(equipment_column, true)
	parts_row.add_theme_constant_override("separation", 4)
	_next_part = _label(parts_row, "NEXT: --", 14)
	_next_part.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_next_part.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_ammo = _label(parts_row, "/ 0 PARTS", 14, MUTED)
	_charge = _bar(equipment_column, 1)
	_weapon_hint = _wrap(_label(equipment_column, "", 11, MUTED))
	_weapon_hint.max_lines_visible = 2
	_heavy_cue = _label(_hud, "READY: POWER THROW\nRELEASE ONE PART", 14, PAPER)
	_heavy_cue.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_heavy_cue.add_theme_color_override("font_outline_color", INK)
	_heavy_cue.add_theme_constant_override("outline_size", 4)
	_place(_heavy_cue, Vector2(0.5, 0.5), Vector2(0.5, 0.5), Vector4(-150, 40, 150, 82))
	_heavy_cue.hide()
	_prompt = _wrap(_label(_hud, "", 16, PAPER))
	_prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_prompt.add_theme_color_override("font_shadow_color", INK)
	_prompt.add_theme_constant_override("shadow_offset_y", 2)
	_place(_prompt, Vector2(0.5, 0.5), Vector2(0.5, 0.5), Vector4(-220, 102, 220, 148))
	_event = _wrap(_label(_hud, "", 22, PAPER))
	_event.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_event.max_lines_visible = 2
	_event.add_theme_stylebox_override("normal", _style(INK, INK, 0))
	_place(_event, Vector2(0.5, 0), Vector2(0.5, 0), Vector4(-235, 118, 235, 180))
	_crosshair = Reticle.new()
	_hud.add_child(_crosshair)
	_place(_crosshair, Vector2(0.5, 0.5), Vector2(0.5, 0.5), Vector4(-32, -32, 32, 32))
	_minimap = MiniMap.new()
	_minimap.name = "MiniMap"
	_hud.add_child(_minimap)
	_killstreak_bar = KillstreakBar.new()
	_killstreak_bar.name = "KillstreakBar"
	_hud.add_child(_killstreak_bar)
	_place(_killstreak_bar, Vector2(1, 1), Vector2(1, 1), Vector4(-302, -252, -24, -196))
	_hud_controls = _wrap(_label(_hud, "", 12, PAPER))
	_hud_controls.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hud_controls.add_theme_color_override("font_outline_color", INK)
	_hud_controls.add_theme_constant_override("outline_size", 4)
	_place(_hud_controls, Vector2(0, 1), Vector2(1, 1), Vector4(16, -46, -16, -6))


func _build_reports() -> void:
	_results = _panel(_root)
	var column := _box(_results)
	_label(column, "HUMAN RESOURCES / INCIDENT REPORT", 12, ORANGE)
	_results_title = _label(column, "PERFORMANCE REVIEW", 30)
	_results_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_results_rows = _table(column)
	_awards = _wrap(_label(column, "", 14, ORANGE))
	_awards.custom_minimum_size.y = 42
	_countdown = _label(column, "", 13, MUTED)
	var actions := _box(column, true)
	_restart = _button(actions, "RESTART", func() -> void:
		if bool(get_meta("is_host", true)):
			restart_requested.emit()
	, true)
	_button(actions, "LEAVE", func() -> void: leave_requested.emit())
	_button(actions, "SETTINGS", func() -> void: settings_requested.emit())
	_scoreboard = _panel(_root)
	var board := _box(_scoreboard)
	_label(board, "LIVE / PERFORMANCE LEDGER", 26)
	_label(board, "EMPLOYEE STANDINGS", 12, ORANGE)
	_scoreboard_rows = _table(board)
	_board_controls = _label(board, "", 11, MUTED)


func _table(parent: Node) -> VBoxContainer:
	var scroll := ScrollContainer.new()
	scroll.mouse_filter = Control.MOUSE_FILTER_PASS
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	parent.add_child(scroll)
	# Header and body share the scrollbar gutter, keeping numeric columns aligned.
	var content := _box(scroll)
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_table_row(content, ["#", "EMPLOYEE", "SCORE", "DEATHS", "COUNTERS"], true)
	var rows := VBoxContainer.new()
	rows.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rows.add_theme_constant_override("separation", 2)
	content.add_child(rows)
	return rows


func _table_row(parent: Node, values: Array, heading: bool = false, winner: bool = false) -> void:
	var panel := _panel(parent)
	panel.add_theme_stylebox_override("panel", _style(INK if winner else Color("e8e0cd"), RULE, 0))
	var row := _box(panel, true)
	for index: int in range(values.size()):
		var cell := _label(row, str(values[index]), 11 if heading else 16, PAPER if winner else (MUTED if heading else INK))
		cell.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		if index == 1:
			cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		else:
			cell.custom_minimum_size.x = 24 if index == 0 else 76
			cell.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT if index == 0 else HORIZONTAL_ALIGNMENT_RIGHT


func _ordered_entries(entries: Array) -> Array[Dictionary]:
	var ordered: Array[Dictionary] = []
	for entry: Variant in entries:
		if entry is Dictionary:
			ordered.append({"name": str(entry.get("name", "Employee")), "score": int(entry.get("score", 0)), "deaths": int(entry.get("deaths", 0)), "counters": int(entry.get("counters", 0))})
	ordered.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a.score != b.score:
			return a.score > b.score
		if a.deaths != b.deaths:
			return a.deaths < b.deaths
		return a.name.naturalnocasecmp_to(b.name) < 0)
	return ordered


func _fill_rows(rows: VBoxContainer, entries: Array[Dictionary]) -> void:
	for child: Node in rows.get_children():
		rows.remove_child(child)
		child.queue_free()
	if entries.is_empty():
		_label(rows, "No employee records filed yet.", 16, MUTED)
	for index: int in range(entries.size()):
		var entry := entries[index]
		_table_row(rows, [index + 1, entry.name, entry.score, entry.deaths, entry.counters], false, index == 0)


func _resize() -> void:
	var viewport_size := _root.size
	var compact := viewport_size.x < 1000 or viewport_size.y < 680
	var width := minf(580.0 if not compact else 490.0, viewport_size.x - 32.0)
	_title.add_theme_font_size_override("font_size", 42 if compact else 50)
	_lobby_sheet.get_child(0).add_theme_constant_override("separation", 4 if compact else 9)
	_place(_lobby_sheet, Vector2.ZERO, Vector2.ZERO, Vector4(20 if compact else 40, 16 if compact else 36, width + (20 if compact else 40), 16 if compact else 36))
	var report_width := minf(700, viewport_size.x - 48)
	var report_height := minf(510, viewport_size.y - 48)
	for report: PanelContainer in [_results, _scoreboard]:
		_place(report, Vector2(0.5, 0.5), Vector2(0.5, 0.5), Vector4(-report_width / 2, -report_height / 2, report_width / 2, report_height / 2))
	# Circular floor map sits top-right; notifications start below it.
	var map_size := 156.0 if compact else 188.0
	var map_margin := 20.0 if compact else 24.0
	_minimap.set_map_size(Vector2(map_size, map_size))
	_place(_minimap, Vector2(1, 0), Vector2(1, 0), Vector4(-map_size - map_margin, 12 if compact else 16, -map_margin, (12 if compact else 16) + map_size))
	# Keep notifications outside the map and central event ribbon at 800px as well.
	_place(_feed, Vector2(1, 0), Vector2(1, 0), Vector4(-250 if compact else -278, 184 if compact else 224, -24, 184 if compact else 224))
	_place(_event, Vector2(0.5, 0), Vector2(0.5, 0), Vector4(-150 if compact else -235, 118, 150 if compact else 235, 180))
	# The compact prompt stays in the gap between the two bottom cards.
	_place(_prompt, Vector2(0.5, 0.5), Vector2(0.5, 0.5), Vector4(-108 if compact else -220, 86 if compact else 102, 96 if compact else 220, 148))
	_prompt.max_lines_visible = 3 if compact else 2


func show_lobby(message: String = "") -> void:
	_refresh_bindings()
	_lobby.show()
	_hud.hide()
	_results.hide()
	_scoreboard.hide()
	_feed.show()
	_clear_notices()
	_crosshair.clear()
	set_connecting(false)
	_lobby_message.text = message


func set_connecting(connecting: bool) -> void:
	_connecting = connecting
	for button: Button in _connect_buttons:
		button.disabled = connecting
	name_input.editable = not connecting
	address_input.editable = not connecting
	bot_selector.editable = not connecting
	_cancel.visible = connecting
	_lobby_message.text = "Connecting. Your desk is being assigned..." if connecting else ""
	if connecting and _lobby.is_visible_in_tree():
		_cancel.grab_focus()


func show_match() -> void:
	_refresh_bindings()
	set_connecting(false)
	_lobby.hide()
	_results.hide()
	_scoreboard.hide()
	_hud.show()
	_feed.show()
	_clear_notices()
	_crosshair.clear()
	update_hud({})
	var focused := get_viewport().gui_get_focus_owner()
	if focused != null and _root.is_ancestor_of(focused):
		focused.release_focus()


func update_hud(state: Dictionary) -> void:
	var health := clampi(int(state.get("health", 100)), 0, 100)
	var alive := bool(state.get("alive", health > 0))
	var protected := bool(state.get("protected", false))
	var charge := clampf(float(state.get("charge", 0.0)), 0.0, 1.0)
	var seconds := maxi(0, ceili(float(state.get("time", 0.0))))
	_clock.text = "%02d:%02d" % [seconds / 60, seconds % 60]
	_score.text = "%s PTS" % str(state.get("score", 0))
	_phase.text = str(state.get("phase", "ON THE CLOCK")).to_upper()
	_room.text = str(state.get("room", "OFFICE FLOOR")).to_upper()
	_health.text = str(health)
	_health_bar.value = health
	_status.text = "OFFLINE" if not alive else ("PROTECTED" if protected else ("CRITICAL" if health <= 25 else ("BRACED" if bool(state.get("brace", false)) else "ACTIVE")))
	_weapon.text = str(state.get("weapon", "BARE HANDS")).to_upper()
	var parts := maxi(0, int(state.get("ammo", 0)))
	var next_part := str(state.get("next_part", "")).strip_edges()
	_next_part.text = "NEXT: " + (next_part.to_upper() if parts > 0 and not next_part.is_empty() else "--")
	_ammo.text = "/ %d %s" % [parts, "PART" if parts == 1 else "PARTS"]
	_charge.value = charge
	_crosshair.set_charge(charge)
	_crosshair.visible = alive
	var status: Array[String] = []
	var streak: Dictionary = state.get("streak", {})
	var available: Array = streak.get("available", [])
	if not available.is_empty():
		status.append("KILLSTREAK %s READY / %s" % [str(available[available.size() - 1]), _binding("shove", "F")])
	if bool(streak.get("plane_active", false)):
		status.append("AIRSTRIKE %02d SECONDS" % ceili(float(streak.get("plane_remaining", 0.0))))
	if int(streak.get("rifle_ammo", 0)) > 0:
		status.append("M16 ROUNDS %d" % int(streak.rifle_ammo))
	if int(streak.get("hr_targets", 0)) > 0:
		status.append("HR TARGETS %d" % int(streak.hr_targets))
	var radar := float(state.get("radar_remaining", 0.0))
	if radar > 0.0:
		status.append("CAMERAS %02d" % ceili(radar))
	if int(streak.get("kills", 0)) > 0:
		status.append("KILLSTREAK %d" % int(streak.kills))
	if bool(state.get("counter_ready", false)):
		status.append("COUNTER READY")
	_counter.text = " / ".join(status)
	_counter.visible = alive and not status.is_empty()
	_heavy_cue.visible = alive and charge >= 1.0
	_weapon_hint.text = "READY: POWER THROW\nRELEASE ONE PART" if charge >= 1.0 else "TAP %s / ONE PART\nHOLD .9s / SAME PART, HARDER" % _attack_binding
	_prompt.text = str(state.get("prompt", ""))
	_prompt.visible = not _prompt.text.is_empty()
	_event.text = str(state.get("event", ""))
	_event.visible = not _event.text.is_empty()


func update_killstreaks(available_tiers: Array[int], active_tiers: Array[int], next: int) -> void:
	_killstreak_bar.set_state(available_tiers, active_tiers, next)


func update_minimap(arena: RumbleArena, position: Vector3, yaw: float, enemy_pings: Array[Vector3] = []) -> void:
	var local_position := arena.to_local(position)
	var floor_y := MiniMap.floor_for(local_position.y)
	_minimap.update_map(arena.minimap_obstacles(floor_y), floor_y, local_position, yaw, enemy_pings)


func show_results(entries: Array, headline: String, countdown: float) -> void:
	_lobby.hide()
	_hud.hide()
	_scoreboard.hide()
	_feed.hide()
	_results.show()
	_results_title.text = headline
	_restart.disabled = not bool(get_meta("is_host", true))
	_restart.text = "WAITING FOR HOST" if _restart.disabled else "RESTART"
	_countdown.text = "NEXT SHIFT IN %ds" % maxi(0, ceili(countdown)) if countdown >= 0.0 else "SHIFT COMPLETE / AWAITING NEXT ROUND"
	var ordered := _ordered_entries(entries)
	var signature := JSON.stringify(ordered)
	if signature == _results_signature:
		return
	_results_signature = signature
	_fill_rows(_results_rows, ordered)
	_awards.text = ""
	if not ordered.is_empty():
		var counter_star := ordered[0]
		for entry: Dictionary in ordered:
			if entry.counters > counter_star.counters:
				counter_star = entry
		_awards.text = "EMPLOYEE OF THE SHIFT / %s" % str(ordered[0].name).left(24)
		if counter_star.counters > 0:
			_awards.text += "\nRETURN TO SENDER / %s / %d counters" % [str(counter_star.name).left(24), counter_star.counters]


func set_scoreboard(entries: Array, visible: bool) -> void:
	_scoreboard.visible = visible and _hud.visible
	_feed.visible = not _scoreboard.visible and not _results.visible
	if not _scoreboard.visible:
		return
	var ordered := _ordered_entries(entries)
	var signature := JSON.stringify(ordered)
	if signature != _scoreboard_signature:
		_scoreboard_signature = signature
		_fill_rows(_scoreboard_rows, ordered)


## Main reports failed releases here with a reason and kind "warning" or "error".
## Charge readiness alone is not confirmation that a part was thrown.
func notify(text: String, kind: String = "info") -> void:
	if text.strip_edges().is_empty():
		return
	var notice_limit := 2 if _root.size.x < 1000 or _root.size.y < 680 else 3
	while _notices.size() >= notice_limit:
		var oldest: Dictionary = _notices.pop_front()
		_feed.remove_child(oldest.node)
		oldest.node.queue_free()
	var card := _panel(_feed)
	var style := _style(PAPER, ORANGE if kind in ["error", "warning", "kill", "success"] else INK, 0)
	style.border_width_left = 4
	card.add_theme_stylebox_override("panel", style)
	var column := _box(card)
	column.add_theme_constant_override("separation", 3)
	_label(column, "INTERNAL MEMO / " + kind.to_upper().left(16), 10, MUTED)
	var body := _wrap(_label(column, text.left(180), 14))
	body.max_lines_visible = 3
	_notices.append({"node": card, "remaining": 4.5})
	set_process(true)


func hit_feedback(lethal: bool) -> void:
	if not _hud.visible:
		return
	var reduced := false
	var menu := get_tree().get_first_node_in_group("session_menu")
	if menu != null:
		reduced = bool(menu.get("reduced_flashes"))
	_crosshair.hit(lethal, reduced)


## Direction toward the damage source in screen space: +X right, +Y down.
## Main projects the source into camera-relative screen space before calling.
func damage_feedback(direction: Vector2) -> void:
	if _hud.visible and _crosshair.visible:
		_crosshair.damage(direction)


func _clear_notices() -> void:
	for notice: Dictionary in _notices:
		_feed.remove_child(notice.node)
		notice.node.queue_free()
	_notices.clear()
	set_process(false)


func _process(delta: float) -> void:
	for index: int in range(_notices.size() - 1, -1, -1):
		_notices[index].remaining -= delta
		if _notices[index].remaining <= 0.0:
			var notice := _notices[index]
			_feed.remove_child(notice.node)
			notice.node.queue_free()
			_notices.remove_at(index)
	if _notices.is_empty():
		set_process(false)
