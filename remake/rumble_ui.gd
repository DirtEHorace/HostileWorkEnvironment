class_name RumbleUI
extends CanvasLayer
## Presentation only. The caller owns networking, mouse capture, and Tab input.
## HUD units: health 0..100, time in seconds, normalized charge; ready at 1.
## ammo is the remaining part count; next_part is a human-readable component title.

signal join_requested
signal leave_requested
signal settings_requested
signal purchase_requested(kind: String, buy: bool)
signal chat_requested(text: String)
signal personnel_changed(choices: PackedByteArray)
signal map_vote_requested(option: String)
signal lobby_personnel_opened(open: bool)

const LoadoutRules = preload("res://remake/loadouts.gd")
const PersonnelEditor = preload("res://remake/personnel_editor.gd")
const ArenaBallot = preload("res://remake/arena_ballot.gd")
const SUPPLY_GREEN := Color("305e4f")

const PAPER := Color("ece7d8")
const INK := Color("37332f")
const MUTED := Color("605e53")
const ORANGE := Color("763f48")
const RULE := Color("b4ac98")
const MAP_INK := Color("37332f")
const MAP_PAPER := Color("ece7d8")
const THROW_HINT := "TAP %s / QUICK THROW\nHOLD %s %.1fs / POWER THROW"

var name_input: LineEdit

var _root: Control
var _lobby: Control
var _lobby_sheet: PanelContainer
var _title: TextureRect
var _title_back: ColorRect
var _diagram := preload("res://remake/part_diagram.gd").new()
var _lobby_message: Label
var _lobby_controls: Label
var _hud_controls: Label
var _board_controls: Label
var _weapon_hint: Label
var _heavy_cue: Label
var _attack_binding := "LMB"
var _charge_binding := "RMB"
## True after the last input came from a controller; prompts then show Xbox buttons.
var using_controller := false
var _connect_buttons: Array[Button] = []
var _cancel: Button
var _hud: Control
var _clock: Label
var _score: Label
var _phase: Label
var _room: Label
var _health: Label
var _health_bar: ProgressBar
var _poison_fill := StyleBoxFlat.new()
var _status: Label
var _weapon: Label
var _next_part: Label
var _ammo: Label
var _charge: ProgressBar
var _status_strip: Label
var _prompt: Label
var _event: Label
var _crosshair: Reticle
var _minimap: MiniMap
var _killstreak_bar: KillstreakBar
var _feed: VBoxContainer
var _notices: Array[Dictionary] = []
var _results: PanelContainer
var _results_title: Label
var _countdown: Label
var _awards: Label
var _results_rows: VBoxContainer
var _scoreboard: PanelContainer
var _scoreboard_rows: VBoxContainer
var _results_signature := ""
var _scoreboard_signature := ""
var desktop: Control
var crt := SubViewport.new()
var desk_hint: Label
var _details: PanelContainer
var _members: Label
var _presence: Label
var _desk_clock: Label
var _balance: Label
var _shop: PanelContainer
var _chat: BoxContainer
var _shop_tab: Button
var _chat_tab: Button
var _personnel_tab: Button
var _vote_tab: Button
var _personnel_editor: PersonnelEditor
var _lobby_personnel: Control
var _lobby_editor: PersonnelEditor
var _vote_panel: PanelContainer
var _vote_buttons: Dictionary = {}
var _vote_status: Label
var _buy_buttons := {}
var _owned := PackedStringArray()
var _transcript: RichTextLabel
var _composer: LineEdit
var _messages: Array[Dictionary] = []
var _unread := 0
var _desk_round := -1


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
	_build_desktop()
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
		button.add_theme_stylebox_override("hover", _style(Color("61353d"), INK))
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
	_title_back = ColorRect.new()
	_title_back.color = Color("302628")
	_title_back.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_lobby.add_child(_title_back)
	_lobby_sheet = _panel(_lobby)
	_lobby_sheet.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	var column := _box(_lobby_sheet)
	column.add_theme_constant_override("separation", 10)
	_title = TextureRect.new()
	_title.texture = preload("res://assets/office/title.svg")
	_title.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_title.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_title.accessibility_name = "Hostile Work Environment"
	_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(_title)
	var gap := Control.new()
	gap.custom_minimum_size.y = 20
	column.add_child(gap)
	_connect_buttons.append(_button(column, "Join game", func() -> void: join_requested.emit(), true))
	_connect_buttons.append(_button(column, "Settings", func() -> void: settings_requested.emit()))
	_connect_buttons.append(_button(column, "Appearance", _open_lobby_personnel))
	var identity := _box(column, true)
	_label(identity, "Playing as", 14, PAPER)
	name_input = LineEdit.new()
	name_input.placeholder_text = "Your name"
	name_input.text = "Player"
	name_input.max_length = 18
	name_input.custom_minimum_size.y = 38
	name_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_input.accessibility_name = "Player name"
	var field := _style(Color("413639"), Color("625457"))
	name_input.add_theme_stylebox_override("normal", field)
	name_input.add_theme_stylebox_override("read_only", field)
	name_input.add_theme_color_override("font_color", PAPER)
	name_input.add_theme_color_override("font_uneditable_color", Color("b9aaa9"))
	identity.add_child(name_input)
	_cancel = _button(column, "Cancel connection", func() -> void: leave_requested.emit())
	var idle := _style(Color.TRANSPARENT, INK, 0)
	var selected := _style(Color("48373a"), Color("e3a482"), 0)
	selected.border_width_left = 3
	for button: Button in _connect_buttons + [_cancel]:
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.add_theme_font_size_override("font_size", 24)
		for state in ["normal", "disabled"]:
			button.add_theme_stylebox_override(state, idle)
		for state in ["hover", "focus", "pressed"]:
			button.add_theme_stylebox_override(state, selected)
		for state in ["font_color", "font_hover_color", "font_focus_color", "font_pressed_color"]:
			button.add_theme_color_override(state, PAPER)
		button.add_theme_color_override("font_disabled_color", Color("b9aaa9"))
	_cancel.hide()
	_lobby_message = _wrap(_label(column, "", 14, PAPER))
	_lobby_message.max_lines_visible = 2
	_lobby_personnel = _screen()
	_lobby_personnel.hide()
	var panel := _panel(_lobby_personnel)
	_place(panel, Vector2(0.12, 0.08), Vector2(0.88, 0.92), Vector4.ZERO)
	var wardrobe := _box(panel)
	_label(wardrobe, "Personnel File", 28)
	_lobby_editor = PersonnelEditor.new()
	_lobby_editor.size_flags_vertical = Control.SIZE_EXPAND_FILL
	wardrobe.add_child(_lobby_editor)
	_lobby_editor.build(false)
	_lobby_editor.changed.connect(func(choices: PackedByteArray) -> void: personnel_changed.emit(choices))
	_button(wardrobe, "Back to main menu", _close_lobby_personnel)


