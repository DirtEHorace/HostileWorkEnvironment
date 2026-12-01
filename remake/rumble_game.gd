extends Node3D
## Owns sessions and the authoritative match. Models and cosmetics never decide hits.

const Arena = preload("res://remake/office_arena.gd")
const Actor = preload("res://remake/rumble_actor.gd")
const Pickup = preload("res://remake/rumble_pickup.gd")
const Catalog = preload("res://remake/weapon_catalog.gd")
const Shot = preload("res://remake/rumble_projectile.gd")
const Bot = preload("res://remake/rumble_bot.gd")
const PaperPlane = preload("res://remake/rumble_paper_plane.gd")
const Interface = preload("res://remake/rumble_ui.gd")
const Effects = preload("res://remake/rumble_effects.gd")
const PROTOCOL := 6
const PORT := 7777
const ROUND_SECONDS := 240.0
const KILLSTREAK_PLANE := 3
const KILLSTREAK_RADAR := 6
const KILLSTREAK_HR := 9
const KILLSTREAK_RIFLE := 12
const PLANE_SECONDS := 20.0
const RADAR_SECONDS := 36.0
const RADAR_PING_INTERVAL := 4.0
const HR_BURN_SECONDS := 10.0
const HR_BURN_TICKS := 10
const RIFLE_ROUNDS := 60
const RIFLE_DAMAGE := 50.0
const BOT_NAMES := ["Pat from Payroll", "The Intern", "Reply All", "Lunch Thief", "Middle Management", "HR Representative", "Last-Minute Larry"]

var arena: RumbleArena
var actors: Dictionary = {}
var pickups: Dictionary = {}
var projectiles: Dictionary = {}
var planes: Dictionary = {}
var brains: Dictionary = {}
var commands: Dictionary = {}
var command_times: Dictionary = {}
var charge_starts: Dictionary = {}
var attack_ready: Dictionary = {}
var counter_ready: Dictionary = {}
var counter_scores: Dictionary = {}
var killstreaks: Dictionary = {}
var burn_effects: Dictionary = {}
var pickup_returns: Dictionary = {}
var pending_peers: Dictionary = {}
var ui: RumbleUI
var menu: SessionMenu
var audio: GameAudio
var effects: RumbleEffects
var lobby_camera: Camera3D
var phase := "lobby"
var remaining := 0.0
var round_number := 0
var solo := false
var dedicated := false
var connecting := false
var connection_deadline := 0.0
var projectile_serial := 0
var snapshot_clock := 0.0
var input_clock := 0.0
var local_yaw := 0.0
var local_pitch := 0.0
var local_charge := -1.0
var local_radar_pings: Array[Vector3] = []
var local_radar_until := 0.0
var hovered: RumblePickup
var next_event := 42.0
var event_remaining := 0.0
var event_name := ""
var supply_warning := false
var match_duration := ROUND_SECONDS
var requested_bots := 5
var listen_port := PORT
var smoke_mode := false
var footsteps := 0.0
var last_second := -1
var remote_targets: Dictionary = {}
var held_bodies: Dictionary = {}
var hovered_piece: RumbleProjectile
var sprint_latched := false
var snapshot_serial := 0
var last_snapshot := -1
var snapshot_parts: Dictionary = {}


func _ready() -> void:
	_register_inputs()
	# This game is a server-authoritative star, never a client-to-client relay.
	(multiplayer as SceneMultiplayer).server_relay = false
	var args := OS.get_cmdline_user_args()
	dedicated = "--dedicated-server" in args
	smoke_mode = "--rumble-smoke" in args
	for arg in args:
		if arg.begins_with("--port="):
			listen_port = clampi(arg.get_slice("=", 1).to_int(), 1024, 65535)
		if arg.begins_with("--bots="):
			requested_bots = clampi(arg.get_slice("=", 1).to_int(), 1, 7)
	arena = Arena.new()
	arena.name = "Arena"
	add_child(arena)
	effects = Effects.new()
	add_child(effects)
	audio = preload("res://scripts/audio/game_audio.gd").new()
	add_child(audio)
	if DisplayServer.get_name() == "headless":
		audio.playback_enabled = false
	for index in arena.pickup_spawns.size():
		var entry: Dictionary = arena.pickup_spawns[index]
		var prop := Pickup.new()
		prop.pickup_id = index
		prop.kind = entry.kind
		prop.position = entry.position
		prop.home_position = prop.position
		prop.set_meta("home_pose", Transform3D(Basis(Vector3.UP, float(entry.get("yaw", 0.0))), prop.position))
		prop.support_id = int(entry.get("support_id", -1))
		prop.set_meta("home_support", prop.support_id)
		prop.rotation.y = float(entry.get("yaw", 0.0))
		prop.name = "Supply%d" % index
		add_child(prop)
		pickups[index] = prop
		arena.track_pickup(prop)
	pickup_serial = arena.pickup_spawns.size()
	lobby_camera = Camera3D.new()
	lobby_camera.position = Vector3(-7.5, 2.6, 15.5)
	add_child(lobby_camera)
	lobby_camera.look_at(Vector3(1.0, 1.2, 8.0))
	lobby_camera.make_current()
	if not dedicated:
		ui = Interface.new()
		add_child(ui)
		menu = preload("res://scripts/ui/session_menu.gd").new()
		menu.hide_lobby_shortcut = true
		add_child(menu)
		menu.leave_requested.connect(leave_session)
		menu.open_changed.connect(_menu_changed)
		ui.name_input.text = menu.player_name
		ui.address_input.text = menu.server_address
		ui.play_requested.connect(func(count: int) -> void: start_game(count, true))
		ui.host_requested.connect(func(count: int) -> void: start_game(count, false))
		ui.join_requested.connect(join_game)
		ui.leave_requested.connect(leave_session)
		ui.restart_requested.connect(func() -> void:
			if multiplayer.is_server() and phase == "results":
				_begin_round()
		)
		ui.settings_requested.connect(menu.open_menu.bind(true))
		ui.show_lobby("A promotion is not guaranteed. Property damage is.")
	multiplayer.peer_connected.connect(_peer_connected)
	multiplayer.peer_disconnected.connect(_peer_left)
	multiplayer.connected_to_server.connect(func() -> void: register_employee.rpc_id(1, PROTOCOL, _nickname()))
	multiplayer.connection_failed.connect(func() -> void: leave_session("Could not connect. Check the address and UDP port."))
	multiplayer.server_disconnected.connect(func() -> void: leave_session("The host left. Your next office awaits."))
	if dedicated or "--host" in args:
		call_deferred("start_game", requested_bots, false)
	elif "--solo" in args or smoke_mode:
		call_deferred("start_game", requested_bots, true)
	else:
		for arg in args:
			if arg.begins_with("--join="):
				call_deferred("join_game", arg.trim_prefix("--join="))
	if smoke_mode:
		call_deferred("_run_smoke")


func _register_inputs() -> void:
	var keys := {"move_forward": KEY_W, "move_back": KEY_S, "move_left": KEY_A, "move_right": KEY_D, "jump": KEY_SPACE, "sprint": KEY_SHIFT, "interact": KEY_E, "slide": KEY_CTRL, "shove": KEY_F, "scoreboard": KEY_TAB}
	for action: String in keys:
		if not InputMap.has_action(action):
			InputMap.add_action(action)
		InputMap.action_erase_events(action)
		var event := InputEventKey.new()
		event.physical_keycode = keys[action]
		InputMap.action_add_event(action, event)
	for action: String in ["attack", "counter"]:
		if not InputMap.has_action(action):
			InputMap.add_action(action)
		InputMap.action_erase_events(action)
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT if action == "attack" else MOUSE_BUTTON_RIGHT
		InputMap.action_add_event(action, event)
	# B is the slide action during play; reserve Start for session controls.
	for event in InputMap.action_get_events("ui_cancel"):
		if event is InputEventJoypadButton or event is InputEventJoypadMotion:
			InputMap.action_erase_event("ui_cancel", event)
	var menu_button := InputEventJoypadButton.new()
	menu_button.button_index = JOY_BUTTON_START
	InputMap.action_add_event("ui_cancel", menu_button)


func _now() -> float:
	return Time.get_ticks_msec() * 0.001


func _nickname() -> String:
	return ui.name_input.text.strip_edges().left(20) if ui and not ui.name_input.text.strip_edges().is_empty() else "New Employee"


func start_game(bot_count: int = 5, offline: bool = true) -> void:
	if phase != "lobby" or connecting:
		return
	solo = offline
	requested_bots = clampi(bot_count, 1, 7)
	if not solo:
		var peer := ENetMultiplayerPeer.new()
		var error := peer.create_server(listen_port, 8 if dedicated else 7)
		if error != OK:
			if ui:
				ui.show_lobby("UDP %d is unavailable: %s" % [listen_port, error_string(error)])
			return
		multiplayer.multiplayer_peer = peer
	if menu:
		menu.remember_connection(ui.name_input.text, ui.address_input.text)
		menu.save_settings()
	if not dedicated:
		_spawn_actor(1, _nickname(), false)
	for index in requested_bots:
		_spawn_actor(-index - 1, BOT_NAMES[index], true)
	_begin_round()
	_enter_match()
	print("Rumble ready: %s, %d employees, UDP %d" % ["solo" if solo else "host", actors.size(), listen_port])


func join_game(address: String) -> void:
	if phase != "lobby" or connecting:
		return
	var peer := ENetMultiplayerPeer.new()
	var error := peer.create_client(address.strip_edges(), listen_port)
	if error != OK:
		ui.show_lobby("Unable to connect: %s" % error_string(error))
		return
	menu.remember_connection(ui.name_input.text, address)
	multiplayer.multiplayer_peer = peer
	connecting = true
	connection_deadline = _now() + 12.0
	ui.set_connecting(true)


