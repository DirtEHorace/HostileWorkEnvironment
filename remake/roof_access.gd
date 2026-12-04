extends Node3D
## Round-local roof objectives and authoritative rotorcraft flight.

const Catalog = preload("res://remake/weapon_catalog.gd")
const Yard = preload("res://remake/grounds_finishes.gd")
const REVEAL_SECONDS := 60.0
const REVEAL_BANNER_SECONDS := 8.0
const REVEAL_BANNER := "ROOF ACCESS REVEALED\nFIND THE GLOWING DOOR AND KEY"
const HELICOPTER_HEALTH := 150.0
const HELICOPTER_LAYER := 16
const MISSILE_COOLDOWN := 3.2
const PAD := RumbleArena.HELIPAD_CENTER
const SEAT := Vector3(0, 3.15, -2.85)
const EYE_RISE := 0.27
const SIGHT_RANGE := 180.0
const DISEMBARK := PAD + Vector3(4.1, 0.08, -2.0)
const FLIGHT_SPEED := 12.0
const CLIMB_SPEED := 5.0
const MIN_ALTITUDE := RumbleArena.ROOF_Y + 3.4
const MAX_ALTITUDE := 32.0
const FLIGHT_LIMIT := RumbleArena.GROUNDS_LIMIT - Vector2(9, 9)

var game: Node3D
var arena: RumbleArena
var door_index := -1
var _last_surface := ""
var _last_key_site := -1
var reveal_banner_until := 0.0
var opened := false
var key_home := Vector3.ZERO
var chair_home := Transform3D.IDENTITY
var items: Dictionary[String, RumblePickup] = {}
var unlocked := false
var pilot := 0
var health := HELICOPTER_HEALTH
var lift := 0.0
var flight_at := PAD
var flight_yaw := 0.0
var tilt := Vector2.ZERO # Pitch, bank.
var airspeed := Vector3.ZERO
var collective := 0.0 # Relative to hover power.
var _yaw_rate := 0.0
var grounded := true
var _cockpit: Node3D
var _local_seated := false
var _pilot_view := Transform3D.IDENTITY # Last rendered, unaffected by actor physics updates.
var _returning_home := false
var missile_ready := 0.0
var breached := PackedInt32Array()
var _door: Node3D
var _return: Node3D
var _helicopter: StaticBody3D
var _rotor: Node3D
var _tail_rotor: Node3D


func _ready() -> void:
	_door = _make_door("Roof Access")
	_return = _make_door("Return to Office")
	_return.transform = Transform3D(Basis(Vector3.UP, PI / 2), RumbleArena.STAIRWELL_RETURN)
	_build_helicopter()
	process_priority = 10 # Place the pilot camera after the ordinary actor camera update.
	_sync_art()


func reset() -> void:
	dismount(false)
	items.clear()
	door_index = -1
	reveal_banner_until = 0.0
	opened = false
	unlocked = false
	health = HELICOPTER_HEALTH
	lift = 0.0
	flight_at = PAD
	flight_yaw = 0.0
	_returning_home = false
	missile_ready = 0.0
	tilt = Vector2.ZERO
	airspeed = Vector3.ZERO
	collective = 0.0
	_yaw_rate = 0.0
	grounded = true
	breached.clear()
	arena.set_breaches(breached)
	_sync_art()


func reveal() -> void:
	if door_index >= 0 or arena.roof_door_sites.is_empty():
		return
	var candidates: Array[int] = []
	for index in arena.roof_door_sites.size():
		if arena.roof_door_sites[index].surface != _last_surface:
			candidates.append(index)
	door_index = candidates.pick_random()
	_last_surface = arena.roof_door_sites[door_index].surface
	var key_index := randi_range(0, arena.key_sites.size() - (2 if _last_key_site >= 0 else 1))
	if _last_key_site >= 0 and key_index >= _last_key_site:
		key_index += 1
	_last_key_site = key_index
	key_home = arena.key_sites[key_index]
	reveal_banner_until = game._now() + REVEAL_BANNER_SECONDS
	_spawn_item("helicopter_key")
	_sync_art()
	game._broadcast("announce", [REVEAL_BANNER, "roof_reveal"])


