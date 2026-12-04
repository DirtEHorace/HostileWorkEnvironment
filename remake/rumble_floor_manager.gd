class_name RumbleFloorManager
extends CharacterBody3D
## A server-owned, unkillable employee who roams the office collecting player
## litter: dropped furniture and spent debris. She is not a combatant, so no
## attack, score, roster slot or bot brain ever touches her. Removing resting
## bodies keeps the physics and snapshot budgets healthy without changing play.

const Catalog = preload("res://remake/weapon_catalog.gd")

## Slow but purposeful. Fast enough that her sweep actually outruns the mess.
const SPEED := 3.0
const ACCELERATION := 22.0
const PICKUP_RANGE := 1.25
const PICKUP_GAP := 0.45
const TARGET_REFRESH := 0.45
const ROUTE_REFRESH := 0.7
const WANDER_PAUSE := 1.6
const MODEL_HEIGHT := 1.62

var simulation_enabled: bool = true
var collected: int = 0

var _target_kind: String = ""
var _target_id: int = -1
var _route := PackedVector3Array()
var _waypoint: int = 0
var _route_at: float = 0.0
var _choose_at: float = 0.0
var _pick_at: float = 0.0
var _idle_until: float = 0.0
var _wander_goal := Vector3.ZERO
var _wander_has_goal: bool = false
var _stride: float = 0.0
var _clean: float = 0.0
var _snapshot: Dictionary = {}

var _art: Node3D
var _head: Node3D
var _legs: Array[Node3D] = []
var _arms: Array[Node3D] = []
var _nameplate: Label3D


func _ready() -> void:
	# Layer 0 keeps her out of every combat, pickup and projectile query. She
	# only reads the architecture mask so she can walk on floors and stairs.
	collision_layer = 0
	collision_mask = 1
	floor_snap_length = 0.4
	floor_max_angle = deg_to_rad(50.0)
	var shape := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.24
	capsule.height = MODEL_HEIGHT
	shape.shape = capsule
	shape.position = Vector3.UP * MODEL_HEIGHT * 0.5
	add_child(shape)
	_build_art()
	set_meta("floor_manager", true)


func _material(color: Color, roughness: float = 0.8, metallic: float = 0.0) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = roughness
	material.metallic = metallic
	return material


func _box(size: Vector3, at: Vector3, material: Material, parent: Node3D) -> MeshInstance3D:
	var mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	mesh.mesh = box
	mesh.material_override = material
	mesh.position = at
	parent.add_child(mesh)
	return mesh


func _sphere(radius: float, at: Vector3, material: Material, parent: Node3D) -> MeshInstance3D:
	var mesh := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = radius
	sphere.height = radius * 2.0
	sphere.radial_segments = 16
	sphere.rings = 8
	mesh.mesh = sphere
	mesh.material_override = material
	mesh.position = at
	parent.add_child(mesh)
	return mesh


