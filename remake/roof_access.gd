extends Node3D
## Round-local roof objectives, vehicle, and authoritative missile flight.

const Catalog = preload("res://remake/weapon_catalog.gd")
const Yard = preload("res://remake/grounds_finishes.gd")
const REVEAL_SECONDS := 120.0
const HELICOPTER_HEALTH := 150.0
const HELICOPTER_LAYER := 16
const MISSILE_COOLDOWN := 3.2
const MISSILE_SPEED := 58.0
const MISSILE_RANGE := 105.0
const MISSILE_BLAST := 3.0
const PAD := Vector3(-19, RumbleArena.ROOF_Y, 2)
const HOVER := Vector3(-30, 11.5, 2)
const SEAT := Vector3(0, 0.80, -0.75)
const DISEMBARK := PAD + Vector3(3.15, 0.08, -0.75)

var game: Node3D
var arena: RumbleArena
var door_index := -1
var opened := false
var key_home := Vector3.ZERO
var chair_home := Transform3D.IDENTITY
var items: Dictionary[String, RumblePickup] = {}
var unlocked := false
var pilot := 0
var health := HELICOPTER_HEALTH
var lift := 0.0
var missile_ready := 0.0
var breached := PackedInt32Array()
var _missile_owner := 0
var _missile_at := Vector3.ZERO
var _missile_heading := Vector3.FORWARD
var _missile_left := 0.0
var _door: Node3D
var _return: Node3D
var _helicopter: StaticBody3D
var _rotor: Node3D
var _missile_art: Node3D


func _ready() -> void:
	_door = _make_door("Roof Access")
	_return = _make_door("Return to Office")
	_return.transform = Transform3D(Basis(Vector3.UP, PI / 2), RumbleArena.STAIRWELL_RETURN)
	_build_helicopter()
	_missile_art = Node3D.new()
	add_child(_missile_art)
	_model_box(_missile_art, Vector3.ZERO, Vector3(0.18, 0.18, 0.68), Color("d2d2c3"))
	_model_box(_missile_art, Vector3(0, 0, 0.47), Vector3(0.12, 0.12, 0.58), Color("ffb34d"), 3.0)
	_sync_art()


func reset() -> void:
	dismount(false)
	items.clear()
	door_index = -1
	opened = false
	unlocked = false
	health = HELICOPTER_HEALTH
	lift = 0.0
	missile_ready = 0.0
	_missile_left = 0.0
	breached.clear()
	arena.set_breaches(breached)
	_sync_art()


func reveal() -> void:
	if door_index >= 0:
		return
	door_index = randi_range(0, arena.roof_door_sites.size() - 1)
	key_home = arena.key_sites[randi_range(0, arena.key_sites.size() - 1)]
	_spawn_item("helicopter_key")
	_sync_art()
	game._broadcast("announce", ["Roof Access has appeared. Find the door and helicopter key.", "info"])


func step(delta: float) -> void:
	var combat: bool = game.phase in ["running", "overtime"]
	if combat and door_index < 0 and game.active_round_play >= REVEAL_SECONDS:
		reveal()
	var previous_lift := lift
	lift = move_toward(lift, 1.0 if pilot != 0 else 0.0, delta / 1.1)
	if pilot != 0 and previous_lift != lift:
		var actor: RumbleActor = game.actors.get(pilot)
		actor.set_pose(_flight_position() + SEAT, actor.aim_yaw, actor.aim_pitch)
	for kind: String in items:
		var prop := items[kind]
		if is_instance_valid(prop) and prop.holder_id == 0 and outside(prop.position):
			prop.reset_home(_home(kind), prop.remaining_parts)
	if combat and _missile_left > 0.0:
		_move_missile(delta)
	_sync_art()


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
			dismount(true)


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
	actor.set_piloting(true)
	_warp_actor(actor, _flight_position() + SEAT)


func dismount(return_to_pad: bool) -> void:
	if pilot == 0:
		return
	var actor: RumbleActor = game.actors.get(pilot)
	pilot = 0
	if not is_instance_valid(actor):
		return
	actor.set_piloting(false)
	if return_to_pad:
		_warp_actor(actor, DISEMBARK)