func _open_lobby_personnel() -> void:
	_lobby.hide()
	_lobby_personnel.show()
	_lobby_editor.focus_editor()
	lobby_personnel_opened.emit(true)


func _close_lobby_personnel() -> void:
	_lobby_personnel.hide()
	_lobby.show()
	_connect_buttons.back().grab_focus()
	lobby_personnel_opened.emit(false)


func set_personnel(choices: PackedByteArray, saved := true) -> void:
	for editor in [_lobby_editor, _personnel_editor]:
		editor.set_choices(choices)
		editor.set_save_status(saved)


func _input(event: InputEvent) -> void:
	if _lobby_personnel.is_visible_in_tree() and event.is_action_pressed("ui_cancel"):
		_close_lobby_personnel()
		get_viewport().set_input_as_handled()
		return
	var controller := using_controller
	if event is InputEventJoypadButton and event.pressed:
		controller = true
	elif event is InputEventJoypadMotion and absf(event.axis_value) > 0.5:
		controller = true
	elif (event is InputEventKey or event is InputEventMouseButton) and event.pressed:
		controller = false
	elif event is InputEventMouseMotion and event.relative.length() > 6.0:
		controller = false
	if controller != using_controller:
		using_controller = controller
		_refresh_bindings()


## Xbox names for controller inputs.
static func _xbox_name(event: InputEvent) -> String:
	if event is InputEventJoypadButton:
		match event.button_index:
			JOY_BUTTON_A: return "A"
			JOY_BUTTON_B: return "B"
			JOY_BUTTON_X: return "X"
			JOY_BUTTON_Y: return "Y"
			JOY_BUTTON_BACK: return "VIEW"
			JOY_BUTTON_START: return "MENU"
			JOY_BUTTON_GUIDE: return "XBOX"
			JOY_BUTTON_LEFT_STICK: return "LS"
			JOY_BUTTON_RIGHT_STICK: return "RS"
			JOY_BUTTON_LEFT_SHOULDER: return "LB"
			JOY_BUTTON_RIGHT_SHOULDER: return "RB"
			JOY_BUTTON_DPAD_UP: return "D-PAD UP"
			JOY_BUTTON_DPAD_DOWN: return "D-PAD DOWN"
			JOY_BUTTON_DPAD_LEFT: return "D-PAD LEFT"
			JOY_BUTTON_DPAD_RIGHT: return "D-PAD RIGHT"
			JOY_BUTTON_MISC1: return "SHARE"
		return "BUTTON %d" % event.button_index
	if event is InputEventJoypadMotion:
		match event.axis:
			JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y: return "LEFT STICK"
			JOY_AXIS_RIGHT_X, JOY_AXIS_RIGHT_Y: return "RIGHT STICK"
			JOY_AXIS_TRIGGER_LEFT: return "LT"
			JOY_AXIS_TRIGGER_RIGHT: return "RT"
		return "AXIS %d" % event.axis
	return ""


