class_name SessionMenu
extends CanvasLayer
## Local-only overlay. Never pauses the tree or changes multiplayer ownership.
## Main calls set_match_active(); gameplay consumers read the session_menu group.

signal leave_requested
signal open_changed(open: bool)
signal settings_changed

const SETTINGS_PATH := "user://session_settings.cfg"
const PAPER := Color("f4ecd9")
const INK := Color("173c43")
const ORANGE := Color("bb431d")
const RULE := Color("c9c3af")
const CONTROL_DEFAULTS := {
	"move_forward": ["axis", JOY_AXIS_LEFT_Y, -1.0],
	"move_back": ["axis", JOY_AXIS_LEFT_Y, 1.0],
	"move_left": ["axis", JOY_AXIS_LEFT_X, -1.0],
	"move_right": ["axis", JOY_AXIS_LEFT_X, 1.0],
	"jump": ["joy", JOY_BUTTON_A], "sprint": ["joy", JOY_BUTTON_LEFT_STICK],
	"interact": ["joy", JOY_BUTTON_X], "slide": ["joy", JOY_BUTTON_B],
	"shove": ["joy", JOY_BUTTON_RIGHT_SHOULDER], "scoreboard": ["joy", JOY_BUTTON_BACK],
	"attack": ["axis", JOY_AXIS_TRIGGER_RIGHT, 1.0],
	"counter": ["axis", JOY_AXIS_TRIGGER_LEFT, 1.0],
}
const NUMERIC_SETTINGS := {
	"mouse_sensitivity": [0.0005, 0.01, 0.0025],
	"fov": [60.0, 110.0, 78.0],
	"master_volume": [0.0, 1.0, 1.0],
	"sfx_volume": [0.0, 1.0, 0.794328],
	"ambience_volume": [0.0, 1.0, 0.398107],
}

var is_open: bool = false
var match_active: bool = false
var mouse_sensitivity: float = 0.0025
var fov: float = 78.0
var master_volume: float = 1.0
var sfx_volume: float = 0.794328
var ambience_volume: float = 0.398107
var reduced_motion: bool = false
var reduced_flashes: bool = false
## Main implements the sprint latch using this preference (or settings.toggle_sprint).
var toggle_sprint: bool = false
## Set before add_child() when the lobby already has its own settings button.
var hide_lobby_shortcut: bool = false:
	set(value):
		hide_lobby_shortcut = value
		if is_instance_valid(_lobby_button):
			_lobby_button.visible = not value and not match_active and not is_open
var player_name: String = "Player"
var server_address: String = "127.0.0.1"
## A snapshot for consumers; change preferences through the UI/remember_connection.
var settings: Dictionary:
	get:
		return {
			"mouse_sensitivity": mouse_sensitivity, "fov": fov,
			"master_volume": master_volume, "sfx_volume": sfx_volume,
			"ambience_volume": ambience_volume, "reduced_motion": reduced_motion,
			"reduced_flashes": reduced_flashes, "player_name": player_name,
			"server_address": server_address, "toggle_sprint": toggle_sprint,
		}

var _root: Control
var _panel: PanelContainer
var _home: VBoxContainer
var _settings: VBoxContainer
var _resume: Button
var _leave: Button
var _lobby_button: Button
var _back: Button
var _status: Label
var _save_timer: Timer
var _previous_focus: Control
var _name_edit: LineEdit
var _address_edit: LineEdit
var _default_bindings: Dictionary = {}
var _binding_buttons: Dictionary = {}
var _capture_action: String = ""
var _capture_controller: bool = false
var _binding_prompt: Label


func _ready() -> void:
	layer = 100
	get_window().min_size = Vector2i(800, 600)
	add_to_group("session_menu")
	_initialize_bindings()
	_load_settings()
	_apply_audio()
	_save_timer = Timer.new()
	_save_timer.one_shot = true
	_save_timer.wait_time = 0.35
	_save_timer.timeout.connect(save_settings)
	add_child(_save_timer)
	_build_ui()
	get_viewport().size_changed.connect(_resize)
	get_window().focus_exited.connect(_on_focus_lost)
	_resize()


func set_match_active(active: bool) -> void:
	match_active = active
	_lobby_button.visible = not hide_lobby_shortcut and not active and not is_open
	_resume.text = "RESUME" if active else "BACK TO LOBBY"
	_leave.visible = active
	if not active:
		close_menu()
	elif DisplayServer.get_name() != "headless" and not get_window().has_focus():
		open_menu()
	elif is_open:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func open_menu(show_settings: bool = false) -> void:
	if not is_open:
		_previous_focus = get_viewport().gui_get_focus_owner()
		is_open = true
		_root.show()
		_lobby_button.hide()
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		open_changed.emit(true)
	_show_settings(show_settings)


