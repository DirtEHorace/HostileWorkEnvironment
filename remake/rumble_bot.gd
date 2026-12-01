class_name RumbleBot
extends RefCounted

const Catalog = preload("res://remake/weapon_catalog.gd")
const RumbleActor = preload("res://remake/rumble_actor.gd")
const RumblePickup = preload("res://remake/rumble_pickup.gd")

var skill: float = randf_range(0.55, 0.85)
var _enemy_id: int = 0
var _pickup_id: int = -1
var _choose_at: float = 0.0
var _route_at: float = 0.0
var _route := PackedVector3Array()
var _waypoint: int = 0
var _unreachable: Dictionary[int, float] = {}
var _progress_position := Vector3.ZERO
var _progress_at: float = 0.0
var _stuck: bool = false
var _steer_side: float = 1.0
var _jump_at: float = 0.0
var _pickup_at: float = 0.0
var _charge_started: float = -1.0
var _charge_kind: String = ""
var _charge_component: String = ""
var _last_sight_at: float = 0.0
var _hold: float = 0.2
var _attack_at: float = 0.0
var _shove_at: float = 0.0
var _aim_error := Vector3.ZERO
var _aim_at: float = 0.0
var _threat_id: int = -1
var _react_at: float = 0.0
var _counter_at: float = 0.0


