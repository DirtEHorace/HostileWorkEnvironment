class_name RumbleMinion
extends CharacterBody3D
## A little walking CRT spawned by "throwing" a monitor component. The server
## simulates it; clients only interpolate replicated transforms. Any hit removes it.

const Catalog = preload("res://remake/weapon_catalog.gd")
## Layer 16 belongs to the roof helicopter.
const LAYER := 32
const SPEED := 3.6
const ATTACK_RANGE := 1.15
const ATTACK_DAMAGE := 7.0
const ATTACK_RECOVERY := 0.85
const LIFETIME := 30.0
const MODEL_SCALE := 0.62
## Hits needed to knock one out.
const HITS := 2

var minion_id: int = 0
var owner_id: int = 0
## Negative IDs below the bot range, so bots and combat code can key targets by ID.
var actor_id: int:
	get:
		return -1000 - minion_id
var health: float = HITS
var dead_until: float = 0.0
var protected_until: float = 0.0
var aim_height: float = 0.38
var simulation_enabled: bool = true
var target_id: int = 0
var life: float = LIFETIME

var _route := PackedVector3Array()
var _waypoint: int = 0
var _route_at: float = 0.0
var _choose_at: float = 0.0
var _attack_at: float = 0.0
var _punch: float = 0.0
var _stride: float = 0.0
var _snapshot: Dictionary = {}
var _art: Node3D
var _legs: Array[Node3D] = []
var _arms: Array[Node3D] = []


func _ready() -> void:
	collision_layer = LAYER
	collision_mask = 1 | 4 | LAYER
	floor_snap_length = 0.35
	floor_max_angle = deg_to_rad(50.0)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.36, 0.56, 0.36)
	shape.shape = box
	shape.position = Vector3.UP * 0.28
	add_child(shape)
	_build_art()
	set_meta("minion", true)


func _build_art() -> void:
	_art = Node3D.new()
	_art.name = "Art"
	add_child(_art)
	# The monitor's screen, bezel and tube; the stand is replaced by legs.
	var body := Catalog.make_model("monitor", PackedStringArray(["screen", "bezel", "tube"]))
	body.scale = Vector3.ONE * MODEL_SCALE
	# Recipe geometry starts ~0.12 m up; lift it so its base sits on the hips.
	body.position = Vector3(0, 0.22 - 0.12 * MODEL_SCALE, 0)
	_art.add_child(body)
	var limb_material := StandardMaterial3D.new()
	limb_material.albedo_color = Catalog.DARK
	limb_material.roughness = 0.7
	var hand_material := StandardMaterial3D.new()
	hand_material.albedo_color = Catalog.STEEL
	hand_material.metallic = 0.4
	for side in [-1.0, 1.0]:
		var hip := Node3D.new()
		hip.position = Vector3(0.09 * side, 0.22, 0.0)
		_art.add_child(hip)
		hip.add_child(_limb(Vector3(0.045, 0.2, 0.045), Vector3(0, -0.1, 0), limb_material))
		hip.add_child(_limb(Vector3(0.08, 0.03, 0.11), Vector3(0, -0.205, -0.02), hand_material))
		_legs.append(hip)
		var shoulder := Node3D.new()
		shoulder.position = Vector3(0.19 * side, 0.36, -0.02)
		_art.add_child(shoulder)
		shoulder.add_child(_limb(Vector3(0.035, 0.17, 0.035), Vector3(0, -0.085, 0), limb_material))
		shoulder.add_child(_limb(Vector3(0.06, 0.06, 0.06), Vector3(0, -0.18, 0), hand_material))
		_arms.append(shoulder)


func _limb(size: Vector3, at: Vector3, material: Material) -> MeshInstance3D:
	var mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	mesh.mesh = box
	mesh.material_override = material
	mesh.position = at
	return mesh