func close_menu() -> void:
	_cancel_binding()
	if not is_open:
		return
	save_settings()
	is_open = false
	_root.hide()
	_lobby_button.visible = not hide_lobby_shortcut and not match_active
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if match_active and get_window().has_focus() else Input.MOUSE_MODE_VISIBLE
	if not match_active and is_instance_valid(_previous_focus) and _previous_focus.is_visible_in_tree():
		_previous_focus.grab_focus()
	open_changed.emit(false)


func _input(event: InputEvent) -> void:
	if not _capture_action.is_empty():
		get_viewport().set_input_as_handled()
		if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
			_cancel_binding()
			return
		if event.is_echo():
			return
		var binding: InputEvent
		if not _capture_controller and event is InputEventKey and event.pressed:
			binding = _decode_binding({"type": "key", "code": int(event.physical_keycode)})
		elif not _capture_controller and event is InputEventMouseButton and event.pressed:
			binding = _decode_binding({"type": "mouse", "code": int(event.button_index)})
		elif _capture_controller and event is InputEventJoypadButton and event.pressed:
			binding = _decode_binding({"type": "joy", "code": int(event.button_index)})
		elif _capture_controller and event is InputEventJoypadMotion and absf(event.axis_value) > 0.75:
			binding = _decode_binding({"type": "axis", "code": int(event.axis), "value": signf(event.axis_value)})
		if binding:
			for action: String in _default_bindings:
				if action == _capture_action:
					continue
				for existing: InputEvent in InputMap.action_get_events(action):
					if existing.is_match(binding):
						_binding_prompt.text = "Already bound to %s. Choose another input; Escape cancels." % action.capitalize()
						_binding_buttons[_capture_action][int(_capture_controller)].text = "Used by %s. Retry / Esc cancels" % action.capitalize()
						return
			for existing: InputEvent in InputMap.action_get_events(_capture_action):
				if _is_controller(existing) == _capture_controller:
					InputMap.action_erase_event(_capture_action, existing)
			InputMap.action_add_event(_capture_action, binding)
			_cancel_binding()
			_refresh_bindings()
			_changed()
		return
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		if event.is_echo():
			return
		if is_open:
			close_menu()
		else:
			open_menu(not match_active)


func _unhandled_input(_event: InputEvent) -> void:
	# Let GUI controls receive typing/navigation first, then swallow gameplay input.
	if is_open:
		get_viewport().set_input_as_handled()


func _on_focus_lost() -> void:
	_cancel_binding()
	if DisplayServer.get_name() != "headless" and match_active and not is_open:
		open_menu()


func remember_connection(nickname: String, address: String) -> void:
	player_name = nickname.strip_edges().left(18)
	if player_name.is_empty():
		player_name = "Player"
	server_address = address.strip_edges().left(255)
	if server_address.is_empty():
		server_address = "127.0.0.1"
	_name_edit.text = player_name
	_address_edit.text = server_address
	_changed()


func save_settings() -> void:
	_save_timer.stop()
	if player_name.is_empty():
		player_name = "Player"
	if server_address.is_empty():
		server_address = "127.0.0.1"
	var config := ConfigFile.new()
	for key: String in NUMERIC_SETTINGS:
		config.set_value("settings", key, get(key))
	for key: String in ["reduced_motion", "reduced_flashes", "toggle_sprint", "player_name", "server_address"]:
		config.set_value("settings", key, get(key))
	for action: String in _default_bindings:
		var events: Array = []
		for event: InputEvent in InputMap.action_get_events(action):
			var fields := _encode_binding(event)
			if not fields.is_empty():
				events.append(fields)
		config.set_value("bindings", action, events)
	var error := config.save(SETTINGS_PATH)
	_status.text = "Saved locally. Changes apply immediately." if error == OK else "Could not save settings (%s). Check user data permissions." % error_string(error)
	if error != OK:
		push_warning(_status.text)


