extends Node3D

const PLAYER_SCENE := preload("res://scenes/Player.tscn")
const CORPSE_SCENE := preload("res://scenes/objects/PlayerCorpse.tscn")
const PORT := 7777
const MAX_PLAYERS := 8
const MATCH_LENGTH := 300.0
const RECAP_LENGTH := 12.0
const COUNTDOWN_LENGTH := 5.0
const RIGID_SNAPSHOT_INTERVAL := 0.05
const RIGID_INTERPOLATION_DELAY_MS := 125
const RIGID_MAX_EXTRAPOLATION_MS := 50
const RIGID_TRACK_MAX_SAMPLES := 12
const RIGID_CLOCK_SYNC_INTERVAL := 0.5
const REGISTRATION_TIMEOUT_MS := 10000
const RIGID_FLAG_HELD := 1
const RIGID_FLAG_SLEEPING := 2
const RIGID_FLAG_FROZEN := 4

enum MatchPhase { LOBBY, RUNNING, RECAP, COUNTDOWN }
enum ChaosEvent { NONE, EARTHQUAKE, BLACKOUT, SPRINKLERS, LOW_GRAVITY, DOWNSIZING }
enum RoundModifier { STANDARD, LIGHTWEIGHT, HEAVYWEIGHT, BOUNCY, FRAGILE, TURBO, CORPSE_CANNON }

const CHAOS_EVENT_NAMES := ["", "STRUCTURAL INSTABILITY", "UNSCHEDULED OUTAGE", "SPRINKLER FAILURE", "GRAVITY AUDIT", "MANDATORY DOWNSIZING"]
const CHAOS_MODIFIER_NAMES := ["STANDARD POLICY", "PAPERWEIGHT OFFICE", "EXECUTIVE WEIGHT", "BOUNCE BENEFITS", "FRAGILE MORALE", "EXPEDITED WORKFLOW", "CORPSE CANNON"]

@onready var players: Node3D = $Players
@onready var corpses: Node3D = $Corpses
@onready var lobby: Control = $UI/Lobby
@onready var address_input: LineEdit = $UI/Lobby/Panel/VBox/Address
@onready var name_input: LineEdit = $UI/Lobby/Panel/VBox/Name
@onready var status_label: Label = $UI/Lobby/Panel/VBox/Status
@onready var hud: Control = $UI/HUD
@onready var health_label: Label = $UI/HUD/Health
@onready var timer_label: Label = $UI/HUD/Timer
@onready var score_label: Label = $UI/HUD/Score
@onready var notice_label: Label = $UI/HUD/Notice
@onready var prompt_label: Label = $UI/HUD/Prompt
@onready var charge_bar: ProgressBar = $UI/HUD/Charge
@onready var damage_overlay: ColorRect = $UI/HUD/DamageOverlay
@onready var hit_marker: Label = $UI/HUD/HitMarker
@onready var held_preview: HeldObjectPreview = $UI/HUD/HeldObjectCard
@onready var recap: Control = $UI/Recap
@onready var recap_title: Label = $UI/Recap/Panel/VBox/Title
@onready var recap_winner: Label = $UI/Recap/Panel/VBox/Winner
@onready var leaderboard: VBoxContainer = $UI/Recap/Panel/VBox/Leaderboard
@onready var recap_countdown: Label = $UI/Recap/Panel/VBox/Countdown
@onready var office_map: Node3D = $OfficeMap
@onready var audio: GameAudio = $Audio
@onready var visual_effects: VisualEffects = $VisualEffects
@onready var chaos_label: Label = $UI/HUD/Chaos
@onready var chaos_event_label: Label = $UI/HUD/ChaosEvent

var roster: Dictionary = {}
var scores: Dictionary = {}
var match_time := MATCH_LENGTH
var match_running := false
var match_phase := MatchPhase.LOBBY
var phase_remaining := 0.0
var round_id := 1
var recap_scores: Dictionary = {}
var recap_roster: Dictionary = {}
var phase_sync_accumulator := 0.0
var match_duration := MATCH_LENGTH
var recap_duration := RECAP_LENGTH
var countdown_duration := COUNTDOWN_LENGTH
var notice_until := 0
var corpse_serial := 0
var accepted_player_states: Dictionary = {}
var accepted_player_times: Dictionary = {}
var accepted_player_pitches: Dictionary = {}
var held_by_player: Dictionary = {}
var holder_by_object: Dictionary = {}
var rigid_sync_accumulator := 0.0
var rigid_snapshot_frame := 0
var last_rigid_snapshot_frame := -1
var pending_rigid_frames: Dictionary = {}
var rigid_clock_offset_ms := 0.0 # Server clock minus local clock.
var rigid_clock_target_offset_ms := 0.0
var rigid_clock_initialized := false
var rigid_clock_sync_accumulator := 0.0
var rigid_clock_samples: Array[Dictionary] = []
var rigid_render_time_ms := 0.0
var rigid_tracks: Dictionary = {}
var rigid_terminal_epochs: Dictionary = {}
var network_smoke_host := false
var network_smoke_client := false
var network_smoke_initial_prop_count := 0
var listen_port := PORT
var last_countdown_second := -1
var last_match_tick := -1
var dedicated_server := false
var dedicated_smoke_host := false
var dedicated_smoke_client := false
var bind_address := "0.0.0.0"
var pending_registrations: Dictionary = {}
var chaos_event := ChaosEvent.NONE
var chaos_event_remaining := 0.0
var chaos_event_cooldown := 22.0
var chaos_modifier := RoundModifier.STANDARD
var chaos_hostility := 0.0
var chaos_revision := 0
var chaos_seed := 1
var chaos_rng := RandomNumberGenerator.new()
var chaos_impulse_accumulator := 0.0
var chaos_sync_accumulator := 0.0
var final_minute_active := false
var final_purge_triggered := false
var session_menu: SessionMenu
var match_guide: CanvasLayer
var practice_mode := false
var connecting := false
var connection_started := 0
var cancel_connection: Button


func _ready() -> void:
	var arguments := OS.get_cmdline_user_args()
	dedicated_server = "--dedicated-server" in arguments or "--dedicated-network-smoke" in arguments
	dedicated_smoke_host = "--dedicated-network-smoke" in arguments
	if not _parse_network_arguments(arguments):
		get_tree().quit(2)
		return
	if dedicated_server and DisplayServer.get_name() != "headless":
		push_error("Dedicated server mode requires Godot's --headless option")
		get_tree().quit(2)
		return
	var host_button: Button = $UI/Lobby/Panel/VBox/Host
	var join_button: Button = $UI/Lobby/Panel/VBox/Join
	if not dedicated_server:
		_setup_session_ui()
		host_button.pressed.connect(_host_game)
		join_button.pressed.connect(_join_game)
		for button in [host_button, join_button]:
			button.mouse_entered.connect(audio.play_ui.bind("ui_hover", -8.0, 1.0))
			button.pressed.connect(audio.play_ui.bind("ui_press", -5.0, 1.0))
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)
	hud.visible = false
	if dedicated_server:
		$UI.visible = false
		held_preview.set_process(false)
		($UI/HUD/HeldObjectCard/Margin/VBox/Preview/Viewport as SubViewport).render_target_update_mode = SubViewport.UPDATE_DISABLED
		call_deferred("_start_dedicated_server")
	elif "--host-network-smoke" in arguments:
		network_smoke_host = true
		listen_port = PORT + 1
		call_deferred("_host_game")
	elif "--smoke-spawns" in arguments:
		call_deferred("_run_spawn_smoke")
	elif "--smoke-map-layout" in arguments:
		call_deferred("_run_map_layout_smoke")
	elif "--smoke-audio" in arguments:
		call_deferred("_run_audio_smoke")
	elif "--smoke-chaos" in arguments:
		call_deferred("_run_chaos_smoke")
	elif "--host" in arguments:
		call_deferred("_host_game")
	else:
		for argument in arguments:
			if argument.begins_with("--join-dedicated-network-smoke="):
				dedicated_smoke_client = true
				listen_port = PORT + 2
				address_input.text = argument.trim_prefix("--join-dedicated-network-smoke=")
				call_deferred("_join_game")
				break
			if argument.begins_with("--join-network-smoke="):
				network_smoke_client = true
				listen_port = PORT + 1
				address_input.text = argument.trim_prefix("--join-network-smoke=")
				call_deferred("_join_game")
				break
			if argument.begins_with("--join="):
				address_input.text = argument.trim_prefix("--join=")
				call_deferred("_join_game")
				break


func _setup_session_ui() -> void:
	session_menu = preload("res://scripts/ui/session_menu.gd").new()
	add_child(session_menu)
	session_menu.leave_requested.connect(_leave_session)
	name_input.text = session_menu.player_name
	address_input.text = session_menu.server_address
	lobby.visibility_changed.connect(func() -> void: session_menu.set_match_active(not lobby.visible))
	match_guide = preload("res://scripts/ui/match_guide.gd").new()
	add_child(match_guide)
	var practice := Button.new()
	practice.text = "EMPLOYEE ORIENTATION / SOLO PRACTICE"
	practice.pressed.connect(_start_practice)
	$UI/Lobby/Panel/VBox.add_child(practice)
	cancel_connection = Button.new()
	cancel_connection.text = "CANCEL CONNECTION"
	cancel_connection.visible = false
	cancel_connection.pressed.connect(func() -> void: _cancel_connection("Connection cancelled"))
	$UI/Lobby/Panel/VBox.add_child(cancel_connection)
	if get_tree().has_meta("session_message"):
		status_label.text = str(get_tree().get_meta("session_message"))
		get_tree().remove_meta("session_message")


func _set_connecting(active: bool) -> void:
	connecting = active
	connection_started = Time.get_ticks_msec()
	for node in $UI/Lobby/Panel/VBox.get_children():
		if node is Button:
			node.disabled = active and node != cancel_connection
	cancel_connection.visible = active


func _cancel_connection(message: String) -> void:
	var peer := multiplayer.multiplayer_peer as ENetMultiplayerPeer
	if peer:
		peer.close()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	_set_connecting(false)
	status_label.text = message


func _on_server_disconnected() -> void:
	get_tree().set_meta("session_message", "The host disconnected. You can host or join another office.")
	_leave_session()


func _leave_session() -> void:
	if session_menu:
		session_menu.save_settings()
	var peer := multiplayer.multiplayer_peer as ENetMultiplayerPeer
	if peer:
		peer.close()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	audio.set_ambience(false)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().call_deferred("reload_current_scene")


func _start_practice() -> void:
	if connecting or not lobby.visible:
		return
	practice_mode = true
	_host_game()
	if not match_running:
		practice_mode = false
		return
	var player := players.get_node_or_null("Player1") as OfficePlayer
	player.snap_to_state(Transform3D(Basis(Vector3.UP, PI), match_guide.PRACTICE_SPAWN))
	accepted_player_states[1] = player.global_transform
	match_guide.start_practice()


func _parse_network_arguments(arguments: PackedStringArray) -> bool:
	for argument in arguments:
		if argument.begins_with("--port="):
			var value := argument.trim_prefix("--port=")
			if not value.is_valid_int() or value.to_int() < 1 or value.to_int() > 65535:
				push_error("Invalid UDP port: %s" % value)
				return false
			listen_port = value.to_int()
		elif argument.begins_with("--bind="):
			bind_address = argument.trim_prefix("--bind=").strip_edges()
			if bind_address.is_empty():
				push_error("Dedicated server bind address cannot be empty")
				return false
	if dedicated_smoke_host:
		listen_port = PORT + 2
	return true


func _exit_tree() -> void:
	var peer := multiplayer.multiplayer_peer as ENetMultiplayerPeer
	if peer:
		peer.close()
	if dedicated_server:
		print("Dedicated server stopped")


func _run_audio_smoke() -> void:
	await get_tree().process_frame
	if not audio.validate_library():
		push_error("Audio smoke test could not load the curated sound library")
		return
	var before := audio.events_played
	audio.play_ui("ui_press")
	audio.play_impact("metal", Vector3.ZERO, 0.8)
	audio.play_footstep("carpet", Vector3.ZERO, true)
	audio.start_charge()
	audio.update_charge(1.0)
	audio.stop_charge()
	if audio.events_played - before != 4:
		push_error("Audio smoke test did not exercise all playback paths")
		return
	print("Audio smoke test loaded the library and exercised local, spatial, and looping playback")


func _run_chaos_smoke() -> void:
	await get_tree().physics_frame
	var fixture: OfficeProp
	var test_body: RigidBody3D
	for node in get_tree().get_nodes_in_group("destructible_prop"):
		var prop := node as OfficeProp
		if not prop:
			continue
		if not test_body:
			test_body = prop
		if prop.kind == OfficeProp.Kind.FLUORESCENT_FIXTURE:
			fixture = prop
			break
	if not fixture or not test_body:
		push_error("Chaos smoke could not find its test props")
		return
	var base_mass := test_body.mass
	chaos_modifier = RoundModifier.LIGHTWEIGHT
	chaos_event = ChaosEvent.BLACKOUT
	_apply_chaos_world_state()
	if fixture.powered or test_body.mass >= base_mass * 0.5:
		push_error("Chaos smoke did not apply blackout and lightweight policy")
		return
	chaos_event = ChaosEvent.SPRINKLERS
	_apply_chaos_world_state()
	if not fixture.powered or not office_map.has_node("ChaosSprinklers"):
		push_error("Chaos smoke did not restore lighting and create sprinklers")
		return
	chaos_event = ChaosEvent.LOW_GRAVITY
	_apply_chaos_world_state()
	if test_body.gravity_scale > 0.3:
		push_error("Chaos smoke did not lower rigid-body gravity")
		return
	chaos_event = ChaosEvent.NONE
	chaos_modifier = RoundModifier.STANDARD
	_apply_chaos_world_state()
	if not is_equal_approx(test_body.mass, base_mass) or not is_equal_approx(test_body.gravity_scale, 1.0) or office_map.has_node("ChaosSprinklers"):
		push_error("Chaos smoke did not restore standard office policy")
		return
	print("Chaos smoke applied and restored blackout, sprinklers, low gravity, and mass policy")


func _run_spawn_smoke() -> void:
	await get_tree().physics_frame
	var spawns := get_tree().get_nodes_in_group("player_spawn")
	if spawns.size() != MAX_PLAYERS:
		push_error("Spawn smoke test expected %d markers, found %d" % [MAX_PLAYERS, spawns.size()])
		return
	var blocker := StaticBody3D.new()
	blocker.position = (spawns[0] as Marker3D).global_position
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(1.4, 1.8, 1.4)
	collision.shape = shape
	blocker.add_child(collision)
	add_child(blocker)
	await get_tree().physics_frame
	var selected := _spawn_position(0)
	if selected.distance_to(blocker.global_position) < 0.1:
		push_error("Spawn smoke test selected a blocked marker")
		return
	print("Spawn smoke test skipped the blocked marker and selected %s" % selected)
	blocker.queue_free()


