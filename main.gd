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
const RIGID_FLAG_HELD := 1
const RIGID_FLAG_SLEEPING := 2
const RIGID_FLAG_FROZEN := 4

enum MatchPhase { LOBBY, RUNNING, RECAP, COUNTDOWN }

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
@onready var recap: Control = $UI/Recap
@onready var recap_title: Label = $UI/Recap/Panel/VBox/Title
@onready var recap_winner: Label = $UI/Recap/Panel/VBox/Winner
@onready var leaderboard: VBoxContainer = $UI/Recap/Panel/VBox/Leaderboard
@onready var recap_countdown: Label = $UI/Recap/Panel/VBox/Countdown
@onready var office_map: Node3D = $OfficeMap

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
var practice_mode := false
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
var listen_port := PORT


func _ready() -> void:
	$UI/Lobby/Panel/VBox/Host.pressed.connect(_host_game)
	$UI/Lobby/Panel/VBox/Join.pressed.connect(_join_game)
	$UI/Lobby/Panel/VBox/Practice.pressed.connect(_start_practice)
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)
	hud.visible = false
	var arguments := OS.get_cmdline_user_args()
	if "--host-network-smoke" in arguments:
		network_smoke_host = true
		listen_port = PORT + 1
		call_deferred("_host_game")
	elif "--smoke-corpses" in arguments:
		call_deferred("_run_corpse_smoke")
	elif "--smoke-damage" in arguments:
		call_deferred("_run_damage_smoke")
	elif "--smoke-aim" in arguments:
		call_deferred("_run_aim_smoke")
	elif "--smoke-rounds" in arguments:
		call_deferred("_run_round_smoke")
	elif "--smoke-jump" in arguments:
		call_deferred("_run_jump_smoke")
	elif "--smoke-stairs" in arguments:
		call_deferred("_run_stair_smoke")
	elif "--smoke-spawns" in arguments:
		call_deferred("_run_spawn_smoke")
	elif "--smoke-map-layout" in arguments:
		call_deferred("_run_map_layout_smoke")
	elif "--smoke-rigid-safety" in arguments:
		call_deferred("_run_rigid_safety_smoke")
	elif "--smoke-actions" in arguments:
		call_deferred("_run_gameplay_smoke")
	elif "--practice" in arguments:
		call_deferred("_start_practice")
	elif "--host" in arguments:
		call_deferred("_host_game")
	else:
		for argument in arguments:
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


func _run_gameplay_smoke() -> void:
	_start_practice()
	await get_tree().process_frame
	await get_tree().physics_frame
	var player := players.get_node_or_null("Player1") as OfficePlayer
	var props := get_tree().get_nodes_in_group("destructible_prop")
	if not player or props.is_empty():
		push_error("Gameplay smoke test could not find a player and prop")
		return
	var prop := props[0] as RigidBody3D
	player.global_position = prop.global_position + Vector3(0, 0.9, 2.0)
	accepted_player_states[1] = player.global_transform
	prop = _smoke_visible_pickup_body(player, prop)
	request_prop_action("pickup", 1, prop.get_path(), _smoke_pickup_direction(player, prop), 0.0, Vector3.ZERO)
	var initial_parts: int = prop.remaining_parts()
	request_prop_action("fire_part", 1, prop.get_path(), Vector3.FORWARD, 0.6, Vector3(4, 8, 2))
	if player.held_object != prop or prop.remaining_parts() != initial_parts - 1:
		push_error("Gameplay smoke test did not consume exactly one component")
		return
	while player.held_object == prop:
		request_prop_action("fire_part", 1, prop.get_path(), Vector3.FORWARD, 0.6, Vector3(4, 8, 2))
	if player.held_object:
		push_error("Gameplay smoke test retained an empty prop")
		return
	var debris := get_tree().get_nodes_in_group("projectile")
	if debris.is_empty():
		push_error("Gameplay smoke test did not create component projectiles")
		return
	var piece := debris.back() as RigidBody3D
	piece.freeze = true
	piece.linear_velocity = Vector3.ZERO
	piece.global_position = player.global_position + Vector3(0, 0, -2)
	request_prop_action("pickup", 1, piece.get_path(), _smoke_pickup_direction(player, piece), 0.0, Vector3.ZERO)
	request_prop_action("throw", 1, piece.get_path(), Vector3.FORWARD, 0.6, Vector3(4, 8, 2))
	if player.held_object:
		push_error("Gameplay smoke test failed to throw detached debris")
		return
	print("Gameplay smoke test consumed a prop's ammunition and reused its debris")