func _binding(action: String, fallback: String) -> String:
	if not InputMap.has_action(action):
		return fallback
	var events := InputMap.action_get_events(action)
	if using_controller:
		for event: InputEvent in events:
			if event is InputEventJoypadButton or event is InputEventJoypadMotion:
				return _xbox_name(event)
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
	_charge_binding = _binding("charged_throw", "RMB")
	var shove := _binding("shove", "F")
	var grab := _binding("interact", "E")
	var standings := _binding("scoreboard", "TAB")
	var movement := "/".join([_binding("move_forward", "W"), _binding("move_left", "A"), _binding("move_back", "S"), _binding("move_right", "D")])
	if using_controller and movement == "LEFT STICK/LEFT STICK/LEFT STICK/LEFT STICK":
		movement = "LEFT STICK"
	_lobby_controls.text = "%s move     %s jump     %s killstreak / shove" % [movement, _binding("jump", "SPACE"), shove]
	_hud_controls.text = "%s GRAB / DROP     %s KILLSTREAK / SHOVE     %s STANDINGS" % [grab, shove, standings]
	_board_controls.text = "%s / BACK TO WORK" % standings
	_weapon_hint.text = THROW_HINT % [_attack_binding, _charge_binding, WeaponCatalog.FULL_CHARGE_SECONDS]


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
	top.add_theme_stylebox_override("panel", _style(Color("302628df"), INK, 0))
	_place(top, Vector2(0.5, 0), Vector2(0.5, 0), Vector4(-80, 12, 80, 12))
	var top_column := _box(top)
	var numbers := _box(top_column, true)
	_clock = _label(numbers, "03:00", 22, PAPER)
	_clock.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_score = _label(numbers, "0 PTS", 14, Color("e3a482"))
	_phase = _label(top_column, "", 11, PAPER)
	_phase.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_room = _label(_hud, "", 14, PAPER)
	_room.add_theme_color_override("font_shadow_color", INK)
	_room.add_theme_constant_override("shadow_offset_x", 1)
	_room.add_theme_constant_override("shadow_offset_y", 1)
	_place(_room, Vector2.ZERO, Vector2.ZERO, Vector4(24, 24, 220, 64))
	_room.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	var personnel := _panel(_hud)
	personnel.add_theme_stylebox_override("panel", _style(Color("302628df"), INK, 0))
	_place(personnel, Vector2(0, 1), Vector2(0, 1), Vector4(22, -106, 198, -20))
	var personnel_column := _box(personnel)
	var health_row := _box(personnel_column, true)
	_health = _label(health_row, "100", 28, PAPER)
	var hp := _label(health_row, "HP", 13, PAPER)
	hp.size_flags_vertical = Control.SIZE_SHRINK_END
	_status = _label(health_row, "", 12, Color("e3a482"))
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_health_bar = _bar(personnel_column, 100)
	_poison_fill.bg_color = Color("65ad44")
	_status_strip = _label(personnel_column, "", 11, PAPER)
	_status_strip.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	var equipment := _panel(_hud)
	_place(equipment, Vector2(1, 1), Vector2(1, 1), Vector4(-262, -120, -22, -20))
	var equipment_column := _box(equipment)
	equipment_column.add_theme_constant_override("separation", 4)
	var held_row := _box(equipment_column, true)
	_diagram.custom_minimum_size = Vector2(66, 50)
	_diagram.mouse_filter = Control.MOUSE_FILTER_IGNORE
	held_row.add_child(_diagram)
	_weapon = _label(held_row, "Bare hands", 16, PAPER)
	equipment.add_theme_stylebox_override("panel", _style(Color("302628ed"), INK, 0))
	_weapon.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_weapon.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	var parts_row := _box(equipment_column, true)
	parts_row.add_theme_constant_override("separation", 4)
	_next_part = _label(parts_row, "", 14, PAPER)
	_next_part.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_next_part.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_ammo = _label(parts_row, "", 14, Color("e3a482"))
	_charge = _bar(equipment_column, 1)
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