func _warp_actor(actor: RumbleActor, at: Vector3) -> void:
	actor.set_pose(at, actor.aim_yaw, actor.aim_pitch)
	actor.set_meta("roof_warp", int(actor.get_meta("roof_warp", 0)) + 1)


func fire(actor: RumbleActor) -> void:
	if pilot != actor.actor_id or health <= 0.0 or lift < 0.97 or game._now() < missile_ready:
		return
	missile_ready = game._now() + MISSILE_COOLDOWN
	_missile_owner = pilot
	_missile_heading = actor.get_aim_direction()
	_missile_at = actor.position + Vector3.UP * 1.55
	_missile_left = MISSILE_RANGE
	game._broadcast("combat_event", ["missile_launch", pilot, 0, _missile_at, ""])


func _move_missile(delta: float) -> void:
	var distance := minf(_missile_left, MISSILE_SPEED * delta)
	var next := _missile_at + _missile_heading * distance
	var excluded: Array[RID] = []
	var owner: RumbleActor = game.actors.get(_missile_owner)
	if is_instance_valid(owner):
		excluded = owner.collision_rids()
	var query := PhysicsRayQueryParameters3D.create(_missile_at, next, 1 | 2 | 4 | 8, excluded)
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		_missile_left -= distance
		_missile_at = next
		return
	_missile_left = 0.0
	var collider: Object = hit.collider
	var at: Vector3 = hit.position
	var normal: Vector3 = hit.normal
	var blast_origin := at + normal * 0.13
	if collider.has_meta("exterior_panel"):
		var panel := int(collider.get_meta("exterior_panel"))
		if panel not in breached:
			breached.append(panel)
			arena.set_breaches(breached)
			# Move the origin through the removed panel so the open side receives the blast.
			blast_origin = at + _missile_heading * 0.26
	var direct: RumbleActor = game._actor_for(collider)
	for target: RumbleActor in game.actors.values():
		var offset := target.position + Vector3.UP - at
		if target == direct or (offset.length() < MISSILE_BLAST and game._line_clear(blast_origin, target.position + Vector3.UP)):
			game._damage(target, _missile_owner, 100.0, offset.normalized() * 17.0, "", at)
	game._broadcast("combat_event", ["missile_blast", _missile_owner, 0, at, ""])


func hit_helicopter(shot: RumbleProjectile, collider: Object) -> bool:
	if collider != _helicopter or health <= 0.0:
		return false
	health = maxf(0.0, health - (HELICOPTER_HEALTH if shot.kind == "cuck_chair" else shot.damage))
	game._broadcast("combat_event", ["impact", shot.owner_id, 0, _helicopter.position + Vector3.UP, shot.kind, shot.component_id])
	if health <= 0.0:
		if lift > 0.05:
			_scatter_wreck(_helicopter.position)
		var victim: RumbleActor = game.actors.get(pilot)
		dismount(false)
		_sync_art()
		if is_instance_valid(victim):
			game._damage(victim, shot.owner_id, 100.0, Vector3.UP * 10.0, shot.kind)
		game._broadcast("combat_event", ["missile_blast", shot.owner_id, 0, _helicopter.position + Vector3.UP, ""])
		game._broadcast("announce", ["Helicopter destroyed for the rest of the round.", "info"])
	return true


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
	_missile_left = 0.0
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
		"ready": maxf(0.0, missile_ready - now), "breached": breached, "missile": _missile_left > 0.0,
		"at": _missile_at, "heading": _missile_heading}


func apply(state: Dictionary, now: float) -> void:
	door_index = int(state.door)
	opened = bool(state.opened)
	unlocked = bool(state.unlocked)
	pilot = int(state.pilot)
	health = float(state.hp)
	lift = float(state.lift)
	missile_ready = now + float(state.ready)
	if breached != state.breached:
		breached = state.breached
		arena.set_breaches(breached)
	_missile_left = 1.0 if state.missile else 0.0
	_missile_at = state.at
	_missile_heading = state.heading
	_sync_art()