func _load_settings() -> void:
	var config := ConfigFile.new()
	if config.load(SETTINGS_PATH) != OK:
		return
	for key: String in NUMERIC_SETTINGS:
		var bounds: Array = NUMERIC_SETTINGS[key]
		var value: Variant = config.get_value("settings", key, bounds[2])
		if (value is float or value is int) and is_finite(float(value)):
			set(key, clampf(float(value), float(bounds[0]), float(bounds[1])))
	for key: String in ["reduced_motion", "reduced_flashes", "toggle_sprint"]:
		var value: Variant = config.get_value("settings", key, false)
		if value is bool:
			set(key, value)
	for key: String in ["player_name", "server_address"]:
		var value: Variant = config.get_value("settings", key, get(key))
		if value is String and not value.strip_edges().is_empty():
			set(key, value.strip_edges().left(18 if key == "player_name" else 255))
	for action: String in _default_bindings:
		var fields: Variant = config.get_value("bindings", action, [])
		if not fields is Array or fields.is_empty() or fields.size() > 32:
			continue
		var events: Array[InputEvent] = []
		for entry: Variant in fields:
			var event := _decode_binding(entry)
			if not event:
				events.clear()
				break
			events.append(event)
		if not events.is_empty():
			InputMap.action_erase_events(action)
			for event: InputEvent in events:
				InputMap.action_add_event(action, event)


func _initialize_bindings() -> void:
	# Main registers its physical keys first. Never create remake-only actions in the old game.
	for action: String in CONTROL_DEFAULTS:
		if not InputMap.has_action(action):
			continue
		var has_controller := false
		for event: InputEvent in InputMap.action_get_events(action):
			has_controller = has_controller or _is_controller(event)
		if not has_controller:
			var data: Array = CONTROL_DEFAULTS[action]
			InputMap.action_add_event(action, _decode_binding({"type": data[0], "code": data[1], "value": data[2] if data.size() > 2 else 0.0}))
		_default_bindings[action] = InputMap.action_get_events(action).duplicate(true)


func _is_controller(event: InputEvent) -> bool:
	return event is InputEventJoypadButton or event is InputEventJoypadMotion


func _encode_binding(event: InputEvent) -> Dictionary:
	if event is InputEventKey:
		return {"type": "key" if event.physical_keycode else "logical_key", "code": int(event.physical_keycode if event.physical_keycode else event.keycode)}
	if event is InputEventMouseButton:
		return {"type": "mouse", "code": int(event.button_index)}
	if event is InputEventJoypadButton:
		return {"type": "joy", "code": int(event.button_index)}
	if event is InputEventJoypadMotion:
		return {"type": "axis", "code": int(event.axis), "value": signf(event.axis_value)}
	return {}


func _decode_binding(fields: Variant) -> InputEvent:
	# Only primitive, bounded fields are accepted, never serialized objects/resources.
	if not fields is Dictionary or not fields.get("type") is String or not fields.get("code") is int:
		return null
	var code: int = fields.code
	match fields.type:
		"key", "logical_key":
			if code <= 0 or code == KEY_ESCAPE or (code > 0x10ffff and (code < KEY_SPECIAL or code > KEY_LAUNCHF)):
				return null
			var event := InputEventKey.new()
			if fields.type == "key":
				event.physical_keycode = code
			else:
				event.keycode = code
			return event
		"mouse":
			if code < MOUSE_BUTTON_LEFT or code > MOUSE_BUTTON_XBUTTON2:
				return null
			var event := InputEventMouseButton.new()
			event.button_index = code
			return event
		"joy":
			if code < 0 or code >= JOY_BUTTON_MAX:
				return null
			var event := InputEventJoypadButton.new()
			event.device = -1
			event.button_index = code
			return event
		"axis":
			var value: Variant = fields.get("value")
			if code < 0 or code >= JOY_AXIS_MAX or not (value is float or value is int):
				return null
			if not is_finite(float(value)) or absf(float(value)) != 1.0:
				return null
			var event := InputEventJoypadMotion.new()
			event.device = -1
			event.axis = code
			event.axis_value = float(value)
			return event
	return null


func _begin_binding(action: String, controller: bool) -> void:
	_capture_action = action
	_capture_controller = controller
	_binding_prompt.text = "%s: press %s. Escape cancels." % [action.capitalize(), "a controller button or move an axis" if controller else "a key or mouse button"]
	_binding_buttons[action][int(controller)].text = "Press pad button / axis; Esc cancels" if controller else "Press key / mouse button; Esc cancels"


func _cancel_binding() -> void:
	_capture_action = ""
	_refresh_bindings()
	if is_instance_valid(_binding_prompt):
		_binding_prompt.text = "Select a binding to replace it. Escape cancels capture. Conflicts are rejected."