func _build_reports() -> void:
	_results = _panel(_root)
	var column := _box(_results)
	_results_title = _label(column, "PERFORMANCE REVIEW", 30)
	_results_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_results_rows = _table(column)
	_awards = _wrap(_label(column, "", 14, ORANGE))
	_awards.custom_minimum_size.y = 42
	_countdown = _label(column, "", 13, MUTED)
	var actions := _box(column, true)
	_button(actions, "LEAVE", func() -> void: leave_requested.emit())
	_button(actions, "SETTINGS", func() -> void: settings_requested.emit())
	_scoreboard = _panel(_root)
	var board := _box(_scoreboard)
	_label(board, "Standings", 26)
	_scoreboard_rows = _table(board)
	_lobby_controls = _wrap(_label(board, "", 12, MUTED))
	_hud_controls = _wrap(_label(board, "", 12, MUTED))
	_weapon_hint = _wrap(_label(board, "", 12, MUTED))
	_board_controls = _label(board, "", 11, MUTED)


func _build_desktop() -> void:
	desk_hint = _label(_root, "", 17, Color.WHITE)
	desk_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	desk_hint.add_theme_constant_override("outline_size", 5)
	desk_hint.add_theme_color_override("font_outline_color", Color("241329"))
	_place(desk_hint, Vector2(0, 1), Vector2.ONE, Vector4(0, -53, 0, -16))
	desk_hint.hide()
	crt.size = Vector2i(900, 630)
	crt.disable_3d = true
	crt.handle_input_locally = true
	crt.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(crt)
	desktop = Control.new()
	desktop.theme = _root.theme
	crt.add_child(desktop)
	desktop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var sheet := _panel(desktop)
	sheet.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	sheet.add_theme_stylebox_override("panel", _flat(Color("ffffff"), 0))
	var column := _box(sheet)
	column.add_theme_constant_override("separation", 0)
	var chrome := _panel(column)
	chrome.add_theme_stylebox_override("panel", _flat(Color("2c102e"), 8))
	var bar := _box(chrome, true)
	_label(bar, "● ● ●", 16, Color("ecad91"))
	var title := _label(bar, "QuarterOS   /   Hostile HQ", 16, Color.WHITE)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_chat_tab = _button(bar, "Slacquer", _select_app.bind(true))
	_shop_tab = _button(bar, "Powerups", _select_app.bind(false))
	_personnel_tab = _button(bar, "Personnel File", _show_workstation_app.bind("personnel"))
	_vote_tab = _button(bar, "Map Vote", _show_workstation_app.bind("vote"))
	for tab: Button in [_chat_tab, _shop_tab, _personnel_tab, _vote_tab]:
		tab.toggle_mode = true
		tab.add_theme_stylebox_override("normal", _flat(Color("412341"), 7))
		tab.add_theme_stylebox_override("hover", _flat(Color("694368"), 7))
		tab.add_theme_stylebox_override("pressed", _flat(Color("754d75"), 7))
		tab.add_theme_stylebox_override("hover_pressed", _flat(Color("754d75"), 7))
		for state in ["font_color", "font_hover_color", "font_focus_color", "font_pressed_color", "font_hover_pressed_color"]:
			tab.add_theme_color_override(state, Color.WHITE)
	_desk_clock = _label(bar, "", 15, Color.WHITE)
	_build_supply_form(column)
	_personnel_editor = PersonnelEditor.new()
	_personnel_editor.hide()
	_personnel_editor.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(_personnel_editor)
	_personnel_editor.build(true)
	_personnel_editor.changed.connect(func(choices: PackedByteArray) -> void: personnel_changed.emit(choices))
	_build_map_vote(column)
	_chat = _box(column, true)
	_chat.add_theme_constant_override("separation", 0)
	_chat.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var ribbon := _panel(_chat)
	ribbon.add_theme_stylebox_override("panel", _flat(Color("28102c"), 7))
	var badges := _box(ribbon)
	for badge: Array in [["HQ", "12639a"], ["HR", "bc782b"]]:
		var tile := _panel(badges)
		tile.add_theme_stylebox_override("panel", _flat(Color(badge[1]), 5))
		_label(tile, badge[0], 16, Color.WHITE)
	var rail := _panel(_chat)
	rail.add_theme_stylebox_override("panel", _flat(Color("421640"), 10))
	rail.custom_minimum_size.x = 156
	var channels := _box(rail)
	_label(channels, "Hostile HQ  ⌄", 19, Color.WHITE)
	_presence = _label(channels, "", 14, Color("a5ddbe"))
	_presence.clip_text = true
	channels.add_child(HSeparator.new())
	_label(channels, "⌄  Channels", 15, Color("e0cddd"))
	var active := _panel(channels)
	active.add_theme_stylebox_override("panel", _flat(Color("10679d"), 6))
	_label(active, "#  general", 16, Color.WHITE)
	var paper := _panel(_chat)
	paper.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	paper.add_theme_stylebox_override("panel", _flat(Color.WHITE, 12))
	var channel := _box(paper)
	var header := _box(channel, true)
	var channel_name := _label(header, "#general", 24, INK)
	channel_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var details_toggle := _button(header, "ⓘ  Details", func() -> void: _details.visible = not _details.visible)
	details_toggle.size_flags_horizontal = Control.SIZE_SHRINK_END
	details_toggle.add_theme_stylebox_override("normal", _flat(Color("f3f3f4"), 7))
	_wrap(_label(channel, "Company-wide  •  This meeting could have been a message.", 14, MUTED))
	channel.add_child(HSeparator.new())
	_transcript = RichTextLabel.new()
	_transcript.scroll_following = true
	_transcript.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_transcript.add_theme_color_override("default_color", INK)
	channel.add_child(_transcript)
	var compose := _box(channel, true)
	_composer = LineEdit.new()
	_composer.placeholder_text = "Message #general"
	_composer.max_length = 240
	_composer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	compose.add_child(_composer)
	_composer.text_submitted.connect(_submit_message)
	var send := _button(compose, "Send", func() -> void: _submit_message(_composer.text))
	send.size_flags_horizontal = Control.SIZE_SHRINK_END
	send.add_theme_stylebox_override("normal", _flat(Color("247557"), 9))
	send.add_theme_color_override("font_color", Color.WHITE)
	_details = _panel(_chat)
	_details.custom_minimum_size.x = 155
	_details.add_theme_stylebox_override("panel", _flat(Color("f4f4f5"), 9))
	var detail_col := _box(_details)
	_label(detail_col, "Details", 20)
	_label(detail_col, "#general", 15, MUTED)
	detail_col.add_child(HSeparator.new())
	_label(detail_col, "About", 17)
	_wrap(_label(detail_col, "Topic\nMandatory voluntary conversation.", 14, MUTED))
	detail_col.add_child(HSeparator.new())
	_label(detail_col, "Clocked in", 17)
	_members = _wrap(_label(detail_col, "", 13, MUTED))
	desktop.hide()