func think(delta: float, actor: RumbleActor, game: Node3D) -> Dictionary:
	var now: float = Time.get_ticks_msec() * 0.001
	var input: Dictionary = {"move": Vector2.ZERO, "yaw": actor.aim_yaw,
		"pitch": actor.aim_pitch, "jump": false, "sprint": false, "slide": false}
	if not actor.simulation_enabled or not actor.motor_enabled or actor.health <= 0.0 or actor.dead_until > now or game.phase == "results":
		if _charge_started >= 0.0 or game.charge_starts.has(actor.actor_id):
			game.perform_action(actor.actor_id, "cancel", {})
		_charge_started = -1.0
		_threat_id = -1
		_route.clear()
		_choose_at = 0.0
		_progress_at = 0.0
		return input
	var feet: Vector3 = actor.global_position
	if game.arena and game.arena.in_break_room(feet):
		# The break room opens straight onto the main floor, outside the combat graph.
		input.yaw = 0.0
		input.move = Vector2.UP
		return input
	var eye: Vector3 = feet + Vector3.UP * 1.4
	var armed: bool = not actor.weapon_kind.is_empty() and not actor.remaining_parts.is_empty()
	var component_id: String = actor.remaining_parts[0] if armed else ""
	var component: Dictionary = Catalog.component(actor.weapon_kind, component_id) if armed else {}
	if not armed or actor.weapon_kind != _charge_kind or component_id != _charge_component:
		if _charge_started >= 0.0 or game.charge_starts.has(actor.actor_id):
			game.perform_action(actor.actor_id, "cancel", {})
		_charge_started = -1.0
	elif _charge_started >= 0.0 and not game.charge_starts.has(actor.actor_id):
		_charge_started = -1.0
	elif _charge_started < 0.0 and game.charge_starts.has(actor.actor_id):
		game.perform_action(actor.actor_id, "cancel", {})
	if now >= _choose_at:
		_choose_at = now + 0.6
		var best: float = INF
		_enemy_id = 0
		for enemy: RumbleActor in game.actors.values():
			if not is_instance_valid(enemy) or enemy == actor or enemy.health <= 0.0 or enemy.dead_until > now:
				continue
			if game.arena and game.arena.in_break_room(enemy.position):
				continue
			var score: float = feet.distance_to(enemy.global_position)
			# Prefer a fight on this floor over a closer opponent through the slab.
			if absf(feet.y - enemy.global_position.y) > 1.8:
				score += 8.0
			if enemy.protected_until > now:
				score += 8.0
			if score < best:
				best = score
				_enemy_id = enemy.actor_id
		# Walking CRT bots are fair game too, unless they belong to this employee.
		var minions: Dictionary = game.get("minions") if "minions" in game else {}
		for minion: Node3D in minions.values():
			if not is_instance_valid(minion) or int(minion.get("owner_id")) == actor.actor_id or float(minion.get("health")) <= 0.0:
				continue
			var score: float = feet.distance_to(minion.global_position)
			if absf(feet.y - minion.global_position.y) > 1.8:
				score += 8.0
			if score < best:
				best = score
				_enemy_id = int(minion.get("actor_id"))
		var old_pickup: int = _pickup_id
		_pickup_id = -1
		if not armed:
			best = INF
			for pickup: RumblePickup in game.pickups.values():
				if not is_instance_valid(pickup) or not pickup.available or pickup.holder_id != 0 or pickup.remaining_parts.is_empty() or pickup.kind == "helicopter_key":
					continue
				if float(_unreachable.get(pickup.pickup_id, 0.0)) > now:
					continue
				var score: float = eye.distance_to(pickup.nearest_point_to(eye))
				if pickup.pickup_id == old_pickup:
					score *= 0.8
				if score < best:
					best = score
					_pickup_id = pickup.pickup_id
		if old_pickup != _pickup_id:
			_route.clear()
	# An actor or a walking CRT bot; both expose health, dead_until, protected_until and velocity.
	var enemy = game.combatant(_enemy_id) if game.has_method("combatant") else game.actors.get(_enemy_id)
	var pickup: RumblePickup = game.pickups.get(_pickup_id)
	var has_enemy: bool = is_instance_valid(enemy) and float(enemy.health) > 0.0 and float(enemy.dead_until) <= now
	var has_pickup: bool = not armed and is_instance_valid(pickup) and pickup.available and pickup.holder_id == 0
	var target_height: float = float(enemy.get("aim_height")) if has_enemy and "aim_height" in enemy else 1.05
	var visible_enemy: bool = has_enemy and _visible(actor, eye, enemy.global_position + Vector3.UP * minf(target_height, 1.0))
	if visible_enemy:
		_last_sight_at = now
	elif _charge_started >= 0.0 and now - _last_sight_at > 1.0:
		game.perform_action(actor.actor_id, "cancel", {})
		_charge_started = -1.0
	var distance: float = feet.distance_to(enemy.global_position) if has_enemy else INF
	if _charge_started < 0.0:
		_hold = 1.0 if distance >= 8.0 else 0.2
	var engaged: bool = armed and visible_enemy and distance < 17.0 and enemy.protected_until <= now
	var goal: Vector3 = feet
	if has_pickup:
		goal = pickup.interaction_point()
		if is_instance_valid(game.arena):
			# Tabletop origins and tall bounds must not select an upstairs graph node.
			var local_goal: Vector3 = game.arena.to_local(goal)
			var base_height: float = game.arena.to_local(pickup.global_position).y
			local_goal.y = game.arena.GROUNDS_Y if base_height < -0.6 else floorf((base_height + 0.1) / game.arena.SECOND_FLOOR_Y) * game.arena.SECOND_FLOOR_Y
			goal = game.arena.to_global(local_goal)
	elif has_enemy:
		goal = enemy.global_position
	if now >= _route_at:
		_route_at = now + 0.8
		_route.clear()
		_waypoint = 0
		if (has_pickup or has_enemy) and is_instance_valid(game.arena):
			_route = game.arena.get_route(feet, goal)
			var approach_eye: Vector3 = _route[_route.size() - 1] + Vector3.UP * 1.4 if not _route.is_empty() else eye
			if has_pickup and (_route.is_empty() or approach_eye.distance_to(pickup.nearest_point_to(approach_eye)) > 2.4):
				_unreachable[_pickup_id] = now + 5.0
				_pickup_id = -1
				_route.clear()
	while _waypoint < _route.size() and Vector2(feet.x, feet.z).distance_to(Vector2(_route[_waypoint].x, _route[_waypoint].z)) < 0.55 and absf(feet.y - _route[_waypoint].y) < 1.0:
		_waypoint += 1
	var move := Vector3.ZERO
	if _waypoint < _route.size():
		move = _route[_waypoint] - feet
		move.y = 0.0
		move = move.normalized()
	# Keep graph-guided travel across floors; only strafe on the same level.
	if engaged and absf(goal.y - feet.y) < 0.7 and distance < 9.0:
		var toward: Vector3 = enemy.global_position - feet
		toward.y = 0.0
		toward = toward.normalized()
		move = (toward * (-0.6 if distance < 3.5 else 0.25) + toward.cross(Vector3.UP) * _steer_side * 0.7).limit_length()
	if now >= _progress_at:
		_stuck = _progress_at > 0.0 and move.length_squared() > 0.1 and feet.distance_to(_progress_position) < 0.35
		_progress_position = feet
		_progress_at = now + 1.1
		if _stuck:
			_steer_side *= -1.0
			_route.clear()
	# Body sweeps also handle dropped props and changes since graph construction.
	if move.length_squared() > 0.01:
		var sweep: Vector3 = move * 0.85
		if _waypoint < _route.size():
			# Sweep up ramps, but never down into the supporting plane when descending.
			var step: Vector3 = _route[_waypoint] - feet
			sweep.y = clampf(step.y / maxf(Vector2(step.x, step.z).length(), 0.1), 0.0, 0.45) * 0.85
		if actor.test_motion(sweep):
			var turned := Vector3.ZERO
			for angle: float in [0.65, -0.65, 1.15, -1.15, 1.65, -1.65]:
				var candidate: Vector3 = move.rotated(Vector3.UP, angle * _steer_side)
				if not actor.test_motion(candidate * 0.9 + Vector3.UP * sweep.y):
					turned = candidate
					break
			move = turned
			if _stuck and actor.is_on_floor() and now >= _jump_at:
				input["jump"] = true
				_jump_at = now + 1.3
		# Do not strafe or steer off stair holes and upper-floor edges.
		var probe: Vector3 = feet + move * 0.8 + Vector3.UP * 0.4
		var floor_query := PhysicsRayQueryParameters3D.create(probe, probe + Vector3.DOWN * 2.5, 1 | 4, actor.collision_rids())
		if actor.is_on_floor() and actor.get_world_3d().direct_space_state.intersect_ray(floor_query).is_empty():
			move = Vector3.ZERO
	if not armed and now >= _pickup_at:
		for nearby: RumblePickup in game.pickups.values():
			if not is_instance_valid(nearby) or not nearby.available or nearby.holder_id != 0 or nearby.remaining_parts.is_empty() or nearby.kind == "helicopter_key":
				continue
			if float(_unreachable.get(nearby.pickup_id, 0.0)) > now:
				continue
			var nearest: Vector3 = nearby.nearest_point_to(eye)
			if eye.distance_to(nearest) <= 2.2 and (_visible(actor, eye, nearest, nearby) or _visible(actor, eye, nearby.interaction_point(), nearby)):
				var attempted_id: int = nearby.pickup_id
				game.perform_action(actor.actor_id, "pickup", {"id": nearby.pickup_id})
				if actor.remaining_parts.is_empty():
					# A rejected interaction must not starve every other nearby pickup.
					_unreachable[attempted_id] = now + 5.0
					_choose_at = 0.0
				_pickup_at = now + 0.35
				break
		if actor.remaining_parts.is_empty() and now >= _pickup_at:
			for id: int in game.projectiles:
				var piece: RumbleProjectile = game.projectiles[id]
				if not is_instance_valid(piece) or piece.armed or not piece.sleeping or piece.kind == "helicopter_key":
					continue
				if eye.distance_to(piece.global_position) <= 2.2 and _visible(actor, eye, piece.global_position, piece):
					game.perform_action(actor.actor_id, "pickup_piece", {"id": id})
					_pickup_at = now + 0.35
					break
	var aim: Vector3 = move
	if visible_enemy:
		if now >= _aim_at:
			_aim_at = now + randf_range(0.25, 0.5)
			_aim_error = Vector3(randf_range(-1.0, 1.0), randf_range(-0.5, 0.5), randf_range(-1.0, 1.0)) * (1.0 - skill)
		# CRT bots: aim true and lead fully; the game's 50% landing roll sets the hit rate.
		var crt_target: bool = _enemy_id <= -1000
		var flight: float = 0.0
		if armed:
			var charge_factor: float = 1.45 if _hold >= 0.9 else 1.0
			flight = minf(distance / (float(component.speed) * charge_factor), 1.5)
		var lead: float = 1.0 if crt_target else skill
		aim = enemy.global_position + Vector3.UP * target_height + enemy.velocity * flight * lead + (Vector3.ZERO if crt_target else _aim_error) - eye
	if aim.length_squared() > 0.001:
		var yaw: float = atan2(-aim.x, -aim.z)
		var pitch: float = atan2(aim.y, Vector2(aim.x, aim.z).length())
		input["yaw"] = actor.aim_yaw + clampf(wrapf(yaw - actor.aim_yaw, -PI, PI), -delta * 4.5, delta * 4.5)
		input["pitch"] = move_toward(actor.aim_pitch, pitch, delta * 3.0)
	# Actions execute before simulate, so publish the same aim used in the input.
	actor.aim_yaw = float(input["yaw"])
	actor.aim_pitch = float(input["pitch"])
	var aligned: bool = visible_enemy and actor.get_aim_direction().dot(aim.normalized()) > 0.97
	if engaged and aligned and armed:
		if _charge_started < 0.0 and now >= _attack_at:
			_charge_kind = actor.weapon_kind
			_charge_component = component_id
			game.perform_action(actor.actor_id, "charge", {})
			_charge_started = float(game.charge_starts.get(actor.actor_id, -1.0))
		elif _charge_started >= 0.0 and now - _charge_started >= _hold:
			game.perform_action(actor.actor_id, "fire", {})
			_charge_started = -1.0
			_attack_at = now + float(component.recovery) + randf_range(0.15, 0.4)
	if has_enemy and visible_enemy and aligned and distance < 1.7 and enemy.protected_until <= now and now >= _shove_at:
		game.perform_action(actor.actor_id, "shove", {})
		_charge_started = -1.0
		_shove_at = now + randf_range(1.0, 1.7)
	var threat: int = -1
	var soonest: float = INF
	for id: int in game.projectiles:
		var projectile: Node3D = game.projectiles[id]
		if not is_instance_valid(projectile) or not bool(projectile.get("armed")) or int(projectile.get("owner_id")) == actor.actor_id:
			continue
		var offset: Vector3 = projectile.global_position - eye
		if offset.length() > 4.2 or actor.get_aim_direction().dot(offset.normalized()) < 0.35:
			continue
		if not _visible(actor, eye, projectile.global_position, projectile as CollisionObject3D):
			continue
		var velocity: Vector3 = projectile.get("velocity")
		var speed_squared: float = velocity.length_squared()
		if speed_squared < 1.0:
			continue
		var arrival: float = -offset.dot(velocity) / speed_squared
		if arrival > 0.0 and arrival < 0.6 and (offset + velocity * arrival).length() < 1.1 and arrival < soonest:
			soonest = arrival
			threat = id
	if threat != _threat_id:
		_threat_id = threat
		_react_at = now + randf_range(0.09, 0.23)
		if randf() > skill:
			_react_at = INF
	if threat != -1 and now >= _react_at and now >= _counter_at:
		game.perform_action(actor.actor_id, "counter", {})
		_charge_started = -1.0
		_counter_at = now + randf_range(1.1, 1.8)
		_react_at = INF
	var local_move: Vector3 = Basis(Vector3.UP, actor.aim_yaw).inverse() * move
	input["move"] = Vector2(local_move.x, local_move.z).limit_length()
	# Walking gives the physical motors time to follow descending support rather
	# than launching across the stairwell and landing on a rail or the far slab.
	input["sprint"] = not engaged and absf(goal.y - feet.y) < 0.7 and (_waypoint >= _route.size() or absf(_route[_waypoint].y - feet.y) < 0.15)
	return input


func _visible(actor: RumbleActor, from: Vector3, to: Vector3, destination: CollisionObject3D = null) -> bool:
	var query := PhysicsRayQueryParameters3D.create(from, to, 1 | 4)
	var excluded: Array[RID] = actor.collision_rids()
	if destination != null:
		excluded.append(destination.get_rid())
	query.exclude = excluded
	var hit: Dictionary = actor.get_world_3d().direct_space_state.intersect_ray(query)
	return hit.is_empty()