func _run_stair_smoke() -> void:
	_start_practice()
	await get_tree().process_frame
	await get_tree().physics_frame
	var player := players.get_node_or_null("Player1") as OfficePlayer
	if not player or get_tree().get_nodes_in_group("stair_ramp").size() != 2:
		push_error("Stair smoke test could not find the player and both ramps")
		return
	player.global_position = Vector3(-11, 0.9, 16.9)
	player.rotation = Vector3.ZERO
	Input.action_press("move_forward")
	for frame in range(150):
		await get_tree().physics_frame
	Input.action_release("move_forward")
	if player.global_position.y < 3.9:
		push_error("Stair smoke test did not reach the second floor: %s" % player.global_position)
		return
	print("Stair smoke test reached the second floor at %s" % player.global_position)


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
	var counts := {
		OfficeProp.Kind.TOILET: 0,
		OfficeProp.Kind.STALL_DOOR: 0,
		OfficeProp.Kind.SINK_COUNTER: 0,
		OfficeProp.Kind.MIRROR: 0,
		OfficeProp.Kind.DISPENSER: 0,
	}
	for child in office_map.get_children():
		var prop := child as OfficeProp
		if prop and counts.has(prop.kind):
			counts[prop.kind] += 1
	if counts[OfficeProp.Kind.TOILET] != 4 or counts[OfficeProp.Kind.STALL_DOOR] != 4 or counts[OfficeProp.Kind.SINK_COUNTER] != 1 or counts[OfficeProp.Kind.MIRROR] != 2 or counts[OfficeProp.Kind.DISPENSER] != 2:
		push_error("Map layout smoke found incorrect bathroom fixture counts: %s" % counts)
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
	print("Map layout smoke reached four stalls and found sealed office corners")


func _run_rigid_safety_smoke() -> void:
	_start_practice()
	await get_tree().process_frame
	await get_tree().physics_frame
	var player := players.get_node_or_null("Player1") as OfficePlayer
	if not player:
		push_error("Rigid safety smoke could not find the player")
		return
	var piece := ProjectilePiece.new()
	piece.name = "RigidSafetyPiece"
	piece.position = Vector3(23.5, 1.0, 0)
	add_child(piece)
	piece.configure("Rigid Safety Piece", Vector3(0.5, 0.5, 0.5), null, 1.0)
	piece.freeze = true
	await get_tree().physics_frame
	var safe_position := player._sweep_held_position(piece, Vector3(26.0, 1.0, 0))
	if safe_position.x > 24.75:
		push_error("Rigid safety smoke swept a held object through the outer wall: %s" % safe_position)
		return
	var embedded_pose := Transform3D(Basis.IDENTITY, Vector3(25.0, 1.0, 0))
	if _body_pose_is_clear(piece, embedded_pose, player):
		push_error("Rigid safety smoke accepted a release pose inside the outer wall")
		return
	var corpse_pose := _find_clear_corpse_transform(Transform3D(Basis.IDENTITY, Vector3(24.75, 0.9, 0)), player)
	if corpse_pose.origin.x > 24.3:
		push_error("Rigid safety smoke did not depenetrate a wall-adjacent corpse: %s" % corpse_pose.origin)
		return
	rigid_tracks.clear()
	pending_rigid_frames.clear()
	last_rigid_snapshot_frame = -1
	rigid_clock_initialized = false
	var now := Time.get_ticks_msec()
	receive_rigid_snapshot_chunk(round_id, 10, now - 200, 0, 1, [[piece.get_path(), Transform3D(Basis.IDENTITY, Vector3(1, 1, 0)), Vector3.ZERO, Vector3.ZERO, RIGID_FLAG_SLEEPING, 1]])
	receive_rigid_snapshot_chunk(round_id, 9, now - 100, 0, 1, [[piece.get_path(), Transform3D(Basis.IDENTITY, Vector3(9, 1, 0)), Vector3.ZERO, Vector3.ZERO, RIGID_FLAG_SLEEPING, 1]])
	var track: Dictionary = rigid_tracks.get(str(piece.get_path()), {})
	var samples: Array = track.get("samples", [])
	if samples.size() != 1 or not is_equal_approx((samples[0][1] as Transform3D).origin.x, 1.0):
		push_error("Rigid safety smoke accepted a stale snapshot")
		return
	rigid_tracks[str(piece.get_path())] = {"epoch": 2, "samples": samples, "last_received": now}
	piece.set_meta("network_motion_epoch", 2)
	receive_rigid_snapshot_chunk(round_id, 11, now, 0, 1, [[piece.get_path(), Transform3D(Basis.IDENTITY, Vector3(7, 1, 0)), Vector3.ZERO, Vector3.ZERO, RIGID_FLAG_HELD, 1]])
	if int((rigid_tracks[str(piece.get_path())] as Dictionary)["epoch"]) != 2:
		push_error("Rigid safety smoke allowed an old held epoch to replace a released epoch")
		return
	print("Rigid safety smoke blocked wall clipping, cleared a corpse, and rejected stale frames and epochs")


