extends SceneTree
## Rendered integration only. Run with fresh XDG_DATA_HOME/XDG_CONFIG_HOME under
## /tmp/opencode, DISPLAY=:1 godot --rendering-method gl_compatibility
## --audio-driver Dummy --script tests/remake_input.gd (no other engine on display).

var game: Node
var failures := 0
var checks := 0
var finishing := false


func _initialize() -> void:
	_run.call_deferred()


func check(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error("Remake input: " + message)


func wait_real(seconds: float) -> void:
	var deadline := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < deadline and not finishing:
		await process_frame


func key(code: Key, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.keycode = code
	event.pressed = pressed
	event.ctrl_pressed = code == KEY_CTRL and pressed
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func mouse(button: MouseButton, pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = button
	event.pressed = pressed
	event.position = root.get_visible_rect().size * 0.5
	event.global_position = event.position
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func motion(relative: Vector2) -> void:
	var event := InputEventMouseMotion.new()
	# parse_input_event takes window pixels; main receives stretched viewport units.
	event.relative = root.get_final_transform().basis_xform(relative)
	event.screen_relative = event.relative
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func finish() -> void:
	if finishing:
		return
	finishing = true
	for code: Key in [KEY_W, KEY_E, KEY_F, KEY_CTRL, KEY_ESCAPE, KEY_TAB, KEY_P]:
		key(code, false)
	mouse(MOUSE_BUTTON_LEFT, false)
	mouse(MOUSE_BUTTON_RIGHT, false)
	if is_instance_valid(game):
		game.leave_session()
		game.audio.stop_all()
	await create_timer(0.1).timeout
	print("REMAKE INPUT %s (%d checks, %d failures)" % ["PASS" if failures == 0 else "FAIL", checks, failures])
	quit(0 if failures == 0 else 1)


func bindings(standings_key: Key) -> void:
	var expected := {"move_forward": KEY_W, "interact": KEY_E, "shove": KEY_F, "slide": KEY_CTRL, "scoreboard": standings_key}
	for action: String in expected:
		var found := false
		for event: InputEvent in InputMap.action_get_events(action):
			found = found or (event is InputEventKey and event.physical_keycode == expected[action])
		check(found, "InputMap physical binding: " + action)
		var caption := OS.get_keycode_string(expected[action])
		check(caption in game.menu._binding_buttons[action][0].text, "settings binding: " + action)
	var label := OS.get_keycode_string(standings_key).to_upper()
	# Godot 4.7 describes letter keys as "W - Physical", older builds use parentheses.
	var hud: String = game.ui._hud_controls.text.replace(" - PHYSICAL", "").replace(" (PHYSICAL)", "")
	var board: String = game.ui._board_controls.text.replace(" - PHYSICAL", "").replace(" (PHYSICAL)", "")
	var lobby: String = game.ui._lobby_controls.text.replace(" - PHYSICAL", "").replace(" (PHYSICAL)", "")
	check(label + " STANDINGS" in hud, "HUD reflects persisted/captured standings binding: " + hud)
	check(board == label + " / BACK TO WORK", "scoreboard reflects binding: " + board)
	check("W/A/S/D" in lobby and "E GRAB" in hud, "orientation reflects physical movement/grab: " + lobby)
	for action: String in ["attack", "charged_throw"]:
		var button := MOUSE_BUTTON_LEFT if action == "attack" else MOUSE_BUTTON_RIGHT
		var found := false
		for event: InputEvent in InputMap.action_get_events(action):
			found = found or (event is InputEventMouseButton and event.button_index == button)
		check(found, "InputMap mouse binding: " + action)
	check("TAP LMB" in game.ui._weapon_hint.text and "HOLD RMB" in game.ui._weapon_hint.text, "HUD reflects quick and charged throw bindings")
	var slide_button := InputEventJoypadButton.new()
	slide_button.button_index = JOY_BUTTON_B
	slide_button.pressed = true
	check(slide_button.is_action_pressed("slide") and not slide_button.is_action_pressed("ui_cancel"), "controller slide does not open menu")
	var menu_button := InputEventJoypadButton.new()
	menu_button.button_index = JOY_BUTTON_START
	menu_button.pressed = true
	check(menu_button.is_action_pressed("ui_cancel"), "controller Start opens menu")


func _run() -> void:
	if DisplayServer.get_name() == "headless" or OS.get_environment("HWE_INPUT_TEST") != "1" or OS.get_environment("XDG_DATA_HOME").is_empty() or OS.get_environment("XDG_CONFIG_HOME").is_empty():
		check(false, "requires a rendered display; run python3 tools/run_remake_input.py for isolated settings")
		await finish()
		return
	if FileAccess.file_exists("user://session_settings.cfg"):
		check(false, "requires fresh isolated user data; refusing to overwrite settings")
		await finish()
		return
	create_timer(65.0).timeout.connect(func() -> void:
		if not finishing:
			check(false, "65-second integration deadline")
			finish()
	)
	# A non-default persisted binding catches UI initialization before settings load.
	var config := ConfigFile.new()
	config.set_value("settings", "mouse_sensitivity", 0.003)
	config.set_value("bindings", "scoreboard", [{"type": "key", "code": KEY_P}])
	check(config.save("user://session_settings.cfg") == OK, "seed isolated startup settings")
	var scene := load(ProjectSettings.get_setting("application/run/main_scene")) as PackedScene
	if scene == null or not scene.can_instantiate():
		check(false, "main scene loads")
		await finish()
		return
	game = scene.instantiate()
	root.add_child(game)
	current_scene = game
	await wait_real(0.3)
	bindings(KEY_P)
	check(is_equal_approx(game.menu.mouse_sensitivity, 0.003), "persisted sensitivity loaded")
	game.ui.settings_requested.emit()
	game.menu._binding_buttons["scoreboard"][0].pressed.emit()
	key(KEY_TAB, true)
	key(KEY_TAB, false)
	await wait_real(0.1)
	check(game.menu._capture_action.is_empty(), "settings captured physical Tab")
	bindings(KEY_TAB)
	key(KEY_ESCAPE, true)
	key(KEY_ESCAPE, false)
	check(not game.menu.is_open, "Escape closes settings and saves capture")
	check(config.load("user://session_settings.cfg") == OK, "saved settings readable")
	check(config.get_value("bindings", "scoreboard", []) == [{"type": "key", "code": KEY_TAB}], "captured binding persisted")
	game.leave_session()
	game.audio.stop_all()
	await wait_real(0.1)
	game.free()
	game = scene.instantiate()
	root.add_child(game)
	current_scene = game
	await wait_real(0.3)
	bindings(KEY_TAB)
	preload("res://tests/match_fixture.gd").stage(game)
	check(current_scene == game and game.actors.size() == 5, "staged scene has the test employee and four bots")
	for actor: Node in game.actors.values():
		actor.is_bot = false
	game.phase = "running"
	game.remaining = 60.0
	# Explicit initial focus/capture setup only. Resume and next-round capture below
	# must be restored by production code, not by the test.
	root.grab_focus()
	await wait_real(0.3)
	game.menu.close_menu()
	var focused := root.gui_get_focus_owner()
	if focused:
		focused.release_focus()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	await wait_real(0.2)
	check(root.has_focus() and not game.menu.is_open, "window focused and menu intentionally closed")
	var actor: Node3D = game.actors[1]
	actor.set_pose(Vector3(0, 0.1, -8), game.local_yaw, game.local_pitch)
	await wait_real(0.3)
	var yaw: float = game.local_yaw
	var pitch: float = game.local_pitch
	motion(Vector2(24, -12))
	check(absf(game.local_yaw - (yaw - 24 * 0.003)) < 0.0001 and absf(game.local_pitch - (pitch + 12 * 0.003)) < 0.0001, "mouse motion reaches main _unhandled_input: before=%s after=%s" % [Vector2(yaw, pitch), Vector2(game.local_yaw, game.local_pitch)])
	var before := actor.position
	key(KEY_W, true)
	await wait_real(0.3)
	check(actor.position.distance_to(before) > 0.5, "physical W moves actor")
	key(KEY_CTRL, true)
	await wait_real(0.08)
	var walking := {"move": Vector2.UP}
	check(actor._motor_input.get("slide", false) and actor._wish_velocity(walking.merged({"slide": true})).is_equal_approx(actor._wish_velocity(walking)), "holding Ctrl does not reduce walking speed")
	key(KEY_CTRL, false)
	key(KEY_W, false)
	await wait_real(0.8)
	actor.set_pose(Vector3(0, 0.1, -8), game.local_yaw, game.local_pitch)
	await wait_real(0.2)
	key(KEY_F, true)
	key(KEY_F, false)
	check(float(game.attack_ready.get(1, 0.0)) > Time.get_ticks_msec() * 0.001, "physical F triggers authoritative shove recovery")
	await wait_real(0.75)
	game._give_starter(actor)
	await wait_real(0.2)
	var ammo: int = actor.ammo
	var parts: PackedStringArray = actor.remaining_parts.duplicate()
	var serial: int = game.projectile_serial
	mouse(MOUSE_BUTTON_LEFT, true)
	check(actor.ammo == ammo - 1 and game.projectile_serial == serial + 1, "LMB press immediately throws one piece")
	await wait_real(0.65)
	mouse(MOUSE_BUTTON_LEFT, false)
	check(actor.ammo == ammo - 1 and not game.charge_starts.has(1), "holding and releasing LMB does not throw again or charge")
	for i in 2:
		mouse(MOUSE_BUTTON_LEFT, true)
		mouse(MOUSE_BUTTON_LEFT, false)
	check(actor.remaining_parts == parts.slice(3) and game.projectile_serial == serial + 3, "rapid clicks spend successive pieces without waiting")
	await wait_real(0.75)
	ammo = actor.ammo
	parts = actor.remaining_parts.duplicate()
	serial = game.projectile_serial
	mouse(MOUSE_BUTTON_RIGHT, true)
	check(game.local_charge >= 0.0 and game.charge_starts.has(1), "RMB reaches main and starts authoritative charge")
	await wait_real(0.15)
	check(game.ui._charge.value > 0.0, "charge displayed on rendered HUD")
	mouse(MOUSE_BUTTON_RIGHT, false)
	check(game.local_charge < 0.0 and not game.charge_starts.has(1), "release clears charge")
	check(game.projectile_serial == serial + 1 and game.projectiles.has(serial + 1) and actor.ammo == ammo - 1, "release creates actual projectile and consumes fragment")
	check(actor.remaining_parts == parts.slice(1), "physical release removes exact next component")
	if game.projectiles.has(serial + 1):
		var shot = game.projectiles[serial + 1]
		check(shot.component_id == parts[0] and shot.charged > 0.0 and shot.charged < 1.0 and shot.heavy == bool(game.Catalog.component(shot.kind, parts[0]).heavy), "partial real charge preserves physical component type")
	await wait_real(0.75)
	ammo = actor.ammo
	serial = game.projectile_serial
	mouse(MOUSE_BUTTON_RIGHT, true)
	check(game.charge_starts.has(1), "second charge accepted after real recovery")
	key(KEY_ESCAPE, true)
	key(KEY_ESCAPE, false)
	check(game.menu.is_open and Input.mouse_mode == Input.MOUSE_MODE_VISIBLE, "Escape opens menu and releases mouse")
	check(game.local_charge < 0.0 and not game.charge_starts.has(1), "Escape cancels local and authoritative charge")
	game.ui.settings_requested.emit()
	check(game.menu._settings.is_visible_in_tree(), "settings page visible")
	mouse(MOUSE_BUTTON_RIGHT, false)
	before = actor.position
	yaw = game.local_yaw
	key(KEY_W, true)
	motion(Vector2(40, 0))
	await wait_real(0.3)
	key(KEY_W, false)
	check(actor.position.distance_to(before) < 0.05 and game.local_yaw == yaw, "settings blocks movement and mouse look")
	check(game.projectile_serial == serial and actor.ammo == ammo, "cancelled release does not shoot")
	key(KEY_ESCAPE, true)
	key(KEY_ESCAPE, false)
	await wait_real(0.1)
	check(not game.menu.is_open and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED, "Escape resumes mouse capture without test intervention")
	# Move an existing supply into the clear aisle; hover must still come from raycast.
	var prop: Node3D = game.pickups[0]
	actor.set_pose(Vector3(0, 0.1, -8), game.local_yaw, game.local_pitch)
	# Aim along the clear east-west aisle using the same mouse input path.
	motion(Vector2((game.local_yaw + PI / 2.0) / game.menu.mouse_sensitivity, game.local_pitch / game.menu.mouse_sensitivity))
	await wait_real(0.1)
	var center := game.Catalog.assembly_bounds(prop.kind, prop.remaining_parts).get_center() as Vector3
	prop.reset_home(Transform3D(Basis.IDENTITY, actor.camera.global_position + actor.get_aim_direction() * 2.0 - center), prop.remaining_parts)
	await wait_real(0.05)
	check(game.hovered == prop, "real hover ray selects relocated supply: hover=%s position=%s aim=%s" % [game.hovered, actor.position, actor.get_aim_direction()])
	key(KEY_E, true)
	key(KEY_E, false)
	check(prop.holder_id == 1 and actor.weapon_kind == prop.kind, "physical E picks up hovered supply")
	check(actor.remaining_parts == prop.remaining_parts, "physical E transfers exact supply components")
	key(KEY_TAB, true)
	await wait_real(0.1)
	check(game.ui._scoreboard.is_visible_in_tree(), "persisted captured Tab opens standings")
	key(KEY_TAB, false)
	await wait_real(0.1)
	check(not game.ui._scoreboard.visible, "Tab release hides standings")
	var previous_round: int = game.round_number
	game.remaining = 0.0
	await wait_real(0.2)
	check(game.phase == "results" and game.ui._results.is_visible_in_tree() and not game.ui._hud.visible, "natural phase processing displays results")
	check(Input.mouse_mode == Input.MOUSE_MODE_VISIBLE, "results release mouse")
	before = actor.position
	serial = game.projectile_serial
	key(KEY_W, true)
	mouse(MOUSE_BUTTON_LEFT, true)
	mouse(MOUSE_BUTTON_LEFT, false)
	await wait_real(0.2)
	key(KEY_W, false)
	check(not game._input_active() and game.projectile_serial == serial, "results block gameplay input")
	var deadline := Time.get_ticks_msec() + 20000
	while game.round_number == previous_round and Time.get_ticks_msec() < deadline:
		await process_frame
	await wait_real(0.1)
	check(game.round_number == previous_round + 1 and game.phase == "setup", "12-second results automatically start next round")
	check(game.ui._hud.is_visible_in_tree() and not game.ui._results.visible and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED, "automatic round restores HUD and capture: hud=%s results=%s mouse=%s menu=%s focus=%s" % [game.ui._hud.visible, game.ui._results.visible, Input.mouse_mode, game.menu.is_open, root.has_focus()])
	actor.set_pose(Vector3(0, 0.1, -8), game.local_yaw, game.local_pitch)
	await wait_real(0.2)
	before = actor.position
	key(KEY_W, true)
	await wait_real(0.3)
	key(KEY_W, false)
	check(actor.position.distance_to(before) > 0.5, "automatic round restores physical movement input")
	await finish()