func leave_session(message: String = "Clocked out. Ready for another round?") -> void:
	for id: int in held_bodies.keys():
		_release_hold(id)
	var peer := multiplayer.multiplayer_peer as ENetMultiplayerPeer
	if peer:
		peer.close()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	phase = "lobby"
	connecting = false
	local_charge = -1.0
	local_radar_pings.clear()
	local_radar_until = 0.0
	for actor: RumbleActor in actors.values():
		actor.free()
	actors.clear()
	for shot: RumbleProjectile in projectiles.values():
		shot.free()
	projectiles.clear()
	for plane: PaperPlane in planes.values():
		plane.free()
	planes.clear()
	for data: Dictionary in [brains, commands, command_times, charge_starts, attack_ready, counter_ready, counter_scores, pickup_returns, pending_peers, remote_targets, snapshot_parts]:
		data.clear()
	killstreaks.clear()
	burn_effects.clear()
	last_snapshot = -1
	snapshot_serial = 0
	_clear_drops()
	pickup_serial = arena.pickup_spawns.size()
	for prop: RumblePickup in pickups.values():
		_restore_supply(prop, true)
		prop.holder_id = 0
	if is_instance_valid(hovered):
		hovered.set_highlight(false)
	hovered = null
	audio.stop_charge()
	audio.set_ambience(false)
	audio.stop_all()
	lobby_camera.make_current()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if menu:
		menu.set_match_active(false)
		ui.show_lobby(message)


func _exit_tree() -> void:
	var peer := multiplayer.multiplayer_peer as ENetMultiplayerPeer
	if peer:
		peer.close()


func _enter_match() -> void:
	connecting = false
	if dedicated:
		return
	ui.show_match()
	menu.set_match_active(true)
	if DisplayServer.get_name() != "headless" and not menu.is_open:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	audio.set_ambience(true)


func _peer_connected(id: int) -> void:
	pending_peers[id] = _now() + 12.0


@rpc("any_peer", "reliable")
func register_employee(version: int, nickname: String) -> void:
	if not multiplayer.is_server():
		return
	var id := multiplayer.get_remote_sender_id()
	if not pending_peers.has(id):
		return
	if version != PROTOCOL:
		reject_version.rpc_id(id)
		return
	pending_peers.erase(id)
	if actors.size() >= 8:
		for existing: int in actors.keys():
			if existing < 0:
				_remove_actor(existing)
				break
	if actors.size() >= 8:
		(multiplayer.multiplayer_peer as ENetMultiplayerPeer).disconnect_peer(id)
		return
	_spawn_actor(id, nickname.strip_edges().left(20), false)
	initial_state.rpc_id(id, _snapshot())
	_broadcast("announce", ["%s clocked in" % actors[id].nickname, "info"])


@rpc("authority", "reliable")
func reject_version() -> void:
	leave_session("Incompatible game build. Host and guests must use the same remake version.")


func _peer_left(id: int) -> void:
	if not multiplayer.is_server():
		return
	pending_peers.erase(id)
	if actors.has(id):
		_broadcast("announce", ["%s clocked out" % actors[id].nickname, "info"])
		_remove_actor(id)
		for index in requested_bots:
			var bot_id := -index - 1
			if not actors.has(bot_id) and actors.size() < 8:
				_spawn_actor(bot_id, BOT_NAMES[index], true)


func _remove_actor(id: int) -> void:
	_release_hold(id)
	for shot: RumbleProjectile in projectiles.values():
		if shot.owner_id == id:
			shot.arm(0, [])
			shot.armed = false
	if planes.has(id):
		_remove_plane(id)
	if actors.has(id):
		actors[id].free()
		actors.erase(id)
	for data: Dictionary in [brains, commands, command_times, charge_starts, attack_ready, counter_ready, counter_scores, remote_targets, killstreaks, burn_effects]:
		data.erase(id)


func _spawn_actor(id: int, nickname: String, bot: bool) -> RumbleActor:
	var actor := Actor.new()
	actor.actor_id = id
	killstreaks[id] = _new_killstreak()
	actor.nickname = nickname if not nickname.is_empty() else "New Employee"
	actor.is_bot = bot
	actor.is_local = not dedicated and id == multiplayer.get_unique_id()
	actor.name = "Employee_%s" % str(id).replace("-", "Bot")
	add_child(actor)
	actors[id] = actor
	actor.reset_at(_safe_spawn(id))
	actor.protected_until = _now() + 2.0
	if multiplayer.is_server() and phase != "lobby":
		_give_starter(actor)
	if bot:
		brains[id] = Bot.new()
	if actor.is_local:
		local_yaw = actor.aim_yaw
		local_pitch = 0.0
	return actor


func _safe_spawn(id: int) -> Vector3:
	var best := arena.spawn_points[posmod(id, arena.spawn_points.size())]
	var best_score := -INF
	for index in arena.spawn_points.size():
		var at: Vector3 = arena.spawn_points[(index + absi(id)) % arena.spawn_points.size()]
		var shape := CapsuleShape3D.new()
		shape.radius = 0.36
		shape.height = 1.7
		var clearance := PhysicsShapeQueryParameters3D.new()
		clearance.shape = shape
		clearance.transform.origin = at + Vector3.UP * 0.9
		clearance.collision_mask = 15
		if actors.has(id):
			clearance.exclude = actors[id].collision_rids()
		if not get_world_3d().direct_space_state.intersect_shape(clearance, 1).is_empty():
			continue
		var score := 100.0
		for other: RumbleActor in actors.values():
			if other.actor_id == id or other.health <= 0.0:
				continue
			var distance := at.distance_to(other.position)
			score = minf(score, distance)
			if distance < 15.0 and _line_clear(at + Vector3.UP, other.position + Vector3.UP):
				score -= 12.0
		if score > best_score:
			best = at
			best_score = score
	return best + Vector3.UP * 0.05


func _begin_round() -> void:
	local_radar_pings.clear()
	local_radar_until = 0.0
	for id: int in held_bodies.keys():
		_release_hold(id)
	for id: int in planes.keys():
		_remove_plane(id)
	round_number += 1
	phase = "warmup"
	remaining = 5.0
	next_event = 42.0
	event_remaining = 0.0
	event_name = ""
	supply_warning = false
	for shot: RumbleProjectile in projectiles.values():
		shot.free()
	projectiles.clear()
	for data: Dictionary in [charge_starts, attack_ready, counter_ready, counter_scores, pickup_returns]:
		data.clear()
	burn_effects.clear()
	_clear_drops()
	for prop: RumblePickup in pickups.values():
		_restore_supply(prop, true)
	for actor: RumbleActor in actors.values():
		killstreaks[actor.actor_id] = _new_killstreak()
		actor.score = 0
		actor.deaths = 0
		actor.reset_at(_safe_spawn(actor.actor_id))
		actor.protected_until = _now() + 6.0
		_give_starter(actor)
		actor.set_meta("charging", false)
		if actor.is_local:
			local_pitch = 0.0
	_broadcast("announce", ["NEW QUARTER. SAME GRIEVANCES.", "info"])
	if ui:
		ui.show_match()
		if not menu.is_open and DisplayServer.get_name() != "headless":
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _menu_changed(open: bool) -> void:
	if open:
		sprint_latched = false
		local_charge = -1.0
		audio.stop_charge()
		_send_action("cancel")
	elif phase == "results":
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _input_active() -> bool:
	return not dedicated and phase in ["warmup", "running", "overtime"] and not menu.is_open and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED


func _unhandled_input(event: InputEvent) -> void:
	if not _input_active():
		return
	if event is InputEventMouseMotion:
		local_yaw -= event.relative.x * menu.mouse_sensitivity
		local_pitch = clampf(local_pitch - event.relative.y * menu.mouse_sensitivity, -1.45, 1.45)
		var plane: PaperPlane = planes.get(multiplayer.get_unique_id())
		if plane:
			plane.set_pilot_aim(local_yaw, local_pitch)
	if event.is_action_pressed("interact") and not event.is_echo():
		local_charge = -1.0
		audio.stop_charge()
		if hovered:
			_send_action("pickup", {"id": hovered.pickup_id})
		elif hovered_piece:
			_send_action("pickup_piece", {"id": hovered_piece.projectile_id})
		else:
			_send_action("drop")
	if event.is_action_pressed("attack") and local_charge < 0.0:
		var active_plane: PaperPlane = planes.get(multiplayer.get_unique_id())
		if active_plane:
			_send_action("plane_detonate")
			return
		var actor: RumbleActor = actors.get(multiplayer.get_unique_id())
		if actor and not actor.weapon_kind.is_empty() and phase != "warmup":
			local_charge = _now()
			audio.start_charge()
			_send_action("charge")
		else:
			_send_action("shove")
	if event.is_action_released("attack") and local_charge >= 0.0:
		local_charge = -1.0
		audio.stop_charge()
		_send_action("fire")
	if event.is_action_pressed("counter"):
		local_charge = -1.0
		audio.stop_charge()
		_send_action("counter")
	if event.is_action_pressed("shove"):
		local_charge = -1.0
		audio.stop_charge()
		_send_action("killstreak")


func _send_action(action: String, payload: Dictionary = {}) -> void:
	if phase == "lobby":
		return
	payload["yaw"] = local_yaw
	payload["pitch"] = local_pitch
	if multiplayer.is_server():
		perform_action(1, action, payload)
	else:
		action_request.rpc_id(1, action, payload)


@rpc("any_peer", "call_remote", "reliable", 1)
func action_request(action: String, payload: Dictionary) -> void:
	if multiplayer.is_server():
		perform_action(multiplayer.get_remote_sender_id(), action, payload)