func _run_corpse_smoke() -> void:
	_start_practice()
	await get_tree().process_frame
	await get_tree().physics_frame
	var player := players.get_node_or_null("Player1") as OfficePlayer
	if not player:
		push_error("Corpse smoke test could not find the player")
		return
	var death_position := Vector3(0, 0.9, 8.5)
	player.global_position = death_position
	accepted_player_states[1] = player.global_transform
	_apply_damage(1, 2, 75.0, Vector3.FORWARD)
	_apply_damage(1, 2, 25.0, Vector3.FORWARD)
	await get_tree().physics_frame
	var bodies := get_tree().get_nodes_in_group("corpse")
	if bodies.size() != 1 or player.health != 100.0:
		push_error("Corpse smoke test expected one body and full health; bodies=%d health=%.1f" % [bodies.size(), player.health])
		return
	var corpse := bodies[0] as RigidBody3D
	if corpse.remaining_parts() != 6:
		push_error("Corpse smoke test expected six body parts")
		return
	corpse.freeze = true
	corpse.linear_velocity = Vector3.ZERO
	player.global_position = corpse.global_position + Vector3(0, 0.9, 2.0)
	accepted_player_states[1] = player.global_transform
	request_prop_action("pickup", 1, corpse.get_path(), _smoke_pickup_direction(player, corpse), 0.0, Vector3.ZERO)
	while player.held_object == corpse:
		request_prop_action("fire_part", 1, corpse.get_path(), Vector3.FORWARD, 0.6, Vector3(4, 8, 2))
	if player.held_object or corpse.remaining_parts() != 0:
		push_error("Corpse smoke test failed to consume all body-part ammunition")
		return
	print("Corpse smoke test spawned and fired all six body parts")


func _run_damage_smoke() -> void:
	_start_practice()
	await get_tree().process_frame
	await get_tree().physics_frame
	spawn_player(2, "Target", Vector3(0, 0.9, 0))
	var target := players.get_node_or_null("Player2") as OfficePlayer
	if not target:
		push_error("Damage smoke test could not create the target player")
		return
	var projectile := ProjectilePiece.new()
	projectile.name = "DamageSmokeProjectile"
	# This overlaps only the forgiving hurtbox and moves below the former speed threshold.
	projectile.position = Vector3(0.62, 0.9, 0.0)
	add_child(projectile)
	projectile.configure("Test Projectile", Vector3(0.3, 0.3, 0.7), null, 1.0, 1.0)
	projectile.arm(1)
	projectile.linear_velocity = Vector3(0, 0, 0.5)
	for frame in range(12):
		await get_tree().physics_frame
		if target.health < 100.0:
			break
	if target.health >= 100.0:
		push_error("Damage smoke test projectile did not damage the target")
		return
	if hit_marker.modulate.a <= 0.0:
		push_error("Damage smoke test did not show attacker hit confirmation")
		return
	var first_hit_health := target.health
	projectile.freeze = true
	projectile.global_position = Vector3(0.62, 0.9, 0.0)
	projectile.linear_velocity = Vector3(0, 0, 0.5)
	projectile.arm(1)
	projectile.freeze = false
	for frame in range(12):
		await get_tree().physics_frame
		if target.health < first_hit_health:
			break
	if target.health >= first_hit_health:
		push_error("Damage smoke test could not damage the same target after rearming")
		return
	var attacker := players.get_node_or_null("Player1") as OfficePlayer
	_apply_damage(1, 2, 10.0, Vector3.RIGHT)
	if damage_overlay.color.a <= 0.0:
		push_error("Damage smoke test did not show victim feedback")
		return
	print("Damage smoke test applied projectile damage; target health=%.1f" % target.health)


func _run_aim_smoke() -> void:
	_start_practice()
	await get_tree().process_frame
	await get_tree().physics_frame
	var player := players.get_node_or_null("Player1") as OfficePlayer
	var props := get_tree().get_nodes_in_group("destructible_prop")
	if not player or props.is_empty():
		push_error("Aim smoke test could not find the player and a prop")
		return
	var prop := props[0] as RigidBody3D
	player.global_position = prop.global_position + Vector3(0, 0.9, 2.0)
	player.rotation = Vector3.ZERO
	accepted_player_states[1] = player.global_transform
	accepted_player_pitches[1] = 0.0
	prop = _smoke_visible_pickup_body(player, prop)
	request_prop_action("pickup", 1, prop.get_path(), _smoke_pickup_direction(player, prop), 0.0, Vector3.ZERO)
	var aim_point := _get_authoritative_aim_point(1, player, prop, Vector3.FORWARD)
	request_prop_action("fire_part", 1, prop.get_path(), Vector3.FORWARD, 0.7, Vector3.ZERO)
	var debris := get_tree().get_nodes_in_group("projectile")
	if debris.is_empty():
		push_error("Aim smoke test did not create a projectile")
		return
	var piece := debris.back() as RigidBody3D
	var expected_direction := (player.last_shot_aim_point - piece.global_position).normalized()
	var actual_direction := player.last_shot_launch_direction
	if expected_direction.dot(actual_direction) < 0.999:
		push_error("Aim smoke test did not converge; dot=%.4f expected=%s actual=%s aim=%s origin=%s" % [expected_direction.dot(actual_direction), expected_direction, actual_direction, player.last_shot_aim_point, piece.global_position])
		return
	print("Aim smoke test converged an offset component on the crosshair target")


func _run_jump_smoke() -> void:
	_start_practice()
	await get_tree().process_frame
	for frame in range(4):
		await get_tree().physics_frame
	var player := players.get_node_or_null("Player1") as OfficePlayer
	if not player:
		push_error("Jump smoke test could not find the player")
		return
	var start_height := player.global_position.y
	var peak_height := start_height
	var became_airborne := false
	Input.action_press("jump")
	await get_tree().physics_frame
	Input.action_release("jump")
	for frame in range(180):
		await get_tree().physics_frame
		peak_height = maxf(peak_height, player.global_position.y)
		became_airborne = became_airborne or not player.is_on_floor()
		if became_airborne and player.is_on_floor() and frame > 10:
			break
	var rise := peak_height - start_height
	if rise < 1.1 or rise > 1.4 or not player.is_on_floor():
		push_error("Jump smoke test expected a 1.25m jump and landing; rise=%.2f" % rise)
		return
	player.set_gameplay_enabled(false)
	Input.action_press("jump")
	await get_tree().physics_frame
	Input.action_release("jump")
	if absf(player.velocity.y) > 0.01:
		push_error("Jump smoke test allowed jumping during intermission")
		return
	print("Jump smoke test reached %.2fm and landed" % rise)