func _flight_position() -> Vector3:
	return PAD.lerp(HOVER, smoothstep(0.0, 1.0, lift))


func _sync_art() -> void:
	_door.visible = door_index >= 0
	if _door.visible:
		var site: Dictionary = arena.roof_door_sites[door_index]
		_door.transform = site.pose
		_door.scale = Vector3.ONE * float(site.scale)
	_return.visible = opened
	_helicopter.visible = health > 0.0
	_helicopter.position = _flight_position()
	_helicopter.collision_layer = HELICOPTER_LAYER if _helicopter.visible else 0
	_missile_art.visible = _missile_left > 0.0
	if _missile_art.visible:
		var up := Vector3.RIGHT if absf(_missile_heading.y) > 0.96 else Vector3.UP
		_missile_art.transform = Transform3D(Basis.looking_at(_missile_heading, up), _missile_at)


func _process(delta: float) -> void:
	if lift > 0.0:
		_rotor.rotate_y(delta * 26.0)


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
		_model_box(door, Vector3(side*0.60,0.97,0.113),Vector3(0.053,0.19,0.014),white,glow)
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
	_helicopter = StaticBody3D.new()
	_helicopter.name = "Helicopter"
	_helicopter.collision_mask = 0
	add_child(_helicopter)
	var body_color := Yard.ENAMEL
	var dark := Color("353735")
	var canopy := Yard.GLASS
	_fairing([Vector4(-2.17,0.64,0.67,0.97),Vector4(-1.32,1.0,0.43,1.61),
		Vector4(0.88,1.0,0.41,1.58),Vector4(1.66,0.52,0.61,1.36)], body_color)
	_fairing([Vector4(-2.19,0.62,0.88,0.98),Vector4(-1.33,0.87,1.09,1.625)], canopy)
	for side in [-1.0, 1.0]:
		_model_box(_helicopter, Vector3(side*1.008,0.81,0), Vector3(0.025,0.09,3.16),Yard.MARK)
		_model_box(_helicopter, Vector3(side*1.016,1.05,0.31), Vector3(0.032,0.041,0.18),Yard.ZINC)
		for vent in 6:
			_model_box(_helicopter,Vector3(side*1.009,1.28,0.62+vent*0.14),Vector3(0.025,0.24,0.047),dark)
		_model_box(_helicopter, Vector3(side * 1.011, 1.24, -0.78), Vector3(0.035, 0.59, 1.30), canopy)
		_model_box(_helicopter, Vector3(side*1.035,1.23,-0.73),Vector3(0.018,0.61,0.063),dark)
		_model_box(_helicopter, Vector3(side * 0.95, 0.16, -0.05), Vector3(0.2, 0.20, 3.95), dark)
		_model_box(_helicopter, Vector3(side * 0.78, 0.35, 0.64), Vector3(0.14, 0.50, 0.16), dark)
		_model_box(_helicopter, Vector3(side * 0.78, 0.35, -1.0), Vector3(0.14, 0.50, 0.16), dark)
	_model_box(_helicopter, Vector3(0, 1.13, 2.53), Vector3(0.45, 0.40, 2.28), body_color)
	_model_box(_helicopter, Vector3(0, 1.47, 3.6), Vector3(0.19, 1.1, 0.56), body_color)
	_model_box(_helicopter, Vector3(0, 1.17, 3.38), Vector3(1.7, 0.12, 0.50), dark)
	_model_box(_helicopter, Vector3(0, 1.77, -0.41), Vector3(0.17, 0.51, 0.17), dark)
	_rotor = Node3D.new()
	_rotor.position = Vector3(0, 2.04, -0.41)
	_helicopter.add_child(_rotor)
	_model_box(_rotor, Vector3.ZERO, Vector3(7.9, 0.075, 0.20), dark)
	_model_box(_rotor, Vector3.ZERO, Vector3(0.20, 0.075, 7.9), dark)
	for section in [[Vector3(0, 1.02, -0.25), Vector3(2.02, 1.13, 3.76)],
			[Vector3(0, 1.2, 2.58), Vector3(0.55, 0.65, 2.42)]]:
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