@rpc("any_peer", "call_remote", "unreliable_ordered", 2)
func input_command(command: Dictionary) -> void:
	if not multiplayer.is_server():
		return
	var id := multiplayer.get_remote_sender_id()
	if not actors.has(id):
		return
	var move: Variant = command.get("move")
	if not move is Vector2 or not move.is_finite():
		return
	var plane_move: Variant = command.get("plane_move", Vector2.ZERO)
	if not plane_move is Vector2 or not plane_move.is_finite():
		return
	var yaw := float(command.get("yaw", 0.0))
	var pitch := float(command.get("pitch", 0.0))
	var plane_yaw := float(command.get("plane_yaw", yaw))
	var plane_pitch := float(command.get("plane_pitch", pitch))
	if not is_finite(yaw) or not is_finite(pitch) or not is_finite(plane_yaw) or not is_finite(plane_pitch):
		return
	commands[id] = {"move": move.limit_length(), "yaw": fposmod(yaw, TAU), "pitch": clampf(pitch, -1.45, 1.45), "sprint": bool(command.get("sprint", false)), "jump": bool(command.get("jump", false)), "slide": bool(command.get("slide", false)), "plane_move": plane_move.limit_length(), "plane_yaw": fposmod(plane_yaw, TAU), "plane_pitch": clampf(plane_pitch, -1.1, 1.1)}
	command_times[id] = _now()


func _physics_process(delta: float) -> void:
	if phase == "lobby":
		return
	var local_id := multiplayer.get_unique_id()
	var input := {"move": Vector2.ZERO, "yaw": local_yaw, "pitch": local_pitch}
	if _input_active():
		if menu.toggle_sprint and Input.is_action_just_pressed("sprint"):
			sprint_latched = not sprint_latched
		for device in Input.get_connected_joypads():
			var look := Vector2(Input.get_joy_axis(device, JOY_AXIS_RIGHT_X), Input.get_joy_axis(device, JOY_AXIS_RIGHT_Y))
			if look.length() > 0.18:
				look = look.normalized() * (look.length() - 0.18) / 0.82
				local_yaw -= look.x * delta * 2.8
				local_pitch = clampf(local_pitch - look.y * delta * 2.3, -1.45, 1.45)
		input.merge({"move": Input.get_vector("move_left", "move_right", "move_forward", "move_back"), "yaw": local_yaw, "pitch": local_pitch, "sprint": sprint_latched if menu.toggle_sprint else Input.is_action_pressed("sprint"), "jump": Input.is_action_pressed("jump"), "slide": Input.is_action_pressed("slide")}, true)
		var local_plane: PaperPlane = planes.get(local_id)
		if local_plane:
			input.merge({"move": Vector2.ZERO, "jump": false, "slide": false, "sprint": false, "plane_move": Input.get_vector("move_left", "move_right", "move_forward", "move_back"), "plane_yaw": local_yaw, "plane_pitch": local_pitch}, true)
			local_plane.set_pilot_aim(local_yaw, local_pitch)
	if multiplayer.is_server():
		if not dedicated:
			commands[1] = input
		for id: int in actors:
			var actor: RumbleActor = actors[id]
			if actor.health <= 0.0 and _now() >= actor.dead_until:
				_release_hold(id)
				actor.reset_at(_safe_spawn(id))
				actor.protected_until = _now() + 2.0
				_give_starter(actor)
			var command: Dictionary = commands.get(id, {})
			if phase == "results":
				command = {"yaw": actor.aim_yaw, "pitch": actor.aim_pitch}
			elif actor.is_bot and arena.navigation_ready:
				command = brains[id].think(delta, actor, self)
			elif id > 1 and _now() - float(command_times.get(id, 0.0)) > 0.3:
				command = {"yaw": actor.aim_yaw, "pitch": actor.aim_pitch}
			var plane: PaperPlane = planes.get(id)
			var actor_command := command
			if plane:
				actor_command = command.duplicate()
				actor_command["move"] = Vector2.ZERO
				actor_command["jump"] = false
				actor_command["slide"] = false
				actor_command["sprint"] = false
			actor.simulate(delta, actor_command)
			if plane and plane.simulate(delta, command.get("plane_move", Vector2.ZERO), float(command.get("plane_yaw", actor.aim_yaw)), float(command.get("plane_pitch", actor.aim_pitch))):
				_detonate_plane(id)
			actor.set_meta("charging", charge_starts.has(id))
			actor.set_meta("charge_progress", clampf((_now() - float(charge_starts.get(id, _now()))) / 0.9, 0.0, 1.0))
			if actor.position.y < -8.0:
				_release_hold(id)
				actor.reset_at(_safe_spawn(id))
		_drive_holds(delta)
		for shot: RumbleProjectile in projectiles.values():
			if is_instance_valid(shot):
				shot.simulate(delta)
		snapshot_clock += delta
		if snapshot_clock >= 0.05:
			snapshot_clock = 0.0
			if not multiplayer.get_peers().is_empty():
				_send_snapshot()
	else:
		if actors.has(local_id) and phase != "results":
			var local_command := input.duplicate()
			if planes.has(local_id):
				local_command["move"] = Vector2.ZERO
			actors[local_id].simulate(delta, local_command)
		input_clock += delta
		if input_clock >= 1.0 / 30.0:
			input_clock = 0.0
			input_command.rpc_id(1, input)


func perform_action(id: int, action: String, payload: Dictionary = {}) -> void:
	if not multiplayer.is_server() or not actors.has(id):
		return
	var actor: RumbleActor = actors[id]
	if action == "cancel":
		charge_starts.erase(id)
		return
	if phase not in ["running", "overtime"] or actor.health <= 0.0:
		return
	if payload.has("yaw"):
		var yaw := float(payload.yaw)
		var pitch := float(payload.get("pitch", 0.0))
		if not is_finite(yaw) or not is_finite(pitch):
			return
		actor.aim_yaw = fposmod(yaw, TAU)
		actor.aim_pitch = clampf(pitch, -1.45, 1.45)
	var now := _now()
	match action:
		"killstreak":
			if _use_active_killstreak(id, payload):
				return
			if _activate_killstreak(id, actor):
				return
			perform_action(id, "shove", payload)
		"plane_launch":
			var streak := _get_killstreak(id)
			if not bool(streak.get("plane_ready", false)) or planes.has(id):
				return
			streak["plane_ready"] = false
			streak["plane_active"] = true
			killstreaks[id] = streak
			charge_starts.erase(id)
			actor.protected_until = 0.0
			_spawn_plane(id, actor.camera.global_position + actor.get_aim_direction() * 0.8, actor.aim_yaw, actor.aim_pitch, true)
		"plane_detonate":
			if planes.has(id):
				_detonate_plane(id)
		"hr_target":
			var hr_streak := _get_killstreak(id)
			if int(hr_streak.get("hr_targets", 0)) <= 0 or now < float(attack_ready.get(id, 0.0)):
				return
			var hr_sight := _aim_query(actor, 65.0)
			if hr_sight.is_empty():
				return
			var hr_target_actor := _actor_for(hr_sight.get("collider"))
			if not hr_target_actor or hr_target_actor.actor_id == id or hr_target_actor.health <= 0.0 or hr_target_actor.protected_until > now:
				return
			var selected_targets: Array = hr_streak.get("hr_selected", [])
			if hr_target_actor.actor_id in selected_targets:
				return
			selected_targets.append(hr_target_actor.actor_id)
			hr_streak["hr_selected"] = selected_targets
			hr_streak["hr_targets"] = int(hr_streak.hr_targets) - 1
			killstreaks[id] = hr_streak
			var burns: Array = burn_effects.get(hr_target_actor.actor_id, [])
			burns.append({"attacker": id, "remaining": HR_BURN_SECONDS, "tick": 1.0, "ticks": 0})
			burn_effects[hr_target_actor.actor_id] = burns
			attack_ready[id] = now + 0.25
			actor.protected_until = 0.0
			_broadcast("combat_event", ["hr_burn", id, hr_target_actor.actor_id, hr_target_actor.position + Vector3.UP, "hr_fire"])
		"rifle_fire":
			var rifle_streak := _get_killstreak(id)
			var ammo := int(rifle_streak.get("rifle_ammo", 0))
			if ammo <= 0 or now < float(attack_ready.get(id, 0.0)):
				return
			rifle_streak["rifle_ammo"] = ammo - 1
			killstreaks[id] = rifle_streak
			charge_starts.erase(id)
			attack_ready[id] = now + 0.16
			actor.protected_until = 0.0
			var direction := actor.get_aim_direction()
			var origin := actor.camera.global_position
			var rifle_sight := _aim_query(actor, 75.0)
			var at: Vector3 = rifle_sight.get("position", origin + direction * 75.0)
			var rifle_target := _actor_for(rifle_sight.get("collider")) if not rifle_sight.is_empty() else null
			if rifle_target and rifle_target.actor_id != id and rifle_target.health > 0.0:
				_damage(rifle_target, id, RIFLE_DAMAGE, direction * 4.0, "m16", at)
			_broadcast("combat_event", ["rifle_fire", id, rifle_target.actor_id if rifle_target else 0, at, "m16"])
		"pickup":
			_expire_drops()
			var prop: RumblePickup = pickups.get(int(payload.get("id", -1)))
			if not prop or not prop.available or prop.holder_id != 0 or not _can_reach_pickup(actor, prop):
				return
			_take_hold(actor, prop)
			_broadcast("combat_event", ["pickup", id, 0, actor.position, prop.kind])
		"pickup_piece":
			var piece: RumbleProjectile = projectiles.get(int(payload.get("id", -1)))
			if not piece or piece.armed or actor.position.distance_to(piece.position) > 3.4:
				return
			if not _line_clear(actor.camera.global_position, piece.global_position):
				return
			if not _make_body_room():
				_action_notice(id, "Too much loose furniture nearby. Try a standing supply.")
				return
			var spec := Catalog.component(piece.kind, piece.component_id)
			var pose := piece.global_transform * Transform3D(Basis.IDENTITY, -spec.bounds.get_center())
			var prop := _new_pickup(piece.kind, PackedStringArray([piece.component_id]), pose)
			prop.linear_velocity = piece.linear_velocity
			prop.angular_velocity = piece.angular_velocity
			_remove_shot(piece)
			_take_hold(actor, prop)
		"drop":
			_release_hold(id)
		"charge":
			if not actor.weapon_kind.is_empty() and now >= float(attack_ready.get(id, 0.0)) and not charge_starts.has(id):
				charge_starts[id] = now
				_broadcast("combat_event", ["charge", id, 0, actor.position, actor.weapon_kind])
		"fire":
			if not charge_starts.has(id) or actor.weapon_kind.is_empty():
				return
			var elapsed := now - float(charge_starts[id])
			charge_starts.erase(id)
			if now < float(attack_ready.get(id, 0.0)):
				return
			if projectiles.size() >= 64 or not held_bodies.has(id):
				return
			var prop: RumblePickup = pickups.get(held_bodies[id])
			if not prop or prop.holder_id != id or prop.remaining_parts.is_empty():
				return
			var component_id := prop.remaining_parts[0]
			var spec := Catalog.component(actor.weapon_kind, component_id)
			var charge := clampf(elapsed / 0.9, 0.0, 1.0)
			var direction := actor.get_aim_direction()
			var source := prop.component_world_transform(component_id)
			var release := Transform3D(source.basis, source * spec.bounds.get_center())
			if actor.position.distance_to(release.origin) > 4.5 or not _line_clear(actor.camera.global_position, release.origin):
				_action_notice(id, "That part is blocked. Move the object into view.")
				return
			var aim_origin := actor.camera.global_position
			var aim_query := PhysicsRayQueryParameters3D.create(aim_origin, aim_origin + direction * 75.0, 1 | 2 | 4)
			aim_query.exclude = actor.collision_rids() + _pickup_rids(prop)
			var aim_hit := get_world_3d().direct_space_state.intersect_ray(aim_query)
			var target: Vector3 = aim_hit.get("position", aim_origin + direction * 75.0)
			direction = (target - release.origin).normalized()
			var inherited := prop.component_velocity(component_id)
			var remaining_parts := prop.remaining_parts.slice(1)
			prop.set_parts(remaining_parts)
			projectile_serial += 1
			var shot := _spawn_shot(projectile_serial, id, actor.weapon_kind, component_id, charge, release, inherited + direction * float(spec.speed) * lerpf(1.0, 1.45, charge))
			shot.arm(id, actor.collision_rids() + _pickup_rids(prop))
			actor.apply_impulse(-direction * shot.mass * lerpf(0.6, 1.8, charge))
			attack_ready[id] = now + float(spec.recovery)
			actor.protected_until = 0.0
			_broadcast("combat_event", ["fire", id, 0, release.origin, actor.weapon_kind, component_id])
			if remaining_parts.is_empty():
				_release_hold(id)
				prop.set_available(false)
				if prop.dynamic_drop:
					_remove_drop(prop.pickup_id)
				else:
					pickup_returns[prop.pickup_id] = now + 18.0
			else:
				actor.set_weapon(prop.kind, remaining_parts)
		"counter":
			if now < float(counter_ready.get(id, 0.0)):
				return
			charge_starts.erase(id)
			counter_ready[id] = now + 1.1
			actor.counter_until = now + 0.24
			actor.protected_until = 0.0
			_broadcast("combat_event", ["counter", id, 0, actor.position + Vector3.UP, ""])
		"shove":
			if now < float(attack_ready.get(id, 0.0)):
				return
			charge_starts.erase(id)
			attack_ready[id] = now + 0.65
			actor.protected_until = 0.0
			_broadcast("combat_event", ["shove", id, 0, actor.position, ""])
			for target: RumbleActor in actors.values():
				var offset := target.position - actor.position
				if target.actor_id != id and offset.length() < 2.1 and actor.get_aim_direction().dot(offset.normalized()) > 0.45 and _line_clear(actor.position + Vector3.UP, target.position + Vector3.UP):
					_damage(target, id, 18.0, offset.normalized() * 9.0, "shove")