func _run_round_smoke() -> void:
	match_duration = 0.35
	recap_duration = 0.3
	countdown_duration = 0.3
	_start_practice()
	await get_tree().process_frame
	await get_tree().physics_frame
	var baseline_props := get_tree().get_nodes_in_group("destructible_prop").size()
	var props := get_tree().get_nodes_in_group("destructible_prop")
	if props.is_empty():
		push_error("Round smoke test could not find office props")
		return
	(props[0] as DestructibleProp).release_next_part()
	scores[1] = 3
	var saw_recap := false
	var saw_countdown := false
	for frame in range(180):
		await get_tree().process_frame
		saw_recap = saw_recap or match_phase == MatchPhase.RECAP
		saw_countdown = saw_countdown or match_phase == MatchPhase.COUNTDOWN
		if round_id >= 2 and match_phase == MatchPhase.RUNNING:
			break
	if not saw_recap or not saw_countdown or round_id < 2 or match_phase != MatchPhase.RUNNING:
		push_error("Round smoke test did not complete recap and countdown")
		return
	if get_tree().get_nodes_in_group("destructible_prop").size() != baseline_props:
		push_error("Round smoke test did not restore the office prop count")
		return
	if int(scores.get(1, -1)) != 0 or not corpses.get_children().is_empty():
		push_error("Round smoke test did not clear scores and corpses")
		return
	var player := players.get_node_or_null("Player1") as OfficePlayer
	if not player or not player.gameplay_enabled or player.health != 100.0:
		push_error("Round smoke test did not reactivate a reset player")
		return
	print("Round smoke test completed recap, reset, countdown, and automatic restart")


func _smoke_pickup_direction(player: OfficePlayer, body: RigidBody3D) -> Vector3:
	var target := body.global_position
	for node in body.find_children("*", "CollisionShape3D", true, false):
		var collision := node as CollisionShape3D
		if collision and not collision.disabled:
			target = collision.global_position
			break
	return (target - player.camera.global_position).normalized()