func _run_map_layout_smoke() -> void:
	await get_tree().physics_frame
	if get_tree().get_nodes_in_group("stair_ramp").size() != 2:
		push_error("Map layout smoke expected both staircase ramps")
		return
	var counts := {
		OfficeProp.Kind.TOILET: 0,
		OfficeProp.Kind.STALL_DOOR: 0,
		OfficeProp.Kind.SINK_COUNTER: 0,
		OfficeProp.Kind.MIRROR: 0,
		OfficeProp.Kind.DISPENSER: 0,
	}
	var fixtures: Array[OfficeProp] = []
	for child in office_map.get_children():
		var prop := child as OfficeProp
		if prop:
			if counts.has(prop.kind):
				counts[prop.kind] += 1
			if prop.kind == OfficeProp.Kind.FLUORESCENT_FIXTURE:
				fixtures.append(prop)
	if counts[OfficeProp.Kind.TOILET] != 4 or counts[OfficeProp.Kind.STALL_DOOR] != 4 or counts[OfficeProp.Kind.SINK_COUNTER] != 1 or counts[OfficeProp.Kind.MIRROR] != 2 or counts[OfficeProp.Kind.DISPENSER] != 2:
		push_error("Map layout smoke found incorrect bathroom fixture counts: %s" % counts)
		return
	if fixtures.size() != 32:
		push_error("Map layout smoke expected 32 removable fluorescent fixtures, found %d" % fixtures.size())
		return
	for fixture in fixtures:
		var fixture_light := fixture.get_node_or_null("Illumination") as OmniLight3D
		if fixture.remaining_parts() != 3 or not fixture_light or not fixture.powered or not fixture.freeze or fixture.collision_layer != 4 or not fixture.is_in_group("pickupable"):
			push_error("Map layout smoke found an invalid fluorescent fixture at %s" % fixture.get_path())
			return
		var ceiling_y := 6.95 if fixture.global_position.y > 3.6 else 3.6
		if fixture.global_position.y + 0.04 >= ceiling_y - 0.09:
			push_error("Map layout smoke found a fluorescent fixture overlapping its ceiling at %s" % fixture.global_position)
			return
	if not office_map.find_children("OfficeLight", "OmniLight3D", true, false).is_empty():
		push_error("Map layout smoke found orphaned legacy office lights")
		return
	var entrance_query := PhysicsRayQueryParameters3D.create(Vector3(19, 1.0, 6.5), Vector3(19, 1.0, 9.0))
	entrance_query.collision_mask = 1
	if not get_world_3d().direct_space_state.intersect_ray(entrance_query).is_empty():
		push_error("Map layout smoke found the bathroom entrance blocked")
		return
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.42
	capsule.height = 1.7
	for x in [14.5, 17.5, 20.5, 23.5]:
		var stall_query := PhysicsShapeQueryParameters3D.new()
		stall_query.shape = capsule
		stall_query.transform = Transform3D(Basis.IDENTITY, Vector3(x, 0.9, 14.6))
		stall_query.collision_mask = 5
		if not get_world_3d().direct_space_state.intersect_shape(stall_query, 1).is_empty():
			push_error("Map layout smoke found stall %.1f inaccessible" % x)
			return
	for floor_y in [1.4, 5.0]:
		for x in [-24.8, -12.55, -12.25, -0.15, 0.15, 12.25, 12.55, 24.8]:
			var seam_query := PhysicsRayQueryParameters3D.create(Vector3(x, floor_y, -9.5), Vector3(x, floor_y, -10.5))
			seam_query.collision_mask = 1
			if get_world_3d().direct_space_state.intersect_ray(seam_query).is_empty():
				push_error("Map layout smoke found an office-front seam at x=%.1f y=%.1f" % [x, floor_y])
				return
	var fixture := fixtures[0]
	fixture.begin_hold()
	if fixture.powered or (fixture.get_node("Illumination") as OmniLight3D).visible:
		push_error("Map layout smoke did not deenergize a removed fluorescent fixture")
		return
	fixture.apply_network_state({"powered": true})
	fixture.sync_remaining_parts(2)
	if fixture.powered or fixture.remaining_parts() != 2:
		push_error("Map layout smoke did not deenergize a stripped fluorescent fixture")
		return
	print("Map layout smoke reached four stalls, sealed office corners, and validated 32 removable lights")


func _smoke_pickup_direction(player: OfficePlayer, body: RigidBody3D) -> Vector3:
	return (_smoke_pickup_target(body) - player.camera.global_position).normalized()


func _smoke_pickup_target(body: RigidBody3D) -> Vector3:
	var target := body.global_position
	for node in body.find_children("*", "CollisionShape3D", true, false):
		var collision := node as CollisionShape3D
		if collision and not collision.disabled:
			target = collision.global_position
			break
	return target