func _action_notice(id: int, message: String) -> void:
	if id == multiplayer.get_unique_id():
		announce(message, "warning")
	elif id in _connected_recipients():
		announce.rpc_id(id, message, "warning")


func _can_reach_pickup(actor: RumbleActor, prop: RumblePickup) -> bool:
	var eye := actor.camera.global_position
	var bounds := Catalog.assembly_bounds(prop.kind, prop.remaining_parts)
	var points: Array[Vector3] = [prop.nearest_point_to(eye), prop.interaction_point()]
	# A monitor can hide a desk's centre without hiding the whole desktop.
	for x in [-0.45, 0.0, 0.45]:
		for z in [-0.45, 0.0, 0.45]:
			points.append(prop.to_global(bounds.get_center() + Vector3(bounds.size.x * float(x), bounds.size.y * 0.48, bounds.size.z * float(z))))
	for point in points:
		if eye.distance_to(point) > 3.4:
			continue
		var query := PhysicsRayQueryParameters3D.create(eye, point, 1 | 4)
		query.exclude = actor.collision_rids() + _pickup_rids(prop)
		if get_world_3d().direct_space_state.intersect_ray(query).is_empty():
			return true
	return false


func _pickup_rids(prop: RumblePickup) -> Array[RID]:
	var result: Array[RID] = [prop.get_rid()]
	for body: RigidBody3D in prop._bodies.values():
		result.append(body.get_rid())
	return result


func _pickup_for(collider: Object) -> RumblePickup:
	if collider is RumblePickup:
		return collider
	return collider.get_meta("pickup_ref") as RumblePickup if collider is Node and collider.has_meta("pickup_ref") else null


func _actor_for(collider: Object) -> RumbleActor:
	if collider is RumbleActor:
		return collider
	return collider.get_meta("actor") as RumbleActor if collider is Node and collider.has_meta("actor") else null


func _aim_query(actor: RumbleActor, distance: float) -> Dictionary:
	var origin := actor.camera.global_position
	var direction := actor.get_aim_direction()
	var query := PhysicsRayQueryParameters3D.create(origin, origin + direction * distance, 1 | 2 | 4)
	query.exclude = actor.collision_rids()
	return get_world_3d().direct_space_state.intersect_ray(query)


func _hold_pose(actor: RumbleActor, prop: RumblePickup) -> Transform3D:
	var bounds := Catalog.assembly_bounds(prop.kind, prop.remaining_parts)
	var facing := Basis(Vector3.UP, actor.aim_yaw) * Basis(Vector3.RIGHT, clampf(actor.aim_pitch, -0.6, 0.6))
	var basis := facing * Basis(Vector3.UP, PI - 0.3)
	var reach := clampf(bounds.size.z * 0.5 + 0.9, 1.0, 1.9)
	var center := actor.position + Vector3.UP * 1.2 - facing.z * reach + facing.x * 0.3
	return Transform3D(basis, center - basis * bounds.get_center())


func _new_pickup(kind: String, parts: PackedStringArray, pose: Transform3D) -> RumblePickup:
	pickup_serial += 1
	var prop := Pickup.new()
	prop.pickup_id = pickup_serial
	prop.kind = kind
	prop.dynamic_drop = true
	prop.simulation_enabled = multiplayer.is_server()
	prop.set_parts(parts)
	prop.transform = pose
	add_child(prop)
	pickups[prop.pickup_id] = prop
	drop_expirations[prop.pickup_id] = _now() + 60.0
	return prop


func _make_body_room() -> bool:
	_expire_drops()
	if drop_expirations.size() < 32:
		return true
	for id: int in drop_expirations.keys():
		var prop: RumblePickup = pickups.get(id)
		if prop and prop.holder_id == 0 and prop.sleeping:
			var nearby := false
			for actor: RumbleActor in actors.values():
				nearby = nearby or actor.position.distance_to(prop.position) < 5.0
			if not nearby:
				_remove_drop(id)
				return true
	return false


func _give_starter(actor: RumbleActor) -> void:
	_release_hold(actor.actor_id)
	if not multiplayer.is_server() or not _make_body_room():
		return
	var prop := _new_pickup("chair", Catalog.component_ids("chair"), Transform3D(Basis(Vector3.UP, actor.aim_yaw), actor.position))
	# Spawning a new loadout is explicit; normal grabs never relocate an object.
	prop.reset_home(_hold_pose(actor, prop), prop.remaining_parts)
	_take_hold(actor, prop)


func _take_hold(actor: RumbleActor, prop: RumblePickup) -> void:
	_release_hold(actor.actor_id)
	prop.begin_hold(actor.actor_id, actor.collision_rids())
	held_bodies[actor.actor_id] = prop.pickup_id
	pickup_returns.erase(prop.pickup_id)
	actor.set_meta("physical_hold", true)
	actor.set_weapon(prop.kind, prop.remaining_parts)
	actor._world_carry.visible = false
	actor._view_carry.visible = false
	_settle_supported_props(prop)


func _release_hold(id: int) -> void:
	charge_starts.erase(id)
	var prop: RumblePickup = pickups.get(int(held_bodies.get(id, -1)))
	held_bodies.erase(id)
	if prop:
		prop.end_hold()
		if prop.dynamic_drop:
			drop_expirations[prop.pickup_id] = _now() + 60.0
	var actor: RumbleActor = actors.get(id)
	if actor:
		actor.set_meta("physical_hold", false)
		actor.set_weapon("")


func _drive_holds(delta: float) -> void:
	for id: int in held_bodies.keys():
		var actor: RumbleActor = actors.get(id)
		var prop: RumblePickup = pickups.get(int(held_bodies[id]))
		if not actor or not prop or actor.health <= 0.0 or not prop.available or prop.remaining_parts.is_empty():
			_release_hold(id)
			continue
		if prop.nearest_point_to(actor.position + Vector3.UP).distance_to(actor.position + Vector3.UP) > 4.0:
			_release_hold(id)
			_action_notice(id, "Grip lost. The object was caught on the office.")
			continue
		var force := prop.drive_hold(_hold_pose(actor, prop), delta)
		prop.set_component_highlight(prop.remaining_parts[0], charge_starts.has(id))
		# Equal-direction reaction is limited so a stuck cabinet cannot launch its holder.
		actor._rig.bodies[0].apply_central_force((-Vector3(force.x, 0.0, force.z) * 0.12).limit_length(180.0))
		if actor.remaining_parts != prop.remaining_parts:
			actor.set_weapon(prop.kind, prop.remaining_parts)