func step(delta: float, command: Dictionary = {}) -> void:
	var combat: bool = game.phase in ["running", "overtime"]
	if combat and door_index < 0 and game.active_round_play >= REVEAL_SECONDS:
		reveal()
	_step_flight(delta, command if combat else {})
	for kind: String in items:
		var prop := items[kind]
		if is_instance_valid(prop) and prop.holder_id == 0 and outside(prop.position):
			prop.reset_home(_home(kind), prop.remaining_parts)
	_sync_art()


func _step_flight(delta: float, command: Dictionary) -> void:
	if health <= 0.0 or delta <= 0.0:
		return
	if pilot == 0:
		tilt = tilt.move_toward(Vector2.ZERO, delta)
		if lift <= 0.0:
			return
		var above_pad := Vector3(PAD.x, maxf(flight_at.y, MIN_ALTITUDE), PAD.z)
		if not _returning_home:
			flight_at = flight_at.move_toward(above_pad, FLIGHT_SPEED * delta)
			flight_yaw = rotate_toward(flight_yaw, 0.0, 2.0 * delta)
			_returning_home = flight_at.is_equal_approx(above_pad)
		else:
			flight_at = flight_at.move_toward(PAD, CLIMB_SPEED * delta)
			flight_yaw = rotate_toward(flight_yaw, 0.0, 2.0 * delta)
			if flight_at.is_equal_approx(PAD):
				lift = 0.0
				flight_yaw = 0.0
				_returning_home = false
		return
	var actor: RumbleActor = game.actors.get(pilot)
	lift = move_toward(lift, 1.0, delta / 1.5)
	var move: Vector2 = command.get("move", Vector2.ZERO)
	var pedals := bool(command.get("sprint", false))
	var climb := int(bool(command.get("jump", false))) - int(bool(command.get("slide", false)))
	var cyclic := Vector2(0.0 if pedals else move.x, move.y).limit_length()
	var control_weight := 1.0 - exp(-3.8 * delta)
	collective = lerpf(collective, float(climb), control_weight)
	var airborne := not grounded and lift >= 0.98
	var bank := Vector2(cyclic.y, -cyclic.x) * 0.25 if airborne else Vector2.ZERO
	tilt = tilt.lerp(bank, control_weight)
	_yaw_rate = lerpf(_yaw_rate, -move.x * 1.15 if pedals and airborne else 0.0, control_weight)
	flight_yaw += _yaw_rate * delta
	var attitude := _attitude()
	# Assisted hover: pitch/bank commands horizontal speed without costing altitude.
	# The shallow bank and velocity have separate response curves so tapping a key
	# eases into motion, while releasing it brakes without swinging past level.
	var cruise := Basis(Vector3.UP, flight_yaw) * Vector3(cyclic.x,0,cyclic.y) * FLIGHT_SPEED
	if not airborne:
		cruise = Vector3.ZERO
	cruise.y = collective * CLIMB_SPEED * lift - (1.0 - lift) * 2.0
	airspeed = airspeed.lerp(cruise, 1.0 - exp(-2.3 * delta))
	var motion := airspeed * delta
	if grounded and motion.y <= 0.0:
		motion.y = minf(motion.y, -0.02)
	var contact := KinematicCollision3D.new()
	if _helicopter.test_move(Transform3D(attitude, flight_at), motion, contact):
		var normal := contact.get_normal()
		flight_at += contact.get_travel()
		if -airspeed.dot(normal) > 6.5 or (normal.y > 0.7 and airspeed.length() > 9.5):
			_destroy(0, "crash")
			return
		grounded = normal.y > 0.7
		airspeed = airspeed.slide(normal) * (0.65 if grounded else 0.9)
		if grounded:
			tilt = tilt.move_toward(Vector2.ZERO, delta)
	else:
		flight_at += motion
		grounded = false
	var bounded := flight_at.clamp(Vector3(-FLIGHT_LIMIT.x, RumbleArena.GROUNDS_Y - 1, -FLIGHT_LIMIT.y),
		Vector3(FLIGHT_LIMIT.x, MAX_ALTITUDE, FLIGHT_LIMIT.y))
	for axis in 3:
		if bounded[axis] != flight_at[axis]:
			airspeed[axis] = 0
	flight_at = bounded
	actor.set_pose(_seat_position(), actor.aim_yaw, actor.aim_pitch)