func _refresh_bindings() -> void:
	for action: String in _binding_buttons:
		for slot in 2:
			var names := PackedStringArray()
			for event: InputEvent in InputMap.action_get_events(action):
				if _is_controller(event) == (slot == 1):
					names.append(event.as_text())
			var button: Button = _binding_buttons[action][slot]
			button.text = ("Pad: " if slot == 1 else "Key: ") + (", ".join(names) if not names.is_empty() else "Unbound")


func restore_default_bindings() -> void:
	_cancel_binding()
	for action: String in _default_bindings:
		InputMap.action_erase_events(action)
		for event: InputEvent in _default_bindings[action]:
			InputMap.action_add_event(action, event.duplicate())
	_refresh_bindings()
	_changed()


func _apply_audio() -> void:
	for bus: String in ["Master", "SFX", "Ambience"]:
		var index := AudioServer.get_bus_index(bus)
		if index < 0:
			continue
		var volume: float = get(bus.to_lower() + "_volume")
		AudioServer.set_bus_volume_db(index, linear_to_db(maxf(volume, 0.0001)))
		AudioServer.set_bus_mute(index, volume <= 0.0)


func _changed() -> void:
	_apply_audio()
	_status.text = "Saving..."
	_save_timer.start()
	settings_changed.emit()


func _build_ui() -> void:
	_root = Control.new()
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.theme = _make_theme()
	add_child(_root)
	var shade := ColorRect.new()
	shade.color = Color(INK, 0.78)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.add_child(shade)
	_panel = PanelContainer.new()
	_root.add_child(_panel)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	_panel.add_child(scroll)
	var content := VBoxContainer.new()
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", 14)
	scroll.add_child(content)
	var title := _label(content, "PERSONNEL SERVICES", 26)
	title.add_theme_color_override("font_color", ORANGE)
	_label(content, "Local preferences / session controls", 16)
	_home = VBoxContainer.new()
	_home.add_theme_constant_override("separation", 12)
	content.add_child(_home)
	_resume = _button(_home, "BACK TO LOBBY", close_menu)
	_button(_home, "SETTINGS", _show_settings.bind(true))
	_leave = _button(_home, "LEAVE SESSION", _request_leave)
	_leave.hide()
	_button(_home, "QUIT TO DESKTOP", _quit)
	_label(_home, "The office keeps running while this menu is open.\nLeaving as host disconnects everyone.", 16)
	_settings = VBoxContainer.new()
	_settings.add_theme_constant_override("separation", 10)
	content.add_child(_settings)
	_slider("Mouse sensitivity", "mouse_sensitivity", 0.0001)
	_slider("Field of view", "fov", 1.0)
	_slider("Master volume", "master_volume", 0.01)
	_slider("SFX volume", "sfx_volume", 0.01)
	_slider("Ambience volume", "ambience_volume", 0.01)
	for key: String in ["reduced_motion", "reduced_flashes", "toggle_sprint"]:
		var toggle := CheckButton.new()
		toggle.text = key.capitalize()
		toggle.button_pressed = get(key)
		toggle.custom_minimum_size.y = 44
		_settings.add_child(toggle)
		toggle.toggled.connect(func(value: bool) -> void:
			set(key, value)
			_changed()
		)
	_label(_settings, "Connection defaults (used on your next join)", 16)
	_name_edit = _text_field("Player name", player_name, 18)
	_address_edit = _text_field("Server address", server_address, 255)
	_name_edit.text_changed.connect(func(_value: String) -> void:
		player_name = _name_edit.text.strip_edges()
		_changed()
	)
	_address_edit.text_changed.connect(func(_value: String) -> void:
		server_address = _address_edit.text.strip_edges()
		_changed()
	)
	if not _default_bindings.is_empty():
		_label(_settings, "CONTROLS", 20)
		_binding_prompt = _label(_settings, "", 16)
		_cancel_binding()
		for action: String in _default_bindings:
			_label(_settings, action.capitalize(), 16)
			var keys := _button(_settings, "", _begin_binding.bind(action, false))
			var pad := _button(_settings, "", _begin_binding.bind(action, true))
			for button: Button in [keys, pad]:
				button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			_binding_buttons[action] = [keys, pad]
		_refresh_bindings()
		_button(_settings, "RESTORE DEFAULT CONTROLS", restore_default_bindings)
	_back = _button(_settings, "BACK", _show_settings.bind(false))
	_status = _label(content, "Settings are stored on this device.", 14)
	_lobby_button = Button.new()
	_lobby_button.text = "SETTINGS"
	_lobby_button.theme = _root.theme
	_lobby_button.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_lobby_button.offset_left = -172
	_lobby_button.offset_right = -16
	_lobby_button.offset_top = 16
	_lobby_button.offset_bottom = 64
	_lobby_button.pressed.connect(open_menu.bind(true))
	add_child(_lobby_button)
	_lobby_button.visible = not hide_lobby_shortcut
	_root.hide()