func _smoke_visible_pickup_body(player: OfficePlayer, intended: RigidBody3D) -> RigidBody3D:
	var direction := _smoke_pickup_direction(player, intended)
	var query := PhysicsRayQueryParameters3D.create(player.camera.global_position, player.camera.global_position + direction * (player.pickup_range + 0.75))
	query.collision_mask = 13
	query.exclude = [player.get_rid(), player.get_node("Hurtbox").get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	var visible := hit.get("collider") as RigidBody3D
	return visible if visible and visible.is_in_group("pickupable") else intended


func _process(delta: float) -> void:
	if match_phase == MatchPhase.LOBBY:
		return
	phase_remaining = maxf(0.0, phase_remaining - delta)
	if practice_mode or multiplayer.is_server():
		if phase_remaining <= 0.0:
			match match_phase:
				MatchPhase.RUNNING: _begin_recap()
				MatchPhase.RECAP: _begin_countdown()
				MatchPhase.COUNTDOWN: _begin_running_round()
		phase_sync_accumulator += delta
		if not practice_mode and phase_sync_accumulator >= 0.25:
			phase_sync_accumulator = 0.0
			sync_phase_clock.rpc(match_phase, phase_remaining, round_id)
	else:
		rigid_clock_sync_accumulator += delta
		if rigid_clock_sync_accumulator >= RIGID_CLOCK_SYNC_INTERVAL:
			rigid_clock_sync_accumulator = 0.0
			request_rigid_clock_sample.rpc_id(1, Time.get_ticks_msec())
		if rigid_clock_initialized:
			rigid_clock_offset_ms = move_toward(rigid_clock_offset_ms, rigid_clock_target_offset_ms, delta * 20.0)
	match_time = phase_remaining if match_phase == MatchPhase.RUNNING else 0.0
	_update_hud()
	_update_phase_ui()


func _physics_process(delta: float) -> void:
	if not is_rigid_simulation_authority():
		_update_rigid_interpolation()
		return
	if practice_mode:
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
	return practice_mode or multiplayer.is_server()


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
		body_states.append([body.get_path(), body.global_transform, body.linear_velocity, body.angular_velocity, _rigid_flags(body), epoch, remaining, _canonical_collision_layer(body), _canonical_collision_mask(body), _holder_for_body(body)])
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
		var projectile := ProjectilePiece.new()
		projectile.name = str(descriptor_state[1])
		parent.add_child(projectile)
		projectile.configure(str(descriptor.get("display_name", "Debris")), descriptor.get("size", Vector3.ONE), material, float(descriptor.get("mass", 1.0)), float(descriptor.get("damage_multiplier", 1.0)))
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
	var peer := ENetMultiplayerPeer.new()
	var error := peer.create_server(listen_port, MAX_PLAYERS)
	if error != OK:
		status_label.text = "Could not host: %s" % error_string(error)
		return
	multiplayer.multiplayer_peer = peer
	_clear_corpses()
	roster[1] = _nickname()
	print("Hosting Hostile Work Environment on UDP %d" % listen_port)
	_start_match()
	spawn_player.rpc(1, roster[1], _spawn_position(0))
	if network_smoke_host:
		_prepare_network_smoke_baseline()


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


func _join_game() -> void:
	var peer := ENetMultiplayerPeer.new()
	var error := peer.create_client(address_input.text.strip_edges(), listen_port)
	if error != OK:
		status_label.text = "Could not connect: %s" % error_string(error)
		return
	multiplayer.multiplayer_peer = peer
	status_label.text = "Connecting..."


func _start_practice() -> void:
	practice_mode = true
	_clear_corpses()
	roster[1] = _nickname()
	_start_match()
	spawn_player(1, roster[1], _spawn_position(0))


func _start_match() -> void:
	lobby.visible = false
	hud.visible = true
	recap.visible = false
	match_phase = MatchPhase.RUNNING
	phase_remaining = match_duration
	match_time = phase_remaining
	match_running = true
	_set_players_gameplay(true)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _begin_recap() -> void:
	if match_phase != MatchPhase.RUNNING:
		return
	match_running = false
	match_phase = MatchPhase.RECAP
	phase_remaining = recap_duration
	recap_scores = scores.duplicate(true)
	recap_roster = roster.duplicate(true)
	for id in held_by_player.keys().duplicate():
		_release_player_object(int(id))
	match_phase_event.rpc(match_phase, phase_remaining, round_id, recap_scores, recap_roster)


func _begin_countdown() -> void:
	if match_phase != MatchPhase.RECAP:
		return
	round_id += 1
	reset_round_event.rpc(round_id)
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


@rpc("authority", "call_local", "reliable")
func match_phase_event(new_phase: int, remaining: float, new_round_id: int, score_snapshot: Dictionary, roster_snapshot: Dictionary) -> void:
	match_phase = new_phase
	phase_remaining = remaining
	round_id = new_round_id
	scores = score_snapshot.duplicate(true)
	if match_phase == MatchPhase.RECAP:
		recap_scores = score_snapshot.duplicate(true)
		recap_roster = roster_snapshot.duplicate(true)
		_render_leaderboard()
	else:
		roster = roster_snapshot.duplicate(true)
	match_running = match_phase == MatchPhase.RUNNING
	lobby.visible = false
	hud.visible = true
	_set_players_gameplay(match_running)
	_update_phase_ui()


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
	register_name.rpc_id(1, _nickname())


func _on_connection_failed() -> void:
	status_label.text = "Connection failed"
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()


func _on_peer_connected(id: int) -> void:
	if not multiplayer.is_server():
		return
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
	_release_player_object(id)
	roster.erase(id)
	scores.erase(id)
	accepted_player_states.erase(id)
	accepted_player_times.erase(id)
	accepted_player_pitches.erase(id)
	remove_player.rpc(id)


@rpc("any_peer", "reliable")
func register_name(nickname: String) -> void:
	if not multiplayer.is_server():
		return
	var id := multiplayer.get_remote_sender_id()
	roster[id] = nickname.left(18)
	spawn_player.rpc(id, roster[id], _spawn_position(id % MAX_PLAYERS))
	var snapshot_scores := recap_scores if match_phase == MatchPhase.RECAP else scores
	var snapshot_roster := recap_roster if match_phase == MatchPhase.RECAP else roster
	match_phase_event.rpc_id(id, match_phase, phase_remaining, round_id, snapshot_scores, snapshot_roster)
	_send_rigid_world_baseline(id)
	if network_smoke_host:
		_send_rigid_world_baseline(id)
	start_client_match.rpc_id(id)


@rpc("authority", "call_local", "reliable")
func start_client_match() -> void:
	lobby.visible = false
	hud.visible = true
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	if network_smoke_client:
		call_deferred("_begin_client_network_smoke")


func _begin_client_network_smoke() -> void:
	await get_tree().physics_frame
	var host_player := players.get_node_or_null("Player1") as OfficePlayer
	if get_tree().get_nodes_in_group("projectile").is_empty() or not host_player or not host_player.held_object:
		push_error("Network smoke client did not reconstruct join-in-progress debris and held ownership")
		return
	if int(host_player.held_object.get_meta("pickup_layer", 0)) == 0 or int(host_player.held_object.get_meta("pickup_mask", 0)) == 0:
		push_error("Network smoke replayed baseline corrupted held collision metadata")
		return
	print("Network smoke client reconstructed join-in-progress rigid state")
	server_begin_network_smoke.rpc_id(1)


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
	var prop := props[0] as RigidBody3D
	var test_transform := player.global_transform
	test_transform.origin = prop.global_position + Vector3(0, 0.9, 2.0)
	player.snap_to_state(test_transform)
	accepted_player_states[id] = test_transform
	accepted_player_times[id] = Time.get_ticks_msec()
	prop = _smoke_visible_pickup_body(player, prop)
	client_run_network_smoke.rpc_id(id, test_transform, prop.get_path())


@rpc("authority", "call_remote", "reliable")
func client_run_network_smoke(test_transform: Transform3D, prop_path: NodePath) -> void:
	var id := multiplayer.get_unique_id()
	var player := players.get_node_or_null("Player%d" % id) as OfficePlayer
	var prop := get_node_or_null(prop_path) as RigidBody3D
	if not player or not prop:
		push_error("Network smoke client could not resolve its player and prop")
		return
	player.snap_to_state(test_transform)
	await get_tree().physics_frame
	request_prop_action("pickup", id, prop_path, _smoke_pickup_direction(player, prop), 0.0, Vector3.ZERO)
	for frame in range(15):
		await get_tree().physics_frame
		if player.held_object == prop:
			break
	if player.held_object != prop:
		push_error("Network smoke client failed to pick up the authoritative prop")
		return
	var initial_parts: int = prop.remaining_parts()
	request_prop_action("fire_part", id, prop_path, Vector3.FORWARD, 0.5, Vector3(2, 4, 1))
	for frame in range(15):
		await get_tree().physics_frame
		if prop.remaining_parts() == initial_parts - 1:
			break
	if prop.remaining_parts() != initial_parts - 1:
		push_error("Network smoke client picked up the prop but could not fire a component")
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
	server_trigger_kill_timeline_smoke.rpc_id(1)
	for frame in range(180):
		await get_tree().physics_frame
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
	print("Kill timeline smoke kept the shared rigid timeline monotonic through an elimination")


@rpc("any_peer", "reliable")
func server_trigger_kill_timeline_smoke() -> void:
	if not multiplayer.is_server() or not network_smoke_host:
		return
	var attacker_id := multiplayer.get_remote_sender_id()
	_apply_damage(1, attacker_id, 75.0, Vector3.FORWARD)
	_apply_damage(1, attacker_id, 25.0, Vector3.FORWARD)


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
	if multiplayer.is_server() or practice_mode:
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
	if practice_mode:
		return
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


func request_damage(victim_id: int, attacker_id: int, damage: float, direction: Vector3) -> bool:
	if practice_mode or multiplayer.is_server():
		return _apply_damage(victim_id, attacker_id, damage, direction)
	return false


func request_prop_action(action: String, player_id: int, path: NodePath, aim_direction: Vector3, charge: float, torque: Vector3) -> void:
	if practice_mode or multiplayer.is_server():
		_validate_prop_action(action, player_id, path, aim_direction, charge, torque)
	else:
		server_prop_action.rpc_id(1, action, player_id, path, aim_direction, charge, torque)


@rpc("any_peer", "reliable")
func server_prop_action(action: String, player_id: int, path: NodePath, aim_direction: Vector3, charge: float, torque: Vector3) -> void:
	if not multiplayer.is_server() or multiplayer.get_remote_sender_id() != player_id:
		return
	_validate_prop_action(action, player_id, path, aim_direction, charge, torque)


func _validate_prop_action(action: String, player_id: int, path: NodePath, aim_direction: Vector3, charge: float, torque: Vector3) -> void:
	if match_phase != MatchPhase.RUNNING:
		return
	if action not in ["pickup", "drop", "fire_part", "throw"]:
		return
	var player := players.get_node_or_null("Player%d" % player_id) as OfficePlayer
	var object := get_node_or_null(path) as RigidBody3D
	if not player or not object or not object.is_in_group("pickupable"):
		return
	if not aim_direction.is_finite() or not is_finite(charge) or not torque.is_finite():
		return
	var object_key := str(path)
	if action == "pickup":
		if held_by_player.has(player_id) or holder_by_object.has(object_key) or player.held_object:
			return
		var accepted: Transform3D = accepted_player_states.get(player_id, player.global_transform)
		if accepted.origin.distance_to(object.global_position) > player.pickup_range + 1.0:
			return
		if not _has_pickup_line_of_sight(player, accepted, object, aim_direction):
			return
	else:
		if held_by_player.get(player_id, "") != object_key or int(holder_by_object.get(object_key, 0)) != player_id:
			return
		if player.held_object != object:
			return
	charge = clampf(charge, 0.0, 1.0)
	torque = torque.limit_length(25.0)
	if action in ["drop", "throw"]:
		var release_transform: Variant = _find_clear_release_transform(object, player)
		if release_transform == null:
			return
		object.global_transform = release_transform
	var aim_point := object.global_position
	if action in ["fire_part", "throw"]:
		aim_point = _get_authoritative_aim_point(player_id, player, object, aim_direction)
	if action == "pickup":
		held_by_player[player_id] = object_key
		holder_by_object[object_key] = player_id
	prop_action_event.rpc(action, player_id, path, aim_point, charge, torque)
	var released := action in ["drop", "throw"] or (action == "fire_part" and player.held_object == null)
	if released:
		held_by_player.erase(player_id)
		holder_by_object.erase(object_key)
	var transitioned_body: RigidBody3D = player.last_created_piece if action == "fire_part" else object
	if transitioned_body:
		_broadcast_rigid_transition(transitioned_body, action == "fire_part")


@rpc("authority", "call_local", "reliable")
func prop_action_event(action: String, player_id: int, path: NodePath, aim_point: Vector3, charge: float, torque: Vector3) -> void:
	var player := players.get_node_or_null("Player%d" % player_id) as OfficePlayer
	if not player:
		return
	match action:
		"pickup": player.network_pickup(path)
		"drop": player.network_drop()
		"fire_part": player.network_fire_part(path, aim_point, charge, torque)
		"throw": player.network_throw(path, aim_point, charge, torque)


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
	var candidates: Array[Transform3D] = [object.global_transform]
	var fallback: Transform3D = object.get_meta("held_safe_transform", object.global_transform)
	candidates.append(fallback)
	for height in [0.5, 1.0]:
		var raised := object.global_transform
		raised.origin += Vector3.UP * height
		candidates.append(raised)
	var toward_player := player.global_position - object.global_position
	toward_player.y = 0.0
	if toward_player.length_squared() < 0.001:
		toward_player = Vector3.BACK
	toward_player = toward_player.normalized()
	var sideways := Vector3(-toward_player.z, 0, toward_player.x)
	for distance in [0.2, 0.45, 0.75, 1.1, 1.5]:
		var candidate := object.global_transform
		candidate.origin += toward_player * distance
		candidates.append(candidate)
		candidate.origin += Vector3.UP * 0.35
		candidates.append(candidate)
		candidate.origin += Vector3.UP * 0.5
		candidates.append(candidate)
	for distance in [0.5, 1.0]:
		for sign_value in [-1.0, 1.0]:
			var candidate := object.global_transform
			candidate.origin += sideways * distance * sign_value + Vector3.UP * 0.5
			candidates.append(candidate)
	for candidate in candidates:
		if _body_pose_is_clear(object, candidate, player):
			return candidate
	return null


func _body_pose_is_clear(body: RigidBody3D, pose: Transform3D, excluded_player: CollisionObject3D = null) -> bool:
	for node in body.find_children("*", "CollisionShape3D", true, false):
		var collision := node as CollisionShape3D
		if not collision or collision.disabled or not collision.shape:
			continue
		var query := PhysicsShapeQueryParameters3D.new()
		query.shape = collision.shape
		query.transform = pose * collision.transform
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
	if not practice_mode and multiplayer.is_server():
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
		else:
			object.global_transform = object.get_meta("held_safe_transform", object.global_transform)
		prop_action_event.rpc("drop", player_id, object.get_path(), object.global_position, 0.0, Vector3.ZERO)
		_broadcast_rigid_transition(object)
	elif player:
		player.clear_network_hold()


func _apply_damage(victim_id: int, attacker_id: int, damage: float, direction: Vector3) -> bool:
	if match_phase != MatchPhase.RUNNING:
		return false
	var victim := players.get_node_or_null("Player%d" % victim_id) as OfficePlayer
	if not victim or victim.health <= 0.0 or victim_id == attacker_id:
		return false
	if not is_finite(damage) or not direction.is_finite():
		return false
	damage = clampf(damage, 0.0, 75.0)
	if damage <= 0.0:
		return false
	if direction.length_squared() < 0.001:
		direction = Vector3.UP
	else:
		direction = direction.normalized()
	var new_health := maxf(0.0, victim.health - damage)
	var will_die := new_health <= 0.0
	damage_state_event.rpc(victim_id, attacker_id, new_health, damage, direction, will_die)
	if will_die:
		_release_player_object(victim_id)
		corpse_serial += 1
		var angular_velocity := Vector3(1.8, 0.6, -1.2) * (-1.0 if corpse_serial % 2 == 0 else 1.0)
		var corpse_transform := _find_clear_corpse_transform(victim.global_transform, victim)
		spawn_corpse_event.rpc(corpse_serial, roster.get(victim_id, "Player"), victim.player_color, corpse_transform, victim.velocity, angular_velocity, 6)
		var spawned_corpse := corpses.get_node_or_null("Corpse%04d" % corpse_serial) as RigidBody3D
		if spawned_corpse:
			_broadcast_rigid_transition(spawned_corpse, true)
		scores[attacker_id] = int(scores.get(attacker_id, 0)) + 1
		respawn_event.rpc(victim_id, _spawn_position(randi() % MAX_PLAYERS, victim), scores)
	return true


@rpc("authority", "call_local", "reliable")
func damage_state_event(victim_id: int, attacker_id: int, new_health: float, damage: float, direction: Vector3, lethal: bool) -> void:
	var victim := players.get_node_or_null("Player%d" % victim_id) as OfficePlayer
	if victim:
		victim.set_authoritative_health(new_health, damage, direction)
	var local_id := 1 if practice_mode else multiplayer.get_unique_id()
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


func _find_clear_corpse_transform(desired: Transform3D, victim: CollisionObject3D) -> Transform3D:
	var offsets := [
		Vector3.ZERO, Vector3.UP * 0.2, Vector3.UP * 0.45, Vector3.UP * 0.7,
		Vector3(0.45, 0.25, 0), Vector3(-0.45, 0.25, 0), Vector3(0, 0.25, 0.45), Vector3(0, 0.25, -0.45),
		Vector3(0.8, 0.35, 0), Vector3(-0.8, 0.35, 0), Vector3(0, 0.35, 0.8), Vector3(0, 0.35, -0.8),
	]
	var shape := BoxShape3D.new()
	shape.size = Vector3(1.2, 1.9, 0.62)
	for offset in offsets:
		var candidate := desired
		candidate.origin += offset
		var query := PhysicsShapeQueryParameters3D.new()
		query.shape = shape
		query.transform = candidate * Transform3D(Basis.IDENTITY, Vector3(0, 0.12, 0))
		query.collision_mask = 15
		query.collide_with_areas = false
		query.collide_with_bodies = true
		query.exclude = [victim.get_rid()]
		if get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty():
			return candidate
	return Transform3D(desired.basis, _spawn_position(randi() % MAX_PLAYERS, victim))


func _clear_corpses() -> void:
	corpse_serial = 0
	for corpse in corpses.get_children():
		corpse.queue_free()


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
		if multiplayer.is_server() or practice_mode:
			accepted_player_states[player.peer_id] = player.global_transform
			accepted_player_times[player.peer_id] = Time.get_ticks_msec()
			accepted_player_pitches[player.peer_id] = 0.0


@rpc("authority", "call_local", "reliable")
func respawn_event(victim_id: int, spawn_position: Vector3, new_scores: Dictionary) -> void:
	scores = new_scores
	var victim := players.get_node_or_null("Player%d" % victim_id) as OfficePlayer
	if victim:
		victim.respawn(spawn_position)
		if multiplayer.is_server() or practice_mode:
			accepted_player_states[victim_id] = victim.global_transform
			accepted_player_times[victim_id] = Time.get_ticks_msec()
			accepted_player_pitches[victim_id] = 0.0
	show_notice("%s eliminated" % roster.get(victim_id, "Player"))


func _spawn_position(index: int, excluded_body: CollisionObject3D = null) -> Vector3:
	var spawns := get_tree().get_nodes_in_group("player_spawn")
	if spawns.is_empty():
		return Vector3(0, 0.9, 8.5)
	for offset in spawns.size():
		var candidate := (spawns[(index + offset) % spawns.size()] as Marker3D).global_position
		if _is_spawn_clear(candidate, excluded_body):
			return candidate
	push_warning("All player spawn markers are occupied; using the fallback position")
	return Vector3(0, 0.9, 8.5)


func _is_spawn_clear(position: Vector3, excluded_body: CollisionObject3D = null) -> bool:
	var shape := CapsuleShape3D.new()
	shape.radius = 0.45
	shape.height = 1.7
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = shape
	query.transform = Transform3D(Basis.IDENTITY, position)
	query.collision_mask = 7
	query.collide_with_areas = false
	query.collide_with_bodies = true
	if excluded_body:
		query.exclude = [excluded_body.get_rid()]
	return get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty()


func _update_hud() -> void:
	var local_id := multiplayer.get_unique_id()
	if practice_mode:
		local_id = 1
	var player := players.get_node_or_null("Player%d" % local_id) as OfficePlayer
	if not player:
		return
	health_label.text = "HEALTH  %03d" % ceili(player.health)
	var displayed_seconds := ceili(match_time)
	timer_label.text = "%02d:%02d" % [displayed_seconds / 60, displayed_seconds % 60]
	score_label.text = "SCORE  %d" % int(scores.get(local_id, 0))
	prompt_label.text = player.get_interaction_text()
	charge_bar.value = player.get_charge() * 100.0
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
	recap_winner.text = "%s wins" % entries[0]["name"] if not entries.is_empty() else "No winner"
	var local_id := 1 if practice_mode else multiplayer.get_unique_id()
	for index in entries.size():
		var entry := entries[index]
		var row := Label.new()
		row.text = "%d.  %-24s  %d" % [index + 1, entry["name"], entry["score"]]
		row.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		row.add_theme_font_size_override("font_size", 22)
		if entry["id"] == local_id:
			row.add_theme_color_override("font_color", Color(0.96, 0.67, 0.14))
		leaderboard.add_child(row)


func show_notice(message: String) -> void:
	notice_label.text = message
	notice_until = Time.get_ticks_msec() + 1600


func show_damage(amount: float, direction := Vector3.ZERO, lethal := false) -> void:
	show_notice("-%.0f health" % amount)
	damage_overlay.color = Color(0.72, 0.015, 0.01, 0.52 if lethal else 0.34)
	var tween := create_tween()
	tween.tween_property(damage_overlay, "color:a", 0.0, 0.42)
	var local_id := 1 if practice_mode else multiplayer.get_unique_id()
	var player := players.get_node_or_null("Player%d" % local_id) as OfficePlayer
	if player:
		player.apply_damage_kick(direction)


func show_hit_marker(lethal: bool) -> void:
	hit_marker.text = "X"
	hit_marker.modulate = Color(1.0, 0.16, 0.1, 1.0) if lethal else Color(1.0, 1.0, 1.0, 1.0)
	var tween := create_tween()
	tween.tween_property(hit_marker, "modulate:a", 0.0, 0.24)


func _nickname() -> String:
	var value := name_input.text.strip_edges()
	return value.left(18) if not value.is_empty() else "Player %d" % randi_range(10, 99)