func _attitude() -> Basis:
	return Basis.from_euler(Vector3(tilt.x, flight_yaw, tilt.y))


func _seat_position() -> Vector3:
	return flight_at + _attitude() * SEAT


func interaction(actor: RumbleActor) -> String:
	if actor.actor_id == pilot:
		return "exit"
	var eye := actor.position + Vector3.UP * 1.48
	var aim := actor.get_aim_direction()
	if door_index >= 0:
		var pose: Transform3D = arena.roof_door_sites[door_index].pose
		if (eye - pose.origin).dot(pose.basis.z) > 0.0 and _facing(eye, aim, pose.origin):
			return "door"
	if opened and eye.x > RumbleArena.STAIRWELL_RETURN.x and _facing(eye, aim, RumbleArena.STAIRWELL_RETURN):
		return "return"
	if health > 0.0 and lift <= 0.01 and pilot == 0 and _facing(eye, aim, PAD + Vector3.UP * 1.2):
		return "board"
	return ""


func _facing(eye: Vector3, aim: Vector3, at: Vector3) -> bool:
	var offset := at - eye
	return offset.length_squared() <= 3.4 * 3.4 and aim.dot(offset.normalized()) >= 0.72 and game._line_clear(eye, at)


func interact(actor: RumbleActor) -> void:
	match interaction(actor):
		"door":
			if not _transfer(actor, RumbleArena.STAIRWELL_ENTRY):
				return
			if not opened:
				opened = true
				var at: Vector3 = RumbleArena.CHAIR_SITES[randi_range(0, RumbleArena.CHAIR_SITES.size() - 1)]
				var toward_building := Vector3(-at.x, 0, -at.z).normalized()
				chair_home = Transform3D(Basis.looking_at(toward_building), at + Vector3.UP * 0.035)
				_spawn_item("cuck_chair")
				_sync_art()
				game._broadcast("announce", ["Roof Access is open. A Cuck Chair is somewhere on the grounds.", "info"])
		"return":
			var approach: Vector3 = arena.roof_door_sites[door_index].approach
			_transfer(actor, approach + Vector3.UP * 0.065)
		"board":
			_board(actor)
		"exit":
			if grounded:
				var exit_at := flight_at + _attitude() * (DISEMBARK - PAD)
				dismount(false)
				_warp_actor(actor, exit_at)
			else:
				game._action_notice(actor.actor_id, "Land before leaving the cockpit.")


func _transfer(actor: RumbleActor, feet: Vector3) -> bool:
	var shape := CapsuleShape3D.new()
	shape.radius = 0.32
	shape.height = 1.64
	var clearance := PhysicsShapeQueryParameters3D.new()
	clearance.shape = shape
	clearance.transform.origin = feet + Vector3.UP * 0.86
	clearance.collision_mask = 1 | 2 | 4
	clearance.exclude = actor.collision_rids()
	if not get_world_3d().direct_space_state.intersect_shape(clearance, 1).is_empty():
		game._action_notice(actor.actor_id, "The other side of the door is blocked.")
		return false
	var key: RumblePickup = items.get("helicopter_key") if actor.weapon_kind == "helicopter_key" else null
	game._release_hold(actor.actor_id)
	_warp_actor(actor, feet)
	if is_instance_valid(key):
		key.reset_home(Transform3D(Basis.IDENTITY, feet + Vector3.UP * 1.0), key.remaining_parts)
		game._take_hold(actor, key)
	return true


func _board(actor: RumbleActor) -> void:
	if not unlocked:
		var key: RumblePickup = items.get("helicopter_key")
		if not is_instance_valid(key) or key.holder_id != actor.actor_id:
			game._action_notice(actor.actor_id, "Locked. Find the glowing Helicopter Key inside the building.")
			return
		game._remove_drop(key.pickup_id)
		unlocked = true
		game._broadcast("announce", ["Helicopter unlocked. Throw objects at it to bring it down.", "info"])
	game._release_hold(actor.actor_id)
	actor.protected_until = 0.0
	pilot = actor.actor_id
	grounded = true
	airspeed = Vector3.ZERO
	_yaw_rate = 0.0
	collective = 0.0
	actor.set_piloting(true)
	actor.aim_yaw = 0.0
	actor.aim_pitch = -0.06
	if actor.is_local:
		game.local_yaw = actor.aim_yaw
		game.local_pitch = actor.aim_pitch
	_warp_actor(actor, _seat_position())