func _settle_supported_props(support: RumblePickup) -> void:
	for child: RumblePickup in pickups.values():
		if child.support_id != support.pickup_id or not child.available:
			continue
		child.sleeping = false
		for body: RigidBody3D in child._bodies.values():
			body.sleeping = false
		child.support_id = -1


func _restore_supply(prop: RumblePickup, force: bool = false) -> bool:
	if not force and (prop.available or prop.holder_id != 0):
		return true
	var pose: Transform3D = prop.get_meta("home_pose", Transform3D(Basis.IDENTITY, prop.home_position))
	var parts := Catalog.component_ids(prop.kind)
	if not force:
		var query := PhysicsShapeQueryParameters3D.new()
		query.collision_mask = 15
		query.exclude = _pickup_rids(prop)
		for item: Dictionary in Catalog.physics_shapes(prop.kind, parts):
			query.shape = item.shape
			query.transform = pose * item.transform
			if not get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty():
				return false
	prop.support_id = int(prop.get_meta("home_support", -1))
	prop.simulation_enabled = multiplayer.is_server()
	prop.reset_home(pose, parts)
	return true


var pickup_serial: int = 0
var drop_expirations: Dictionary = {}


func _remove_drop(id: int) -> void:
	drop_expirations.erase(id)
	pickup_returns.erase(id)
	var prop: RumblePickup = pickups.get(id)
	if not prop or not prop.dynamic_drop:
		return
	if prop.holder_id != 0:
		_release_hold(prop.holder_id)
	if hovered == prop:
		hovered = null
	pickups.erase(id)
	prop.set_available(false)
	prop.queue_free()


func _clear_drops() -> void:
	for id: int in pickups.keys():
		if pickups[id].dynamic_drop:
			_remove_drop(id)
	drop_expirations.clear()
	if get_tree().process_frame.is_connected(_expire_drops):
		get_tree().process_frame.disconnect(_expire_drops)


func _expire_drops() -> void:
	if not multiplayer.is_server():
		return
	for id: int in drop_expirations.keys():
		var prop: RumblePickup = pickups.get(id)
		if prop and prop.holder_id != 0:
			continue
		if not prop or not prop.available or (_now() >= float(drop_expirations[id]) and prop.sleeping):
			_remove_drop(id)


func _break_piece(prop: RumblePickup, id: String) -> void:
	var descriptor := Catalog.component(prop.kind, id)
	var source := prop.component_world_transform(id)
	var pose := Transform3D(source.basis, source * descriptor.bounds.get_center())
	var motion := prop.linear_velocity + prop.angular_velocity.cross(pose.origin - prop.global_transform * prop.center_of_mass)
	var angular := prop.angular_velocity
	var parts := prop.remaining_parts.duplicate()
	parts.remove_at(parts.find(id))
	var holder := prop.holder_id
	prop.set_parts(parts)
	projectile_serial += 1
	var piece := _spawn_shot(projectile_serial, 0, prop.kind, id, 0.0, pose, motion)
	piece.angular_velocity = angular
	piece.armed = false
	if parts.is_empty():
		_release_hold(holder)
		prop.set_available(false)
		if prop.dynamic_drop:
			_remove_drop(prop.pickup_id)
		else:
			pickup_returns[prop.pickup_id] = _now() + 18.0
	elif actors.has(holder):
		actors[holder].set_weapon(prop.kind, parts)
	_settle_supported_props(prop)


func _spawn_shot(serial: int, owner: int, kind: String, component_id: String, charge: float, pose: Transform3D, motion: Vector3) -> RumbleProjectile:
	var shot := Shot.new()
	shot.projectile_id = serial
	shot.owner_id = owner
	shot.owner_body = actors.get(owner)
	shot.kind = kind
	shot.component_id = component_id
	shot.charged = charge
	shot.transform = pose
	shot.velocity = motion
	var spec := Catalog.component(kind, component_id)
	shot.heavy = bool(spec.heavy)
	shot.damage = float(spec.damage) * lerpf(1.0, 1.5, charge)
	shot.knockback = float(spec.knockback) * lerpf(1.0, 1.4, charge)
	shot.simulation_enabled = multiplayer.is_server()
	shot.contacted.connect(_shot_contact)
	shot.expired.connect(_remove_shot)
	add_child(shot)
	if multiplayer.is_server():
		var actor: RumbleActor = actors.get(owner)
		var exclusions: Array[RID] = []
		if actor:
			exclusions = actor.collision_rids()
		shot.arm(owner, exclusions)
		shot.angular_velocity = Vector3(2.0, 1.0, -1.5) / maxf(1.0, sqrt(shot.mass))
	projectiles[serial] = shot
	return shot


func _remove_shot(shot: RumbleProjectile) -> void:
	projectiles.erase(shot.projectile_id)
	shot.queue_free()


func _shot_contact(shot: RumbleProjectile, collider: Object, at: Vector3, _normal: Vector3) -> void:
	if phase not in ["running", "overtime"] or not is_instance_valid(shot) or not shot.armed:
		return
	var target := _actor_for(collider)
	if target and target.health > 0.0 and not shot.has_hit(target.actor_id):
		var incoming := -shot.impact_velocity.normalized()
		if target.counter_until >= _now() and target.get_aim_direction().dot(incoming) > 0.2:
			counter_scores[target.actor_id] = int(counter_scores.get(target.actor_id, 0)) + 1
			_broadcast("combat_event", ["parry", target.actor_id, shot.owner_id, at, shot.kind, shot.component_id])
			target.counter_until = 0.0
			if not shot.heavy:
				shot.deflect(target.actor_id, target.get_aim_direction(), target.collision_rids())
				return
			shot.damage *= 0.3
			shot.knockback *= 0.35
		shot.record_hit(target.actor_id)
		_damage(target, shot.owner_id, shot.damage, shot.impact_velocity.normalized() * shot.knockback, shot.kind, at)
	if shot.charged >= 0.8 and not shot.has_meta("burst_spent") and str(Catalog.component(shot.kind, shot.component_id).special) == "rocket":
		shot.set_meta("burst_spent", true)
		for nearby: RumbleActor in actors.values():
			var offset := nearby.position + Vector3.UP - at
			if nearby != target and offset.length() < 3.5 and _line_clear(at + _normal * 0.12, nearby.position + Vector3.UP):
				_damage(nearby, shot.owner_id, 28.0 * (1.0 - offset.length() / 3.5), offset.normalized() * 12.0, shot.kind)
		_broadcast("combat_event", ["burst", shot.owner_id, 0, at, shot.kind])
	var supply := _pickup_for(collider)
	if supply and supply.available and projectiles.size() < 64:
		var momentum := shot.mass * shot.impact_velocity.length()
		var part := supply.break_candidate(momentum)
		if not part.is_empty() and momentum > 45.0:
			_break_piece(supply, part)
	_broadcast("combat_event", ["impact", shot.owner_id, 0, at, shot.kind, shot.component_id])


func _damage(target: RumbleActor, attacker: int, amount: float, impulse: Vector3, weapon: String, at: Vector3 = Vector3.INF) -> void:
	if phase not in ["running", "overtime"] or target.health <= 0.0 or target.protected_until > _now() or target.actor_id == attacker:
		return
	target.health = maxf(0.0, target.health - amount)
	if impulse.length_squared() > 0.0001:
		target.apply_impulse(impulse.limit_length(20.0) * 8.0 + Vector3.UP * 12.0, at)
	var lethal := target.health <= 0.0
	_broadcast("combat_event", ["ko" if lethal else "hit", attacker, target.actor_id, target.position + Vector3.UP, weapon])
	if lethal:
		target.motor_enabled = false
		target.deaths += 1
		target.dead_until = _now() + 3.0
		var victim_streak := _get_killstreak(target.actor_id)
		victim_streak["kills"] = 0
		killstreaks[target.actor_id] = victim_streak
		burn_effects.erase(target.actor_id)
		if planes.has(target.actor_id):
			_remove_plane(target.actor_id)
		_release_hold(target.actor_id)
		charge_starts.erase(target.actor_id)
		if actors.has(attacker):
			actors[attacker].score += 1
			var attacker_streak := _get_killstreak(attacker)
			attacker_streak["kills"] = int(attacker_streak.get("kills", 0)) + 1
			killstreaks[attacker] = attacker_streak
			_grant_killstreak(attacker)
			_broadcast("announce", ["%s  >  %s" % [actors[attacker].nickname, target.nickname], "ko"])
		if phase == "overtime":
			var entries := standings()
			if entries.size() < 2 or entries[0].score > entries[1].score:
				_finish_round()


func _new_killstreak() -> Dictionary:
	return {"kills": 0, "available": [], "plane_ready": false, "plane_active": false, "radar_until": 0.0, "radar_next": 0.0, "hr_targets": 0, "hr_selected": [], "rifle_ammo": 0}


func _get_killstreak(id: int) -> Dictionary:
	var state: Variant = killstreaks.get(id)
	return state.duplicate(true) if state is Dictionary else _new_killstreak()


func _killstreak_name(tier: int) -> String:
	match tier:
		KILLSTREAK_PLANE: return "PAPERWORK AIRSTRIKE"
		KILLSTREAK_RADAR: return "SECURITY CAMERAS"
		KILLSTREAK_HR: return "HUMAN RESOURCE FIRING"
		KILLSTREAK_RIFLE: return "ACTIVE SHOOTER"
	return ""


func _grant_killstreak(id: int) -> void:
	var state := _get_killstreak(id)
	var tier := int(state.get("kills", 0))
	if tier not in [KILLSTREAK_PLANE, KILLSTREAK_RADAR, KILLSTREAK_HR, KILLSTREAK_RIFLE]:
		return
	var available: Array = state.get("available", [])
	available.append(tier)
	available.sort()
	state["available"] = available
	match tier:
		KILLSTREAK_RADAR:
			_broadcast("announce", ["The walls have ears", "kill"])
		KILLSTREAK_HR:
			_broadcast("announce", ["You're fired!", "kill"])
		KILLSTREAK_RIFLE:
			_broadcast("announce", ["There's an active shooter in the buildling.", "kill"])
	killstreaks[id] = state