func _supply_rule(parent: Control) -> void:
	var line := ColorRect.new()
	line.color = Color("c8c9bc")
	line.custom_minimum_size.y = 1
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(line)


func _build_supply_form(parent: Control) -> void:
	_shop = _panel(parent)
	_shop.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_shop.add_theme_stylebox_override("panel", _flat(Color("f6f5ed"), 28))
	var page := _box(_shop)
	page.add_theme_constant_override("separation", 6)
	_label(page, "PROCUREMENT     /     EQUIPMENT REQUISITION", 14, SUPPLY_GREEN)
	var header := _box(page, true)
	_label(header, "Office Supply", 32).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_balance = _label(header, "", 20, SUPPLY_GREEN)
	_supply_rule(page)
	for kind: String in LoadoutRules.locker_kinds():
		var row := _box(page, true)
		row.size_flags_vertical = Control.SIZE_EXPAND_FILL
		var item := _label(row, kind.to_upper(), 15, MUTED)
		item.custom_minimum_size.x = 90
		var info := _box(row)
		info.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info.add_theme_constant_override("separation", 2)
		_label(info, LoadoutRules.alt_name(kind), 21)
		_wrap(_label(info, LoadoutRules.summary(kind), 16, MUTED))
		var button := _button(row, "", func() -> void: purchase_requested.emit(kind, kind not in _owned))
		button.custom_minimum_size = Vector2(202, 38)
		button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		button.size_flags_horizontal = Control.SIZE_SHRINK_END
		button.add_theme_stylebox_override("normal", _style(Color("e8eee6"), Color("9eafa1")))
		button.add_theme_stylebox_override("hover", _style(Color("d6e3d8"), SUPPLY_GREEN))
		button.add_theme_stylebox_override("focus", _style(Color.TRANSPARENT, SUPPLY_GREEN, 2))
		button.add_theme_stylebox_override("disabled", _flat(Color("eae9df"), 7))
		button.add_theme_color_override("font_color", SUPPLY_GREEN)
		_buy_buttons[kind] = button
		_supply_rule(page)
	_label(page, "Issued for this round only. Refunds close at the start of the shift.", 15, MUTED)