func dismount(return_to_pad: bool) -> void:
	if pilot == 0:
		return
	var actor: RumbleActor = game.actors.get(pilot)
	pilot = 0
	_local_seated = false
	if _cockpit:
		_cockpit.hide()
	if not is_instance_valid(actor):
		return
	actor.set_piloting(false)
	if return_to_pad:
		_warp_actor(actor, DISEMBARK)


func _warp_actor(actor: RumbleActor, at: Vector3) -> void:
	actor.set_pose(at, actor.aim_yaw, actor.aim_pitch)
	actor.set_meta("roof_warp", int(actor.get_meta("roof_warp", 0)) + 1)


func rendered_sight() -> Dictionary:
	if not _local_seated:
		return {}
	return {"eye": _pilot_view.origin, "look": -_pilot_view.basis.z}


func fire(actor: RumbleActor, sight: Dictionary = {}) -> void:
	if pilot != actor.actor_id or health <= 0.0 or lift < 0.97 or game._now() < missile_ready:
		return
	missile_ready = game._now() + MISSILE_COOLDOWN
	var heading := Basis(Vector3.UP, flight_yaw) * actor.get_aim_direction()
	var origin := _seat_position() + _attitude().y * 0.8
	var eye := origin + Vector3.UP * EYE_RISE
	var reported_eye: Variant = sight.get("eye")
	var look: Variant = sight.get("look")
	if reported_eye is Vector3 and reported_eye.is_finite() and look is Vector3 and look.is_finite() and look.is_normalized():
		# The smoothed camera can trail the aircraft on a remote client. Keep the
		# sight near the seat; collision, muzzle and projectile remain server-owned.
		eye = eye + (Vector3(reported_eye) - eye).limit_length(3.0)
		heading = look
	var exclude := actor.collision_rids()
	exclude.append(_helicopter.get_rid())
	var muzzle := origin + heading * 0.4
	var far := eye + heading * SIGHT_RANGE
	var query := PhysicsRayQueryParameters3D.create(eye, far, 1 | 2 | 4 | 16, exclude)
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	var target: Vector3 = hit.get("position", far)
	if (target - muzzle).dot(heading) > 0.01:
		heading = muzzle.direction_to(target)
	var pose := Transform3D(Basis.looking_at(heading, Vector3.RIGHT if absf(heading.y) > 0.99 else Vector3.UP), muzzle)
	game._make_throw_room()
	game.projectile_serial += 1
	var rocket: RumbleProjectile = game._spawn_shot(game.projectile_serial, pilot, "rpg", "memo", 0.0,
		pose, heading * float(Catalog.component("rpg", "memo").speed))
	rocket.arm(pilot, exclude)
	game._broadcast("combat_event", ["fire", pilot, 0, muzzle, "rpg", "memo"])


func hit_helicopter(shot: RumbleProjectile, collider: Object) -> bool:
	if collider != _helicopter or health <= 0.0:
		return false
	health = maxf(0.0, health - (HELICOPTER_HEALTH if shot.kind == "cuck_chair" else shot.damage))
	game._broadcast("combat_event", ["impact", shot.owner_id, 0, _helicopter.position + Vector3.UP, shot.kind, shot.component_id])
	if health <= 0.0:
		_destroy(shot.owner_id, shot.kind)
	return true


func _destroy(owner_id: int, cause: String) -> void:
	health = 0.0
	if lift > 0.05 or cause == "crash":
		_scatter_wreck(flight_at)
	var victim: RumbleActor = game.actors.get(pilot)
	dismount(false)
	_sync_art()
	if is_instance_valid(victim):
		game._damage(victim, owner_id, victim.health, Vector3.UP * 10.0, cause)
	game._broadcast("combat_event", ["missile_blast", owner_id, 0, flight_at + Vector3.UP, ""])
	game._broadcast("announce", ["Helicopter destroyed for the rest of the round.", "info"])