## Server-only: pick the nearest enemy, walk the arena graph to it, and punch in range.
func simulate(delta: float, game: Node) -> void:
	if not simulation_enabled or health <= 0.0:
		return
	var now: float = game._now()
	life -= delta
	if not is_on_floor():
		velocity.y -= 18.0 * delta
	else:
		velocity.y = maxf(velocity.y, -1.0)
	if now >= _choose_at:
		_choose_at = now + 0.4
		target_id = _closest_enemy(game, now)
		_route_at = 0.0
	var target: Node3D = game.combatant(target_id)
	var horizontal := Vector3.ZERO
	if is_instance_valid(target) and float(target.get("health")) > 0.0:
		var goal: Vector3 = target.global_position
		var flat := Vector3(goal.x - global_position.x, 0.0, goal.z - global_position.z)
		var close := flat.length() < ATTACK_RANGE and absf(goal.y - global_position.y) < 1.2
		if close:
			_face(flat, delta)
			if now >= _attack_at:
				_attack_at = now + ATTACK_RECOVERY
				_punch = 1.0
				game.minion_attack(self, target)
		else:
			if now >= _route_at and is_instance_valid(game.arena) and game.arena.navigation_ready:
				_route_at = now + 0.7
				_route = game.arena.get_route(global_position, goal)
				_waypoint = 0
			while _waypoint < _route.size() and Vector2(global_position.x, global_position.z).distance_to(Vector2(_route[_waypoint].x, _route[_waypoint].z)) < 0.45:
				_waypoint += 1
			var next: Vector3 = _route[_waypoint] if _waypoint < _route.size() else goal
			horizontal = Vector3(next.x - global_position.x, 0.0, next.z - global_position.z)
			# Head straight in for the last few metres on the same floor.
			if flat.length() < 3.0 and absf(goal.y - global_position.y) < 0.8:
				horizontal = flat
			horizontal = horizontal.normalized() * SPEED
			_face(horizontal, delta)
	if is_on_floor():
		velocity.x = move_toward(velocity.x, horizontal.x, 30.0 * delta)
		velocity.z = move_toward(velocity.z, horizontal.z, 30.0 * delta)
	move_and_slide()


func _face(direction: Vector3, delta: float) -> void:
	if direction.length_squared() < 0.0001:
		return
	var yaw := atan2(-direction.x, -direction.z)
	rotation.y = rotation.y + clampf(wrapf(yaw - rotation.y, -PI, PI), -delta * 10.0, delta * 10.0)


func _closest_enemy(game: Node, now: float) -> int:
	var best := INF
	var chosen := 0
	for actor: Node3D in game.actors.values():
		if int(actor.get("actor_id")) == owner_id or float(actor.get("health")) <= 0.0 or float(actor.get("dead_until")) > now:
			continue
		# Employees in the break room are in the safe zone.
		if float(actor.get("protected_until")) > now or game.arena.in_break_room(actor.position):
			continue
		var score := global_position.distance_to(actor.global_position)
		if absf(actor.global_position.y - global_position.y) > 1.8:
			score += 8.0
		if score < best:
			best = score
			chosen = int(actor.get("actor_id"))
	for other: RumbleMinion in game.minions.values():
		if other == self or other.owner_id == owner_id or other.health <= 0.0:
			continue
		var score := global_position.distance_to(other.global_position)
		if absf(other.global_position.y - global_position.y) > 1.8:
			score += 8.0
		if score < best:
			best = score
			chosen = other.actor_id
	return chosen


func _process(delta: float) -> void:
	if not simulation_enabled and not _snapshot.is_empty():
		global_transform = global_transform.interpolate_with(_snapshot["t"], 1.0 - exp(-18.0 * delta))
		velocity = _snapshot.get("v", Vector3.ZERO)
		_punch = maxf(_punch, float(_snapshot.get("p", 0.0)))
	# Waddle: legs and arms swing with ground speed; a punch thrusts both arms.
	var speed := Vector2(velocity.x, velocity.z).length()
	_stride += delta * (4.0 + speed * 3.5)
	var swing := sin(_stride) * clampf(speed / SPEED, 0.0, 1.0) * 0.8
	_punch = maxf(0.0, _punch - delta * 4.0)
	if _legs.size() == 2:
		_legs[0].rotation.x = swing
		_legs[1].rotation.x = -swing
		_arms[0].rotation.x = -swing * 0.8 + _punch * 1.6
		_arms[1].rotation.x = swing * 0.8 + _punch * 1.6
	if is_instance_valid(_art):
		_art.position.y = absf(sin(_stride)) * 0.03 * clampf(speed, 0.0, 1.0)
		# A damaged bot walks dented: tilted, with a flickering screen.
		var damaged := health < HITS
		_art.rotation.z = 0.2 if damaged else 0.0
		if damaged and _art.get_child_count() > 0:
			var screen := _art.get_child(0).get_node_or_null("screen") as Node3D
			if screen:
				screen.visible = fmod(_stride, 1.3) > 0.25


func take_hit() -> bool:
	health = maxf(0.0, health - 1.0)
	return health <= 0.0


func capture_physics() -> Dictionary:
	return {"id": minion_id, "owner": owner_id, "t": global_transform, "v": velocity, "p": _punch, "h": health}


func apply_physics(state: Dictionary, snap: bool = false) -> void:
	_snapshot = state.duplicate()
	owner_id = int(state.get("owner", owner_id))
	health = float(state.get("h", health))
	if snap:
		global_transform = state["t"]
		reset_physics_interpolation()
