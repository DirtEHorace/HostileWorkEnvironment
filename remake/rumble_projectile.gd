class_name RumbleProjectile
extends RigidBody3D

signal contacted(projectile: RumbleProjectile, collider: Object, at: Vector3, normal: Vector3)
signal expired(projectile: RumbleProjectile)

const Catalog = preload("res://remake/weapon_catalog.gd")
const MAX_LIFE := 25.0
const FLIGHT_LAYER := 8
const DEBRIS_LAYER := 64
## Held furniture shielding its holder; projectiles strike it before the actor.
const SHIELD_LAYER := 128

var projectile_id: int = 0
var owner_id: int = 0
var kind: String = "chair"
var component_id: String = ""
var heavy: bool = false
var charged: float = 0.0:
	set(value):
		charged = clampf(value, 0.0, 1.0)
var damage: float = 0.0
var knockback: float = 0.0
var radius: float = 0.0
var velocity: Vector3:
	get:
		return linear_velocity
	set(value):
		linear_velocity = value
var life: float = MAX_LIFE
var owner_body: Node
var simulation_enabled: bool = true:
	set(value):
		simulation_enabled = value
		freeze = not value
		gravity_scale = 1.0 if value else 0.0
var armed: bool = true:
	set(value):
		armed = value
		set_meta("armed", value)
		# Spent pieces stay physical against the world and each other, but
		# neither they nor the player rig request contact with each other.
		var layer := FLIGHT_LAYER if value else DEBRIS_LAYER
		if collision_layer != layer:
			collision_layer = layer
			collision_mask = 1 | 4 | FLIGHT_LAYER | DEBRIS_LAYER | SHIELD_LAYER | (2 | 16 | 32 if value else 0)
var impact_velocity: Vector3 = Vector3.ZERO

var _model: Node3D
var _special: String = ""
var _contacts: Dictionary = {}
var _victims: Dictionary = {}
var _owner_rids: Array[RID] = []
var _throw_serial: int = 0
var _throw_age: float = 0.0
var _throw_origin: Vector3
var _slow_time: float = 0.0
var _expired: bool = false
var _previous_velocity: Vector3 = Vector3.ZERO
var _memo_heading := Vector3.ZERO
var _memo_drift := Vector3.ZERO
var _snapshot: Dictionary = {}


func _ready() -> void:
	var ids := Catalog.component_ids(kind)
	if component_id not in ids:
		component_id = ids[0]
	var descriptor: Dictionary = Catalog.component(kind, component_id)
	if Catalog.FOOD.has(kind):
		life = float(Catalog.FOOD[kind].throw_life)
	var bounds: AABB = descriptor["bounds"]
	mass = maxf(0.001, float(descriptor["mass"]))
	radius = bounds.size.length() * 0.5
	_special = descriptor["special"]
	continuous_cd = true
	contact_monitor = true
	max_contacts_reported = 32
	physics_material_override = PhysicsMaterial.new()
	physics_material_override.bounce = 0.25
	physics_material_override.friction = 0.65
	for entry: Dictionary in Catalog.physics_shapes(kind, PackedStringArray([component_id])):
		var collision := CollisionShape3D.new()
		collision.shape = entry["shape"].duplicate()
		collision.shape.margin = 0.001
		var placement: Transform3D = entry["transform"]
		placement.origin -= bounds.get_center()
		collision.transform = placement
		add_child(collision)
	_model = Catalog.make_component_model(kind, component_id, true)
	add_child(_model)
	set_meta("component_id", component_id)
	set_meta("owner_id", owner_id)
	armed = armed
	simulation_enabled = simulation_enabled
	if is_office_rocket():
		gravity_scale = 0.0
		linear_damp_mode = DAMP_MODE_REPLACE
		linear_damp = 0.0
		if DisplayServer.get_name() != "headless":
			_start_memo_trail()
	_throw_origin = global_position
	_previous_velocity = linear_velocity
	sleeping_state_changed.connect(_sleep_changed)


func is_office_rocket() -> bool:
	return kind == "rpg" and component_id == "memo"


func enable_handheld_drift() -> void:
	_memo_heading = linear_velocity.normalized()
	_memo_drift = global_basis.x.rotated(_memo_heading, randf() * TAU)


func _start_memo_trail() -> void:
	var smoke := CPUParticles3D.new()
	smoke.local_coords = false
	smoke.amount = 44
	smoke.lifetime = 0.85
	smoke.gravity = Vector3.UP * 0.8
	smoke.spread = 180
	smoke.initial_velocity_max = 0.6
	smoke.scale_amount_min = 0.7
	smoke.scale_amount_max = 1.4
	smoke.color_ramp = Gradient.new()
	smoke.color_ramp.offsets = PackedFloat32Array([0, 0.15, 1])
	smoke.color_ramp.colors = PackedColorArray([Color("ffbd4b"), Color("aaa59d"), Color("ccc8bc00")])
	var puff := SphereMesh.new()
	puff.radius = 0.18
	puff.height = 0.36
	puff.radial_segments = 6
	puff.rings = 3
	var paint := StandardMaterial3D.new()
	paint.vertex_color_use_as_albedo = true
	paint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	puff.material = paint
	smoke.mesh = puff
	smoke.position.z = 0.2
	add_child(smoke)