func _scatter_wreck(at: Vector3) -> void:
	var parts := Catalog.component_ids("helicopter_wreck")
	for index in parts.size():
		var side := float(index - 1)
		var pose := Transform3D(Basis(Vector3.UP, side * 0.7), at + Vector3(side * 0.6, 0.65, side * 1.28))
		var piece: RumblePickup = game._new_pickup("helicopter_wreck", PackedStringArray([parts[index]]), pose)
		piece.linear_velocity = Vector3(side * 1.4, 1.0, side * 1.9)
		piece.angular_velocity = Vector3(-0.6, side, 1.6)


func stop_combat() -> void:
	dismount(true)
	_sync_art()


func _home(kind: String) -> Transform3D:
	return Transform3D(Basis.IDENTITY, key_home + Vector3.UP * 0.11) if kind == "helicopter_key" else chair_home


func _spawn_item(kind: String) -> void:
	game._new_pickup(kind, Catalog.component_ids(kind), _home(kind))


func return_lost_shot(shot: RumbleProjectile) -> void:
	_spawn_item(shot.kind)


func outside(at: Vector3) -> bool:
	return at.y < RumbleArena.GROUNDS_Y - 3.0 or absf(at.x) > RumbleArena.GROUNDS_LIMIT.x + 0.6 or absf(at.z) > RumbleArena.GROUNDS_LIMIT.y + 0.6


func capture(now: float) -> Dictionary:
	return {"door": door_index, "opened": opened, "unlocked": unlocked, "pilot": pilot, "hp": health, "lift": lift,
		"flight": flight_at, "flight_yaw": flight_yaw, "banner": maxf(0.0, reveal_banner_until - now),
		"ready": maxf(0.0, missile_ready - now), "breached": breached, "tilt": tilt,
		"collective": collective, "grounded": grounded, "airspeed": airspeed}


func apply(state: Dictionary, now: float) -> void:
	door_index = int(state.door)
	opened = bool(state.opened)
	unlocked = bool(state.unlocked)
	pilot = int(state.pilot)
	health = float(state.hp)
	lift = float(state.lift)
	flight_at = state.flight
	flight_yaw = float(state.flight_yaw)
	# A motion snapshot sent before the reliable reveal may arrive after it.
	if float(state.banner) > 0.0:
		reveal_banner_until = maxf(reveal_banner_until, now + float(state.banner))
	missile_ready = now + float(state.ready)
	if breached != state.breached:
		breached = state.breached
		arena.set_breaches(breached)
	tilt = state.tilt
	collective = state.collective
	grounded = state.grounded
	airspeed = state.airspeed
	_sync_art()


func _sync_art() -> void:
	_door.visible = door_index >= 0
	if _door.visible:
		var site: Dictionary = arena.roof_door_sites[door_index]
		_door.transform = site.pose
		_door.scale = Vector3.ONE * float(site.scale)
	_return.visible = opened
	_helicopter.visible = health > 0.0 and not _local_seated
	_helicopter.transform = Transform3D(_attitude(), flight_at)
	_helicopter.collision_layer = HELICOPTER_LAYER if health > 0.0 else 0


func _process(delta: float) -> void:
	if lift > 0.0:
		_rotor.rotate_y(delta * 26.0)
		_tail_rotor.rotate_x(delta * 34.0)
	var actor: RumbleActor = game.actors.get(pilot) if pilot else null
	var continuing := _local_seated
	_local_seated = is_instance_valid(actor) and actor.is_local and actor.piloting
	_helicopter.visible = health > 0 and not _local_seated
	if _local_seated:
		if not _cockpit:
			_cockpit = preload("res://remake/gunship_cockpit.gd").new()
			_cockpit.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
			add_child(_cockpit)
		var target := Transform3D(_attitude(), _seat_position() + _attitude().y * 0.8)
		_cockpit.transform = _cockpit.transform.interpolate_with(target, 1.0-exp(-14.0*delta)) if continuing else target
		_cockpit.update_panel(tilt, collective, airspeed.length(), flight_at.y - RumbleArena.GROUNDS_Y)
		var frame := _cockpit.global_transform
		# Stabilize the sight against pitch and roll. Looking down smoothly brings
		# the eye past the coaming before the instrument panel can cover the reticle.
		var yaw := atan2(frame.basis.z.x, frame.basis.z.z) + actor.aim_yaw
		var view_basis := Basis.from_euler(Vector3(actor.aim_pitch, yaw, 0))
		var forward := Basis(Vector3.UP, yaw) * Vector3.FORWARD
		var nose := smoothstep(0.10, 0.57, -actor.aim_pitch)
		_pilot_view = Transform3D(view_basis, frame.origin + Vector3.UP * EYE_RISE + forward * nose * 1.35)
		actor.camera.global_transform = _pilot_view
		actor.camera.cull_mask = actor._normal_cull_mask
	if _cockpit:
		_cockpit.visible = _local_seated