func _flat(color: Color, margin: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		style.set_content_margin(side, margin)
	return style


func update_members(employee: String, names: PackedStringArray) -> void:
	_presence.text = "●  " + employee
	_members.text = "\n".join(names)


func focus_app() -> void:
	if _chat.visible:
		_composer.grab_focus()
	elif _personnel_editor.visible:
		_personnel_tab.grab_focus()
	elif _vote_panel.visible:
		_vote_tab.grab_focus()
	else:
		_shop_tab.grab_focus()


func _submit_message(text: String) -> void:
	if not text.strip_edges().is_empty():
		chat_requested.emit(text)
		_composer.clear()
	_composer.grab_focus()


func _select_app(chat: bool) -> void:
	_show_workstation_app("chat" if chat else "shop")


func _show_workstation_app(app: String) -> void:
	_chat.visible = app == "chat"
	_shop.visible = app == "shop"
	_personnel_editor.visible = app == "personnel"
	_vote_panel.visible = app == "vote"
	_chat_tab.set_pressed_no_signal(_chat.visible)
	_shop_tab.set_pressed_no_signal(_shop.visible)
	_personnel_tab.set_pressed_no_signal(_personnel_editor.visible)
	_vote_tab.set_pressed_no_signal(_vote_panel.visible)
	if _chat.visible:
		_unread = 0
		_chat_tab.text = "Slacquer"
		_composer.grab_focus()


func _build_map_vote(parent: Control) -> void:
	_vote_panel = _panel(parent)
	_vote_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var column := _box(_vote_panel)
	_label(column, "Next Quarter / Map Vote", 26)
	_wrap(_label(column, "Optional. Click your selection again to retract it. No votes means a random map.", 16, MUTED))
	for option: String in ArenaBallot.MAPS.keys() + ArenaBallot.SPECIAL.keys():
		_vote_buttons[option] = _button(column, "", func() -> void: map_vote_requested.emit(option))
	_vote_status = _label(column, "", 16, MUTED)


func update_map_vote(current: String, counts: Dictionary, selection: String) -> void:
	for option: String in _vote_buttons:
		var title: String = ArenaBallot.MAPS[option] if ArenaBallot.MAPS.has(option) else ArenaBallot.SPECIAL[option]
		if option == "stay":
			title += " · " + ArenaBallot.MAPS[current]
		var button: Button = _vote_buttons[option]
		button.visible = option != current
		button.text = "%s%s   ·   %d" % ["✓ " if option == selection else "", title, counts.get(option, 0)]
	_vote_status.text = "No vote selected" if selection.is_empty() else "Vote counted for the next round"


func update_desktop(seconds: float, owned: PackedStringArray, history: Array, quarter: int) -> void:
	if not desktop.visible or _desk_round != quarter:
		_desk_round = quarter
		desktop.show()
		_hud.hide()
		_feed.hide()
		crt.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		desk_hint.show()
		_select_app(true)
		_details.show()
		_composer.clear()
		_messages.clear()
		_transcript.text = ""
		_draw_chat()
		_unread = 0
		_chat_tab.text = "Slacquer"
		for entry: Dictionary in history:
			if entry.round == quarter:
				receive_message(entry)
		crt.gui_release_focus()
	_desk_clock.text = "Morning Brief · %02ds" % maxi(0, ceili(seconds))
	_owned = owned
	var balance := LoadoutRules.DESK_CREDITS - owned.size()
	_balance.text = "Balance: %d %s" % [balance, "credit" if balance == 1 else "credits"]
	for kind: String in _buy_buttons:
		var button: Button = _buy_buttons[kind]
		button.text = "✓ Purchased · Refund" if kind in owned else "Buy · 1 credit"
		button.disabled = kind not in owned and owned.size() >= LoadoutRules.DESK_CREDITS


func receive_message(entry: Dictionary) -> void:
	if not desktop.visible:
		return
	_messages.append(entry)
	if _messages.size() > 40:
		_messages.remove_at(0)
	_draw_chat()
	if not _chat.visible:
		_unread += 1
		_chat_tab.text = "Slacquer  (%d)" % _unread


func _draw_chat() -> void:
	_transcript.clear()
	_transcript.push_bold()
	_transcript.add_text("Welcome to #general\n")
	_transcript.pop()
	_transcript.add_text("Your quarter starts here. Say hi to the next cubicle.\n\n")
	for entry: Dictionary in _messages:
		var sender := str(entry.sender)
		_transcript.push_bgcolor(Color.from_hsv(posmod(sender.hash(), 360) / 360.0, 0.65, 0.53))
		_transcript.push_color(Color.WHITE)
		_transcript.add_text(" " + sender.left(2).to_upper() + " ")
		_transcript.pop()
		_transcript.pop()
		_transcript.push_bold()
		_transcript.add_text("  " + sender)
		_transcript.pop()
		_transcript.push_color(MUTED)
		_transcript.add_text("   " + str(entry.stamp))
		_transcript.pop()
		_transcript.add_text("\n" + str(entry.text) + "\n\n")


func close_desktop() -> void:
	if desktop.visible:
		crt.render_target_update_mode = SubViewport.UPDATE_DISABLED
		desk_hint.hide()
		desktop.hide()
		_composer.clear()
		_hud.show()
		_feed.show()


func _table(parent: Node) -> VBoxContainer:
	var scroll := ScrollContainer.new()
	scroll.mouse_filter = Control.MOUSE_FILTER_PASS
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	parent.add_child(scroll)
	# Header and body share the scrollbar gutter, keeping numeric columns aligned.
	var content := _box(scroll)
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_table_row(content, ["#", "EMPLOYEE", "SCORE", "DEATHS"], true)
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
			ordered.append({"name": str(entry.get("name", "Employee")), "score": int(entry.get("score", 0)), "deaths": int(entry.get("deaths", 0))})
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
		_table_row(rows, [index + 1, entry.name, entry.score, entry.deaths], false, index == 0)


func _resize() -> void:
	var viewport_size := _root.size
	var compact := viewport_size.x < 1000 or viewport_size.y < 680
	var width := minf(viewport_size.x, clampf(viewport_size.x * 0.38, 310, 590))
	var inset := 22.0 if compact else 38.0
	_place(_title_back, Vector2.ZERO, Vector2(0,1), Vector4(0,0,width,0))
	_title.custom_minimum_size.y = (width-2*inset)*0.32
	_place(_lobby_sheet, Vector2(0,0.5), Vector2(0,0.5), Vector4(inset,-(width*0.16+87),width-inset,0))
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
	close_desktop()
	if _lobby_personnel.visible:
		lobby_personnel_opened.emit(false)
	_lobby_personnel.hide()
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
	_lobby_message.visible = not message.is_empty()
	_connect_buttons[0].grab_focus.call_deferred()


func set_connecting(connecting: bool) -> void:
	for button: Button in _connect_buttons:
		button.disabled = connecting
	name_input.editable = not connecting
	_cancel.visible = connecting
	_lobby_message.text = "Connecting…" if connecting else ""
	_lobby_message.visible = connecting
	if connecting and _lobby.is_visible_in_tree():
		_cancel.grab_focus()


func show_match() -> void:
	_refresh_bindings()
	set_connecting(false)
	_lobby.hide()
	if _lobby_personnel.visible:
		lobby_personnel_opened.emit(false)
	_lobby_personnel.hide()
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
	if _phase.text == "SETUP":
		_phase.text = "MORNING BRIEF"
	_phase.visible = _phase.text not in ["RUNNING", "ON THE CLOCK"]
	_room.text = str(state.get("room", "OFFICE FLOOR")).to_upper()
	_health.text = str(health)
	_health_bar.value = health
	var poisoned := alive and bool(state.get("poisoned", false))
	if poisoned and not _health_bar.has_theme_stylebox_override("fill"):
		_health_bar.add_theme_stylebox_override("fill", _poison_fill)
	elif not poisoned and _health_bar.has_theme_stylebox_override("fill"):
		_health_bar.remove_theme_stylebox_override("fill")
	_status.text = "OFFLINE" if not alive else ("POISONED" if poisoned else ("PROTECTED" if protected else ("CRITICAL" if health <= 25 else "ACTIVE")))
	_status.visible = _status.text != "ACTIVE"
	_diagram.update_parts(state.get("kind", ""), state.get("parts", PackedStringArray()))
	_diagram.visible = not _diagram.kind.is_empty()
	_weapon.text = str(state.get("weapon", "Bare hands")).capitalize()
	var parts := maxi(0, int(state.get("ammo", 0)))
	var next_part := str(state.get("next_part", "")).strip_edges()
	_next_part.text = "Next: " + next_part if parts > 0 else ""
	_ammo.text = "%d left" % parts if parts > 0 else ""
	_charge.value = charge
	_charge.visible = charge > 0.0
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
	_status_strip.text = " / ".join(status)
	_status_strip.visible = alive and not status.is_empty()
	_heavy_cue.visible = alive and charge >= 1.0
	_weapon_hint.text = "READY: POWER THROW\nRELEASE ONE PART" if charge >= 1.0 else THROW_HINT % [_attack_binding, _charge_binding, WeaponCatalog.FULL_CHARGE_SECONDS]
	var gusts := int(state.get("gusts_left", -1))
	if gusts >= 0:
		_next_part.text = ""
		_ammo.text = "%d %s left" % [gusts, "gust" if gusts == 1 else "gusts"]
		_weapon_hint.text = "HOLD %s / BLOW INTO OBSTACLES" % _attack_binding if gusts > 0 else "BLOWER EMPTY"
	var pilot_status := str(state.get("pilot_status", ""))
	if state.get("phase") == "setup":
		_weapon_hint.text = "Grab an object when the doors open."
	if not pilot_status.is_empty():
		_weapon.text = "Gunship"
		_next_part.text = pilot_status
		_weapon_hint.text = "MOVE TO FLY / LOOK TO AIM"
		_status_strip.hide()
		var reload := clampf(float(state.get("missile_reload", 0.0)), 0.0, 1.0)
		_charge.value = 1.0 - reload
		_charge.visible = reload > 0.0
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


func place_prompt(point: Vector2) -> void:
	var w := minf(280, _root.size.x-32)
	var x := clampf(point.x-w*0.5, 16, _root.size.x-w-16)
	var y := clampf(point.y+16, 84, _root.size.y-160)
	_place(_prompt, Vector2.ZERO, Vector2.ZERO, Vector4(x,y,x+w,y+46))


func show_results(entries: Array, headline: String, countdown: float) -> void:
	_lobby.hide()
	_hud.hide()
	_scoreboard.hide()
	_feed.hide()
	var entering := not _results.visible
	_results.show()
	if entering:
		var actions := _results.find_children("*", "Button", true, false)
		if not actions.is_empty():
			actions.back().grab_focus()
	_results_title.text = headline
	_countdown.text = "Next round in %ds" % maxi(0, ceili(countdown)) if countdown >= 0.0 else "Waiting for the next round"
	var ordered := _ordered_entries(entries)
	var signature := JSON.stringify(ordered)
	if signature == _results_signature:
		return
	_results_signature = signature
	_fill_rows(_results_rows, ordered)
	_awards.text = ""
	if not ordered.is_empty():
		_awards.text = "EMPLOYEE OF THE SHIFT / %s" % str(ordered[0].name).left(24)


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