func _sleep_changed() -> void:
	if simulation_enabled and sleeping:
		armed = false


func arm(new_owner: int, owner_rids: Array[RID]) -> void:
	if new_owner != owner_id:
		owner_body = null
	for rid in _owner_rids:
		PhysicsServer3D.body_remove_collision_exception(get_rid(), rid)
	_owner_rids = owner_rids.duplicate()
	for rid in _owner_rids:
		PhysicsServer3D.body_add_collision_exception(get_rid(), rid)
		var node := instance_from_id(PhysicsServer3D.body_get_object_instance_id(rid)) as Node
		while is_instance_valid(node):
			if "actor_id" in node and int(node.get("actor_id")) == new_owner:
				owner_body = node
				break
			node = node.get_parent()
	owner_id = new_owner
	set_meta("owner_id", owner_id)
	_throw_serial += 1
	_contacts.clear()
	_victims.clear()
	_throw_age = 0.0
	_throw_origin = global_position if is_inside_tree() else position
	_slow_time = 0.0
	_expired = false
	if not Catalog.FOOD.has(kind):
		life = Catalog.DESK_GRENADE_FUSE if kind in Catalog.DESK_GRENADES else MAX_LIFE
	armed = true
	sleeping = false
	_previous_velocity = linear_velocity
	impact_velocity = linear_velocity


func has_hit(actor_id: int) -> bool:
	return _victims.has(actor_id)


func record_hit(actor_id: int) -> void:
	_victims[actor_id] = true


func simulate(delta: float) -> void:
	if not simulation_enabled or _expired or delta <= 0.0 or not is_inside_tree():
		return
	life = maxf(0.0, life - delta)
	_throw_age += delta
	if armed and not _memo_heading.is_zero_approx():
		var bend := tan(deg_to_rad(3.0)) * smoothstep(10.0, 36.0, global_position.distance_to(_throw_origin))
		linear_velocity = (_memo_heading + _memo_drift * bend).normalized() * linear_velocity.length()
	if _throw_age >= 0.3 and global_position.distance_to(_throw_origin) > radius + 0.5:
		for rid in _owner_rids:
			PhysicsServer3D.body_remove_collision_exception(get_rid(), rid)
		_owner_rids.clear()
	if armed and _special == "rocket" and charged >= 0.8 and linear_velocity.length() < 24.0:
		apply_central_force(linear_velocity.normalized() * mass * 9.0)
	if life <= 0.0:
		armed = false
		if kind not in Catalog.OBJECTIVE_ITEMS:
			_expired = true
			expired.emit(self)


func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	if not simulation_enabled:
		return
	if state.sleeping:
		armed = false
	if state.linear_velocity.length() < 2.0:
		_slow_time += state.step
		if _slow_time >= 0.5:
			armed = false
	else:
		_slow_time = 0.0
	if armed:
		for index in state.get_contact_count():
			var collider_id := state.get_contact_collider_id(index)
			if _contacts.has(collider_id) or state.get_contact_collider(index) in _owner_rids:
				continue
			var collider := instance_from_id(collider_id)
			if not is_instance_valid(collider):
				continue
			if is_instance_valid(owner_body) and (collider == owner_body or (collider is Node and owner_body.is_ancestor_of(collider))):
				continue
			_contacts[collider_id] = true
			var incoming := _previous_velocity
			if incoming.is_zero_approx():
				incoming = state.get_contact_local_velocity_at_position(index)
			# Godot's contact positions and normals are world-space, despite 'local' in the API name.
			_deliver_contact.call_deferred(_throw_serial, collider_id,
				state.get_contact_local_position(index), state.get_contact_local_normal(index), incoming)
	_previous_velocity = state.linear_velocity


func _deliver_contact(serial: int, collider_id: int, at: Vector3, normal: Vector3, incoming: Vector3) -> void:
	if serial != _throw_serial or not armed or not simulation_enabled or _expired:
		return
	var collider := instance_from_id(collider_id)
	if not is_instance_valid(collider) or is_queued_for_deletion():
		return
	impact_velocity = incoming
	contacted.emit(self, collider, at, normal)


func capture_physics() -> Dictionary:
	return {"t": global_transform, "v": linear_velocity, "w": angular_velocity,
		"sleep": sleeping, "armed": armed}


func apply_physics(state: Dictionary, snap: bool = false) -> void:
	if simulation_enabled:
		return
	_snapshot = state.duplicate()
	linear_velocity = state["v"]
	angular_velocity = state["w"]
	sleeping = bool(state["sleep"])
	armed = bool(state["armed"])
	if snap:
		global_transform = state["t"]
		reset_physics_interpolation()


func _process(delta: float) -> void:
	if not simulation_enabled and not _snapshot.is_empty():
		global_transform = global_transform.interpolate_with(_snapshot["t"], 1.0 - exp(-18.0 * delta))