func _make_door(title: String) -> Node3D:
	var door := Node3D.new()
	add_child(door)
	var tone := Yard.ENAMEL
	var white := Catalog.OBJECTIVE_GLOW
	var glow := Catalog.OBJECTIVE_GLOW_ENERGY
	_model_box(door, Vector3(0, 0, 0), Vector3(1.16, 2.13, 0.065), tone)
	_model_box(door, Vector3(0, 0.09, 0.039), Vector3(0.95, 1.68, 0.02), Color("625c51"))
	_model_box(door, Vector3(0,-0.78,0.061), Vector3(1.04,0.29,0.018), Yard.ZINC)
	for side in [-1.0, 1.0]:
		_model_box(door, Vector3(side * 0.60, 0, 0.055), Vector3(0.09, 2.23, 0.10), Yard.ZINC)
		_model_box(door, Vector3(0, side * 1.09, 0.055), Vector3(1.20, 0.09, 0.10), Yard.ZINC)
		_model_box(door, Vector3(side * 0.60, 0, 0.113), Vector3(0.046, 2.16, 0.014), white, glow)
		_model_box(door, Vector3(0, side * 1.09, 0.113), Vector3(1.20, 0.046, 0.014), white, glow)
	_model_box(door, Vector3(0.37, -0.16, 0.075), Vector3(0.19, 0.055, 0.045), white, glow)
	_model_box(door, Vector3(0, 1.25, 0.006), Vector3(1.55, 0.30, 0.08), tone)
	var label := Label3D.new()
	label.text = title
	label.font_size = 44
	label.pixel_size = 0.0042
	label.outline_size = 2
	label.position = Vector3(0, 1.25, 0.051)
	door.add_child(label)
	return door