func _slider(caption: String, key: String, step: float) -> void:
	var value_label := _label(_settings, "", 16)
	var slider := HSlider.new()
	var bounds: Array = NUMERIC_SETTINGS[key]
	slider.min_value = float(bounds[0])
	slider.max_value = float(bounds[1])
	slider.step = step
	slider.value = get(key)
	slider.custom_minimum_size.y = 32
	_settings.add_child(slider)
	var update_label := func(value: float) -> void:
		var display := "%.4f" % value if key == "mouse_sensitivity" else "%.0f degrees" % value if key == "fov" else "%.0f%%" % (value * 100.0)
		value_label.text = "%s: %s" % [caption, display]
	update_label.call(slider.value)
	slider.value_changed.connect(func(value: float) -> void:
		set(key, value)
		update_label.call(value)
		_changed()
	)


func _text_field(caption: String, value: String, length: int) -> LineEdit:
	_label(_settings, caption, 16)
	var edit := LineEdit.new()
	edit.text = value
	edit.max_length = length
	edit.custom_minimum_size.y = 44
	_settings.add_child(edit)
	return edit


func _label(parent: Node, text: String, font_size: int) -> Label:
	var label := Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", font_size)
	parent.add_child(label)
	return label


func _button(parent: Node, text: String, callback: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size.y = 48
	button.pressed.connect(callback)
	parent.add_child(button)
	return button


func _show_settings(enabled: bool) -> void:
	_cancel_binding()
	_home.visible = not enabled
	_settings.visible = enabled
	if enabled:
		(_settings.get_child(1) as Control).grab_focus()
	else:
		_resume.grab_focus()


func _request_leave() -> void:
	save_settings()
	# Main owns disconnect/cleanup. Keep the overlay open until it completes.
	leave_requested.emit()


func _quit() -> void:
	save_settings()
	get_tree().quit()


func _resize() -> void:
	var viewport_size := get_viewport().get_visible_rect().size
	_panel.position = Vector2(maxf(16.0, (viewport_size.x - 560.0) * 0.5), 24.0)
	_panel.size = Vector2(minf(560.0, viewport_size.x - 32.0), viewport_size.y - 48.0)


func _make_theme() -> Theme:
	var theme := Theme.new()
	theme.default_font_size = 18
	theme.set_color("font_color", "Label", INK)
	theme.set_color("font_placeholder_color", "LineEdit", Color("53696a"))
	theme.set_color("caret_color", "LineEdit", ORANGE)
	theme.set_color("selection_color", "LineEdit", Color("dbcfaa"))
	theme.set_color("font_selected_color", "LineEdit", INK)
	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color = PAPER
	panel_style.border_color = RULE
	panel_style.set_border_width_all(1)
	panel_style.content_margin_left = 24
	panel_style.content_margin_right = 24
	panel_style.content_margin_top = 20
	panel_style.content_margin_bottom = 20
	theme.set_stylebox("panel", "PanelContainer", panel_style)
	for type: String in ["Button", "LineEdit"]:
		for state: String in ["normal", "hover", "pressed", "focus"]:
			var style := StyleBoxFlat.new()
			style.bg_color = Color("fff9eb") if type == "LineEdit" else PAPER
			if state == "hover":
				style.bg_color = Color("e6ddc7")
			elif state == "pressed":
				style.bg_color = Color("d4c8aa")
			style.border_color = ORANGE if state == "focus" else INK
			style.set_border_width_all(2 if state == "focus" else 1)
			style.draw_center = state != "focus"
			style.content_margin_left = 12
			style.content_margin_right = 12
			theme.set_stylebox(state, type, style)
	for type: String in ["Button", "LineEdit", "CheckButton"]:
		for state: String in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]:
			theme.set_color(state, type, INK)
		theme.set_color("font_disabled_color", type, Color("53696a"))
	for state: String in ["slider", "grabber_area", "grabber_area_highlight"]:
		var track := StyleBoxFlat.new()
		track.bg_color = RULE if state == "slider" else ORANGE
		track.content_margin_top = 3
		track.content_margin_bottom = 3
		theme.set_stylebox(state, "HSlider", track)
	return theme