func _top_killstreak(state: Dictionary) -> int:
	var available: Array = state.get("available", [])
	return int(available[available.size() - 1]) if not available.is_empty() else 0


func _activate_killstreak(id: int, actor: RumbleActor) -> bool:
	var state := _get_killstreak(id)
	var tier := _top_killstreak(state)
	if tier == 0:
		return false
	var available: Array = state.get("available", [])
	available.erase(tier)
	state["available"] = available
	var now := _now()
	match tier:
		KILLSTREAK_PLANE:
			if planes.has(id):
				return false
			state["plane_ready"] = false
			state["plane_active"] = true
			charge_starts.erase(id)
			actor.protected_until = 0.0
			_spawn_plane(id, actor.camera.global_position + actor.get_aim_direction() * 0.8, actor.aim_yaw, actor.aim_pitch, true)
		KILLSTREAK_RADAR:
			state["radar_until"] = now + RADAR_SECONDS
			state["radar_next"] = now
		KILLSTREAK_HR:
			state["hr_targets"] = 3
			state["hr_selected"] = []
		KILLSTREAK_RIFLE:
			state["rifle_ammo"] = RIFLE_ROUNDS
	killstreaks[id] = state
	return true


func _use_active_killstreak(id: int, payload: Dictionary) -> bool:
	var state := _get_killstreak(id)
	if planes.has(id):
		perform_action(id, "plane_detonate", payload)
		return true
	if int(state.get("rifle_ammo", 0)) > 0:
		perform_action(id, "rifle_fire", payload)
		return true
	if int(state.get("hr_targets", 0)) > 0:
		perform_action(id, "hr_target", payload)
		return true
	return false


func _update_radar_pings() -> void:
	var now := _now()
	for owner_id: int in killstreaks.keys():
		var streak := _get_killstreak(owner_id)
		var radar_until := float(streak.get("radar_until", 0.0))
		if radar_until <= 0.0:
			continue
		if now >= radar_until:
			streak["radar_until"] = 0.0
			streak["radar_next"] = 0.0
			killstreaks[owner_id] = streak
			_send_radar_ping(owner_id, [], 0.0)
			continue
		if now < float(streak.get("radar_next", 0.0)):
			continue
		var positions: Array[Vector3] = []
		for target: RumbleActor in actors.values():
			if target.actor_id != owner_id and target.health > 0.0:
				positions.append(target.position)
		streak["radar_next"] = now + RADAR_PING_INTERVAL
		killstreaks[owner_id] = streak
		_send_radar_ping(owner_id, positions, minf(RADAR_PING_INTERVAL, radar_until - now))


func _send_radar_ping(owner_id: int, positions: Array[Vector3], duration: float) -> void:
	if owner_id == multiplayer.get_unique_id():
		radar_ping(positions, duration)
	elif owner_id in _connected_recipients():
		radar_ping.rpc_id(owner_id, positions, duration)


@rpc("authority", "call_remote", "reliable")
func radar_ping(positions: Array, duration: float) -> void:
	local_radar_pings.clear()
	for position: Variant in positions:
		if position is Vector3 and position.is_finite():
			local_radar_pings.append(position)
	local_radar_until = _now() + maxf(0.0, duration)


func _spawn_plane(id: int, position: Vector3, yaw: float, pitch: float, authoritative: bool) -> PaperPlane:
	var aircraft := PaperPlane.new()
	aircraft.owner_id = id
	aircraft.remaining = PLANE_SECONDS
	aircraft.simulation_enabled = authoritative
	add_child(aircraft)
	aircraft.global_position = position
	aircraft.set_pilot_aim(yaw, pitch)
	planes[id] = aircraft
	return aircraft


func _detonate_plane(id: int) -> void:
	var plane: PaperPlane = planes.get(id)
	if not plane:
		return
	var at := plane.global_position
	_broadcast("combat_event", ["burst", id, 0, at, "plane_grenade"])
	for target: RumbleActor in actors.values():
		var offset := target.position + Vector3.UP - at
		if target.actor_id != id and offset.length() < 5.0 and _line_clear(at, target.position + Vector3.UP):
			var damage := 75.0 * (1.0 - offset.length() / 5.0)
			_damage(target, id, damage, offset.normalized() * 8.0, "plane_grenade", at)
	_remove_plane(id)


func _remove_plane(id: int) -> void:
	var plane: PaperPlane = planes.get(id)
	if plane:
		planes.erase(id)
		plane.queue_free()
	var streak := _get_killstreak(id)
	streak["plane_active"] = false
	killstreaks[id] = streak
	var actor: RumbleActor = actors.get(id)
	if actor and actor.is_local:
		actor.camera.make_current()


func _update_burn_effects(delta: float) -> void:
	for target_id: int in burn_effects.keys():
		var target: RumbleActor = actors.get(target_id)
		if not target or target.health <= 0.0:
			burn_effects.erase(target_id)
			continue
		var active: Array = []
		for burn: Dictionary in burn_effects[target_id]:
			burn["remaining"] = float(burn.remaining) - delta
			burn["tick"] = float(burn.tick) - delta
			while float(burn.tick) <= 0.0 and int(burn.ticks) < HR_BURN_TICKS:
				burn["tick"] = float(burn.tick) + 1.0
				burn["ticks"] = int(burn.ticks) + 1
				_damage(target, int(burn.attacker), 100.0 * 0.5 / float(HR_BURN_TICKS), Vector3.ZERO, "hr_fire", target.position + Vector3.UP)
			if float(burn.remaining) > 0.0 and target.health > 0.0:
				active.append(burn)
		if active.is_empty():
			burn_effects.erase(target_id)
		else:
			burn_effects[target_id] = active


func _line_clear(from: Vector3, to: Vector3) -> bool:
	var query := PhysicsRayQueryParameters3D.create(from, to, 1)
	return get_world_3d().direct_space_state.intersect_ray(query).is_empty()


@rpc("authority", "call_remote", "reliable")
func combat_event(kind: String, who: int, victim: int, at: Vector3, weapon: String, component_id: String = "") -> void:
	var actor: RumbleActor = actors.get(who)
	if actor:
		actor.animate_action(kind)
	if dedicated:
		return
	var material := "soft"
	if weapon != "shove" and Catalog.kinds().has(weapon):
		material = str(Catalog.spec(weapon).get("material", "plastic"))
	if not component_id.is_empty() and Catalog.kinds().has(weapon):
		material = str(Catalog.component(weapon, component_id).get("material", material))
	match kind:
		"burst":
			effects.burst(at, Color("ffd7a1") if weapon == "plane_grenade" else (Color("d8e9e2") if weapon == "extinguisher" else Color("fff6da")), 1.8)
			audio.play_impact("soft", at, 0.95)
		"hr_burn":
			effects.burst(at, Color("ef8247"), 0.7)
			audio.play_impact("soft", at, 0.5)
			if who == multiplayer.get_unique_id():
				ui.notify("PERFORMANCE REVIEW INITIATED", "info")
		"rifle_fire":
			effects.burst(at, Color("fff1c2"), 0.5)
			audio.play_launch(at, "metal", 0.5)
		"fire": audio.play_launch(at, material, 0.6)
		"pickup": audio.play_pickup(at, material, who == multiplayer.get_unique_id())
		"impact":
			effects.burst(at, Color("e9b45e"), 0.6)
			audio.play_impact(material, at, 0.55)
		"parry":
			effects.counter(at)
			audio.play_ui("full_charge", -4.0, 1.2)
			if who == multiplayer.get_unique_id():
				ui.notify("RETURN TO SENDER", "info")
		"hit", "ko":
			var target: RumbleActor = actors.get(victim)
			if target:
				target.impact_feedback(0.6)
			audio.play_damage(at, 0.6, kind == "ko", victim == multiplayer.get_unique_id(), who == multiplayer.get_unique_id())
			if who == multiplayer.get_unique_id():
				ui.hit_feedback(kind == "ko")
			if victim == multiplayer.get_unique_id():
				if target and actor:
					var local_direction := Basis(Vector3.UP, target.aim_yaw).inverse() * (actor.position - target.position)
					ui.damage_feedback(Vector2(local_direction.x, local_direction.z))
				ui.notify("You were reassigned by %s" % actor.nickname if kind == "ko" and actor else "Incoming complaint!", "damage")


func _connected_recipients() -> PackedInt32Array:
	var recipients := PackedInt32Array()
	var peer := multiplayer.multiplayer_peer as ENetMultiplayerPeer
	if not peer:
		return recipients
	for id in multiplayer.get_peers():
		if actors.has(id) and peer.get_peer(id).get_state() == ENetPacketPeer.STATE_CONNECTED:
			recipients.append(id)
	return recipients


func _broadcast(method: String, arguments: Array) -> void:
	callv(method, arguments)
	# ENet can already have closed other peers when a disconnect callback fires.
	for id in _connected_recipients():
		callv("rpc_id", [id, method] + arguments)


@rpc("authority", "call_remote", "reliable")
func announce(text: String, kind: String = "info") -> void:
	if ui:
		ui.notify(text, kind)