func _build_helicopter() -> void:
	var airframe := AnimatableBody3D.new()
	airframe.sync_to_physics = false
	_helicopter = airframe
	_helicopter.name = "Helicopter"
	_helicopter.collision_mask = 1
	add_child(_helicopter)
	var olive := Color("526044")
	var armor := Color("394632")
	var dark := Color("262e2b")
	var canopy := Yard.GLASS
	_model_box(_helicopter, Vector3(0, 1.68, -0.1), Vector3(4.32, 2.5, 8.2), olive)
	_model_box(_helicopter, Vector3(0, 0.78, -0.4), Vector3(3.7, 0.75, 8.4), armor)
	_model_box(_helicopter, Vector3(0, 1.51, -4.55), Vector3(3.38, 1.27, 1.65), armor)
	_fairing([Vector4(-5.2, 1.60, 1.95, 2.12), Vector4(-4.15, 1.80, 1.95, 2.85)], canopy)
	_model_box(_helicopter, Vector3(0, 3.09, 0.25), Vector3(2.75, 0.48, 3.1), armor)
	_model_box(_helicopter, Vector3(0, 2.02, 6.0), Vector3(1.14, 0.88, 5.7), armor)
	_model_box(_helicopter, Vector3(0, 2.83, 8.53), Vector3(0.48, 2.5, 0.85), olive)
	_model_box(_helicopter, Vector3(0, 2.14, 7.72), Vector3(3.45, 0.19, 1.04), olive)
	for side in [-1.0, 1.0]:
		_model_box(_helicopter, Vector3(side * 2.177, 2.33, -3.10), Vector3(0.06, 0.88, 1.54), canopy)
		_model_box(_helicopter, Vector3(side * 2.18, 1.67, -0.78), Vector3(0.08, 1.85, 2.38), armor)
		_model_box(_helicopter, Vector3(side * 2.229, 2.16, -0.78), Vector3(0.07, 0.62, 1.68), canopy)
		_model_box(_helicopter, Vector3(side * 2.175, 0.88, 0.25), Vector3(0.028, 0.12, 5.9), Yard.MARK)
		for vent in 5:
			_model_box(_helicopter, Vector3(side * 2.178, 2.18, 1.25 + vent * 0.28), Vector3(0.04, 0.45, 0.095), dark)
		_model_box(_helicopter, Vector3(side * 2.56, 1.41, 0.64), Vector3(1.45, 0.24, 1.05), armor)
		_model_box(_helicopter, Vector3(side * 3.13, 1.15, 0.58), Vector3(0.54, 0.44, 1.76), dark)
		_model_box(_helicopter, Vector3(side * 3.2, 1.46, 0.64), Vector3(0.15, 0.16, 0.18),
			Color("f46e60") if side < 0 else Color("72d8a6"), 2.2)
		_model_box(_helicopter, Vector3(side * 1.72, 0.19, -2.8), Vector3(0.52, 0.42, 0.64), dark)
		_model_box(_helicopter, Vector3(side * 1.72, 0.24, 2.73), Vector3(0.66, 0.52, 0.76), dark)
	_model_box(_helicopter, Vector3(0, 3.49, 0.10), Vector3(0.31, 0.76, 0.31), dark)
	_rotor = Node3D.new()
	_rotor.position = Vector3(0, 3.86, 0.10)
	_helicopter.add_child(_rotor)
	_model_box(_rotor, Vector3.ZERO, Vector3(13.8, 0.095, 0.35), dark)
	_model_box(_rotor, Vector3.ZERO, Vector3(0.35, 0.095, 13.8), dark)
	for side in [-1.0, 1.0]:
		_model_box(_rotor, Vector3(side * 6.76, 0.01, 0), Vector3(0.28, 0.105, 0.35), Color("d2bf7a"))
		_model_box(_rotor, Vector3(0, 0.01, side * 6.76), Vector3(0.35, 0.105, 0.28), Color("d2bf7a"))
	_tail_rotor = Node3D.new()
	_tail_rotor.position = Vector3(0.38, 3.04, 8.56)
	_helicopter.add_child(_tail_rotor)
	_model_box(_tail_rotor, Vector3.ZERO, Vector3(0.10, 2.4, 0.25), dark)
	_model_box(_tail_rotor, Vector3.ZERO, Vector3(0.10, 0.25, 2.4), dark)
	for section in [[Vector3(0, 1.68, -0.15), Vector3(4.32, 2.50, 8.2)],
			[Vector3(0, 1.75, -4.46), Vector3(3.56, 1.85, 1.56)],
			[Vector3(0, 2.10, 6.05), Vector3(1.14, 0.88, 5.4)]]:
		var collision := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = section[1]
		collision.position = section[0]
		collision.shape = shape
		_helicopter.add_child(collision)


## Cross sections: z, half-width, sill, crown. Connect clockwise faces so
## the canopy slopes into the roof and the rear narrows around the boom.
func _fairing(sections: Array, finish: Color) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var prev := PackedVector3Array()
	for i in sections.size():
		var s: Vector4 = sections[i]
		var ring := PackedVector3Array([Vector3(-s.y,s.z,s.x), Vector3(s.y,s.z,s.x),
			Vector3(s.y,s.w,s.x),Vector3(-s.y,s.w,s.x)])
		if i == 0 or i == sections.size()-1:
			for k in ([0,1,2,0,2,3] if i == 0 else [0,2,1,0,3,2]):
				st.set_smooth_group(-1)
				st.add_vertex(ring[k])
		if i > 0:
			for j in 4:
				var n := (j+1)%4
				for p in [prev[j],ring[j],ring[n],prev[j],ring[n],prev[n]]:
					st.set_smooth_group(-1)
					st.add_vertex(p)
		prev = ring
	st.generate_normals()
	var art := MeshInstance3D.new()
	art.mesh = st.commit()
	art.material_override = Yard.material(finish)
	_helicopter.add_child(art)


func _model_box(parent: Node3D, at: Vector3, size: Vector3, color: Color, glow := 0.0) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	var material := Yard.material(color)
	if glow > 0.0:
		material = material.duplicate()
		material.emission_enabled = true
		material.emission = color
		material.emission_energy_multiplier = glow
	mesh.material = material
	var art := MeshInstance3D.new()
	art.mesh = mesh
	art.position = at
	parent.add_child(art)