func _build_art() -> void:
	_art = Node3D.new()
	_art.name = "Art"
	add_child(_art)

	var skin := _material(Color("c89670"), 0.75)
	var hair := _material(Color("2a2420"), 0.9)
	var shirt := _material(Color("d8d4c6"), 0.85)
	var vest := _material(Color("2f7d6a"), 0.7)
	var pants := _material(Color("3b4048"), 0.85)
	var shoe := _material(Color("1f2226"), 0.6)
	var badge := _material(Catalog.AMBER, 0.4, 0.35)

	# Hips and torso, with a high-visibility vest and a laminated badge.
	var hips := Node3D.new()
	hips.position = Vector3(0, 0.92, 0)
	_art.add_child(hips)
	_box(Vector3(0.30, 0.18, 0.22), Vector3(0, 0.02, 0), pants, hips)
	_box(Vector3(0.42, 0.50, 0.24), Vector3(0, 0.36, 0), shirt, hips)
	_box(Vector3(0.44, 0.30, 0.26), Vector3(0, 0.40, 0), vest, hips)
	_box(Vector3(0.10, 0.12, 0.02), Vector3(0.11, 0.44, -0.135), badge, hips)

	# Neck and head; the face is a lighter panel so the silhouette reads forward.
	_box(Vector3(0.12, 0.10, 0.12), Vector3(0, 0.66, 0), skin, hips)
	_head = Node3D.new()
	_head.position = Vector3(0, 0.82, 0)
	hips.add_child(_head)
	_sphere(0.135, Vector3.ZERO, skin, _head)
	_box(Vector3(0.24, 0.12, 0.22), Vector3(0, 0.09, 0.01), hair, _head)
	_box(Vector3(0.20, 0.04, 0.02), Vector3(0, 0.0, -0.12), _material(Color("3a2f28"), 0.5), _head)

	# Legs hang from hip pivots so they can swing while she walks.
	for side in [-1.0, 1.0]:
		var leg := Node3D.new()
		leg.position = Vector3(0.10 * side, 0.86, 0)
		_art.add_child(leg)
		_box(Vector3(0.15, 0.78, 0.17), Vector3(0, -0.38, 0), pants, leg)
		_box(Vector3(0.16, 0.09, 0.27), Vector3(0, -0.79, -0.045), shoe, leg)
		_legs.append(leg)

	# Arms hang from shoulder pivots; they reach forward when she stoops to tidy.
	for side in [-1.0, 1.0]:
		var arm := Node3D.new()
		arm.position = Vector3(0.25 * side, 1.50, 0)
		_art.add_child(arm)
		_box(Vector3(0.11, 0.52, 0.13), Vector3(0, -0.24, 0), shirt, arm)
		_box(Vector3(0.12, 0.10, 0.12), Vector3(0, -0.53, 0), skin, arm)
		_arms.append(arm)

	_nameplate = Label3D.new()
	_nameplate.position.y = 1.92
	_nameplate.font_size = 32
	_nameplate.pixel_size = 0.006
	_nameplate.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_nameplate.modulate = Color(0.72, 0.94, 0.82)
	_nameplate.text = "FLOOR MANAGER"
	add_child(_nameplate)


## Server-only: choose the nearest resting litter, walk there and sweep it up.
func simulate(delta: float, game: Node) -> void:
	if not simulation_enabled:
		return
	var now: float = game._now()
	if not is_on_floor():
		velocity.y -= 18.0 * delta
	else:
		velocity.y = maxf(velocity.y, -1.0)
	_clean = maxf(0.0, _clean - delta * 3.5)

	var horizontals := Vector3.ZERO
	if now >= _choose_at:
		_choose_at = now + TARGET_REFRESH
		_acquire(game)

	var target := _target_node(game)
	var goal := Vector3.ZERO
	var pursuing := is_instance_valid(target)
	if pursuing:
		goal = target.global_position
	elif now >= _idle_until:
		if not _wander_has_goal or _flat_distance(_wander_goal) < 0.7:
			_pick_wander(game)
		goal = _wander_goal
	else:
		goal = global_position

	var flat := Vector3(goal.x - global_position.x, 0.0, goal.z - global_position.z)
	var reachable := pursuing and flat.length() < PICKUP_RANGE and absf(goal.y - global_position.y) < 1.1
	if reachable:
		_face(flat, delta)
		if now >= _pick_at:
			_pick_at = now + PICKUP_GAP
			if game.floor_manager_clean(_target_kind, _target_id):
				_clean = 1.0
				collected += 1
				_target_kind = ""
				_target_id = -1
				_choose_at = now
	else:
		horizontals = _steer(game, now, goal, flat, delta)
	if is_on_floor():
		velocity.x = move_toward(velocity.x, horizontals.x, ACCELERATION * delta)
		velocity.z = move_toward(velocity.z, horizontals.z, ACCELERATION * delta)
	move_and_slide()


func _acquire(game: Node) -> void:
	var pick: Dictionary = game.floor_manager_target(global_position)
	_target_kind = String(pick.get("kind", ""))
	_target_id = int(pick.get("id", -1))
	_route_at = 0.0
	_waypoint = 0