func _process(delta: float) -> void:
	if connecting and _now() > connection_deadline:
		leave_session("Connection timed out. Check the address and UDP port.")
	if phase == "lobby":
		return
	if multiplayer.is_server():
		if phase in ["running", "overtime"]:
			_update_radar_pings()
			_update_burn_effects(delta)
		for id: int in pending_peers.keys():
			if _now() > float(pending_peers[id]):
				pending_peers.erase(id)
				(multiplayer.multiplayer_peer as ENetMultiplayerPeer).disconnect_peer(id)
		if arena.navigation_ready:
			remaining = maxf(0.0, remaining - delta)
		if remaining <= 0.0:
			match phase:
				"warmup":
					phase = "running"
					remaining = match_duration
					_broadcast("announce", ["OFFICE RUMBLE / OPEN FOR BUSINESS", "info"])
				"running":
					var entries := standings()
					if entries.size() > 1 and entries[0].score == entries[1].score and entries[0].score > 0:
						phase = "overtime"
						remaining = 30.0
						_broadcast("announce", ["OVERTIME / TAKE THE OUTRIGHT LEAD", "info"])
					else:
						_finish_round()
				"overtime": _finish_round()
				"results": _begin_round()
		if phase == "running":
			next_event -= delta
			event_remaining = maxf(0.0, event_remaining - delta)
			if event_remaining <= 0.0:
				event_name = ""
			if next_event <= 5.0 and not supply_warning:
				supply_warning = true
				event_name = "SUPPLY DROP IN 5 / FIND YOUR NEXT WEAPON"
			if next_event <= 0.0:
				for prop: RumblePickup in pickups.values():
					if not prop.dynamic_drop:
						if not _restore_supply(prop):
							pickup_returns[prop.pickup_id] = _now() + 2.0
				next_event = 45.0
				supply_warning = false
				event_remaining = 4.0
				event_name = "BUDGET APPROVED / ALL SUPPLIES RESTOCKED"
				_broadcast("announce", [event_name, "info"])
		for id: int in pickup_returns.keys():
			if _now() >= float(pickup_returns[id]):
				if pickups.has(id) and not pickups[id].dynamic_drop:
					if not _restore_supply(pickups[id]):
						pickup_returns[id] = _now() + 2.0
						continue
				pickup_returns.erase(id)
	else:
		remaining = maxf(0.0, remaining - delta)
	if ui:
		_update_local_ui(delta)


func _finish_round() -> void:
	phase = "results"
	remaining = 12.0
	charge_starts.clear()
	burn_effects.clear()
	for id: int in planes.keys():
		_remove_plane(id)
	for shot: RumbleProjectile in projectiles.values():
		shot.simulation_enabled = false
		shot.queue_free()
	projectiles.clear()
	_broadcast("announce", ["PERFORMANCE REVIEWS ARE IN", "info"])
	if ui:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		_update_local_ui(0.0)


func standings() -> Array:
	var entries: Array = []
	for actor: RumbleActor in actors.values():
		entries.append({"id": actor.actor_id, "name": actor.nickname, "score": actor.score, "deaths": actor.deaths, "counters": int(counter_scores.get(actor.actor_id, 0))})
	entries.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.score > b.score if a.score != b.score else a.id < b.id)
	return entries


func _update_local_ui(delta: float) -> void:
	var actor: RumbleActor = actors.get(multiplayer.get_unique_id())
	if not actor:
		return
	if phase == "results":
		ui.set_meta("is_host", multiplayer.is_server())
		var entries := standings()
		var winner := "%s / EMPLOYEE OF THE ROUND" % entries[0].name if not entries.is_empty() else "NO EMPLOYEE OF THE ROUND"
		if entries.size() > 1 and entries[0].score == entries[1].score:
			winner = "SHARED CREDIT / A DRAW"
		ui.show_results(entries, winner, remaining)
		local_charge = -1.0
		audio.stop_charge()
		return
	if local_charge >= 0.0 and (actor.health <= 0.0 or actor.weapon_kind.is_empty()):
		local_charge = -1.0
		audio.stop_charge()
	var selected: RumblePickup
	hovered_piece = null
	if _input_active() and actor.health > 0.0:
		var from := actor.camera.global_position
		var query := PhysicsRayQueryParameters3D.create(from, from + actor.get_aim_direction() * 3.4, 1 | 4 | 8)
		query.exclude = actor.collision_rids()
		var held: RumblePickup = pickups.get(int(held_bodies.get(actor.actor_id, -1)))
		if held:
			query.exclude = actor.collision_rids() + _pickup_rids(held)
		var hit := get_world_3d().direct_space_state.intersect_ray(query)
		selected = _pickup_for(hit.get("collider"))
		if selected and (selected.holder_id != 0 or not selected.available):
			selected = null
		hovered_piece = hit.get("collider") as RumbleProjectile
		if hovered_piece and hovered_piece.armed:
			hovered_piece = null
	if selected != hovered:
		if is_instance_valid(hovered):
			hovered.set_highlight(false)
		hovered = selected
		if hovered:
			hovered.set_highlight(true)
	var charge := clampf((_now() - local_charge) / 0.9, 0.0, 1.0) if local_charge >= 0.0 else 0.0
	if local_charge >= 0.0:
		audio.update_charge(charge)
	var attack_binding := ui._binding("attack", "LMB")
	var prompt := "%s  GRAB %s" % [ui._binding("interact", "E"), Catalog.spec(hovered.kind).title] if hovered else ""
	if hovered_piece:
		prompt = "%s  RECOVER %s" % [ui._binding("interact", "E"), Catalog.component(hovered_piece.kind, hovered_piece.component_id).title]
	var active_plane: PaperPlane = planes.get(actor.actor_id)
	var streak := _get_killstreak(actor.actor_id)
	var available_tiers: Array[int] = []
	for tier: Variant in streak.get("available", []):
		var value := int(tier)
		if value in [KILLSTREAK_PLANE, KILLSTREAK_RADAR, KILLSTREAK_HR, KILLSTREAK_RIFLE]:
			available_tiers.append(value)
	var active_tiers: Array[int] = []
	if active_plane or bool(streak.get("plane_active", false)):
		active_tiers.append(KILLSTREAK_PLANE)
	var radar_remaining := maxf(0.0, float(streak.get("radar_until", 0.0)) - _now())
	if radar_remaining > 0.0:
		active_tiers.append(KILLSTREAK_RADAR)
	if int(streak.get("hr_targets", 0)) > 0:
		active_tiers.append(KILLSTREAK_HR)
	if int(streak.get("rifle_ammo", 0)) > 0:
		active_tiers.append(KILLSTREAK_RIFLE)
	var next_tier := available_tiers[available_tiers.size() - 1] if not available_tiers.is_empty() else 0
	var killstreak_binding := ui._binding("shove", "F")
	if active_plane:
		streak["plane_remaining"] = active_plane.remaining
		prompt = "%s / %s DETONATE / WASD STEER / %02d SECONDS" % [attack_binding, killstreak_binding, ceili(active_plane.remaining)]
	elif int(streak.get("rifle_ammo", 0)) > 0:
		prompt = "%s  FIRE M16 / %d ROUNDS / 2 SHOTS TO KO" % [killstreak_binding, int(streak.rifle_ammo)]
	elif int(streak.get("hr_targets", 0)) > 0:
		prompt = "AIM AT AN EMPLOYEE / %s  FIRE THEM / %d LEFT" % [killstreak_binding, int(streak.hr_targets)]
	elif next_tier > 0:
		prompt = "%s  ACTIVATE %s" % [killstreak_binding, _killstreak_name(next_tier)]
	var held: RumblePickup = pickups.get(int(held_bodies.get(actor.actor_id, -1)))
	if held and not held.remaining_parts.is_empty():
		held.set_component_highlight(held.remaining_parts[0], local_charge >= 0.0)
	var event := event_name
	if phase == "warmup":
		event = "ORIENTATION / FIND YOUR BALANCE / %d" % ceili(remaining)
	elif phase == "overtime":
		event = "OVERTIME / TAKE THE OUTRIGHT LEAD"
	var next_part := str(Catalog.component(actor.weapon_kind, actor.remaining_parts[0]).title) if not actor.remaining_parts.is_empty() else ""
	ui.update_killstreaks(available_tiers, active_tiers, next_tier)
	ui.update_hud({"health": actor.health, "score": actor.score, "time": remaining, "phase": phase, "room": arena.room_name(actor.position), "weapon": Catalog.spec(actor.weapon_kind).title if not actor.weapon_kind.is_empty() else "EMPTY HANDED", "ammo": actor.ammo, "next_part": next_part, "charge": charge, "counter_ready": _now() >= float(counter_ready.get(actor.actor_id, 0.0)), "protected": actor.protected_until > _now(), "brace": _input_active() and Input.is_action_pressed("slide"), "prompt": prompt, "event": event, "alive": actor.health > 0.0, "streak": streak, "radar_remaining": radar_remaining})
	var map_pings: Array[Vector3] = []
	if _now() < local_radar_until:
		map_pings = local_radar_pings
	else:
		local_radar_pings.clear()
	ui.update_minimap(arena, actor.position, actor.aim_yaw, map_pings)
	ui.set_scoreboard(standings(), Input.is_action_pressed("scoreboard") and not menu.is_open)
	var speed := Vector2(actor.velocity.x, actor.velocity.z).length()
	if speed > 1.0 and actor.is_on_floor() and actor.health > 0.0:
		footsteps += delta * speed
		if footsteps >= 2.8:
			footsteps = 0.0
			audio.play_footstep("carpet", actor.position, true, speed > 6.0)


func _snapshot() -> Dictionary:
	_expire_drops()
	var people: Array = []
	var shots: Array = []
	var flying_planes: Array = []
	var supplies: Array = []
	var drops: Array = []
	var now := _now()
	for actor: RumbleActor in actors.values():
		var streak := _get_killstreak(actor.actor_id)
		streak["radar_remaining"] = maxf(0.0, float(streak.get("radar_until", 0.0)) - now)
		people.append({"id": actor.actor_id, "name": actor.nickname, "bot": actor.is_bot, "rig": actor.capture_physics(), "held": int(held_bodies.get(actor.actor_id, -1)), "y": actor.aim_yaw, "a": actor.aim_pitch, "hp": actor.health, "s": actor.score, "d": actor.deaths, "w": actor.weapon_kind, "parts": actor.remaining_parts.duplicate(), "protect": maxf(0.0, actor.protected_until - now), "counter": maxf(0.0, actor.counter_until - now), "ready": maxf(0.0, float(counter_ready.get(actor.actor_id, 0.0)) - now), "dead": maxf(0.0, actor.dead_until - now), "charging": charge_starts.has(actor.actor_id), "charge": clampf((now - float(charge_starts.get(actor.actor_id, now))) / 0.9, 0.0, 1.0), "ks": streak})
	for owner_id: int in planes:
		var plane: PaperPlane = planes[owner_id]
		flying_planes.append({"owner": owner_id, "transform": plane.global_transform, "yaw": plane.aim_yaw, "pitch": plane.aim_pitch, "remaining": plane.remaining})
	for shot: RumbleProjectile in projectiles.values():
		var item := shot.capture_physics()
		item.merge({"id": shot.projectile_id, "owner": shot.owner_id, "kind": shot.kind, "component": shot.component_id, "charge": shot.charged})
		shots.append(item)
	for prop: RumblePickup in pickups.values():
		var item := prop.capture_physics()
		item.merge({"id": prop.pickup_id, "kind": prop.kind, "parts": prop.remaining_parts.duplicate(), "available": prop.available, "support": prop.support_id, "holder": prop.holder_id})
		if prop.dynamic_drop:
			drops.append(item)
		else:
			supplies.append(item)
	return {"frame": snapshot_serial, "round": round_number, "phase": phase, "time": remaining, "actors": people, "shots": shots, "planes": flying_planes, "supplies": supplies, "drops": drops, "event": event_name, "counters": counter_scores}