func _smoke_visible_pickup_body(player: OfficePlayer, intended: RigidBody3D) -> RigidBody3D:
	var direction := _smoke_pickup_direction(player, intended)
	var query := PhysicsRayQueryParameters3D.create(player.camera.global_position, player.camera.global_position + direction * (player.pickup_range + 0.75))
	query.collision_mask = 13
	query.exclude = [player.get_rid(), player.get_node("Hurtbox").get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	var visible := hit.get("collider") as RigidBody3D
	return visible if visible and visible.is_in_group("pickupable") else intended


func _process(delta: float) -> void:
	if connecting and Time.get_ticks_msec() - connection_started > REGISTRATION_TIMEOUT_MS:
		_cancel_connection("Connection timed out. Check the address and UDP port.")
	if multiplayer.is_server() and not pending_registrations.is_empty():
		_expire_pending_registrations()
	if match_phase == MatchPhase.LOBBY:
		return
	if practice_mode:
		_update_hud()
		timer_label.text = "PRACTICE"
		return
	phase_remaining = maxf(0.0, phase_remaining - delta)
	if multiplayer.is_server():
		if phase_remaining <= 0.0:
			match match_phase:
				MatchPhase.RUNNING: _begin_recap()
				MatchPhase.RECAP: _begin_countdown()
				MatchPhase.COUNTDOWN: _begin_running_round()
		phase_sync_accumulator += delta
		if phase_sync_accumulator >= 0.25:
			phase_sync_accumulator = 0.0
			sync_phase_clock.rpc(match_phase, phase_remaining, round_id)
		if match_phase == MatchPhase.RUNNING:
			_process_chaos(delta)
	else:
		chaos_event_remaining = maxf(0.0, chaos_event_remaining - delta)
		rigid_clock_sync_accumulator += delta
		if rigid_clock_sync_accumulator >= RIGID_CLOCK_SYNC_INTERVAL:
			rigid_clock_sync_accumulator = 0.0
			request_rigid_clock_sample.rpc_id(1, Time.get_ticks_msec())
		if rigid_clock_initialized:
			rigid_clock_offset_ms = move_toward(rigid_clock_offset_ms, rigid_clock_target_offset_ms, delta * 20.0)
	match_time = phase_remaining if match_phase == MatchPhase.RUNNING else 0.0
	if dedicated_server:
		return
	_update_audio_clock()
	_update_hud()
	_update_phase_ui()


func _update_audio_clock() -> void:
	var second := ceili(phase_remaining)
	if match_phase == MatchPhase.COUNTDOWN:
		if second != last_countdown_second and second <= 5 and second > 0:
			audio.play_ui("urgent_tick" if second <= 3 else "tick", -5.0, 1.0 + (5 - second) * 0.04)
		last_countdown_second = second
	elif match_phase == MatchPhase.RUNNING:
		if second != last_match_tick and second <= 10 and second > 0:
			audio.play_ui("urgent_tick", -8.0, 0.92 + (10 - second) * 0.025)
		last_match_tick = second


func _physics_process(delta: float) -> void:
	if not is_rigid_simulation_authority():
		_update_rigid_interpolation()
		return
	rigid_sync_accumulator += delta
	if rigid_sync_accumulator < RIGID_SNAPSHOT_INTERVAL:
		return
	rigid_sync_accumulator = 0.0
	var states: Array = []
	for node in get_tree().get_nodes_in_group("pickupable"):
		var body := node as RigidBody3D
		if not body:
			continue
		var runtime_body := body.is_in_group("projectile") or body.is_in_group("corpse")
		if body.freeze and body.collision_layer != 0 and not runtime_body:
			continue
		var flags := _rigid_flags(body)
		var mode := flags & (RIGID_FLAG_HELD | RIGID_FLAG_SLEEPING | RIGID_FLAG_FROZEN)
		var epoch := int(body.get_meta("network_motion_epoch", 1))
		var previous_mode := int(body.get_meta("network_motion_mode", mode))
		if previous_mode != mode:
			epoch += 1
			body.set_meta("network_motion_epoch", epoch)
		body.set_meta("network_motion_mode", mode)
		var key := str(body.get_path())
		if (flags & RIGID_FLAG_SLEEPING) != 0 and (flags & RIGID_FLAG_HELD) == 0:
			if int(rigid_terminal_epochs.get(key, -1)) == epoch:
				continue
			rigid_terminal_epochs[key] = epoch
			rigid_body_transition_event.rpc(round_id, body.get_path(), epoch, Time.get_ticks_msec(), body.global_transform, body.linear_velocity, body.angular_velocity, flags, _canonical_collision_layer(body), _canonical_collision_mask(body), _holder_for_body(body), false)
			continue
		else:
			rigid_terminal_epochs.erase(key)
		states.append([body.get_path(), body.global_transform, body.linear_velocity, body.angular_velocity, flags, epoch])
	var server_time := Time.get_ticks_msec()
	rigid_snapshot_frame += 1
	var chunk_count := maxi(1, ceili(float(states.size()) / 6.0))
	for offset in range(0, states.size(), 6):
		var chunk_index := offset / 6
		receive_rigid_snapshot_chunk.rpc(round_id, rigid_snapshot_frame, server_time, chunk_index, chunk_count, states.slice(offset, mini(offset + 6, states.size())))


func is_rigid_simulation_authority() -> bool:
	return multiplayer.is_server()


@rpc("any_peer", "unreliable")
func request_rigid_clock_sample(client_send_time: int) -> void:
	if not multiplayer.is_server():
		return
	receive_rigid_clock_sample.rpc_id(multiplayer.get_remote_sender_id(), client_send_time, Time.get_ticks_msec())


@rpc("authority", "call_remote", "unreliable")
func receive_rigid_clock_sample(client_send_time: int, server_time: int) -> void:
	var client_receive_time := Time.get_ticks_msec()
	var round_trip := client_receive_time - client_send_time
	var midpoint := (float(client_send_time) + float(client_receive_time)) * 0.5
	var sample := {"rtt": round_trip, "offset": float(server_time) - midpoint}
	rigid_clock_samples.append(sample)
	while rigid_clock_samples.size() > 12:
		rigid_clock_samples.pop_front()
	var best: Dictionary = rigid_clock_samples[0]
	for candidate in rigid_clock_samples:
		if int(candidate["rtt"]) < int(best["rtt"]):
			best = candidate
	rigid_clock_target_offset_ms = float(best["offset"])
	if not rigid_clock_initialized:
		rigid_clock_offset_ms = rigid_clock_target_offset_ms
		rigid_clock_initialized = true
		rigid_render_time_ms = float(client_receive_time) + rigid_clock_offset_ms - RIGID_INTERPOLATION_DELAY_MS


func _send_rigid_world_baseline(peer_id: int) -> void:
	var map_props: Array = []
	var projectile_descriptors: Array = []
	var body_states: Array = []
	for node in get_tree().get_nodes_in_group("pickupable"):
		var body := node as RigidBody3D
		if not body:
			continue
		var epoch := int(body.get_meta("network_motion_epoch", 1))
		var remaining: int = int(body.remaining_parts()) if body.has_method("remaining_parts") else -1
		var custom_state: Dictionary = body.network_state() if body.has_method("network_state") else {}
		body_states.append([body.get_path(), body.global_transform, body.linear_velocity, body.angular_velocity, _rigid_flags(body), epoch, remaining, _canonical_collision_layer(body), _canonical_collision_mask(body), _holder_for_body(body), custom_state])
		if body is DestructibleProp and not body.is_in_group("corpse"):
			map_props.append(body.get_path())
		if body is ProjectilePiece:
			projectile_descriptors.append([body.get_parent().get_path(), body.name, (body as ProjectilePiece).network_descriptor()])
	var held_states: Array = []
	for holder_id in held_by_player:
		held_states.append([int(holder_id), NodePath(str(held_by_player[holder_id]))])
	sync_rigid_world_baseline.rpc_id(peer_id, round_id, Time.get_ticks_msec(), map_props, projectile_descriptors, body_states, held_states)


@rpc("authority", "call_remote", "reliable")
func sync_rigid_world_baseline(body_round_id: int, server_time_ms: int, map_prop_paths: Array, projectile_descriptors: Array, body_states: Array, held_states: Array) -> void:
	if body_round_id != round_id:
		return
	var present_map_props: Dictionary = {}
	for path in map_prop_paths:
		present_map_props[str(path)] = true
	for node in get_tree().get_nodes_in_group("destructible_prop"):
		var prop := node as DestructibleProp
		if prop and office_map.is_ancestor_of(prop) and not present_map_props.has(str(prop.get_path())):
			prop.free()
	for descriptor_state in projectile_descriptors:
		if not descriptor_state is Array or descriptor_state.size() < 3:
			continue
		var parent := get_node_or_null(descriptor_state[0])
		if not parent or parent.has_node(str(descriptor_state[1])):
			continue
		var descriptor: Dictionary = descriptor_state[2]
		var material := StandardMaterial3D.new()
		material.albedo_color = descriptor.get("color", Color(0.42, 0.44, 0.46))
		material.roughness = float(descriptor.get("roughness", 0.5))
		material.metallic = float(descriptor.get("metallic", 0.0))
		material.emission_enabled = bool(descriptor.get("emission_enabled", false))
		material.emission = descriptor.get("emission", Color.BLACK)
		material.emission_energy_multiplier = float(descriptor.get("emission_energy", 1.0))
		var projectile := ProjectilePiece.new()
		projectile.name = str(descriptor_state[1])
		parent.add_child(projectile)
		projectile.configure(str(descriptor.get("display_name", "Debris")), descriptor.get("size", Vector3.ONE), material, float(descriptor.get("mass", 1.0)), float(descriptor.get("damage_multiplier", 1.0)), str(descriptor.get("audio_material", "plastic")))
		projectile.freeze = true
		projectile.sleeping = true
		projectile.reset_physics_interpolation()
	for player_node in players.get_children():
		var existing_holder := player_node as OfficePlayer
		if existing_holder:
			existing_holder.clear_network_hold()
	rigid_tracks.clear()
	for state in body_states:
		if not state is Array or state.size() < 10:
			continue
		var body := get_node_or_null(state[0]) as RigidBody3D
		if not body:
			continue
		if body.has_method("sync_remaining_parts") and int(state[6]) >= 0:
			body.sync_remaining_parts(int(state[6]))
		if state.size() >= 11 and body.has_method("apply_network_state"):
			body.apply_network_state(state[10])
		body.global_transform = state[1]
		body.reset_physics_interpolation()
		body.freeze = true
		body.sleeping = true
		body.set_meta("pickup_layer", int(state[7]))
		body.set_meta("pickup_mask", int(state[8]))
		if int(state[9]) > 0:
			body.collision_layer = 0
			body.collision_mask = 0
		else:
			body.collision_layer = int(state[7])
			body.collision_mask = int(state[8])
		body.set_meta("network_motion_epoch", int(state[5]))
		body.set_meta("network_motion_mode", int(state[4]) & (RIGID_FLAG_HELD | RIGID_FLAG_SLEEPING | RIGID_FLAG_FROZEN))
		rigid_tracks[str(state[0])] = {"epoch": int(state[5]), "samples": [[server_time_ms, state[1], state[2], state[3], int(state[4])]], "last_received": Time.get_ticks_msec()}
	for held_state in held_states:
		if not held_state is Array or held_state.size() < 2:
			continue
		var holder := players.get_node_or_null("Player%d" % int(held_state[0])) as OfficePlayer
		if holder:
			holder.network_pickup(held_state[1])


func _host_game() -> void:
	if connecting or not lobby.visible:
		return
	if session_menu:
		session_menu.remember_connection(name_input.text, address_input.text)
		session_menu.save_settings()
	if not _create_server(MAX_PLAYERS - 1):
		return
	roster[1] = _nickname()
	print("Hosting Hostile Work Environment listen server on UDP %d" % listen_port)
	_start_match()
	spawn_player.rpc(1, roster[1], _spawn_position(0))
	if network_smoke_host:
		_prepare_network_smoke_baseline()


func _start_dedicated_server() -> void:
	if not _create_server(MAX_PLAYERS):
		get_tree().quit(1)
		return
	roster.clear()
	scores.clear()
	match_phase = MatchPhase.LOBBY
	match_running = false
	print("Dedicated server ready on %s:%d; waiting for the first player" % [bind_address, listen_port])
	if players.has_node("Player1") or roster.has(1):
		push_error("Dedicated server incorrectly reserved peer 1 as a player")
		get_tree().quit(1)


func _create_server(max_remote_players: int) -> bool:
	var peer := ENetMultiplayerPeer.new()
	peer.set_bind_ip(bind_address)
	var error := peer.create_server(listen_port, max_remote_players)
	if error != OK:
		var message := "Could not bind UDP %s:%d: %s" % [bind_address, listen_port, error_string(error)]
		push_error(message)
		if not dedicated_server:
			status_label.text = message
			audio.play_ui("error")
		return false
	multiplayer.multiplayer_peer = peer
	_clear_corpses()
	return true


func _prepare_network_smoke_baseline() -> void:
	var props := get_tree().get_nodes_in_group("destructible_prop")
	var host_player := players.get_node_or_null("Player1") as OfficePlayer
	if props.size() < 3 or not host_player:
		return
	var consumed_source := props[props.size() - 1] as DestructibleProp
	var existing_piece := consumed_source.release_next_part()
	if existing_piece:
		existing_piece.freeze = true
		existing_piece.sleeping = true
	var held_prop := props[props.size() - 2] as RigidBody3D
	host_player.network_pickup(held_prop.get_path())
	held_by_player[1] = str(held_prop.get_path())
	holder_by_object[str(held_prop.get_path())] = 1
	for node in props:
		var fixture := node as OfficeProp
		if fixture and fixture.kind == OfficeProp.Kind.FLUORESCENT_FIXTURE:
			fixture.apply_network_state({"powered": false})
			break


func _join_game() -> void:
	if connecting or not lobby.visible:
		return
	if session_menu:
		session_menu.remember_connection(name_input.text, address_input.text)
		session_menu.save_settings()
	var peer := ENetMultiplayerPeer.new()
	var error := peer.create_client(address_input.text.strip_edges(), listen_port)
	if error != OK:
		status_label.text = "Could not connect: %s" % error_string(error)
		audio.play_ui("error")
		return
	multiplayer.multiplayer_peer = peer
	status_label.text = "Connecting..."
	_set_connecting(true)


func _start_match() -> void:
	if multiplayer.is_server() and not practice_mode:
		_prepare_chaos_round()
	match_phase = MatchPhase.RUNNING
	phase_remaining = match_duration
	match_time = phase_remaining
	match_running = true
	_set_players_gameplay(true)
	if not dedicated_server:
		lobby.visible = false
		hud.visible = true
		recap.visible = false
		if not session_menu or not session_menu.is_open:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		audio.set_ambience(true)
		audio.play_ui("round_start", -4.0)
	else:
		print("Dedicated match started with round %d" % round_id)


func _begin_recap() -> void:
	if match_phase != MatchPhase.RUNNING:
		return
	match_running = false
	_stop_chaos_event()
	match_phase = MatchPhase.RECAP
	phase_remaining = recap_duration
	recap_scores = scores.duplicate(true)
	recap_roster = roster.duplicate(true)
	for id in held_by_player.keys().duplicate():
		_release_player_object(int(id))
	match_phase_event.rpc(match_phase, phase_remaining, round_id, recap_scores, recap_roster)
	if not dedicated_server:
		audio.play_ui("round_end", -2.0)


func _begin_countdown() -> void:
	if match_phase != MatchPhase.RECAP:
		return
	round_id += 1
	reset_round_event.rpc(round_id)
	_prepare_chaos_round()
	match_phase = MatchPhase.COUNTDOWN
	phase_remaining = countdown_duration
	match_phase_event.rpc(match_phase, phase_remaining, round_id, scores, roster)


func _begin_running_round() -> void:
	if match_phase != MatchPhase.COUNTDOWN:
		return
	match_phase = MatchPhase.RUNNING
	phase_remaining = match_duration
	match_running = true
	match_phase_event.rpc(match_phase, phase_remaining, round_id, scores, roster)
	if not dedicated_server:
		audio.play_ui("round_start", -2.0)


@rpc("authority", "call_local", "reliable")
func match_phase_event(new_phase: int, remaining: float, new_round_id: int, score_snapshot: Dictionary, roster_snapshot: Dictionary) -> void:
	var previous_phase := match_phase
	match_phase = new_phase
	phase_remaining = remaining
	round_id = new_round_id
	scores = score_snapshot.duplicate(true)
	if match_phase == MatchPhase.RECAP:
		recap_scores = score_snapshot.duplicate(true)
		recap_roster = roster_snapshot.duplicate(true)
	else:
		roster = roster_snapshot.duplicate(true)
	match_running = match_phase == MatchPhase.RUNNING
	_set_players_gameplay(match_running)
	if dedicated_server:
		return
	if match_phase == MatchPhase.RECAP:
		_render_leaderboard()
	lobby.visible = false
	hud.visible = true
	_update_phase_ui()
	audio.set_ambience(true)
	last_countdown_second = -1
	last_match_tick = -1
	if match_phase == MatchPhase.RECAP and previous_phase != MatchPhase.RECAP:
		audio.play_ui("round_end", -2.0)
	elif match_phase == MatchPhase.RUNNING and previous_phase == MatchPhase.COUNTDOWN:
		audio.play_ui("round_start", -2.0)


@rpc("authority", "call_remote", "unreliable")
func sync_phase_clock(server_phase: int, remaining: float, server_round_id: int) -> void:
	if server_round_id != round_id or server_phase != match_phase:
		return
	phase_remaining = remaining


func _set_players_gameplay(enabled: bool) -> void:
	for node in players.get_children():
		var player := node as OfficePlayer
		if player:
			player.set_gameplay_enabled(enabled)


func _on_connected_to_server() -> void:
	print("Connected to office host")
	audio.play_ui("success")
	register_name.rpc_id(1, _nickname())


func _on_connection_failed() -> void:
	audio.play_ui("error")
	_cancel_connection("Connection failed. Check the address and UDP port.")


func _on_peer_connected(id: int) -> void:
	if not multiplayer.is_server():
		return
	if practice_mode:
		(multiplayer.multiplayer_peer as ENetMultiplayerPeer).disconnect_peer(id)
		return
	pending_registrations[id] = Time.get_ticks_msec() + REGISTRATION_TIMEOUT_MS
	if dedicated_server:
		print("Peer %d connected; awaiting registration" % id)
	for existing_id in roster:
		var existing := players.get_node_or_null("Player%d" % existing_id) as OfficePlayer
		var position := existing.global_position if existing else _spawn_position(int(existing_id))
		spawn_player.rpc_id(id, existing_id, roster[existing_id], position)
	for body in corpses.get_children():
		var corpse := body as PlayerCorpse
		if not corpse:
			continue
		var serial := corpse.name.trim_prefix("Corpse").to_int()
		spawn_corpse_event.rpc_id(id, serial, corpse.victim_name, corpse.player_color, corpse.global_transform, corpse.linear_velocity, corpse.angular_velocity, corpse.remaining_parts())


func _on_peer_disconnected(id: int) -> void:
	if not multiplayer.is_server():
		return
	pending_registrations.erase(id)
	_release_player_object(id)
	roster.erase(id)
	scores.erase(id)
	accepted_player_states.erase(id)
	accepted_player_times.erase(id)
	accepted_player_pitches.erase(id)
	remove_player.rpc(id)
	if dedicated_server:
		print("Peer %d disconnected; %d player(s) remain" % [id, roster.size()])


@rpc("any_peer", "reliable")
func register_name(nickname: String) -> void:
	if not multiplayer.is_server() or practice_mode:
		return
	var id := multiplayer.get_remote_sender_id()
	if roster.has(id):
		return
	pending_registrations.erase(id)
	if roster.size() >= MAX_PLAYERS:
		push_warning("Rejecting peer %d because the server is full" % id)
		var server_peer := multiplayer.multiplayer_peer as ENetMultiplayerPeer
		if server_peer:
			server_peer.disconnect_peer(id)
		return
	var clean_nickname := nickname.strip_edges().left(18)
	roster[id] = clean_nickname if not clean_nickname.is_empty() else "Player %d" % id
	if dedicated_server and match_phase == MatchPhase.LOBBY:
		_start_match()
	spawn_player.rpc(id, roster[id], _spawn_position(id % MAX_PLAYERS))
	var snapshot_scores := recap_scores if match_phase == MatchPhase.RECAP else scores
	var snapshot_roster := recap_roster if match_phase == MatchPhase.RECAP else roster
	match_phase_event.rpc_id(id, match_phase, phase_remaining, round_id, snapshot_scores, snapshot_roster)
	chaos_state_event.rpc_id(id, round_id, chaos_revision, chaos_event, chaos_event_remaining, chaos_modifier, chaos_hostility, chaos_seed, "")
	_send_rigid_world_baseline(id)
	if network_smoke_host:
		_send_rigid_world_baseline(id)
	start_client_match.rpc_id(id)
	if dedicated_server:
		print("Registered peer %d as %s (%d/%d players)" % [id, roster[id], roster.size(), MAX_PLAYERS])


func _expire_pending_registrations() -> void:
	var now := Time.get_ticks_msec()
	var server_peer := multiplayer.multiplayer_peer as ENetMultiplayerPeer
	if not server_peer:
		pending_registrations.clear()
		return
	for id in pending_registrations.keys().duplicate():
		if now < int(pending_registrations[id]):
			continue
		pending_registrations.erase(id)
		push_warning("Disconnecting peer %d after registration timeout" % int(id))
		server_peer.disconnect_peer(int(id))


@rpc("authority", "call_local", "reliable")
func start_client_match() -> void:
	lobby.visible = false
	hud.visible = true
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	audio.set_ambience(true)
	if network_smoke_client:
		call_deferred("_begin_client_network_smoke")
	elif dedicated_smoke_client:
		call_deferred("_begin_client_dedicated_smoke")


func _begin_client_network_smoke() -> void:
	await get_tree().physics_frame
	var host_player := players.get_node_or_null("Player1") as OfficePlayer
	if get_tree().get_nodes_in_group("projectile").is_empty() or not host_player or not host_player.held_object:
		push_error("Network smoke client did not reconstruct join-in-progress debris and held ownership")
		return
	if int(host_player.held_object.get_meta("pickup_layer", 0)) == 0 or int(host_player.held_object.get_meta("pickup_mask", 0)) == 0:
		push_error("Network smoke replayed baseline corrupted held collision metadata")
		return
	var reconstructed_unpowered_fixture := false
	for node in get_tree().get_nodes_in_group("destructible_prop"):
		var fixture := node as OfficeProp
		if fixture and fixture.kind == OfficeProp.Kind.FLUORESCENT_FIXTURE and not fixture.powered:
			reconstructed_unpowered_fixture = true
			break
	if not reconstructed_unpowered_fixture:
		push_error("Network smoke client did not reconstruct fluorescent fixture power state")
		return
	network_smoke_initial_prop_count = get_tree().get_nodes_in_group("destructible_prop").size()
	var local_player := players.get_node_or_null("Player%d" % multiplayer.get_unique_id()) as OfficePlayer
	if not local_player:
		push_error("Network smoke could not find the local client player")
		return
	for frame in range(4):
		await get_tree().physics_frame
	var jump_start := local_player.global_position.y
	var jump_peak := jump_start
	var became_airborne := false
	Input.action_press("jump")
	await get_tree().physics_frame
	Input.action_release("jump")
	for frame in range(180):
		await get_tree().physics_frame
		jump_peak = maxf(jump_peak, local_player.global_position.y)
		became_airborne = became_airborne or not local_player.is_on_floor()
		if became_airborne and local_player.is_on_floor() and frame > 10:
			break
	var jump_rise := jump_peak - jump_start
	if jump_rise < 1.1 or jump_rise > 1.4 or not local_player.is_on_floor():
		push_error("Network smoke client jump regression: rise=%.2f" % jump_rise)
		return
	print("Network smoke client jumped %.2fm and landed under real peer authority" % jump_rise)
	print("Network smoke client reconstructed join-in-progress rigid state")
	server_begin_network_smoke.rpc_id(1)


func _begin_client_dedicated_smoke() -> void:
	for frame in range(4):
		await get_tree().physics_frame
	var id := multiplayer.get_unique_id()
	var local_player := players.get_node_or_null("Player%d" % id) as OfficePlayer
	if not local_player or players.has_node("Player1") or roster.has(1):
		push_error("Dedicated smoke client found a missing local player or a reserved Player1")
		return
	if match_phase != MatchPhase.RUNNING or not local_player.gameplay_enabled:
		push_error("Dedicated smoke match did not start when the first player registered")
		return
	server_begin_dedicated_smoke.rpc_id(1)


@rpc("any_peer", "reliable")
func server_begin_dedicated_smoke() -> void:
	if not multiplayer.is_server() or not dedicated_smoke_host:
		return
	var id := multiplayer.get_remote_sender_id()
	var player := players.get_node_or_null("Player%d" % id) as OfficePlayer
	var props := get_tree().get_nodes_in_group("destructible_prop")
	if not player or props.is_empty() or players.has_node("Player1") or roster.has(1):
		push_error("Dedicated smoke server did not preserve its server-only roster")
		return
	var prop := props[0] as RigidBody3D
	for node in props:
		var fixture := node as OfficeProp
		if fixture and fixture.kind == OfficeProp.Kind.FLUORESCENT_FIXTURE:
			prop = fixture
			break
	var target := _smoke_pickup_target(prop)
	var floor_height := 4.55 if target.y > 3.6 else 0.9
	var player_origin := Vector3(prop.global_position.x, floor_height, prop.global_position.z + 2.0)
	var direction := (target - (player_origin + Vector3.UP * 0.65)).normalized()
	var flat_direction := Vector3(direction.x, 0.0, direction.z).normalized()
	var player_transform := Transform3D(Basis.looking_at(flat_direction, Vector3.UP), player_origin)
	var pitch := asin(clampf(direction.y, -1.0, 1.0))
	player.snap_to_state(player_transform, pitch)
	accepted_player_states[id] = player_transform
	accepted_player_pitches[id] = pitch
	accepted_player_times[id] = Time.get_ticks_msec()
	prop = _smoke_visible_pickup_body(player, prop)
	client_run_dedicated_smoke.rpc_id(id, player_transform, pitch, prop.get_path())


@rpc("authority", "call_remote", "reliable")
func client_run_dedicated_smoke(player_transform: Transform3D, pitch: float, prop_path: NodePath) -> void:
	var id := multiplayer.get_unique_id()
	var player := players.get_node_or_null("Player%d" % id) as OfficePlayer
	var prop := get_node_or_null(prop_path) as RigidBody3D
	if not player or not prop:
		push_error("Dedicated smoke client could not resolve its player and test prop")
		return
	player.snap_to_state(player_transform, pitch)
	for frame in range(3):
		await get_tree().physics_frame
	player._update_hovered_object(true)
	if player.hovered_object != prop or player.hover_mesh_overlays.is_empty():
		push_error("Dedicated smoke client did not highlight the pickup candidate; mouse=%d candidate=%s expected=%s" % [Input.mouse_mode, player._get_pickup_candidate(), prop])
		return
	for mesh in player.hover_mesh_overlays:
		if not is_instance_valid(mesh) or (mesh as MeshInstance3D).material_overlay != player.hover_material:
			push_error("Dedicated smoke client did not apply the amber glow to every tracked mesh")
			return
	var restored_mesh := player.hover_mesh_overlays.keys()[0] as MeshInstance3D
	var previous_overlay: Material = player.hover_mesh_overlays[restored_mesh]
	player._clear_hovered_object()
	if restored_mesh.material_overlay != previous_overlay:
		push_error("Dedicated smoke client did not restore the prop's previous material overlay")
		return
	player._update_hovered_object(true)
	player._toggle_pickup()
	for frame in range(20):
		await get_tree().physics_frame
		if player.held_object == prop:
			break
	if player.held_object != prop or player.hovered_object or not player.hover_mesh_overlays.is_empty():
		push_error("Dedicated smoke client did not clear hover state during authoritative pickup")
		return
	if prop is OfficeProp and (prop as OfficeProp).kind == OfficeProp.Kind.FLUORESCENT_FIXTURE:
		var fixture := prop as OfficeProp
		if fixture.powered or (fixture.get_node("Illumination") as OmniLight3D).visible:
			push_error("Dedicated smoke client picked up a fluorescent fixture without deenergizing it")
			return
	for node in prop.find_children("*", "MeshInstance3D", true, false):
		var mesh := node as MeshInstance3D
		if mesh and mesh.material_overlay == player.hover_material:
			push_error("Dedicated smoke client leaked the world hover tint onto its held object")
			return
	print("Dedicated smoke client highlighted and picked up an authoritative prop")
	server_complete_dedicated_smoke.rpc_id(1, prop_path)


@rpc("any_peer", "reliable")
func server_complete_dedicated_smoke(prop_path: NodePath) -> void:
	if not multiplayer.is_server() or not dedicated_smoke_host:
		return
	var id := multiplayer.get_remote_sender_id()
	var player := players.get_node_or_null("Player%d" % id) as OfficePlayer
	if players.has_node("Player1") or roster.has(1) or roster.size() != 1 or match_phase != MatchPhase.RUNNING:
		push_error("Dedicated smoke server lifecycle validation failed")
		return
	if not player or player.held_object != get_node_or_null(prop_path) or held_by_player.get(id, "") != str(prop_path):
		push_error("Dedicated smoke server did not retain authoritative held ownership")
		return
	print("Dedicated network smoke passed without a local server player")


@rpc("any_peer", "reliable")
func server_begin_network_smoke() -> void:
	if not multiplayer.is_server() or not network_smoke_host:
		return
	var id := multiplayer.get_remote_sender_id()
	var player := players.get_node_or_null("Player%d" % id) as OfficePlayer
	var props := get_tree().get_nodes_in_group("destructible_prop")
	if not player or props.is_empty():
		push_error("Network smoke host could not find the joining player and a prop")
		return
	var prop: RigidBody3D
	for node in props:
		var rack := node as OfficeProp
		if rack and rack.kind == OfficeProp.Kind.SERVER_RACK and not holder_by_object.has(str(rack.get_path())):
			prop = rack
			break
	if not prop:
		push_error("Network smoke host could not find an available server rack")
		return
	var test_transform := player.global_transform
	test_transform.origin = prop.global_position + Vector3(0, 0.9, 2.0)
	player.snap_to_state(test_transform)
	accepted_player_states[id] = test_transform
	accepted_player_times[id] = Time.get_ticks_msec()
	prop = _smoke_visible_pickup_body(player, prop)
	var resting_piece := ProjectilePiece.new()
	resting_piece.name = "RestingDamageSmokePiece"
	add_child(resting_piece)
	resting_piece.configure("Resting Damage Smoke Piece", Vector3(0.3, 0.3, 0.3), null, 1.0)
	resting_piece.arm(1)
	resting_piece.previous_velocity = Vector3.ZERO
	var health_before := player.health
	resting_piece.try_hit_player(player)
	resting_piece.queue_free()
	if player.health != health_before:
		push_error("Network smoke allowed resting debris contact to damage a player")
		return
	var knocked_fixture: OfficeProp
	for node in props:
		var fixture := node as OfficeProp
		if fixture and fixture.kind == OfficeProp.Kind.FLUORESCENT_FIXTURE and fixture.powered:
			knocked_fixture = fixture
			break
	if not knocked_fixture:
		push_error("Network smoke host could not find a powered fluorescent fixture")
		return
	var knock_source := ProjectilePiece.new()
	knock_source.name = "FixtureKnockSmokeSource"
	add_child(knock_source)
	knock_source._on_body_entered(knocked_fixture)
	knock_source.queue_free()
	if knocked_fixture.powered or knocked_fixture.freeze:
		push_error("Network smoke host did not knock loose and deenergize the fluorescent fixture")
		return
	client_run_network_smoke.rpc_id(id, test_transform, prop.get_path(), knocked_fixture.get_path())


@rpc("authority", "call_remote", "reliable")
func client_run_network_smoke(test_transform: Transform3D, prop_path: NodePath, knocked_fixture_path: NodePath) -> void:
	var id := multiplayer.get_unique_id()
	var player := players.get_node_or_null("Player%d" % id) as OfficePlayer
	var prop := get_node_or_null(prop_path) as RigidBody3D
	if not player or not prop:
		push_error("Network smoke client could not resolve its player and prop")
		return
	player.snap_to_state(test_transform)
	await get_tree().physics_frame
	var knocked_fixture := get_node_or_null(knocked_fixture_path) as OfficeProp
	if not knocked_fixture or knocked_fixture.powered:
		push_error("Network smoke client did not receive the knocked fixture's power state")
		return
	var pickup_position := prop.global_position
	request_prop_action("pickup", id, prop_path, _smoke_pickup_direction(player, prop), 0.0, Vector3.ZERO)
	for frame in range(15):
		await get_tree().physics_frame
		if player.held_object == prop:
			break
	if player.held_object != prop:
		push_error("Network smoke client failed to pick up the authoritative prop")
		return
	var initial_parts: int = prop.remaining_parts()
	await get_tree().process_frame
	await get_tree().process_frame
	var held_bottom := prop.global_position.y + player._held_visual_bottom_offset(prop)
	var expected_bottom := player.global_position.y + 1.08 + player.held_head_clearance
	if prop.collision_layer != 0 or prop.collision_mask != 0 or absf(held_bottom - expected_bottom) > 0.02 or not player._held_pose_is_clear(prop, prop.global_transform) or not held_preview.visible or held_preview.preview_mesh_count() == 0:
		push_error("Network smoke client did not present the collisionless overhead object and preview")
		return
	request_prop_action("fire_part", id, prop_path, Vector3.FORWARD, 0.5, Vector3(2, 4, 1))
	for frame in range(15):
		await get_tree().physics_frame
		if prop.remaining_parts() == initial_parts - 1:
			break
	if prop.remaining_parts() != initial_parts - 1:
		push_error("Network smoke client picked up the prop but could not fire a component")
		return
	if not is_instance_valid(player.last_created_piece):
		push_error("Network smoke client consumed a rack part without creating clear debris")
		return
	await get_tree().process_frame
	await get_tree().process_frame
	if player.get_held_piece_count() != initial_parts - 1:
		push_error("Network smoke held preview did not follow authoritative component count")
		return
	print("Network smoke client picked up and fired an authoritative prop")
	request_prop_action("drop", id, prop_path, Vector3.ZERO, 0.0, Vector3.ZERO)
	for frame in range(10):
		await get_tree().physics_frame
		if not player.held_object:
			break
	if player.held_object:
		push_error("Network smoke client could not drop the authoritative prop before corpse test")
		return
	var player_horizontal := Vector2(player.global_position.x, player.global_position.z)
	var prop_horizontal := Vector2(prop.global_position.x, prop.global_position.z)
	if prop_horizontal.distance_to(player_horizontal) > 1.0 or prop.global_position.distance_to(pickup_position) < 1.0:
		push_error("Network smoke returned a dropped rack toward its pickup position: pickup=%s player=%s drop=%s" % [pickup_position, player.global_position, prop.global_position])
		return
	print("Network smoke kept the full-height rack clear and dropped it at the player")
	server_begin_repeat_pickup_smoke.rpc_id(1, prop_path)


@rpc("any_peer", "reliable")
func server_begin_repeat_pickup_smoke(prop_path: NodePath) -> void:
	if not multiplayer.is_server() or not network_smoke_host:
		return
	var id := multiplayer.get_remote_sender_id()
	var player := players.get_node_or_null("Player%d" % id) as OfficePlayer
	var prop := get_node_or_null(prop_path) as RigidBody3D
	if not player or not prop or holder_by_object.has(str(prop_path)):
		push_error("Repeat pickup smoke host could not prepare the released prop")
		return
	var collision_height := 0.0
	for node in prop.find_children("*", "CollisionShape3D", true, false):
		var collision := node as CollisionShape3D
		if collision and not collision.disabled:
			collision_height = collision.position.y
			break
	prop.global_transform = Transform3D(Basis.IDENTITY, Vector3(0, 1.55 - collision_height, 0))
	prop.freeze = true
	prop.sleeping = true
	prop.collision_layer = _canonical_collision_layer(prop)
	prop.collision_mask = _canonical_collision_mask(prop)
	var player_transform := Transform3D(Basis.IDENTITY, Vector3(0, 0.9, 2.0))
	player.snap_to_state(player_transform)
	accepted_player_states[id] = player_transform
	accepted_player_pitches[id] = 0.0
	accepted_player_times[id] = Time.get_ticks_msec()
	_broadcast_rigid_transition(prop)
	client_run_repeat_pickup_smoke.rpc_id(id, player_transform, prop_path, _canonical_collision_layer(prop), _canonical_collision_mask(prop))


@rpc("authority", "call_remote", "reliable")
func client_run_repeat_pickup_smoke(player_transform: Transform3D, prop_path: NodePath, expected_layer: int, expected_mask: int) -> void:
	var id := multiplayer.get_unique_id()
	var player := players.get_node_or_null("Player%d" % id) as OfficePlayer
	var prop := get_node_or_null(prop_path) as RigidBody3D
	if not player or not prop:
		push_error("Repeat pickup smoke client could not resolve the player and released prop")
		return
	player.snap_to_state(player_transform)
	await get_tree().physics_frame
	player._toggle_pickup()
	for frame in range(15):
		await get_tree().physics_frame
		if player.held_object == prop:
			break
	if player.held_object != prop:
		push_error("Repeat pickup smoke client could not pick up a previously released prop")
		return
	if int(prop.get_meta("pickup_layer", 0)) != expected_layer or int(prop.get_meta("pickup_mask", 0)) != expected_mask:
		push_error("Repeat pickup smoke corrupted canonical collision metadata")
		return
	request_prop_action("drop", id, prop_path, Vector3.ZERO, 0.0, Vector3.ZERO)
	for frame in range(15):
		await get_tree().physics_frame
		if not player.held_object:
			break
	if player.held_object or prop.collision_layer != expected_layer or prop.collision_mask != expected_mask:
		push_error("Repeat pickup smoke did not restore canonical collision state after the second drop")
		return
	print("Network smoke client picked up a previously released prop and restored its collision state")
	server_begin_corpse_network_smoke.rpc_id(1)


@rpc("any_peer", "reliable")
func server_begin_corpse_network_smoke() -> void:
	if not multiplayer.is_server() or not network_smoke_host:
		return
	var id := multiplayer.get_remote_sender_id()
	corpse_serial += 1
	var corpse_transform := Transform3D(Basis.IDENTITY, Vector3(0, 1.1, 0))
	spawn_corpse_event.rpc(corpse_serial, "Network Target", Color(0.3, 0.5, 0.8), corpse_transform, Vector3(3, 1, 0), Vector3(1, 2, 1), 6)
	await get_tree().create_timer(0.7).timeout
	var corpse := corpses.get_node_or_null("Corpse%04d" % corpse_serial) as PlayerCorpse
	var player := players.get_node_or_null("Player%d" % id) as OfficePlayer
	if not corpse or not player:
		push_error("Network corpse smoke host could not resolve the corpse and player")
		return
	corpse.freeze = true
	corpse.global_transform = Transform3D(Basis.IDENTITY, Vector3(0, 0.9, 0))
	corpse.linear_velocity = Vector3.ZERO
	corpse.angular_velocity = Vector3.ZERO
	var player_transform := Transform3D(Basis.IDENTITY, Vector3(0, 0.9, 2.0))
	player.snap_to_state(player_transform)
	accepted_player_states[id] = player_transform
	accepted_player_pitches[id] = 0.0
	accepted_player_times[id] = Time.get_ticks_msec()
	client_run_corpse_network_smoke.rpc_id(id, player_transform, corpse.get_path())


@rpc("authority", "call_remote", "reliable")
func client_run_corpse_network_smoke(player_transform: Transform3D, corpse_path: NodePath) -> void:
	var id := multiplayer.get_unique_id()
	var player := players.get_node_or_null("Player%d" % id) as OfficePlayer
	var corpse := get_node_or_null(corpse_path) as PlayerCorpse
	if not player or not corpse:
		push_error("Network corpse smoke client could not resolve the corpse and player")
		return
	player.snap_to_state(player_transform)
	# Allow the buffered rigid track to reach the host's terminal corpse pose.
	for frame in range(18):
		await get_tree().physics_frame
	var ray_query := PhysicsRayQueryParameters3D.create(player.camera.global_position, player.camera.global_position - player.camera.global_basis.z * player.pickup_range)
	ray_query.exclude = [player.get_rid()]
	var ray_hit := get_world_3d().direct_space_state.intersect_ray(ray_query)
	player._toggle_pickup()
	for frame in range(15):
		await get_tree().physics_frame
		if player.held_object == corpse:
			break
	if player.held_object != corpse:
		push_error("Network corpse smoke client could not pick up the corpse with its camera ray; player=%s corpse=%s ray=%s" % [player.global_position, corpse.global_position, ray_hit])
		return
	var initial_parts := corpse.remaining_parts()
	request_prop_action("fire_part", id, corpse_path, Vector3.FORWARD, 0.5, Vector3.ZERO)
	for frame in range(15):
		await get_tree().physics_frame
		if corpse.remaining_parts() == initial_parts - 1:
			break
	if corpse.remaining_parts() != initial_parts - 1:
		push_error("Network corpse smoke client could not fire a body part")
		return
	print("Network corpse smoke client picked up and fired a synchronized corpse")
	server_validate_network_clock.rpc_id(1, match_phase, phase_remaining, round_id)


@rpc("any_peer", "reliable")
func server_validate_network_clock(client_phase: int, client_remaining: float, client_round_id: int) -> void:
	if not multiplayer.is_server() or not network_smoke_host:
		return
	if client_phase != match_phase or client_round_id != round_id or absf(client_remaining - phase_remaining) > 0.75:
		push_error("Network clock smoke test diverged: host=%.2f client=%.2f" % [phase_remaining, client_remaining])
		return
	print("Network clock smoke test synchronized within %.2f seconds" % absf(client_remaining - phase_remaining))
	client_run_kill_timeline_smoke.rpc_id(multiplayer.get_remote_sender_id())


@rpc("authority", "call_remote", "reliable")
func client_run_kill_timeline_smoke() -> void:
	var initial_corpses := get_tree().get_nodes_in_group("corpse").size()
	var previous_render_time := rigid_render_time_ms
	var observed_epochs: Dictionary = {}
	var saw_hit_feedback := false
	server_trigger_kill_timeline_smoke.rpc_id(1)
	for frame in range(180):
		await get_tree().physics_frame
		saw_hit_feedback = saw_hit_feedback or hit_marker.modulate.a > 0.0
		if rigid_render_time_ms < previous_render_time:
			push_error("Kill timeline smoke rewound render time from %.2f to %.2f" % [previous_render_time, rigid_render_time_ms])
			return
		previous_render_time = rigid_render_time_ms
		for key in rigid_tracks:
			var epoch := int((rigid_tracks[key] as Dictionary).get("epoch", 0))
			if epoch < int(observed_epochs.get(key, epoch)):
				push_error("Kill timeline smoke regressed %s from epoch %d to %d" % [key, int(observed_epochs[key]), epoch])
				return
			observed_epochs[key] = epoch
	if get_tree().get_nodes_in_group("corpse").size() <= initial_corpses:
		push_error("Kill timeline smoke did not receive the host's new corpse")
		return
	if not saw_hit_feedback:
		push_error("Kill timeline smoke did not show client attacker feedback")
		return
	print("Kill timeline smoke kept the shared rigid timeline monotonic through an elimination")
	var starting_round := round_id
	server_begin_network_round_smoke.rpc_id(1, starting_round)
	var saw_recap := false
	var saw_countdown := false
	for frame in range(300):
		await get_tree().process_frame
		saw_recap = saw_recap or match_phase == MatchPhase.RECAP
		saw_countdown = saw_countdown or match_phase == MatchPhase.COUNTDOWN
		if round_id > starting_round and match_phase == MatchPhase.RUNNING:
			break
	var local_player := players.get_node_or_null("Player%d" % multiplayer.get_unique_id()) as OfficePlayer
	if not saw_recap or not saw_countdown or round_id <= starting_round or match_phase != MatchPhase.RUNNING:
		push_error("Network round smoke did not complete recap, reset, countdown, and restart")
		return
	if get_tree().get_nodes_in_group("destructible_prop").size() != network_smoke_initial_prop_count or not get_tree().get_nodes_in_group("corpse").is_empty():
		push_error("Network round smoke did not restore map props and clear corpses")
		return
	if not local_player or not local_player.gameplay_enabled or local_player.health != 100.0:
		push_error("Network round smoke did not restore the local player")
		return
	for node in get_tree().get_nodes_in_group("destructible_prop"):
		var fixture := node as OfficeProp
		if fixture and fixture.kind == OfficeProp.Kind.FLUORESCENT_FIXTURE and not fixture.powered:
			push_error("Network round smoke did not restore fluorescent fixture power")
			return
	print("Network round smoke synchronized recap, reset, countdown, and automatic restart")


@rpc("any_peer", "reliable")
func server_trigger_kill_timeline_smoke() -> void:
	if not multiplayer.is_server() or not network_smoke_host:
		return
	var attacker_id := multiplayer.get_remote_sender_id()
	var victim := players.get_node_or_null("Player1") as OfficePlayer
	if not victim:
		push_error("Kill timeline smoke could not find the host victim")
		return
	var death_position := victim.global_position
	var impactor := RigidBody3D.new()
	impactor.name = "CorpsePlacementImpactor"
	impactor.freeze = true
	impactor.collision_layer = 8
	var impact_shape := CollisionShape3D.new()
	var impact_box := BoxShape3D.new()
	impact_box.size = Vector3(1.2, 1.2, 1.2)
	impact_shape.shape = impact_box
	impactor.add_child(impact_shape)
	add_child(impactor)
	impactor.global_position = death_position
	_apply_damage(1, attacker_id, 75.0, Vector3.FORWARD, impactor)
	_apply_damage(1, attacker_id, 25.0, Vector3.FORWARD, impactor)
	var showed_damage_overlay := damage_overlay.color.a > 0.0
	var corpse := corpses.get_node_or_null("Corpse%04d" % corpse_serial) as PlayerCorpse
	if not corpse or corpse.linear_velocity.length() > 2.21:
		push_error("Kill timeline smoke moved the corpse away from its death point: death=%s corpse=%s velocity=%s" % [death_position, corpse.global_position if corpse else Vector3.INF, corpse.linear_velocity if corpse else Vector3.INF])
		impactor.queue_free()
		return
	for frame in range(30):
		await get_tree().physics_frame
	if corpse.global_position.distance_to(death_position) > 1.5:
		push_error("Kill timeline smoke displaced the corpse after physics: death=%s corpse=%s" % [death_position, corpse.global_position])
		impactor.queue_free()
		return
	print("Network corpse placement smoke kept the body %.2fm from the death point" % corpse.global_position.distance_to(death_position))
	impactor.queue_free()
	if not showed_damage_overlay:
		push_error("Kill timeline smoke did not show host victim feedback")


@rpc("any_peer", "reliable")
func server_begin_network_round_smoke(starting_round: int) -> void:
	if not multiplayer.is_server() or not network_smoke_host or starting_round != round_id:
		return
	match_duration = 0.5
	recap_duration = 0.3
	countdown_duration = 0.3
	phase_remaining = 0.1


@rpc("authority", "call_local", "reliable")
func spawn_player(id: int, nickname: String, spawn_position: Vector3) -> void:
	if players.has_node("Player%d" % id):
		return
	var player := PLAYER_SCENE.instantiate() as OfficePlayer
	player.setup(id, nickname)
	player.position = players.to_local(spawn_position)
	players.add_child(player)
	player.snap_to_state(Transform3D(player.global_basis, spawn_position))
	player.set_gameplay_enabled(match_phase == MatchPhase.RUNNING)
	_apply_player_chaos(player)
	if multiplayer.is_server():
		accepted_player_states[id] = player.global_transform
		accepted_player_times[id] = Time.get_ticks_msec()
		accepted_player_pitches[id] = 0.0
	roster[id] = nickname
	if not scores.has(id):
		scores[id] = 0


@rpc("authority", "call_local", "reliable")
func remove_player(id: int) -> void:
	roster.erase(id)
	scores.erase(id)
	var player := players.get_node_or_null("Player%d" % id)
	if player:
		player.queue_free()


func submit_player_state(id: int, value: Transform3D, pitch: float) -> void:
	if multiplayer.is_server():
		accepted_player_states[id] = value
		accepted_player_times[id] = Time.get_ticks_msec()
		accepted_player_pitches[id] = pitch
		receive_player_state.rpc(id, value, pitch)
	else:
		server_receive_state.rpc_id(1, id, value, pitch)


@rpc("any_peer", "unreliable_ordered")
func server_receive_state(id: int, value: Transform3D, pitch: float) -> void:
	if not multiplayer.is_server() or multiplayer.get_remote_sender_id() != id or match_phase != MatchPhase.RUNNING:
		return
	var player := players.get_node_or_null("Player%d" % id) as OfficePlayer
	if not player or not _is_valid_player_state(value, pitch):
		return
	var now := Time.get_ticks_msec()
	var previous: Transform3D = accepted_player_states.get(id, player.global_transform)
	var previous_time := int(accepted_player_times.get(id, now - 50))
	var elapsed := maxf(0.05, float(now - previous_time) / 1000.0)
	var allowed_distance := player.sprint_speed * elapsed + 1.25
	if previous.origin.distance_to(value.origin) > allowed_distance:
		return
	accepted_player_states[id] = value
	accepted_player_times[id] = now
	accepted_player_pitches[id] = pitch
	player.global_transform = value
	player.set_remote_state(value, pitch)
	receive_player_state.rpc(id, value, pitch)


@rpc("authority", "call_remote", "unreliable_ordered")
func receive_player_state(id: int, value: Transform3D, pitch: float) -> void:
	var player := players.get_node_or_null("Player%d" % id) as OfficePlayer
	if player and not player.is_multiplayer_authority():
		player.set_remote_state(value, pitch)


func _is_valid_player_state(value: Transform3D, pitch: float) -> bool:
	if not value.origin.is_finite() or not is_finite(pitch) or absf(pitch) > 1.5:
		return false
	if absf(value.origin.x) > 30.0 or value.origin.y < -2.0 or value.origin.y > 9.0 or absf(value.origin.z) > 22.0:
		return false
	return value.basis.x.is_finite() and value.basis.y.is_finite() and value.basis.z.is_finite()


func request_damage(victim_id: int, attacker_id: int, damage: float, direction: Vector3, source: CollisionObject3D = null) -> bool:
	if multiplayer.is_server():
		return _apply_damage(victim_id, attacker_id, damage, direction, source)
	return false


func request_prop_charge(player_id: int, path: NodePath, begin: bool) -> void:
	if multiplayer.is_server():
		_validate_prop_charge(player_id, path, begin)
	else:
		server_prop_charge.rpc_id(1, player_id, path, begin)


@rpc("any_peer", "reliable")
func server_prop_charge(player_id: int, path: NodePath, begin: bool) -> void:
	if multiplayer.is_server() and multiplayer.get_remote_sender_id() == player_id:
		_validate_prop_charge(player_id, path, begin)


func _validate_prop_charge(player_id: int, path: NodePath, begin: bool) -> void:
	if not multiplayer.is_server():
		return
	var player := players.get_node_or_null("Player%d" % player_id) as OfficePlayer
	if not player:
		return
	if not begin:
		player.set_meta("prop_charge", {})
		return
	var object := get_node_or_null(path) as RigidBody3D
	if match_phase != MatchPhase.RUNNING or player.health <= 0.0 or not player.gameplay_enabled or not object or player.held_object != object or held_by_player.get(player_id, "") != str(path) or int(holder_by_object.get(str(path), 0)) != player_id:
		player.set_meta("prop_charge", {})
		_prop_action_blocked(player_id, "Cannot charge without a held object.")
		return
	if _drop_stranded_hold(player):
		return
	var active: Dictionary = player.get_meta("prop_charge", {})
	if not active.is_empty():
		return
	player.set_meta("prop_charge", {"started": Time.get_ticks_msec(), "object": object.get_instance_id(), "epoch": int(object.get_meta("network_motion_epoch", 1)), "round": round_id})


func _prop_action_blocked(player_id: int, message: String) -> void:
	if player_id == multiplayer.get_unique_id():
		prop_action_blocked_event(message)
	else:
		prop_action_blocked_event.rpc_id(player_id, message)


@rpc("authority", "call_remote", "reliable")
func prop_action_blocked_event(message: String) -> void:
	var player := players.get_node_or_null("Player%d" % multiplayer.get_unique_id()) as OfficePlayer
	if player:
		player._cancel_charge()
		player._notify(message)


# Optional server tick hook; validation also performs this check before actions.
func _release_stranded_holds() -> void:
	if not multiplayer.is_server():
		return
	for player_id in held_by_player.keys():
		var player := players.get_node_or_null("Player%d" % player_id) as OfficePlayer
		if player:
			_drop_stranded_hold(player)


func _drop_stranded_hold(player: OfficePlayer) -> bool:
	if not multiplayer.is_server() or not is_instance_valid(player.held_object):
		return false
	var object := player.held_object
	var accepted: Transform3D = accepted_player_states.get(player.peer_id, player.global_transform)
	if Vector2(object.global_position.x - accepted.origin.x, object.global_position.z - accepted.origin.z).length() <= 1.25:
		return false
	player.set_meta("prop_charge", {})
	var safe: Transform3D = object.get_meta("held_safe_transform", object.global_transform)
	if _body_pose_is_clear(object, safe, player):
		var path := object.get_path()
		held_by_player.erase(player.peer_id)
		holder_by_object.erase(str(path))
		prop_action_event.rpc("drop", player.peer_id, path, safe, safe.origin, 0.0, Vector3.ZERO)
		_broadcast_rigid_transition(object)
		_prop_action_blocked(player.peer_id, "Held object was obstructed and dropped safely.")
	else:
		_prop_action_blocked(player.peer_id, "Release blocked. Move back to your held object.")
	return true


func _release_path_is_clear(player: OfficePlayer, source: RigidBody3D, start: Transform3D, finish: Transform3D, shape: Shape3D) -> bool:
	var accepted: Transform3D = accepted_player_states.get(player.peer_id, player.global_transform)
	var eye := accepted.origin + Vector3.UP * 0.65
	var space := get_world_3d().direct_space_state
	# Use rays from the eye for wall separation; sweeping a large overhead prop
	# up from the eye would incorrectly intersect floors and nearby furniture.
	for point in [start.origin, finish.origin]:
		var ray := PhysicsRayQueryParameters3D.create(eye, point, 1, [source.get_rid(), player.get_rid()])
		if not space.intersect_ray(ray).is_empty():
			return false
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = shape
	query.transform = start
	query.collision_mask = 1
	query.exclude = [source.get_rid(), player.get_rid()]
	if not space.intersect_shape(query, 1).is_empty():
		return false
	query.motion = finish.origin - start.origin
	if query.motion.length_squared() > 0.000001:
		var fractions := space.cast_motion(query)
		if fractions[0] < 1.0:
			return false
	return true


func request_prop_action(action: String, player_id: int, path: NodePath, aim_direction: Vector3, charge: float, torque: Vector3) -> void:
	if multiplayer.is_server():
		_validate_prop_action(action, player_id, path, aim_direction, charge, torque)
	else:
		server_prop_action.rpc_id(1, action, player_id, path, aim_direction, charge, torque)


@rpc("any_peer", "reliable")
func server_prop_action(action: String, player_id: int, path: NodePath, aim_direction: Vector3, charge: float, torque: Vector3) -> void:
	if not multiplayer.is_server() or multiplayer.get_remote_sender_id() != player_id:
		return
	_validate_prop_action(action, player_id, path, aim_direction, charge, torque)


func _validate_prop_action(action: String, player_id: int, path: NodePath, aim_direction: Vector3, charge: float, torque: Vector3) -> void:
	if not multiplayer.is_server() or match_phase != MatchPhase.RUNNING:
		return
	if action not in ["pickup", "drop", "fire_part", "throw", "deflect"]:
		return
	var player := players.get_node_or_null("Player%d" % player_id) as OfficePlayer
	if not player:
		return
	if player.health <= 0.0 or not player.gameplay_enabled:
		player.set_meta("prop_charge", {})
		_prop_action_blocked(player_id, "Actions are unavailable right now.")
		return
	if _drop_stranded_hold(player):
		return
	var active_charge: Dictionary = player.get_meta("prop_charge", {})
	if action in ["drop", "throw", "fire_part", "pickup", "deflect"]:
		player.set_meta("prop_charge", {})
	var object := get_node_or_null(path) as RigidBody3D
	if not player or not object or not object.is_in_group("pickupable"):
		_prop_action_blocked(player_id, "Object is no longer available.")
		return
	if not aim_direction.is_finite() or not is_finite(charge) or not torque.is_finite():
		_prop_action_blocked(player_id, "Invalid release request.")
		return
	var object_key := str(path)
	var now := Time.get_ticks_msec()
	if action in ["throw", "fire_part", "deflect"] and now < int(player.get_meta("prop_action_ready", 0)):
		_prop_action_blocked(player_id, "Recovering. Try again.")
		return
	if action in ["throw", "fire_part"]:
		if active_charge.is_empty() or int(active_charge.get("object", 0)) != object.get_instance_id() or int(active_charge.get("epoch", -1)) != int(object.get_meta("network_motion_epoch", 1)) or int(active_charge.get("round", -1)) != round_id:
			_prop_action_blocked(player_id, "Start charging before releasing.")
			return
		# Reliable begin/release ordering permits a small jitter allowance, not client-timed power.
		charge = minf(charge, float(maxi(0, now - int(active_charge["started"])) + 100) / 1100.0)
	if action == "deflect":
		if held_by_player.has(player_id) or not object.has_method("deflect") or object.linear_velocity.length() < 2.0:
			_prop_action_blocked(player_id, "Cannot deflect this object.")
			return
		var accepted_deflect: Transform3D = accepted_player_states.get(player_id, player.global_transform)
		if accepted_deflect.origin.distance_to(object.global_position) > player.pickup_range + 1.25:
			_prop_action_blocked(player_id, "Object is out of reach.")
			return
		if not _has_pickup_line_of_sight(player, accepted_deflect, object, aim_direction):
			_prop_action_blocked(player_id, "Deflection is obstructed.")
			return
		var deflect_point := _get_authoritative_aim_point(player_id, player, object, aim_direction)
		player.set_meta("prop_action_ready", now + 150)
		prop_action_event.rpc(action, player_id, path, object.global_transform, deflect_point, 0.0, Vector3.ZERO)
		_add_hostility(2.5)
		_broadcast_rigid_transition(object)
		return
	if action == "pickup":
		if held_by_player.has(player_id) or holder_by_object.has(object_key) or player.held_object:
			_prop_action_blocked(player_id, "Object is already held.")
			return
		var accepted: Transform3D = accepted_player_states.get(player_id, player.global_transform)
		if accepted.origin.distance_to(object.global_position) > player.pickup_range + 1.0:
			_prop_action_blocked(player_id, "Object is out of reach.")
			return
		if not _has_pickup_line_of_sight(player, accepted, object, aim_direction):
			_prop_action_blocked(player_id, "Pickup is obstructed.")
			return
	else:
		if held_by_player.get(player_id, "") != object_key or int(holder_by_object.get(object_key, 0)) != player_id:
			_prop_action_blocked(player_id, "Object is no longer held.")
			return
		if player.held_object != object:
			_prop_action_blocked(player_id, "Object is no longer held.")
			return
	if action == "fire_part" and not object.has_method("release_next_part"):
		_prop_action_blocked(player_id, "Object has no releasable parts.")
		return
	charge = clampf(charge, 0.0, 1.5)
	torque = torque.limit_length(40.0)
	var action_transform := object.global_transform
	if action in ["drop", "throw"]:
		var release_transform: Variant = _find_clear_release_transform(object, player)
		if release_transform == null:
			_prop_action_blocked(player_id, "Release blocked. Move into open space.")
			return
		action_transform = release_transform
		object.global_transform = action_transform
	var aim_point := object.global_position
	if action in ["fire_part", "throw"]:
		aim_point = _get_authoritative_aim_point(player_id, player, object, aim_direction)
	if action == "fire_part":
		var part_transform: Variant = _find_clear_part_release_transform(object, player, aim_point)
		if part_transform == null:
			_prop_action_blocked(player_id, "Shot blocked. Move into open space.")
			return
		action_transform = part_transform
	if action == "pickup":
		held_by_player[player_id] = object_key
		holder_by_object[object_key] = player_id
	if action in ["throw", "fire_part"]:
		player.set_meta("prop_action_ready", now + 150)
	prop_action_event.rpc(action, player_id, path, action_transform, aim_point, charge, torque)
	var released := action in ["drop", "throw"] or (action == "fire_part" and player.held_object == null)
	if released:
		held_by_player.erase(player_id)
		holder_by_object.erase(object_key)
	var transitioned_body: RigidBody3D = player.last_created_piece if action == "fire_part" else object
	if transitioned_body:
		_apply_body_chaos(transitioned_body)
		_broadcast_rigid_transition(transitioned_body, action == "fire_part")
	_add_hostility(0.8 if action == "pickup" else 1.8)
	if charge >= 1.35 and action in ["fire_part", "throw"]:
		chaos_burst_event.rpc("overcharge", action_transform.origin, 1.0)
		overcharge_kick_event.rpc(player_id, -aim_direction.normalized() * 4.5 + Vector3.UP * 1.8)


@rpc("authority", "call_local", "reliable")
func prop_action_event(action: String, player_id: int, path: NodePath, action_transform: Transform3D, aim_point: Vector3, charge: float, torque: Vector3) -> void:
	var player := players.get_node_or_null("Player%d" % player_id) as OfficePlayer
	if not player:
		return
	var object := get_node_or_null(path) as RigidBody3D
	var material := _body_audio_material(object)
	var at := object.global_position if object else player.global_position
	var local_action := player_id == multiplayer.get_unique_id()
	var gore := object != null and object.is_in_group("corpse")
	match action:
		"pickup":
			player.network_pickup(path)
			audio.play_pickup(at, material, local_action)
		"drop":
			player.network_drop(path, action_transform)
			audio.play_drop(action_transform.origin, material)
		"fire_part":
			player.network_fire_part(path, action_transform, aim_point, charge, torque)
			var piece := player.last_created_piece
			if piece:
				audio.play_launch(piece.global_position, _body_audio_material(piece), charge, gore)
				if not dedicated_server:
					visual_effects.spawn_launch(_body_audio_material(piece), piece.global_position, player.last_shot_launch_direction, charge)
		"throw":
			player.network_throw(path, action_transform, aim_point, charge, torque)
			audio.play_launch(action_transform.origin, material, charge, gore)
			if not dedicated_server:
				visual_effects.spawn_launch(material, action_transform.origin, player.last_shot_launch_direction, charge)
		"deflect":
			if object and object.has_method("deflect"):
				object.deflect(player_id, (aim_point - object.global_position).normalized())
			audio.play_ui("hit", -7.0, 1.3)


func _body_audio_material(body: Object) -> String:
	if body and body.has_method("get_audio_material"):
		return str(body.get_audio_material())
	return GameAudio.MATERIAL_DEFAULT


func report_impact_audio(at: Vector3, material: String, strength: float) -> void:
	if multiplayer.is_server():
		impact_audio_event.rpc(at, material, clampf(strength, 0.0, 1.0))


func report_chaos_impact(source: RigidBody3D, hit: Node, speed: float) -> void:
	if not multiplayer.is_server() or match_phase != MatchPhase.RUNNING:
		return
	var prop := hit as OfficeProp
	if not prop:
		prop = source as OfficeProp
	if not prop or prop.kind not in [OfficeProp.Kind.CHAIR, OfficeProp.Kind.MONITOR, OfficeProp.Kind.WATER_COOLER, OfficeProp.Kind.COPY_MACHINE, OfficeProp.Kind.MICROWAVE, OfficeProp.Kind.SERVER_RACK, OfficeProp.Kind.FIRE_EXTINGUISHER]:
		return
	var now := Time.get_ticks_msec()
	if now < int(prop.get_meta("chaos_reaction_ready", 0)):
		return
	prop.set_meta("chaos_reaction_ready", now + 5000)
	var attacker := int(source.get("thrown_by"))
	var at := prop.global_position
	match prop.kind:
		OfficeProp.Kind.CHAIR:
			if speed < 5.0:
				return
			prop.freeze = false
			prop.sleeping = false
			prop.apply_central_impulse(source.linear_velocity.normalized() * maxf(10.0, prop.mass * 7.0) + Vector3.UP * 2.0)
			chaos_burst_event.rpc("soft", at, 0.55)
		OfficeProp.Kind.FIRE_EXTINGUISHER:
			prop.freeze = false
			prop.sleeping = false
			prop.apply_central_impulse(Vector3(chaos_rng.randf_range(-1.0, 1.0), 0.5, chaos_rng.randf_range(-1.0, 1.0)).normalized() * maxf(24.0, prop.mass * 16.0))
			prop.apply_torque_impulse(Vector3(18, 25, -20))
			chaos_burst_event.rpc("extinguisher", at, 1.0)
		OfficeProp.Kind.MICROWAVE:
			_radial_chaos(at, 7.0, 26.0, 42.0, attacker, prop)
			chaos_burst_event.rpc("explosion", at, 1.0)
		OfficeProp.Kind.SERVER_RACK, OfficeProp.Kind.MONITOR:
			var electrical_damage := 38.0 if chaos_event == ChaosEvent.SPRINKLERS else 22.0
			var electrical_radius := 7.0 if chaos_event == ChaosEvent.SPRINKLERS else 4.5
			_radial_chaos(at, electrical_radius, 11.0, electrical_damage, attacker, prop)
			chaos_burst_event.rpc("electric", at, 0.85)
		OfficeProp.Kind.WATER_COOLER:
			_radial_chaos(at, 4.0, 8.0, 0.0, attacker, prop)
			chaos_burst_event.rpc("water", at, 0.8)
			if chaos_event == ChaosEvent.NONE:
				_start_chaos_event(ChaosEvent.SPRINKLERS, 8.0)
		OfficeProp.Kind.COPY_MACHINE:
			_radial_chaos(at, 5.0, 14.0, 12.0, attacker, prop)
			chaos_burst_event.rpc("paper", at, 0.9)
	_add_hostility(5.0)


func _radial_chaos(at: Vector3, radius: float, impulse: float, damage: float, attacker: int, excluded: RigidBody3D) -> void:
	var space := get_world_3d().direct_space_state
	# Only architecture blocks radial effects, not movable furniture or players.
	var sight := PhysicsRayQueryParameters3D.create(at, at, 1)
	sight.hit_from_inside = true
	for node in get_tree().get_nodes_in_group("pickupable"):
		var body := node as RigidBody3D
		if not body or body == excluded or _holder_for_body(body) > 0:
			continue
		var distance := body.global_position.distance_to(at)
		if distance >= radius:
			continue
		sight.to = body.global_position
		if distance > 0.001 and not space.intersect_ray(sight).is_empty():
			continue
		var direction := (body.global_position - at).normalized()
		body.freeze = false
		body.sleeping = false
		var fixture := body as OfficeProp
		if fixture and fixture.kind == OfficeProp.Kind.FLUORESCENT_FIXTURE:
			if fixture.powered:
				fixture.knock_loose()
			else:
				broadcast_prop_state(fixture)
		body.apply_central_impulse((direction + Vector3.UP * 0.3).normalized() * impulse * (1.0 - distance / radius) * maxf(0.35, body.mass))
	for node in players.get_children():
		var player := node as OfficePlayer
		if not player:
			continue
		var distance := player.global_position.distance_to(at)
		if distance >= radius:
			continue
		sight.to = player.global_position
		if distance > 0.001 and not space.intersect_ray(sight).is_empty():
			continue
		var direction := (player.global_position - at).normalized()
		if attacker > 0 and damage > 0.0:
			_apply_damage(player.peer_id, attacker, damage * (1.0 - distance / radius), direction, excluded)


@rpc("authority", "call_local", "unreliable")
func chaos_burst_event(kind: String, at: Vector3, strength: float) -> void:
	if dedicated_server:
		return
	var material := "plastic"
	match kind:
		"electric", "extinguisher": material = "metal"
		"water": material = "glass"
		"paper": material = "soft"
		"explosion", "overcharge": material = "ceramic"
	visual_effects.spawn_chaos(kind, at, strength)
	audio.play_impact(material, at, strength)
	var local_player := players.get_node_or_null("Player%d" % multiplayer.get_unique_id()) as OfficePlayer
	if local_player and local_player.global_position.distance_to(at) < 10.0:
		local_player.apply_chaos_shake(strength * (1.0 - local_player.global_position.distance_to(at) / 10.0))


@rpc("authority", "call_local", "reliable")
func overcharge_kick_event(player_id: int, impulse: Vector3) -> void:
	var player := players.get_node_or_null("Player%d" % player_id) as OfficePlayer
	if player:
		player.velocity += impulse


func broadcast_prop_state(body: RigidBody3D) -> void:
	if multiplayer.is_server() and body and body.has_method("network_state"):
		prop_state_event.rpc(body.get_path(), body.network_state())


@rpc("authority", "call_remote", "reliable")
func prop_state_event(path: NodePath, state: Dictionary) -> void:
	var body := get_node_or_null(path) as RigidBody3D
	if body and body.has_method("apply_network_state"):
		body.apply_network_state(state)


@rpc("authority", "call_local", "unreliable")
func impact_audio_event(at: Vector3, material: String, strength: float) -> void:
	if not dedicated_server:
		visual_effects.spawn_impact(material, at, strength)
	audio.play_impact(material, at, strength)


func _get_authoritative_aim_point(player_id: int, player: OfficePlayer, held_object: RigidBody3D, submitted_direction: Vector3) -> Vector3:
	var state: Transform3D = accepted_player_states.get(player_id, player.global_transform)
	var pitch := float(accepted_player_pitches.get(player_id, 0.0))
	var expected_direction := (-state.basis.z).rotated(state.basis.x.normalized(), pitch).normalized()
	var direction := submitted_direction.normalized()
	if direction.length_squared() < 0.9 or direction.dot(expected_direction) < 0.7:
		direction = expected_direction
	var origin := state.origin + Vector3.UP * 0.65
	var query := PhysicsRayQueryParameters3D.create(origin, origin + direction * 75.0)
	query.collision_mask = 23
	query.collide_with_areas = true
	query.exclude = [player.get_rid(), held_object.get_rid(), player.get_node("Hurtbox").get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	return hit["position"] if not hit.is_empty() else origin + direction * 75.0


func _has_pickup_line_of_sight(player: OfficePlayer, accepted: Transform3D, object: RigidBody3D, submitted_direction: Vector3) -> bool:
	var origin := accepted.origin + Vector3.UP * 0.65
	var pitch := float(accepted_player_pitches.get(player.peer_id, 0.0))
	var expected_direction := (-accepted.basis.z).rotated(accepted.basis.x.normalized(), pitch).normalized()
	var direction := submitted_direction.normalized()
	if direction.length_squared() < 0.9 or direction.dot(expected_direction) < 0.65:
		direction = expected_direction
	var query := PhysicsRayQueryParameters3D.create(origin, origin + direction * (player.pickup_range + 0.75))
	query.collision_mask = 13
	query.collide_with_areas = false
	query.exclude = [player.get_rid(), player.get_node("Hurtbox").get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	return not hit.is_empty() and hit["collider"] == object


func _find_clear_release_transform(object: RigidBody3D, player: OfficePlayer) -> Variant:
	player.set_meta("prop_charge", {})
	var accepted: Transform3D = accepted_player_states.get(player.peer_id, player.global_transform)
	var candidates: Array[Transform3D] = [object.global_transform]
	for distance in [0.2, 0.45, 0.75]:
		for direction in [Vector3.DOWN, -player.global_basis.z, player.global_basis.x, -player.global_basis.x]:
			var candidate := object.global_transform
			candidate.origin += direction * distance
			candidates.append(candidate)
	for candidate in candidates:
		var horizontal_offset := Vector2(candidate.origin.x - accepted.origin.x, candidate.origin.z - accepted.origin.z)
		if horizontal_offset.length() > 1.25 or not _body_pose_is_clear(object, candidate, player):
			continue
		var path_clear := true
		var inverse_body := object.global_transform.affine_inverse()
		for node in object.find_children("*", "CollisionShape3D", true, false):
			var collision := node as CollisionShape3D
			if not collision or collision.disabled or not collision.shape:
				continue
			if not _release_path_is_clear(player, object, collision.global_transform, candidate * inverse_body * collision.global_transform, collision.shape):
				path_clear = false
				break
		if path_clear:
			return candidate
	return null


func _find_clear_part_release_transform(source: RigidBody3D, player: OfficePlayer, aim_point: Vector3) -> Variant:
	var accepted: Transform3D = accepted_player_states.get(player.peer_id, player.global_transform)
	if Vector2(source.global_position.x - accepted.origin.x, source.global_position.z - accepted.origin.z).length() > 1.25:
		return null
	if not source.has_method("next_part_descriptor"):
		return null
	var descriptor: Dictionary = source.next_part_descriptor()
	if descriptor.is_empty():
		return null
	var shape := BoxShape3D.new()
	shape.size = descriptor.get("size", Vector3.ONE)
	var desired := source.global_transform * Transform3D(Basis.IDENTITY, descriptor.get("position", Vector3.ZERO))
	var candidates: Array[Transform3D] = [desired]
	for distance in [0.2, 0.4, 0.7, 1.0]:
		var lowered := desired
		lowered.origin += Vector3.DOWN * distance
		candidates.append(lowered)
	var direction := (aim_point - player.camera.global_position).normalized()
	if direction.length_squared() < 0.9:
		direction = -player.global_basis.z
	var clearance := (shape.size as Vector3).length() * 0.5 + 0.65
	for extra in [0.0, 0.35, 0.7]:
		var forward := desired
		forward.origin = player.camera.global_position + direction * (clearance + extra)
		candidates.append(forward)
		for side in [-0.45, 0.45]:
			var offset := forward
			offset.origin += player.global_basis.x * side
			candidates.append(offset)
	for candidate in candidates:
		if Vector2(candidate.origin.x - accepted.origin.x, candidate.origin.z - accepted.origin.z).length() > 1.25:
			continue
		if not _release_path_is_clear(player, source, desired, candidate, shape):
			continue
		var query := PhysicsShapeQueryParameters3D.new()
		query.shape = shape
		query.transform = candidate
		query.collision_mask = 7
		query.collide_with_areas = false
		query.collide_with_bodies = true
		query.exclude = [source.get_rid()]
		if get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty():
			return candidate
	return null


func _body_pose_is_clear(body: RigidBody3D, pose: Transform3D, excluded_player: CollisionObject3D = null) -> bool:
	var inverse_body := body.global_transform.affine_inverse()
	for node in body.find_children("*", "CollisionShape3D", true, false):
		var collision := node as CollisionShape3D
		if not collision or collision.disabled or not collision.shape:
			continue
		var query := PhysicsShapeQueryParameters3D.new()
		query.shape = collision.shape
		query.transform = pose * inverse_body * collision.global_transform
		query.collision_mask = 15
		query.collide_with_areas = false
		query.collide_with_bodies = true
		query.exclude = [body.get_rid()]
		if excluded_player:
			query.exclude.append(excluded_player.get_rid())
		if not get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty():
			return false
	return true


func _rigid_flags(body: RigidBody3D) -> int:
	var flags := 0
	if _holder_for_body(body) > 0:
		flags |= RIGID_FLAG_HELD
	if body.sleeping:
		flags |= RIGID_FLAG_SLEEPING
	if body.freeze:
		flags |= RIGID_FLAG_FROZEN
	return flags


func _holder_for_body(body: RigidBody3D) -> int:
	return int(holder_by_object.get(str(body.get_path()), 0))


func _canonical_collision_layer(body: RigidBody3D) -> int:
	var fallback := 8 if body.is_in_group("projectile") else 4 if body.is_in_group("destructible_prop") else 1
	var value := int(body.get_meta("pickup_layer", fallback))
	if value == 0:
		value = fallback
		body.set_meta("pickup_layer", value)
	return value


func _canonical_collision_mask(body: RigidBody3D) -> int:
	var fallback := 7 if body.is_in_group("projectile") else 15 if body.is_in_group("destructible_prop") else 1
	var value := int(body.get_meta("pickup_mask", fallback))
	if value == 0:
		value = fallback
		body.set_meta("pickup_mask", value)
	return value


func _broadcast_rigid_transition(body: RigidBody3D, is_new := false) -> void:
	var flags := _rigid_flags(body)
	var epoch := 1 if is_new else int(body.get_meta("network_motion_epoch", 1)) + 1
	body.set_meta("network_motion_epoch", epoch)
	body.set_meta("network_motion_mode", flags & (RIGID_FLAG_HELD | RIGID_FLAG_SLEEPING | RIGID_FLAG_FROZEN))
	if multiplayer.is_server():
		rigid_body_transition_event.rpc(round_id, body.get_path(), epoch, Time.get_ticks_msec(), body.global_transform, body.linear_velocity, body.angular_velocity, flags, _canonical_collision_layer(body), _canonical_collision_mask(body), _holder_for_body(body), true)


@rpc("authority", "call_remote", "reliable")
func rigid_body_transition_event(body_round_id: int, path: NodePath, epoch: int, server_time_ms: int, value: Transform3D, linear_velocity: Vector3, angular_velocity: Vector3, flags: int, pickup_layer: int, pickup_mask: int, holder_id: int, snap_now: bool) -> void:
	if body_round_id != round_id:
		return
	var body := get_node_or_null(path) as RigidBody3D
	if not body:
		return
	var current_track: Dictionary = rigid_tracks.get(str(path), {})
	var current_epoch := maxi(int(body.get_meta("network_motion_epoch", 0)), int(current_track.get("epoch", 0)))
	if epoch < current_epoch:
		return
	body.set_meta("network_motion_epoch", epoch)
	body.set_meta("network_motion_mode", flags & (RIGID_FLAG_HELD | RIGID_FLAG_SLEEPING | RIGID_FLAG_FROZEN))
	body.set_meta("pickup_layer", pickup_layer)
	body.set_meta("pickup_mask", pickup_mask)
	body.freeze = true
	body.sleeping = true
	if holder_id > 0:
		body.collision_layer = 0
		body.collision_mask = 0
	else:
		body.collision_layer = pickup_layer
		body.collision_mask = pickup_mask
	if snap_now and (flags & RIGID_FLAG_HELD) == 0:
		body.global_transform = value
		body.reset_physics_interpolation()
	var sample := [server_time_ms, value, linear_velocity, angular_velocity, flags]
	rigid_tracks[str(path)] = {"epoch": epoch, "samples": [sample], "last_received": Time.get_ticks_msec()}


@rpc("authority", "call_remote", "unreliable_ordered", 1)
func receive_rigid_snapshot_chunk(body_round_id: int, frame_id: int, server_time_ms: int, chunk_index: int, chunk_count: int, states: Array) -> void:
	if body_round_id != round_id or frame_id <= last_rigid_snapshot_frame:
		return
	for pending_id in pending_rigid_frames.keys().duplicate():
		if int(pending_id) < frame_id:
			_commit_rigid_snapshot_frame(int(pending_id))
	var frame: Dictionary = pending_rigid_frames.get(frame_id, {
		"server_time": server_time_ms,
		"chunk_count": chunk_count,
		"chunks": {},
	})
	(frame["chunks"] as Dictionary)[chunk_index] = states
	pending_rigid_frames[frame_id] = frame
	if (frame["chunks"] as Dictionary).size() >= chunk_count:
		_commit_rigid_snapshot_frame(frame_id)


func _commit_rigid_snapshot_frame(frame_id: int) -> void:
	var frame: Dictionary = pending_rigid_frames.get(frame_id, {})
	if frame.is_empty():
		return
	pending_rigid_frames.erase(frame_id)
	if frame_id <= last_rigid_snapshot_frame:
		return
	last_rigid_snapshot_frame = frame_id
	var server_time_ms := int(frame["server_time"])
	var chunks: Dictionary = frame["chunks"]
	var chunk_indices := chunks.keys()
	chunk_indices.sort()
	for chunk_index in chunk_indices:
		for state in chunks[chunk_index]:
			if not state is Array or state.size() < 6:
				continue
			var path: NodePath = state[0]
			var key := str(path)
			var epoch := int(state[5])
			var track: Dictionary = rigid_tracks.get(key, {"epoch": epoch, "samples": [], "last_received": 0})
			if epoch < int(track["epoch"]):
				continue
			if epoch > int(track["epoch"]):
				track = {"epoch": epoch, "samples": [], "last_received": 0}
				var tracked_body := get_node_or_null(path) as RigidBody3D
				if tracked_body:
					tracked_body.set_meta("network_motion_epoch", epoch)
			var samples: Array = track["samples"]
			samples.append([server_time_ms, state[1], state[2], state[3], int(state[4])])
			while samples.size() > RIGID_TRACK_MAX_SAMPLES:
				samples.pop_front()
			track["samples"] = samples
			track["last_received"] = Time.get_ticks_msec()
			rigid_tracks[key] = track
	if not rigid_clock_initialized:
		var receive_time := Time.get_ticks_msec()
		rigid_clock_offset_ms = float(server_time_ms - receive_time)
		rigid_clock_target_offset_ms = rigid_clock_offset_ms
		rigid_clock_initialized = true
		rigid_render_time_ms = float(server_time_ms - RIGID_INTERPOLATION_DELAY_MS)


func _update_rigid_interpolation() -> void:
	if not rigid_clock_initialized:
		return
	var target_render_time := float(Time.get_ticks_msec()) + rigid_clock_offset_ms - RIGID_INTERPOLATION_DELAY_MS
	rigid_render_time_ms = maxf(rigid_render_time_ms, target_render_time)
	var render_time := rigid_render_time_ms
	for key in rigid_tracks.keys().duplicate():
		var body := get_node_or_null(NodePath(key)) as RigidBody3D
		var track: Dictionary = rigid_tracks[key]
		var samples: Array = track["samples"]
		if not body:
			if Time.get_ticks_msec() - int(track["last_received"]) > 3000:
				rigid_tracks.erase(key)
			continue
		while samples.size() >= 3 and float(samples[1][0]) <= render_time:
			samples.pop_front()
		track["samples"] = samples
		if samples.is_empty():
			continue
		body.freeze = true
		body.sleeping = true
		var rendered: Transform3D
		if samples.size() >= 2 and render_time >= float(samples[0][0]) and render_time <= float(samples[1][0]):
			var older: Array = samples[0]
			var newer: Array = samples[1]
			if int(older[4]) & RIGID_FLAG_HELD:
				continue
			var duration := maxf(1.0, float(newer[0] - older[0]))
			var weight := clampf((render_time - float(older[0])) / duration, 0.0, 1.0)
			rendered = (older[1] as Transform3D).interpolate_with(newer[1], weight)
		else:
			var newest: Array = samples.back()
			if render_time < float(newest[0]):
				continue
			if int(newest[4]) & RIGID_FLAG_HELD:
				continue
			rendered = newest[1]
			var flags := int(newest[4])
			if (flags & RIGID_FLAG_SLEEPING) == 0:
				var extrapolation := clampf((render_time - float(newest[0])) / 1000.0, 0.0, float(RIGID_MAX_EXTRAPOLATION_MS) / 1000.0)
				rendered.origin += (newest[2] as Vector3) * extrapolation
				var angular_velocity: Vector3 = newest[3]
				var angular_speed := angular_velocity.length()
				if angular_speed > 0.001:
					rendered.basis = Basis(angular_velocity / angular_speed, angular_speed * extrapolation) * rendered.basis
		body.global_transform = rendered


func _release_player_object(player_id: int) -> void:
	var object_key := str(held_by_player.get(player_id, ""))
	var player := players.get_node_or_null("Player%d" % player_id) as OfficePlayer
	if object_key.is_empty() and player and player.held_object:
		object_key = str(player.held_object.get_path())
	var object := get_node_or_null(NodePath(object_key)) as RigidBody3D
	held_by_player.erase(player_id)
	for key in holder_by_object.keys().duplicate():
		if int(holder_by_object[key]) == player_id:
			holder_by_object.erase(key)
	if player and object and player.held_object == object:
		var release_transform: Variant = _find_clear_release_transform(object, player)
		if release_transform != null:
			object.global_transform = release_transform
		prop_action_event.rpc("drop", player_id, object.get_path(), object.global_transform, object.global_position, 0.0, Vector3.ZERO)
		_broadcast_rigid_transition(object)
	elif player:
		player.clear_network_hold()


func _apply_damage(victim_id: int, attacker_id: int, damage: float, direction: Vector3, source: CollisionObject3D = null) -> bool:
	if match_phase != MatchPhase.RUNNING:
		return false
	var victim := players.get_node_or_null("Player%d" % victim_id) as OfficePlayer
	if not victim or victim.health <= 0.0 or victim_id == attacker_id:
		return false
	if not is_finite(damage) or not direction.is_finite():
		return false
	damage = clampf(damage, 0.0, 75.0)
	if chaos_modifier == RoundModifier.FRAGILE:
		damage = minf(75.0, damage * 1.45)
	_add_hostility(damage * 0.075)
	if damage <= 0.0:
		return false
	if direction.length_squared() < 0.001:
		direction = Vector3.UP
	else:
		direction = direction.normalized()
	var new_health := maxf(0.0, victim.health - damage)
	var will_die := new_health <= 0.0
	var death_transform := victim.global_transform
	damage_state_event.rpc(victim_id, attacker_id, new_health, damage, direction, will_die)
	if will_die:
		_release_player_object(victim_id)
		corpse_serial += 1
		var angular_velocity := Vector3(0.8, 0.3, -0.6) * (-1.0 if corpse_serial % 2 == 0 else 1.0)
		var corpse_transform := _find_clear_corpse_transform(death_transform, victim, source)
		var corpse_force := 3.4 if chaos_modifier == RoundModifier.CORPSE_CANNON or final_minute_active else 1.45
		var corpse_velocity := (direction * corpse_force + Vector3.UP * corpse_force * 0.4).limit_length(corpse_force)
		spawn_corpse_event.rpc(corpse_serial, roster.get(victim_id, "Player"), victim.player_color, corpse_transform, Vector3.ZERO, Vector3.ZERO, 6)
		var spawned_corpse := corpses.get_node_or_null("Corpse%04d" % corpse_serial) as RigidBody3D
		if spawned_corpse:
			spawned_corpse.freeze = true
			_protect_new_corpse(spawned_corpse, victim, source)
			_broadcast_rigid_transition(spawned_corpse, true)
			_activate_new_corpse(spawned_corpse, corpse_velocity, angular_velocity)
		scores[attacker_id] = int(scores.get(attacker_id, 0)) + 1
		_add_hostility(8.0)
		respawn_event.rpc(victim_id, _spawn_position(randi() % MAX_PLAYERS, victim), scores)
	return true


@rpc("authority", "call_local", "reliable")
func damage_state_event(victim_id: int, attacker_id: int, new_health: float, damage: float, direction: Vector3, lethal: bool) -> void:
	var victim := players.get_node_or_null("Player%d" % victim_id) as OfficePlayer
	if victim:
		victim.set_authoritative_health(new_health, damage, direction)
	if dedicated_server:
		return
	var local_id := multiplayer.get_unique_id()
	if victim:
		audio.play_damage(victim.global_position, clampf(damage / 75.0, 0.0, 1.0), lethal, local_id == victim_id, local_id == attacker_id)
	if local_id == victim_id:
		show_damage(damage, direction, lethal)
	if local_id == attacker_id:
		show_hit_marker(lethal)


@rpc("authority", "call_local", "reliable")
func spawn_corpse_event(serial: int, victim_name: String, color: Color, death_transform: Transform3D, death_velocity: Vector3, death_angular_velocity: Vector3, remaining_parts: int) -> void:
	var corpse_name := "Corpse%04d" % serial
	if corpses.has_node(corpse_name):
		return
	var corpse := CORPSE_SCENE.instantiate() as PlayerCorpse
	corpse.name = corpse_name
	corpse.setup(victim_name, color)
	corpses.add_child(corpse)
	corpse.global_transform = death_transform
	corpse.reset_physics_interpolation()
	corpse.linear_velocity = death_velocity
	corpse.angular_velocity = death_angular_velocity
	corpse.sync_remaining_parts(remaining_parts)
	if not is_rigid_simulation_authority():
		corpse.freeze = true
		corpse.sleeping = true


func _find_clear_corpse_transform(desired: Transform3D, victim: CollisionObject3D, source: CollisionObject3D = null) -> Transform3D:
	var offsets := [
		Vector3.ZERO, Vector3.UP * 0.2, Vector3.UP * 0.45, Vector3.UP * 0.7,
		Vector3(0.45, 0.25, 0), Vector3(-0.45, 0.25, 0), Vector3(0, 0.25, 0.45), Vector3(0, 0.25, -0.45),
		Vector3(0.8, 0.35, 0), Vector3(-0.8, 0.35, 0), Vector3(0, 0.35, 0.8), Vector3(0, 0.35, -0.8),
		Vector3(1.2, 0.5, 0), Vector3(-1.2, 0.5, 0), Vector3(0, 0.5, 1.2), Vector3(0, 0.5, -1.2),
	]
	var shape := BoxShape3D.new()
	shape.size = Vector3(1.2, 1.9, 0.62)
	var excluded: Array[RID] = [victim.get_rid()]
	if source and is_instance_valid(source):
		excluded.append(source.get_rid())
	var best_local_candidate := desired
	var fewest_dynamic_blockers := 1000000
	for offset in offsets:
		var candidate := desired
		candidate.origin += offset
		if not _corpse_pose_hits(shape, candidate, 1, excluded, 1).is_empty():
			continue
		var dynamic_blockers := _corpse_pose_hits(shape, candidate, 14, excluded, 32)
		if dynamic_blockers.is_empty():
			return candidate
		if dynamic_blockers.size() < fewest_dynamic_blockers:
			fewest_dynamic_blockers = dynamic_blockers.size()
			best_local_candidate = candidate
	return best_local_candidate


func _corpse_pose_hits(shape: Shape3D, pose: Transform3D, collision_mask: int, excluded: Array[RID], max_results: int) -> Array[Dictionary]:
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = shape
	query.transform = pose * Transform3D(Basis.IDENTITY, Vector3(0, 0.12, 0))
	query.collision_mask = collision_mask
	query.collide_with_areas = false
	query.collide_with_bodies = true
	query.exclude = excluded
	return get_world_3d().direct_space_state.intersect_shape(query, max_results)


func _protect_new_corpse(corpse: RigidBody3D, victim: CollisionObject3D, source: CollisionObject3D) -> void:
	var blockers: Array[PhysicsBody3D] = []
	if source is PhysicsBody3D and is_instance_valid(source):
		blockers.append(source as PhysicsBody3D)
	var shape := BoxShape3D.new()
	shape.size = Vector3(1.2, 1.9, 0.62)
	var excluded: Array[RID] = [corpse.get_rid(), victim.get_rid()]
	for hit in _corpse_pose_hits(shape, corpse.global_transform, 14, excluded, 32):
		var blocker := hit.get("collider") as PhysicsBody3D
		if blocker and blocker != corpse and blocker not in blockers:
			blockers.append(blocker)
	for blocker in blockers:
		if is_instance_valid(blocker):
			corpse.add_collision_exception_with(blocker)
			blocker.add_collision_exception_with(corpse)
	_remove_corpse_collision_exceptions(corpse, blockers)


func _remove_corpse_collision_exceptions(corpse: RigidBody3D, blockers: Array[PhysicsBody3D]) -> void:
	await get_tree().create_timer(0.75).timeout
	if not is_instance_valid(corpse):
		return
	for blocker in blockers:
		if is_instance_valid(blocker):
			corpse.remove_collision_exception_with(blocker)
			blocker.remove_collision_exception_with(corpse)


func _activate_new_corpse(corpse: RigidBody3D, linear_velocity: Vector3, angular_velocity: Vector3) -> void:
	await get_tree().create_timer(0.22).timeout
	if not is_instance_valid(corpse) or _holder_for_body(corpse) > 0:
		return
	corpse.freeze = false
	corpse.sleeping = false
	corpse.linear_velocity = linear_velocity
	corpse.angular_velocity = angular_velocity
	_broadcast_rigid_transition(corpse)


func _clear_corpses() -> void:
	corpse_serial = 0
	for corpse in corpses.get_children():
		corpse.queue_free()


func _prepare_chaos_round() -> void:
	if not multiplayer.is_server():
		return
	chaos_seed = int(Time.get_ticks_msec()) ^ (round_id * 7919)
	chaos_rng.seed = chaos_seed
	chaos_modifier = chaos_rng.randi_range(RoundModifier.STANDARD, RoundModifier.CORPSE_CANNON)
	chaos_event = ChaosEvent.NONE
	chaos_event_remaining = 0.0
	chaos_event_cooldown = chaos_rng.randf_range(16.0, 27.0)
	chaos_hostility = 0.0
	final_minute_active = false
	final_purge_triggered = false
	_broadcast_chaos("ROUND POLICY: %s" % CHAOS_MODIFIER_NAMES[chaos_modifier])


func _process_chaos(delta: float) -> void:
	if chaos_event != ChaosEvent.NONE:
		chaos_event_remaining = maxf(0.0, chaos_event_remaining - delta)
		chaos_impulse_accumulator += delta
		if chaos_impulse_accumulator >= (0.24 if chaos_event == ChaosEvent.EARTHQUAKE else 0.8):
			chaos_impulse_accumulator = 0.0
			if chaos_event == ChaosEvent.EARTHQUAKE:
				_shake_office()
			elif chaos_event == ChaosEvent.DOWNSIZING:
				_launch_random_prop()
		if chaos_event_remaining <= 0.0:
			_stop_chaos_event()
	else:
		chaos_event_cooldown -= delta * lerpf(1.0, 2.5, chaos_hostility / 100.0)
		if chaos_event_cooldown <= 0.0:
			_start_chaos_event(chaos_rng.randi_range(ChaosEvent.EARTHQUAKE, ChaosEvent.DOWNSIZING))
	chaos_sync_accumulator += delta
	if chaos_sync_accumulator >= 1.0:
		chaos_sync_accumulator = 0.0
		sync_chaos_meter.rpc(round_id, chaos_hostility, chaos_event_remaining)
	if match_duration >= 90.0 and phase_remaining <= 60.0 and not final_minute_active:
		final_minute_active = true
		_broadcast_chaos("FINAL MINUTE: ALL POLICIES VOID")
	if match_duration >= 90.0 and phase_remaining <= 10.0 and not final_purge_triggered:
		final_purge_triggered = true
		_broadcast_chaos("ASSET LIQUIDATION: EVERYTHING MOVES")
		_unfreeze_the_office()


func _start_chaos_event(event_id: int, duration := -1.0) -> void:
	chaos_event = event_id
	chaos_event_remaining = duration if duration > 0.0 else chaos_rng.randf_range(9.0, 15.0)
	chaos_impulse_accumulator = 0.0
	_broadcast_chaos(CHAOS_EVENT_NAMES[chaos_event])


func _stop_chaos_event() -> void:
	if chaos_event == ChaosEvent.NONE:
		return
	var ended_event := chaos_event
	chaos_event = ChaosEvent.NONE
	chaos_event_remaining = 0.0
	chaos_event_cooldown = chaos_rng.randf_range(12.0, 23.0)
	_broadcast_chaos("")
	if ended_event == ChaosEvent.BLACKOUT:
		for node in get_tree().get_nodes_in_group("destructible_prop"):
			var fixture := node as OfficeProp
			if fixture and fixture.kind == OfficeProp.Kind.FLUORESCENT_FIXTURE:
				broadcast_prop_state(fixture)


func _broadcast_chaos(announcement: String) -> void:
	chaos_revision += 1
	chaos_state_event.rpc(round_id, chaos_revision, chaos_event, chaos_event_remaining, chaos_modifier, chaos_hostility, chaos_seed, announcement)


@rpc("authority", "call_local", "reliable")
func chaos_state_event(event_round_id: int, revision: int, event_id: int, remaining: float, modifier: int, hostility: float, seed: int, announcement: String) -> void:
	if event_round_id != round_id or revision < chaos_revision:
		return
	chaos_revision = revision
	chaos_event = event_id
	chaos_event_remaining = remaining
	chaos_modifier = modifier
	chaos_hostility = hostility
	if chaos_seed != seed:
		chaos_seed = seed
		chaos_rng.seed = seed
	_apply_chaos_world_state()
	if not announcement.is_empty() and not dedicated_server:
		show_notice(announcement)
		audio.play_ui("urgent_tick", -4.0, 0.82)


@rpc("authority", "call_remote", "unreliable")
func sync_chaos_meter(event_round_id: int, hostility: float, remaining: float) -> void:
	if event_round_id == round_id:
		chaos_hostility = hostility
		chaos_event_remaining = remaining


func _apply_chaos_world_state() -> void:
	if not office_map or not is_instance_valid(office_map):
		return
	office_map.set_blackout(chaos_event == ChaosEvent.BLACKOUT)
	office_map.set_sprinklers(chaos_event == ChaosEvent.SPRINKLERS)
	for node in players.get_children():
		var player := node as OfficePlayer
		if player:
			_apply_player_chaos(player)
	for node in get_tree().get_nodes_in_group("pickupable"):
		var body := node as RigidBody3D
		if body:
			_apply_body_chaos(body)


func _apply_player_chaos(player: OfficePlayer) -> void:
	var gravity_scale := 0.28 if chaos_event == ChaosEvent.LOW_GRAVITY else 1.0
	var speed_scale := 1.45 if chaos_modifier == RoundModifier.TURBO else 1.0
	player.set_chaos_movement(gravity_scale, speed_scale, chaos_event == ChaosEvent.SPRINKLERS)


func _apply_body_chaos(body: RigidBody3D) -> void:
	if not body.has_meta("chaos_base_mass"):
		body.set_meta("chaos_base_mass", body.mass)
	var mass_scale := 0.32 if chaos_modifier == RoundModifier.LIGHTWEIGHT else 2.2 if chaos_modifier == RoundModifier.HEAVYWEIGHT else 1.0
	body.mass = maxf(0.1, float(body.get_meta("chaos_base_mass")) * mass_scale)
	body.gravity_scale = 0.22 if chaos_event == ChaosEvent.LOW_GRAVITY else 1.0
	if chaos_modifier == RoundModifier.BOUNCY:
		var material := PhysicsMaterial.new()
		material.bounce = 0.86
		material.friction = 0.18
		body.physics_material_override = material
	else:
		body.physics_material_override = null


func get_throw_force_multiplier() -> float:
	var value := 1.0
	if chaos_modifier == RoundModifier.LIGHTWEIGHT:
		value *= 1.3
	elif chaos_modifier == RoundModifier.HEAVYWEIGHT:
		value *= 0.88
	if final_minute_active:
		value *= 1.75
	return value


func _add_hostility(amount: float) -> void:
	if multiplayer.is_server() and match_phase == MatchPhase.RUNNING:
		chaos_hostility = clampf(chaos_hostility + amount, 0.0, 100.0)


func _shake_office() -> void:
	var bodies := get_tree().get_nodes_in_group("pickupable")
	bodies.shuffle()
	for index in mini(32, bodies.size()):
		var body := bodies[index] as RigidBody3D
		if not body or _holder_for_body(body) > 0:
			continue
		body.freeze = false
		body.sleeping = false
		var fixture := body as OfficeProp
		if fixture and fixture.kind == OfficeProp.Kind.FLUORESCENT_FIXTURE:
			if fixture.powered:
				fixture.knock_loose()
			else:
				broadcast_prop_state(fixture)
		body.apply_central_impulse(Vector3(chaos_rng.randf_range(-2.8, 2.8), chaos_rng.randf_range(0.4, 2.4), chaos_rng.randf_range(-2.8, 2.8)) * maxf(0.5, body.mass))


func _launch_random_prop() -> void:
	var props := get_tree().get_nodes_in_group("destructible_prop")
	if props.is_empty():
		return
	for attempt in 12:
		var body := props[chaos_rng.randi_range(0, props.size() - 1)] as RigidBody3D
		if body and _holder_for_body(body) == 0:
			body.freeze = false
			body.sleeping = false
			var fixture := body as OfficeProp
			if fixture and fixture.kind == OfficeProp.Kind.FLUORESCENT_FIXTURE:
				if fixture.powered:
					fixture.knock_loose()
				else:
					broadcast_prop_state(fixture)
			body.apply_central_impulse(Vector3(chaos_rng.randf_range(-1.0, 1.0), 0.65, chaos_rng.randf_range(-1.0, 1.0)).normalized() * maxf(12.0, body.mass * 8.0))
			body.apply_torque_impulse(Vector3(8, 13, -9))
			_broadcast_rigid_transition(body)
			return


func _unfreeze_the_office() -> void:
	var bodies := get_tree().get_nodes_in_group("destructible_prop")
	bodies.shuffle()
	for index in mini(72, bodies.size()):
		var body := bodies[index] as RigidBody3D
		if not body or _holder_for_body(body) > 0:
			continue
		body.freeze = false
		body.sleeping = false
		var fixture := body as OfficeProp
		if fixture and fixture.kind == OfficeProp.Kind.FLUORESCENT_FIXTURE:
			if fixture.powered:
				fixture.knock_loose()
			else:
				broadcast_prop_state(fixture)
		body.apply_central_impulse(Vector3(chaos_rng.randf_range(-1.0, 1.0), chaos_rng.randf_range(0.2, 0.8), chaos_rng.randf_range(-1.0, 1.0)).normalized() * maxf(8.0, body.mass * 5.0))


@rpc("authority", "call_local", "reliable")
func reset_round_event(new_round_id: int) -> void:
	round_id = new_round_id
	match_running = false
	_set_players_gameplay(false)
	held_by_player.clear()
	holder_by_object.clear()
	rigid_tracks.clear()
	pending_rigid_frames.clear()
	last_rigid_snapshot_frame = -1
	rigid_clock_initialized = false
	rigid_clock_samples.clear()
	rigid_terminal_epochs.clear()
	for child in corpses.get_children():
		child.free()
	corpse_serial = 0
	office_map.reset_map()
	_apply_chaos_world_state()
	scores.clear()
	for id in roster:
		scores[id] = 0
	var spawn_nodes := get_tree().get_nodes_in_group("player_spawn")
	spawn_nodes.sort_custom(func(a: Node, b: Node) -> bool: return a.name.naturalnocasecmp_to(b.name) < 0)
	var player_nodes := players.get_children()
	player_nodes.sort_custom(func(a: Node, b: Node) -> bool: return (a as OfficePlayer).peer_id < (b as OfficePlayer).peer_id)
	for index in player_nodes.size():
		var player := player_nodes[index] as OfficePlayer
		var spawn_position := Vector3(0, 0.9, 8.5)
		if not spawn_nodes.is_empty():
			spawn_position = (spawn_nodes[index % spawn_nodes.size()] as Marker3D).global_position
		player.reset_for_round(spawn_position)
		_apply_player_chaos(player)
		if multiplayer.is_server():
			accepted_player_states[player.peer_id] = player.global_transform
			accepted_player_times[player.peer_id] = Time.get_ticks_msec()
			accepted_player_pitches[player.peer_id] = 0.0


@rpc("authority", "call_local", "reliable")
func respawn_event(victim_id: int, spawn_position: Vector3, new_scores: Dictionary) -> void:
	scores = new_scores
	var victim := players.get_node_or_null("Player%d" % victim_id) as OfficePlayer
	if victim:
		victim.respawn(spawn_position)
		if not dedicated_server:
			audio.play_respawn(victim_id == multiplayer.get_unique_id())
		if multiplayer.is_server():
			accepted_player_states[victim_id] = victim.global_transform
			accepted_player_times[victim_id] = Time.get_ticks_msec()
			accepted_player_pitches[victim_id] = 0.0
	if not dedicated_server:
		show_notice("%s eliminated" % roster.get(victim_id, "Player"))


func _spawn_position(index: int, excluded_body: CollisionObject3D = null) -> Vector3:
	var spawns := get_tree().get_nodes_in_group("player_spawn")
	spawns.sort_custom(func(a: Node, b: Node) -> bool: return a.name.naturalnocasecmp_to(b.name) < 0)
	var origins: Array[Vector3] = []
	for offset in spawns.size():
		origins.append((spawns[posmod(index + offset, spawns.size())] as Marker3D).global_position)
	if origins.is_empty():
		origins.append(Vector3(0, 0.9, 8.5))
	var space := get_world_3d().direct_space_state
	# Prefer clear markers; only search nearby floor-supported offsets if needed.
	for pass_index in 2:
		var candidates: Array[Vector3] = []
		for origin in origins:
			if pass_index == 0:
				candidates.append(origin)
			else:
				for ring in range(1, 4):
					for step in 8:
						var angle := TAU * float(step) / 8.0
						candidates.append(origin + Vector3(cos(angle), 0, sin(angle)) * float(ring) * 1.25)
		var found := false
		var best := origins[0]
		var best_visible := 2147483647
		var best_distance := -1.0
		for candidate in candidates:
			if not _is_spawn_clear(candidate, excluded_body):
				continue
			var visible_opponents := 0
			var nearest_distance := INF
			for node in players.get_children():
				var opponent := node as OfficePlayer
				if not opponent or opponent == excluded_body or opponent.health <= 0.0:
					continue
				nearest_distance = minf(nearest_distance, candidate.distance_squared_to(opponent.global_position))
				var sight := PhysicsRayQueryParameters3D.create(candidate + Vector3.UP * 0.65, opponent.global_position + Vector3.UP * 0.65, 1)
				sight.hit_from_inside = true
				if space.intersect_ray(sight).is_empty():
					visible_opponents += 1
			if not found or visible_opponents < best_visible or (visible_opponents == best_visible and nearest_distance > best_distance):
				found = true
				best = candidate
				best_visible = visible_opponents
				best_distance = nearest_distance
		if found:
			return best
	if excluded_body and _is_spawn_clear(excluded_body.global_position, excluded_body):
		return excluded_body.global_position
	# The caller requires a position even if the entire search area is obstructed.
	push_error("No clear player spawn marker or local fallback; using the preferred marker")
	return origins[0]


func _is_spawn_clear(position: Vector3, excluded_body: CollisionObject3D = null) -> bool:
	if not position.is_finite():
		return false
	var shape := CapsuleShape3D.new()
	shape.radius = 0.45
	shape.height = 1.7
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = shape
	query.transform = Transform3D(Basis.IDENTITY, position)
	query.collision_mask = 15
	query.collide_with_areas = false
	query.collide_with_bodies = true
	if excluded_body:
		query.exclude = [excluded_body.get_rid()]
	var space := get_world_3d().direct_space_state
	if not space.intersect_shape(query, 1).is_empty():
		return false
	# Keep local fallbacks on supported floors, not over stairwell/slab openings.
	for offset in [Vector3.ZERO, Vector3(0.3, 0, 0), Vector3(-0.3, 0, 0), Vector3(0, 0, 0.3), Vector3(0, 0, -0.3)]:
		var floor_query := PhysicsRayQueryParameters3D.create(position + offset, position + offset + Vector3.DOWN * 1.15, 1)
		var floor_hit := space.intersect_ray(floor_query)
		if floor_hit.is_empty() or (floor_hit["normal"] as Vector3).dot(Vector3.UP) < 0.7:
			return false
	return true


func _update_hud() -> void:
	var local_id := multiplayer.get_unique_id()
	var player := players.get_node_or_null("Player%d" % local_id) as OfficePlayer
	if not player:
		held_preview.clear()
		return
	health_label.text = "HEALTH  %03d" % ceili(player.health)
	var displayed_seconds := ceili(match_time)
	timer_label.text = "%02d:%02d" % [displayed_seconds / 60, displayed_seconds % 60]
	score_label.text = "SCORE  %d" % int(scores.get(local_id, 0))
	chaos_label.text = "HOSTILITY  %d%%\n%s" % [roundi(chaos_hostility), CHAOS_MODIFIER_NAMES[chaos_modifier]]
	var displaying_final_minute := match_duration >= 90.0 and match_phase == MatchPhase.RUNNING and phase_remaining <= 60.0
	chaos_event_label.text = "%s  %ds" % [CHAOS_EVENT_NAMES[chaos_event], ceili(chaos_event_remaining)] if chaos_event != ChaosEvent.NONE else ("FINAL MINUTE: ALL POLICIES VOID" if displaying_final_minute else "")
	prompt_label.text = player.get_interaction_text()
	charge_bar.value = player.get_charge() * 100.0
	if match_phase == MatchPhase.RUNNING and is_instance_valid(player.held_object):
		held_preview.present(player.held_object, player.get_held_identity(), player.get_held_piece_count())
	else:
		held_preview.clear()
	if Time.get_ticks_msec() > notice_until:
		notice_label.text = ""


func _update_phase_ui() -> void:
	match_running = match_phase == MatchPhase.RUNNING
	if match_phase == MatchPhase.RUNNING:
		recap.visible = false
		return
	if match_phase == MatchPhase.LOBBY:
		recap.visible = false
		return
	recap.visible = true
	if match_phase == MatchPhase.RECAP:
		recap_title.text = "MATCH RESULTS"
		recap_countdown.text = "NEXT MATCH IN %d" % maxi(1, ceili(phase_remaining + countdown_duration))
		if leaderboard.get_child_count() == 0:
			_render_leaderboard()
	elif match_phase == MatchPhase.COUNTDOWN:
		recap_title.text = "NEXT MATCH"
		recap_countdown.text = "NEXT MATCH IN %d" % maxi(1, ceili(phase_remaining))


func _render_leaderboard() -> void:
	for child in leaderboard.get_children():
		child.free()
	var entries: Array[Dictionary] = []
	for id in recap_roster:
		entries.append({
			"id": int(id),
			"name": str(recap_roster[id]),
			"score": int(recap_scores.get(id, 0)),
		})
	entries.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a["score"] != b["score"]:
			return a["score"] > b["score"]
		var name_order := str(a["name"]).nocasecmp_to(str(b["name"]))
		return name_order < 0 if name_order != 0 else a["id"] < b["id"]
	)
	var winners: PackedStringArray = []
	for entry in entries:
		if entry["score"] == entries[0]["score"]:
			winners.append(str(entry["name"]))
	recap_winner.text = "No winner" if winners.is_empty() else "%s wins" % winners[0] if winners.size() == 1 else "Tie: %s" % ", ".join(winners)
	var local_id := multiplayer.get_unique_id()
	var rank := 0
	var rank_width := 48.0
	var score_width := 64.0
	var font := leaderboard.get_theme_font("font", "Label")
	for entry in entries:
		score_width = maxf(score_width, font.get_string_size(str(entry["score"]), HORIZONTAL_ALIGNMENT_LEFT, -1, 22).x)
	rank_width = maxf(rank_width, font.get_string_size("%d." % entries.size(), HORIZONTAL_ALIGNMENT_LEFT, -1, 22).x)
	for index in entries.size():
		var entry := entries[index]
		if index == 0 or entry["score"] != entries[index - 1]["score"]:
			rank = index + 1
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 16)
		for column in 3:
			var label := Label.new()
			label.text = ["%d." % rank, str(entry["name"]), str(entry["score"])][column]
			label.add_theme_font_size_override("font_size", 22)
			if column == 1:
				label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			else:
				label.custom_minimum_size.x = rank_width if column == 0 else score_width
				label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			if entry["id"] == local_id:
				label.add_theme_color_override("font_color", Color(0.96, 0.67, 0.14))
			row.add_child(label)
		leaderboard.add_child(row)


func show_notice(message: String) -> void:
	if dedicated_server:
		return
	notice_label.text = message
	notice_until = Time.get_ticks_msec() + 1600


func show_damage(amount: float, direction := Vector3.ZERO, lethal := false) -> void:
	if dedicated_server:
		return
	show_notice("-%.0f health" % amount)
	if not session_menu or not session_menu.reduced_flashes:
		damage_overlay.color = Color(0.72, 0.015, 0.01, 0.52 if lethal else 0.34)
		var tween := create_tween()
		tween.tween_property(damage_overlay, "color:a", 0.0, 0.42)
	var local_id := multiplayer.get_unique_id()
	var player := players.get_node_or_null("Player%d" % local_id) as OfficePlayer
	if player:
		player.apply_damage_kick(direction)


func show_hit_marker(lethal: bool) -> void:
	if dedicated_server:
		return
	hit_marker.text = "KO" if lethal else "X"
	hit_marker.modulate = Color(1.0, 0.16, 0.1, 1.0) if lethal else Color(1.0, 1.0, 1.0, 1.0)
	var tween := create_tween()
	tween.tween_property(hit_marker, "modulate:a", 0.0, 0.24)


func _nickname() -> String:
	var value := name_input.text.strip_edges()
	return value.left(18) if not value.is_empty() else "Player %d" % randi_range(10, 99)