func _target_node(game: Node) -> Node3D:
	var node: Node3D
	if _target_kind == "drop":
		var prop: RumblePickup = game.pickups.get(_target_id)
		if is_instance_valid(prop) and prop.dynamic_drop and prop.holder_id == 0:
			node = prop
	elif _target_kind == "debris":
		var shot: RumbleProjectile = game.projectiles.get(_target_id)
		if is_instance_valid(shot) and not shot.armed:
			node = shot
	if not node:
		_target_kind = ""
		_target_id = -1
	return node


func _pick_wander(game: Node) -> void:
	_wander_has_goal = true
	_idle_until = game._now() + WANDER_PAUSE
	var points: Array[Vector3] = game.arena.spawn_points
	if points.is_empty():
		_wander_goal = global_position
		return
	for attempt in 6:
		var candidate: Vector3 = points[randi() % points.size()]
		if _flat_distance(candidate) > 3.0 or attempt == 5:
			_wander_goal = candidate
			return


func _steer(game: Node, now: float, goal: Vector3, flat: Vector3, delta: float) -> Vector3:
	if now >= _route_at:
		_route_at = now + ROUTE_REFRESH
		_route = game.arena.get_route(global_position, goal)
		_waypoint = 0
	while _waypoint < _route.size() and _flat_distance(_route[_waypoint]) < 0.45:
		_waypoint += 1
	var next: Vector3 = _route[_waypoint] if _waypoint < _route.size() else goal
	var heading := Vector3(next.x - global_position.x, 0.0, next.z - global_position.z)
	# Cover the last few metres directly when the goal is on this floor.
	if flat.length() < 3.0 and absf(goal.y - global_position.y) < 0.8:
		heading = flat
	if heading.length_squared() < 0.0001:
		return Vector3.ZERO
	heading = heading.normalized() * SPEED
	_face(heading, delta)
	return heading


func _flat_distance(at: Vector3) -> float:
	return Vector2(at.x - global_position.x, at.z - global_position.z).length()


func _face(direction: Vector3, delta: float) -> void:
	if direction.length_squared() < 0.0001:
		return
	var yaw := atan2(-direction.x, -direction.z)
	rotation.y = rotation.y + clampf(wrapf(yaw - rotation.y, -PI, PI), -delta * 8.0, delta * 8.0)


func _process(delta: float) -> void:
	if not simulation_enabled and not _snapshot.is_empty():
		global_transform = global_transform.interpolate_with(_snapshot["t"], 1.0 - exp(-18.0 * delta))
		velocity = _snapshot.get("v", Vector3.ZERO)
		_clean = maxf(_clean, float(_snapshot.get("p", 0.0)))
	# A measured, unhurried walk: shorter stride and a soft stoop while tidying.
	var speed := Vector2(velocity.x, velocity.z).length()
	_stride += delta * (3.0 + speed * 2.6)
	var swing := sin(_stride) * clampf(speed / SPEED, 0.0, 1.0) * 0.55
	if _legs.size() == 2:
		_legs[0].rotation.x = swing
		_legs[1].rotation.x = -swing
	if _arms.size() == 2:
		var reach := _clean * 1.15
		_arms[0].rotation.x = -swing * 0.6 + reach
		_arms[1].rotation.x = swing * 0.6 + reach
	if is_instance_valid(_art):
		_art.position.y = absf(sin(_stride)) * 0.022 * clampf(speed, 0.0, 1.0)
	if is_instance_valid(_head):
		_head.rotation.x = _clean * 0.5


func capture_physics() -> Dictionary:
	return {"t": global_transform, "v": velocity, "p": _clean, "n": collected}


func apply_physics(state: Dictionary, snap: bool = false) -> void:
	_snapshot = state.duplicate()
	collected = int(state.get("n", collected))
	if snap:
		global_transform = state["t"]
		reset_physics_interpolation()