@rpc("authority", "reliable")
func initial_state(state: Dictionary) -> void:
	snapshot_parts.clear()
	# The reliable baseline can overtake older motion packets on channel 3.
	last_snapshot = int(state.frame)
	_apply_snapshot(state, true)
	_enter_match()
	print("Rumble joined: %d employees, round %d" % [actors.size(), round_number])


func _send_snapshot() -> void:
	# Keep UDP datagrams below the MTU. A lost partial frame never blocks the next.
	snapshot_serial += 1
	var encoded := var_to_bytes(_snapshot())
	set_meta("snapshot_decoded_bytes", encoded.size())
	if encoded.size() > 262144:
		push_error("Physics snapshot exceeds decoded frame budget: %d / 262144 bytes" % encoded.size())
		return
	var packet := encoded.compress(FileAccess.COMPRESSION_DEFLATE)
	var count := ceili(float(packet.size()) / 960.0)
	set_meta("snapshot_compressed_bytes", packet.size())
	set_meta("snapshot_fragments", count)
	if count < 1 or count > 64:
		push_error("Physics snapshot exceeds fragment budget: %d / 64 fragments, %d bytes" % [count, packet.size()])
		return
	for index in count:
		for id in _connected_recipients():
			world_snapshot.rpc_id(id, snapshot_serial, index, count, packet.slice(index * 960, (index + 1) * 960))


@rpc("authority", "call_remote", "unreliable", 3)
func world_snapshot(frame: int, index: int, count: int, packet: PackedByteArray) -> void:
	if connecting or phase == "lobby" or frame <= last_snapshot or count < 1 or count > 64 or index < 0 or index >= count or packet.is_empty() or packet.size() > 960:
		return
	for old: int in snapshot_parts.keys():
		if frame < old - 3:
			return
	if not snapshot_parts.has(frame):
		snapshot_parts[frame] = {"count": count}
	if snapshot_parts[frame]["count"] != count:
		return
	snapshot_parts[frame][index] = packet
	if snapshot_parts[frame].size() == count + 1:
		var complete := PackedByteArray()
		for part in count:
			complete.append_array(snapshot_parts[frame][part])
		var decoded := complete.decompress_dynamic(262144, FileAccess.COMPRESSION_DEFLATE)
		var state: Variant = bytes_to_var(decoded) if not decoded.is_empty() else null
		if state is Dictionary and state.get("frame") == frame:
			last_snapshot = frame
			_apply_snapshot(state)
	for old: int in snapshot_parts.keys():
		if old <= last_snapshot or old < frame - 3:
			snapshot_parts.erase(old)


func _apply_snapshot(state: Dictionary, force_snap: bool = false) -> void:
	var new_round := round_number != int(state.round)
	if new_round:
		local_radar_pings.clear()
		local_radar_until = 0.0
	var previous_phase := phase
	round_number = state.round
	phase = state.phase
	if ui and previous_phase != phase:
		if phase == "results":
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		elif phase == "warmup":
			ui.show_match()
			if not menu.is_open and DisplayServer.get_name() != "headless":
				Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	remaining = state.time
	event_name = state.event
	counter_scores = state.counters
	held_bodies.clear()
	var present: Array = []
	for data: Dictionary in state.actors:
		var id := int(data.id)
		present.append(id)
		var fresh := not actors.has(id)
		var actor: RumbleActor = actors.get(id)
		if fresh:
			actor = _spawn_actor(id, data.name, data.bot)
		var revived := actor.health <= 0.0 and float(data.hp) > 0.0
		actor.simulation_enabled = false
		if force_snap or fresh or new_round or revived:
			if actor.is_local:
				local_yaw = data.y
				local_pitch = data.a
		if not actor.is_local:
			actor.aim_yaw = data.y
			actor.aim_pitch = data.a
		actor.apply_physics(data.rig, force_snap or fresh or new_round or revived)
		actor.health = data.hp
		actor.motor_enabled = float(data.hp) > 0.0
		actor.score = data.s
		actor.deaths = data.d
		actor.protected_until = _now() + float(data.protect)
		actor.counter_until = _now() + float(data.counter)
		actor.dead_until = _now() + float(data.dead)
		var streak_data: Variant = data.get("ks", _new_killstreak())
		var replicated_streak: Dictionary = streak_data.duplicate(true) if streak_data is Dictionary else _new_killstreak()
		replicated_streak["radar_until"] = _now() + float(replicated_streak.get("radar_remaining", 0.0))
		killstreaks[id] = replicated_streak
		counter_ready[id] = _now() + float(data.ready)
		var held := int(data.held)
		actor.set_meta("physical_hold", held >= 0)
		if held >= 0:
			held_bodies[id] = held
		if actor.weapon_kind != data.w or actor.remaining_parts != PackedStringArray(data.parts):
			actor.set_weapon(data.w, PackedStringArray(data.parts))
		actor.set_meta("charging", bool(data.get("charging", false)))
		actor.set_meta("charge_progress", float(data.get("charge", 0.0)))
	for id: int in actors.keys():
		if id not in present:
			_remove_actor(id)
	var shot_ids: Array = []
	for data: Dictionary in state.shots:
		shot_ids.append(int(data.id))
		var shot: RumbleProjectile = projectiles.get(int(data.id))
		var fresh := not is_instance_valid(shot)
		if not shot:
			shot = _spawn_shot(data.id, data.owner, data.kind, data.component, data.charge, data.t, data.v)
		shot.simulation_enabled = false
		shot.apply_physics(data, force_snap or fresh or new_round)
		shot.owner_id = data.owner
		shot.owner_body = actors.get(int(data.owner))
	for id: int in projectiles.keys():
		if id not in shot_ids:
			_remove_shot(projectiles[id])
	var active_planes: Array[int] = []
	for plane_data: Dictionary in state.get("planes", []):
		var owner_id := int(plane_data.owner)
		if not actors.has(owner_id):
			continue
		active_planes.append(owner_id)
		var pose: Transform3D = plane_data.transform
		var plane: PaperPlane = planes.get(owner_id)
		if not plane:
			plane = _spawn_plane(owner_id, pose.origin, float(plane_data.yaw), float(plane_data.pitch), false)
		plane.simulation_enabled = false
		plane.apply_network_state({"transform": pose, "yaw": plane_data.yaw, "pitch": plane_data.pitch, "remaining": plane_data.remaining})
	for owner_id: int in planes.keys():
		if owner_id not in active_planes:
			_remove_plane(owner_id)
	var drop_ids: Array = []
	for data: Dictionary in state.drops:
		var id := int(data.id)
		drop_ids.append(id)
		var prop: RumblePickup = pickups.get(id)
		var fresh := not is_instance_valid(prop)
		if not prop:
			prop = Pickup.new()
			prop.pickup_id = id
			prop.kind = data.kind
			prop.dynamic_drop = true
			prop.simulation_enabled = false
			prop.set_parts(PackedStringArray(data.parts))
			add_child(prop)
			pickups[id] = prop
		prop.simulation_enabled = false
		var changed := prop.remaining_parts != PackedStringArray(data.parts)
		if changed:
			prop.set_parts(PackedStringArray(data.parts))
		prop.holder_id = int(data.holder)
		prop.support_id = int(data.support)
		prop.set_available(bool(data.available))
		prop.apply_physics(data, force_snap or fresh or new_round or changed)
	for data: Dictionary in state.supplies:
		var prop: RumblePickup = pickups.get(int(data.id))
		if prop:
			prop.simulation_enabled = false
			prop.support_id = int(data.support)
			prop.holder_id = int(data.holder)
			var changed := prop.remaining_parts != PackedStringArray(data.parts)
			var restored := not prop.available and bool(data.available)
			if changed:
				prop.set_parts(PackedStringArray(data.parts))
			if prop.available != bool(data.available):
				prop.set_available(bool(data.available))
			prop.apply_physics(data, force_snap or new_round or changed or restored)
	for prop: RumblePickup in pickups.values():
		if prop.dynamic_drop:
			if prop.pickup_id not in drop_ids:
				_remove_drop(prop.pickup_id)


func _run_smoke() -> void:
	var deadline := _now() + 30.0
	while not arena.navigation_ready and _now() < deadline:
		await get_tree().physics_frame
	if not arena.navigation_ready or not arena.validate_navigation():
		push_error("Rumble smoke: navigation failed")
		get_tree().quit(1)
		return
	phase = "running"
	remaining = 60.0
	await get_tree().create_timer(12.0).timeout
	var score := 0
	for actor: RumbleActor in actors.values():
		score += actor.score
	if actors.size() < 2 or projectile_serial < 5:
		push_error("Rumble smoke: bots failed to engage (%d shots)" % projectile_serial)
		get_tree().quit(1)
		return
	print("RUMBLE SMOKE PASS: %d employees, %d shots, %d KOs, %d supplies" % [actors.size(), projectile_serial, score, pickups.size()])
	leave_session()
	get_tree().quit(0)
